@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BufferedStreamSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func scalarMembersPreserveDirectAndBaseDispatch(profile: StdlibProfile) throws {
        let pathByLink = [
            "__kk_buffered_reader_read": "__bundled_java/io/BufferedReader.kt",
            "__kk_buffered_writer_new_line": "__bundled_java/io/BufferedWriter.kt",
        ]
        let conveniencePathByLink = [
            "__kk_buffered_reader_readLines": "__bundled_java/io/BufferedReader.kt",
            "__kk_buffered_reader_iterator": "__bundled_java/io/BufferedReader.kt",
        ]
        let allPathByLink = pathByLink.merging(conveniencePathByLink) { original, _ in original }
        let selectedPaths = Set(pathByLink.values)
        let source = try BundledStdlib.collectBundledStdlibSources(profile: profile).filter { selectedPaths.contains($0.path) }
        try #require(Set(source.map(\.path)) == selectedPaths)
        let wasmSource = try BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true)
            .filter { selectedPaths.contains($0.path) }
        var baseCalls: [String: Bool] = [:]
        for (target, sources) in [
            (TargetTriple.hostDefault(), []), (.hostDefault(), source),
            (.wasmWASI, []), (.wasmWASI, wasmSource),
        ] {
            let path = "buffered-stream-consumer.kt"
            let manager = SourceManager()
            var consumer = """
            import java.io.BufferedReader
            import java.io.BufferedWriter
            import java.io.Reader
            import java.io.Writer

            fun one(reader: BufferedReader): Int = reader.read()
            fun line(writer: BufferedWriter): Boolean =
                try { writer.newLine(); true } catch (problem: Throwable) { false }
            fun expert(reader: Reader, buffer: CharArray): Int = reader.read(buffer, 0, 1)
            fun flush(writer: Writer): Unit = writer.flush()
            """
            if !sources.isEmpty {
                consumer += """

                fun lines(reader: BufferedReader): List<out String> = reader.readLines()
                fun entries(reader: BufferedReader): Iterator<out String> = reader.iterator()
                """
            }
            _ = manager.addFile(path: path, contents: Data(consumer.utf8))
            for input in sources {
                _ = manager.addFile(path: input.path, contents: input.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "BufferedStreamSourceOwnership", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ), sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            var directCalls: [String: Bool] = [:]
            var baseFlushes = 0
            var baseReads = 0
            for declaration in module.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for instruction in function.body {
                    if case let .virtualCall(symbol, _, _, arguments, _, canThrow, _, _) = instruction,
                       let member = symbol.flatMap(sema.symbols.symbol),
                       member.fqName.map(ctx.interner.resolve) == ["java", "io", "Writer", "flush"]
                    {
                        #expect(canThrow)
                        #expect(arguments.isEmpty)
                        baseFlushes += 1
                    }
                    if case let .call(_, name, arguments, _, _, _, _, _) = instruction,
                       ctx.interner.resolve(function.name) == "expert",
                       ctx.interner.resolve(name) == "__kk_reader_read_range"
                    {
                        // Reader range reads use a direct bridge; the runtime
                        // dispatches to the concrete Reader as needed.
                        #expect(arguments.count == 4)
                        baseReads += 1
                    }
                    guard case let .call(symbol, name, arguments, _, canThrow, _, _, _) = instruction,
                          let ownerFile = allPathByLink[ctx.interner.resolve(name)]
                    else { continue }
                    let previous = directCalls.updateValue(canThrow, forKey: ctx.interner.resolve(name))
                    #expect(previous == nil)
                    #expect(arguments.count == 1)
                    let member = try #require(symbol.flatMap(sema.symbols.symbol))
                    let owner = ownerFile.hasSuffix("BufferedReader.kt") ? "BufferedReader" : "BufferedWriter"
                    #expect(Array(member.fqName.dropLast()).map(ctx.interner.resolve) == ["java", "io", owner])
                    let expectedOrigin = sources.contains { $0.path == ownerFile } ? ownerFile : nil
                    #expect(member.declSite.map { manager.path(of: $0.start.file) } == expectedOrigin)
                }
            }
            let expectedLinks = sources.isEmpty ? Set(pathByLink.keys) : Set(allPathByLink.keys)
            #expect(Set(directCalls.keys) == expectedLinks)
            #expect(baseFlushes == 1)
            #expect(baseReads == 1)
            if sources.isEmpty {
                baseCalls = directCalls
                for member in ["readLines", "iterator"] {
                    let fqName = ["java", "io", "BufferedReader", member].map(ctx.interner.intern)
                    #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
                }
            } else {
                #expect(directCalls.filter { pathByLink[$0.key] != nil } == baseCalls)
                for link in conveniencePathByLink.keys {
                    #expect(directCalls[link] == false)
                }
            }

            try LoweringPhase().run(ctx)
            let lowered = try #require(ctx.kir)
            let protectedNewLine = lowered.arena.declarations.flatMap { declaration -> [KIRInstruction] in
                guard case let .function(function) = declaration, ctx.interner.resolve(function.name) == "line"
                else { return [] }
                return function.body.filter {
                    guard case let .call(_, name, _, _, canThrow, thrown, _, _) = $0 else { return false }
                    return ctx.interner.resolve(name) == "__kk_buffered_writer_new_line" && canThrow && thrown != nil
                }
            }
            #expect(protectedNewLine.count == 1)

            if !sources.isEmpty {
                let encoder = MetadataEncoder()
                let records = encoder.buildRecords(
                    symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
                    interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
                )
                let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
                let found = Set(decoded.compactMap(\.externalLinkName)).intersection(allPathByLink.keys)
                let expected = allPathByLink.filter { pair in sources.contains { $0.path == pair.value } }.keys
                #expect(found == Set(expected))
            }
        }
    }
}
