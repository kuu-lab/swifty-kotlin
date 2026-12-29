@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeFileSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func nativeFileMembersKeepTheirRuntimeFactoriesAndGetter(profile: StdlibProfile) throws {
        let libraryPath = "__bundled_native/File.kt"
        let library = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == libraryPath
        })
        let companionPath = "__bundled_java/io/File.kt"
        let companion = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == companionPath
        })
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasm.contains { $0.path == libraryPath })
        let expected = [
            "__kk_file_new": 1,
            "__kk_file_new_parent_child": 2,
            "__kk_file_path": 1,
        ]

        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let path = "native-file-consumer.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: path, contents: Data("""
            import java.io.File
            import kotlin.io.path.marker

            fun one(): String = File(path = "parent").path
            fun two(): String = File(parent = "parent", child = "child").path
            fun slash(): String = File.separator
            fun packageIsSeparate(): String = marker()
            """.utf8))
            _ = manager.addFile(path: "path-package.kt", contents: Data("""
            package kotlin.io.path
            fun marker(): String = "/"
            """.utf8))
            _ = manager.addFile(path: companion.path, contents: companion.contents, origin: .bundledStdlib)
            if bundled {
                _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "NativeFileSourceOwnership", inputs: [path, "path-package.kt"],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            let ownerName = ["java", "io", "File"].map(ctx.interner.intern)
            let owners = sema.symbols.lookupAll(fqName: ownerName)
            #expect(owners.count == 1)
            let owner = try #require(owners.first)
            let pathMembers = sema.symbols.lookupAll(fqName: ownerName + [ctx.interner.intern("path")])
            #expect(pathMembers.count == 1)
            let pathMember = try #require(pathMembers.first)
            #expect(sema.symbols.parentSymbol(for: pathMember) == owner)
            #expect(sema.symbols.propertyType(for: pathMember) == sema.types.stringType)
            var seen: [String: Int] = [:]
            for declaration in module.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for instruction in function.body {
                    guard case let .call(symbol, name, arguments, _, canThrow, _, _, _) = instruction,
                          let arity = expected[ctx.interner.resolve(name)]
                    else { continue }
                    seen[ctx.interner.resolve(name), default: 0] += 1
                    #expect(arguments.count == arity)
                    #expect(!canThrow)
                    let member = try #require(symbol.flatMap(sema.symbols.symbol))
                    #expect(sema.symbols.parentSymbol(for: member.id) == owner)
                    #expect(member.declSite.map { manager.path(of: $0.start.file) } == (bundled ? libraryPath : nil))
                }
            }
            #expect(seen == ["__kk_file_new": 1, "__kk_file_new_parent_child": 1, "__kk_file_path": 2])

            if bundled {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let members = decoded.filter {
                    $0.fqName.hasPrefix("java.io.File.") && $0.externalLinkName.map { expected[$0] != nil } == true
                }
                #expect(members.count == expected.count)
                #expect(members.first { $0.fqName == "java.io.File.path" }?.externalLinkName == "__kk_file_path")
            }
        }
    }
}

@Suite
struct NativeResourceHelperSourceOwnershipTests {
    private let consumer = """
    import kotlin.io.resourceExists
    import kotlin.io.readResourceAsText

    fun exists(name: String): Boolean = resourceExists(name = name)
    fun text(name: String): String? =
        try { readResourceAsText(name = name) } catch (failure: Throwable) { null }
    """
    private let linkage = ["resourceExists": "__kk_resource_exists", "readResourceAsText": "__kk_readResourceAsText"]

    @Test(arguments: StdlibProfile.allCases)
    func bundledResourcesKeepResultAndExceptionABI(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_native/ResourceHelpers.kt"
        let library = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasm.contains { $0.path == sourcePath })

        let input = "resource-helpers-consumer.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: input, contents: Data(consumer.utf8))
        _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
        let ctx = CompilationContext(options: CompilerOptions(
            moduleName: "NativeResourceHelperSourceOwnership", inputs: [input],
            outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(), includeStdlib: false,
            allowDefaultStdlibLibrary: false, stdlibProfile: profile
        ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
        try runToKIR(ctx)
        try verifyResourceABI(in: ctx) { id in
            ctx.sema?.symbols.symbol(id)?.declSite.map { manager.path(of: $0.start.file) } == sourcePath
        }

        let sema = try #require(ctx.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
            interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
        )
        let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
        let publicSymbols = decoded.filter { $0.externalLinkName.map { linkage.values.contains($0) } == true }
        #expect(publicSymbols.count == linkage.count)
        #expect(Set(publicSymbols.compactMap(\.externalLinkName)) == Set(linkage.values))
    }

    @Test
    func importedResourcesKeepResultAndExceptionABI() throws {
        // Shared artifact cache, rather than rebuilding stdlib per profile.
        let mode = NativeStdlibOwnershipMode.artifact
        let ctx = try mode.context(for: consumer)
        try BuildKIRPhase().run(ctx)
        try verifyResourceABI(in: ctx) { mode.matchesOrigin(of: $0, in: ctx) }
    }

    @Test(arguments: [false, true])
    func missingResourceDeclarationsAreNotInvented(isWasm: Bool) throws {
        let target: TargetTriple = isWasm ? .wasmWASI : .hostDefault()
        let path = "missing-resource-declarations.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        fun exists(name: String): Boolean = resourceExists(name = name)
        fun text(name: String): String = readResourceAsText(name = name)
        """.utf8))
        let ctx = CompilationContext(options: CompilerOptions(
            moduleName: "MissingResourceDeclarations", inputs: [path],
            outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
            allowDefaultStdlibLibrary: false
        ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0023", "KSWIFTK-SEMA-0023"])
        let sema = try #require(ctx.sema)
        for name in linkage.keys {
            #expect(errors.filter { $0.message.contains("'\(name)'") }.count == 1)
            #expect(sema.symbols.lookupAll(fqName: ["kotlin", "io", name].map(ctx.interner.intern)).isEmpty)
        }
    }

    @Test(arguments: [false, true])
    func localResourceNamesUseOrdinaryDeclarations(isWasm: Bool) throws {
        let target: TargetTriple = isWasm ? .wasmWASI : .hostDefault()
        let path = "local-resource-declarations.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        package consumer
        fun resourceExists(name: String): Boolean = true
        fun readResourceAsText(name: String): String = name
        fun probe(name: String): String =
            if (resourceExists(name = name)) readResourceAsText(name = name) else ""
        """.utf8))
        let ctx = CompilationContext(options: CompilerOptions(
            moduleName: "LocalResourceDeclarations", inputs: [path],
            outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
            allowDefaultStdlibLibrary: false
        ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let owners = try linkage.keys.map { name in
            try #require(ctx.symbol("consumer.\(name)"))
        }
        for owner in owners {
            #expect(sema.symbols.isSourceBackedSymbol(owner))
            #expect(sema.symbols.externalLinkName(for: owner) == nil)
        }
        let calls = module.arena.declarations.flatMap { declaration -> [SymbolID] in
            guard case let .function(function) = declaration else { return [] }
            return function.body.compactMap { instruction in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction, owners.contains(symbol)
                else { return nil }
                return symbol
            }
        }
        #expect(calls.count == owners.count)
        #expect(Set(calls) == Set(owners))
    }

    private func verifyResourceABI(
        in ctx: CompilationContext, matchesOrigin: (SymbolID) -> Bool
    ) throws {
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        var byABI: [String: SymbolID] = [:]
        for (name, abi) in linkage {
            let declarations = sema.symbols.lookupAll(fqName: ["kotlin", "io", name].map(ctx.interner.intern))
            #expect(declarations.count == 1)
            let id = try #require(declarations.first)
            let signature = try #require(sema.symbols.functionSignature(for: id))
            #expect(matchesOrigin(id))
            #expect(signature.parameterTypes == [sema.types.stringType])
            let expectedType = name == "resourceExists" ? sema.types.booleanType : sema.types.stringType
            #expect(signature.returnType == expectedType)
            #expect(sema.symbols.externalLinkName(for: id) == abi)
            byABI[abi] = id
        }

        let calls = module.arena.declarations.flatMap { declaration -> [KIRInstruction] in
            guard case let .function(function) = declaration else { return [] }
            return function.body
        }
        var seen: Set<String> = []
        for instruction in calls {
            guard case let .call(symbol, name, arguments, _, _, _, _, _) = instruction,
                  let original = byABI[ctx.interner.resolve(name)]
            else { continue }
            #expect(symbol == original)
            #expect(arguments.count == 1)
            let inserted = seen.insert(ctx.interner.resolve(name)).inserted
            #expect(inserted)
        }
        #expect(seen == Set(byABI.keys))

        try LoweringPhase().run(ctx)
        let lowered = try #require(ctx.kir)
        var throwability: [String: Bool] = [:]
        for declaration in lowered.arena.declarations {
            guard case let .function(function) = declaration else { continue }
            for instruction in function.body {
                guard case let .call(_, name, _, _, canThrow, thrownResult, _, _) = instruction,
                      byABI[ctx.interner.resolve(name)] != nil
                else { continue }
                let abi = ctx.interner.resolve(name)
                throwability[abi] = canThrow
                #expect((thrownResult != nil) == (abi == "__kk_readResourceAsText"))
            }
        }
        #expect(throwability == ["__kk_resource_exists": false, "__kk_readResourceAsText": true])
    }
}
