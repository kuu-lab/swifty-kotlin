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
    @Test(arguments: StdlibProfile.allCases)
    func bundledResourcesKeepResultAndExceptionABI(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_native/ResourceHelpers.kt"
        let library = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let wasm = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasm.contains { $0.path == sourcePath })
        let linkage = ["resourceExists": "__kk_resource_exists", "readResourceAsText": "__kk_readResourceAsText"]
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let input = "resource-helpers-consumer.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: input, contents: Data("""
            import kotlin.io.resourceExists
            import kotlin.io.readResourceAsText

            fun exists(name: String): Boolean = resourceExists(name = name)
            fun text(name: String): String? =
                try { readResourceAsText(name = name) } catch (failure: Throwable) { null }
            """.utf8))
            if bundled {
                _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "NativeResourceHelperSourceOwnership", inputs: [input],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            var byABI: [String: SymbolID] = [:]
            for (name, abi) in linkage {
                let declarations = sema.symbols.lookupAll(fqName: ["kotlin", "io", name].map(ctx.interner.intern))
                #expect(declarations.count == 1)
                let id = try #require(declarations.first)
                let symbol = try #require(sema.symbols.symbol(id))
                let signature = try #require(sema.symbols.functionSignature(for: id))
                #expect(symbol.declSite.map { manager.path(of: $0.start.file) } == (bundled ? sourcePath : nil))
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

            if bundled {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let publicSymbols = decoded.filter { $0.externalLinkName.map { byABI[$0] != nil } == true }
                #expect(publicSymbols.count == linkage.count)
                #expect(Set(publicSymbols.compactMap(\.externalLinkName)) == Set(linkage.values))
            }
        }
    }
}
