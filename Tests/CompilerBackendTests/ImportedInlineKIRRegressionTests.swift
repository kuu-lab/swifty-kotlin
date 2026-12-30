@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import RuntimeABI
import Testing

@Suite
struct ImportedInlineKIRRegressionTests {
    private static let artifactLock = NSLock()
    nonisolated(unsafe) private static var cachedArtifactPath: String?

    private static func buildStdlibArtifact() throws -> String {
        artifactLock.lock()
        defer { artifactLock.unlock() }

        if let cachedArtifactPath {
            return cachedArtifactPath
        }

        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("KSP1374-ImportedInlineKIR-\(UUID().uuidString)")
            .path
        let ctx = makeCompilationContext(
            inputs: [],
            moduleName: "KSwiftKStdlib",
            emit: .library,
            outputPath: outputBase,
            includeStdlib: true,
            stdlibOnly: true
        )
        try runToKIR(ctx)
        try LoweringPhase().run(ctx)
        try CodegenPhase().run(ctx)

        let artifactPath = outputBase + ".kklib"
        #expect(FileManager.default.fileExists(atPath: artifactPath))
        #expect(FileManager.default.fileExists(atPath: artifactPath + "/inline-kir"))
        cachedArtifactPath = artifactPath
        return artifactPath
    }

    @Test
    func publishedAPIInternalInlineHelperRemainsCallableThroughLibrary() throws {
        try withCompiledLibrary(
            source: """
            package publishedcleanup
            @PublishedApi internal inline fun hidden(): Int {
                try { return 55 } finally { println("hidden-finally") }
            }
            inline fun exposed(): Int = hidden()
            """,
            moduleName: "PublishedInlineCleanup"
        ) { libraryPath in
            try withTemporaryFile(contents: """
            import publishedcleanup.exposed
            fun caller(): Int {
                try { return exposed() } finally { println("caller-finally") }
            }
            fun main() { println(caller()) }
            """) { path in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: output) }
                let context = makeCompilationContext(
                    inputs: [path], emit: .executable, outputPath: output, searchPaths: [libraryPath], includeStdlib: true
                )
                try runToLowering(context)
                #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
                try CodegenPhase().run(context)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stdout == "hidden-finally\ncaller-finally\n55\n")
            }
        }
    }

    @Test
    func importedInlineInvokesSixArgumentDoubleFunctionReference() throws {
        try withCompiledLibrary(
            source: """
            package sixarity
            inline fun <T> call6(a: T, b: T, c: T, d: T, e: T, g: T, f: (T, T, T, T, T, T) -> T): T =
                f(a, b, c, d, e, g)
            """,
            moduleName: "SixArityInline"
        ) { libraryPath in
            try withTemporaryFile(contents: """
            import sixarity.call6
            fun add6(a: Double, b: Double, c: Double, d: Double, e: Double, g: Double): Double =
                a + b + c + d + e + g
            fun main() { println(call6(1.5, 2.5, 3.5, 4.5, 5.5, 6.5, ::add6)) }
            """) { path in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: output) }
                let context = makeCompilationContext(
                    inputs: [path], emit: .executable, outputPath: output, searchPaths: [libraryPath], includeStdlib: true
                )
                try runToLowering(context)
                #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
                try CodegenPhase().run(context)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stdout == "24.0\n")
            }
        }
    }

    @Test
    func importedInlineWritesUpdateTopLevelVariables() throws {
        try withCompiledLibrary(
            source: """
            package inlinewrites
            var counter: Int = 0
            lateinit var lazyName: String

            inline fun accumulate(label: String, action: () -> Int): Int {
                counter += 1
                return action()
            }
            inline fun initLazy(v: String) { lazyName = v }
            """,
            moduleName: "InlineTopLevelWrites"
        ) { libraryPath in
            try withTemporaryFile(contents: """
            import inlinewrites.accumulate
            import inlinewrites.counter
            import inlinewrites.initLazy
            import inlinewrites.lazyName

            fun main() {
                println(accumulate("run") { counter })
                initLazy("lazy!")
                println(lazyName)
            }
            """) { path in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: output) }
                let context = makeCompilationContext(
                    inputs: [path], emit: .executable, outputPath: output, searchPaths: [libraryPath], includeStdlib: true
                )
                try runToLowering(context)
                #expect(!context.diagnostics.hasError, "unexpected diagnostics: \(context.diagnostics.diagnostics)")
                try CodegenPhase().run(context)
                try LinkPhase().run(context)

                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stdout == "1\nlazy!\n")
            }
        }
    }

    @Test
    func importedInlineFunctionKeepsOwnNonLocalReturnTarget() throws {
        try withCompiledLibrary(
            source: """
            package returntarget
            @PublishedApi internal inline fun hidden(): Int {
                try { around { return 55 } } finally { println("hidden-finally") }
                return -1
            }
            inline fun exposed(): Int = hidden()
            inline fun around(block: () -> Unit) { block() }
            inline fun value(): Int {
                try { around { return 42 } } finally { println("value-finally") }
                return -1
            }
            inline fun nested(): Int {
                try { return value() + 1 } finally { println("nested-finally") }
            }
            inline fun capturing(): Int {
                var answer = 53
                around { answer += 1; return answer }
                return -1
            }
            """,
            moduleName: "InlineReturnTarget"
        ) { libraryPath in
            let inlineDirectory = URL(fileURLWithPath: libraryPath).appendingPathComponent("inline-kir")
            let artifacts = try FileManager.default.contentsOfDirectory(at: inlineDirectory, includingPropertiesForKeys: nil)
            let serialized = try artifacts.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
            #expect(serialized.contains("targetB64="))
            #expect(serialized.contains("functionB64="))
            // Lambdas carrying non-local returns are `isInlineOnly` and never
            // reach an object file, so serializing their link name would leave
            // a dangling extern reference in consumers (KUU-1207). Emitted
            // functions legitimately keep extern refs, so check definedness
            // rather than the symbol's name shape.
            let externLinkNames = serialized
                .split(whereSeparator: \.isWhitespace)
                .compactMap { token -> String? in
                    guard let range = token.range(of: "externB64:"),
                          let data = Data(base64Encoded: String(token[range.upperBound...])),
                          let name = String(data: data, encoding: .utf8)
                    else { return nil }
                    return name
                }
            let moduleExternNames = Set(externLinkNames.filter { $0.hasPrefix(RuntimeABISpec.compilerGeneratedLinkNamePrefix) })
            let definedObjectSymbols = try Self.definedObjectSymbols(in: libraryPath)
            #expect(moduleExternNames.isSubset(of: definedObjectSymbols))
            let source = """
            import returntarget.value
            import returntarget.nested
            import returntarget.exposed
            import returntarget.capturing
            fun main() {
                println("before")
                try {
                    println(value())
                    println(value())
                    println(nested())
                    println("after-value")
                } finally { println("main-finally") }
                println("after")
                println(exposed())
                println("after-hidden")
                println(capturing())
                println("after-capture")
            }
            """
            try assertKotlinExecutableOutput(
                source,
                expected: "before\nvalue-finally\n42\nvalue-finally\n42\nvalue-finally\nnested-finally\n43\nafter-value\nmain-finally\nafter\nhidden-finally\n55\nafter-hidden\n54\nafter-capture\n",
                searchPaths: [libraryPath],
                requireNoDiagnosticErrors: true
            )
        }
    }

    @Test
    func importedInlineFinallyRunsBeforeCallerFinally() throws {
        try withCompiledLibrary(
            source: """
            package cleanup
            inline fun guarded(block: () -> Unit) {
                try { block() } finally { println("imported-finally") }
            }
            """,
            moduleName: "InlineCleanup"
        ) { libraryPath in
            let inlineDirectory = URL(fileURLWithPath: libraryPath).appendingPathComponent("inline-kir")
            let artifacts = try FileManager.default.contentsOfDirectory(at: inlineDirectory, includingPropertiesForKeys: nil)
            let serialized = try artifacts.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
            #expect(serialized.contains("beginNonLocalReturnScope"))
            #expect(serialized.contains("resumeNonLocalReturn"))
            let source = """
            import cleanup.guarded
            fun escape(): Int {
                try { guarded { return 31 } } finally { println("caller-finally") }
                return -1
            }
            fun main() { println(escape()) }
            """
            try withTemporaryFile(contents: source) { path in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: output) }
                let context = makeCompilationContext(
                    inputs: [path], emit: .executable, outputPath: output, searchPaths: [libraryPath], includeStdlib: true
                )
                try runToLowering(context)
                #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
                try CodegenPhase().run(context)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stdout == "imported-finally\ncaller-finally\n31\n")
            }
        }
    }

    @Test
    func importedFirstPredicateFalseBranchRunsThroughArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("stdlib_kotlin_text_CharSequence_first_imported_nlr.kt", file: #filePath)

        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent("KSP1374-ImportedInlineKIR-User-\(UUID().uuidString)")
                .path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = makeCompilationContext(
                inputs: [userPath],
                moduleName: "KSP1374ImportedInlineKIRUser",
                emit: .executable,
                outputPath: outputBase,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath
            )
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "33\n")
        }
    }

    @Test
    func importedFlatMapWithoutThrowDoesNotRethrowZeroFallback() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        fun main() {
            println(listOf('a', 'b').flatMap { listOf(it) })
        }
        """

        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent("KSP1374-ImportedInlineKIR-FlatMap-\(UUID().uuidString)")
                .path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = makeCompilationContext(
                inputs: [userPath],
                moduleName: "KSP1374ImportedInlineKIRFlatMap",
                emit: .executable,
                outputPath: outputBase,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath
            )
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "[a, b]\n")
        }
    }

    @Test
    func importedFlatMapPropagatesAndCatchesCallbackException() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        fun main() {
            val marker = try {
                listOf('a').flatMap { throw IllegalStateException("callback") }
                "not-caught"
            } catch (e: IllegalStateException) {
                "caught"
            }
            println(marker)
        }
        """

        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent("KSP1374-ImportedInlineKIR-FlatMapThrow-\(UUID().uuidString)")
                .path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = makeCompilationContext(
                inputs: [userPath],
                moduleName: "KSP1374ImportedInlineKIRFlatMapThrow",
                emit: .executable,
                outputPath: outputBase,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath
            )
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "caught\n")
        }
    }

    @Test
    func importedIterableReducePreservesCollectionAndIteratorSemantics() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        var trace = ""
        class TrackedIterable(private val failAt: Int) : Iterable<Int> {
            override fun iterator(): Iterator<Int> = object : Iterator<Int> {
                var index = 0
                override fun hasNext(): Boolean {
                    trace += "h" + index + ";"
                    return index < 3
                }
                override fun next(): Int {
                    trace += "n" + index + ";"
                    if (index == failAt) throw IllegalStateException("iterator")
                    index += 1
                    return index
                }
            }
        }
        fun observe(values: Iterable<Int>): String =
            try { "value:" + values.reduce { acc, next -> trace += "c;"; acc + next } }
            catch (failure: UnsupportedOperationException) { "message:" + failure.message }
            catch (failure: IllegalStateException) { "message:" + failure.message }
        fun observeSequence(values: Sequence<Int>): String =
            try { "value:" + values.reduce { acc, next -> acc + next } }
            catch (failure: UnsupportedOperationException) { "message:" + failure.message }
        fun main() {
            println(observe(emptyList<Int>()))
            trace = ""
            println(observe(listOf(7)) + ":" + trace)
            trace = ""
            println(observe(listOf(1, 2, 3)) + ":" + trace)
            trace = ""
            println(observe(TrackedIterable(-1)) + ":" + trace)
            trace = ""
            println(observe(TrackedIterable(1)) + ":" + trace)
            println(observeSequence(emptySequence<Int>()))
        }
        """
        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent("ImportedIterableReduce-\(UUID().uuidString)").path
            defer { try? FileManager.default.removeItem(atPath: outputBase) }
            let ctx = makeCompilationContext(
                inputs: [userPath], moduleName: "ImportedIterableReduce",
                emit: .executable, outputPath: outputBase,
                includeStdlib: false, stdlibLibraryPath: artifactPath
            )
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            let module = try #require(ctx.kir)
            let sema = try #require(ctx.sema)
            let body = try findKIRFunctionBody(named: "observe", in: module, interner: ctx.interner)
            let reductions = body.compactMap { instruction -> (SymbolID, InternedString)? in
                guard case let .call(symbol?, name, _, _, _, _, _, _) = instruction,
                      sema.symbols.symbol(symbol)?.fqName.map(ctx.interner.resolve)
                        == ["kotlin", "collections", "reduce"]
                else { return nil }
                return (symbol, name)
            }
            #expect(reductions.count == 1)
            let (callee, name) = try #require(reductions.first)
            #expect(sema.symbols.isImportedStdlibSymbol(callee))
            #expect(sema.importedInlineFunctions.hasBodyAvailable(for: callee))
            #expect(ctx.interner.resolve(name) == sema.symbols.externalLinkName(for: callee))
            #expect(ctx.interner.resolve(name) != "kk_sequence_reduce")

            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.exitCode == 0)
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
                message:Empty collection can't be reduced.
                value:7:
                value:6:c;c;
                value:6:h0;n0;h1;n1;c;h2;n2;c;h3;
                message:iterator:h0;n0;h1;n1;
                message:Empty sequence can't be reduced.
                """ + "\n")
        }
    }

    private static func definedObjectSymbols(in libraryPath: String) throws -> Set<String> {
        let objectsURL = URL(fileURLWithPath: libraryPath).appendingPathComponent("objects")
        let objectFiles = try FileManager.default.contentsOfDirectory(atPath: objectsURL.path)
            .filter { $0.hasSuffix(".o") }
        var defined = Set<String>()
        for objectFile in objectFiles {
            let result = try CommandRunner.run(
                executable: CommandRunner.resolveExecutable("nm", fallback: "/usr/bin/nm"),
                arguments: [objectsURL.appendingPathComponent(objectFile).path]
            )
            for line in result.stdout.split(separator: "\n") {
                let fields = line.split(separator: " ")
                guard fields.count >= 3, fields[1].count == 1, fields[1] != "U" else { continue }
                var name = fields[2]
                if name.hasPrefix("_") { name = name.dropFirst() }
                defined.insert(String(name))
            }
        }
        return defined
    }
}
