@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BufferedWriterDispatchSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func sourceOverridesKeepWriterSlotsAndExceptionABI(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_java/io/BufferedWriter.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let wasmSource = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
            .first { $0.path == sourcePath }
        let linkage = [
            "write": "__kk_buffered_writer_write",
            "flush": "__kk_buffered_writer_flush",
            "close": "__kk_buffered_writer_close_throwing",
        ]
        let slots = ["write": 0, "flush": 1, "close": 2]
        for (target, library) in [
            (TargetTriple.hostDefault(), nil), (.hostDefault(), source),
            (.wasmWASI, nil), (.wasmWASI, wasmSource),
        ] {
            let path = "buffered-writer-consumer.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: path, contents: Data("""
            import java.io.BufferedWriter
            import java.io.Writer

            fun throughBase(writer: Writer) {
                writer.write("a")
                writer.flush()
                writer.close()
            }

            fun throughConcrete(writer: BufferedWriter) {
                writer.write(text = "a")
                writer.flush()
                writer.close()
            }
            """.utf8))
            if let library {
                _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "BufferedWriterDispatchSourceOwnership", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            for (functionName, owner) in [("throughBase", "Writer"), ("throughConcrete", "BufferedWriter")] {
                let function = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
                    guard case let .function(function) = entry, ctx.interner.resolve(function.name) == functionName
                    else { return nil }
                    return function
                }.first)
                var seen: Set<String> = []
                for instruction in function.body {
                    let symbol: SymbolID?
                    let arguments: [KIRExprID]
                    let dispatch: KIRDispatchKind?
                    let canThrow: Bool
                    switch (owner, instruction) {
                    case let ("Writer", .virtualCall(chosen, _, _, args, _, throwing, _, plan)):
                        (symbol, arguments, canThrow, dispatch) = (chosen, args, throwing, plan)
                    case let ("BufferedWriter", .call(chosen, _, args, _, throwing, thrown, _, _)):
                        #expect(thrown != nil)
                        (symbol, arguments, canThrow, dispatch) = (chosen, args, throwing, nil)
                    default:
                        continue
                    }
                    guard let member = symbol.flatMap(sema.symbols.symbol) else { continue }
                    let method = ctx.interner.resolve(member.name)
                    guard let expectedABI = linkage[method], let expectedSlot = slots[method] else { continue }
                    let inserted = seen.insert(method).inserted
                    #expect(inserted)
                    #expect(member.fqName.map(ctx.interner.resolve) == ["java", "io", owner, method])
                    #expect(sema.symbols.externalLinkName(for: member.id) == expectedABI)
                    #expect(dispatch == (owner == "Writer" ? .vtable(slot: expectedSlot) : nil))
                    #expect(arguments.count == (method == "write" ? 1 : 0) + (owner == "Writer" ? 0 : 1))
                    #expect(canThrow)
                    let sourceOrigin = owner == "BufferedWriter" && library != nil ? sourcePath : nil
                    #expect(member.declSite.map { manager.path(of: $0.start.file) } == sourceOrigin)
                }
                #expect(seen == Set(linkage.keys))
            }

            if library != nil {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let found = decoded.filter { $0.fqName.hasPrefix("java.io.BufferedWriter.") }.compactMap(\.externalLinkName)
                #expect(Set(found).isSuperset(of: linkage.values))
            }
        }
    }
}
