@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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
