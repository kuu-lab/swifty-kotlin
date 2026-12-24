@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeSequenceInputStreamSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func nativeSequenceStreamKeepsTypedDispatchAndExceptionABI(profile: StdlibProfile) throws {
        let sourcePath = "__bundled_native/SequenceInputStream.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == sourcePath
        })
        let wasmSources = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
        #expect(!wasmSources.contains { $0.path == sourcePath })
        let linkage = [
            "__kk_sequence_input_stream_new": 2,
            "__kk_sequence_input_stream_read": 1,
            "__kk_sequence_input_stream_available_throwing": 1,
            "__kk_sequence_input_stream_close_throwing": 1,
        ]
        var baselineThrowability: [String: Bool] = [:]
        for (target, bundled) in [(TargetTriple.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false)] {
            let path = "sequence-stream-consumer.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: path, contents: Data("""
            import java.io.InputStream
            import java.io.SequenceInputStream

            fun make(first: InputStream, second: InputStream): SequenceInputStream =
                SequenceInputStream(first = first, second = second)
            fun next(stream: SequenceInputStream): Int = stream.read()
            fun ready(stream: SequenceInputStream): Int = stream.available()
            fun close(stream: SequenceInputStream): Unit = stream.close()
            fun viaBase(stream: InputStream): Int = stream.read()
            """.utf8))
            if bundled {
                _ = manager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "NativeSequenceInputStreamSourceOwnership", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            let ownerName = ["java", "io", "SequenceInputStream"].map(ctx.interner.intern)
            let owners = sema.symbols.lookupAll(fqName: ownerName)
            #expect(owners.count == 1)
            let owner = try #require(owners.first)
            var throwability: [String: Bool] = [:]
            var baseReads = 0
            for declaration in module.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for instruction in function.body {
                    if case let .virtualCall(symbol, _, _, arguments, _, canThrow, _, _) = instruction,
                       ctx.interner.resolve(function.name) == "viaBase",
                       let member = symbol.flatMap(sema.symbols.symbol),
                       member.fqName.map(ctx.interner.resolve) == ["java", "io", "InputStream", "read"]
                    {
                        #expect(arguments.isEmpty)
                        #expect(canThrow)
                        baseReads += 1
                    }
                    guard case let .call(symbol, name, arguments, _, canThrow, _, _, _) = instruction,
                          let arity = linkage[ctx.interner.resolve(name)]
                    else { continue }
                    let label = ctx.interner.resolve(name)
                    let previous = throwability.updateValue(canThrow, forKey: label)
                    #expect(previous == nil)
                    #expect(arguments.count == arity)
                    let member = try #require(symbol.flatMap(sema.symbols.symbol))
                    #expect(sema.symbols.parentSymbol(for: member.id) == owner)
                    #expect(member.declSite.map { manager.path(of: $0.start.file) } == (bundled ? sourcePath : nil))
                }
            }
            #expect(baseReads == 1)
            #expect(throwability.count == linkage.count)
            #expect(throwability["__kk_sequence_input_stream_read"] == true)
            #expect(throwability["__kk_sequence_input_stream_available_throwing"] == true)
            #expect(throwability["__kk_sequence_input_stream_close_throwing"] == true)
            if bundled || target.isWasm {
                #expect(throwability == baselineThrowability)
            } else {
                baselineThrowability = throwability
            }

            if bundled {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let members = decoded.filter { $0.fqName.hasPrefix("java.io.SequenceInputStream.") }
                #expect(Set(members.compactMap(\.externalLinkName)) == Set(linkage.keys))
            }
        }
    }
}
