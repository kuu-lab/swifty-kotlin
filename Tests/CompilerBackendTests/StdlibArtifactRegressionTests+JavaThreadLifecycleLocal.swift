@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testConcurrentThreadStartsAndJoins() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import kotlin.concurrent.thread
        import kotlin.concurrent.timer
        import kotlin.concurrent.schedule
        import java.util.concurrent.CountDownLatch
        import java.util.concurrent.TimeUnit

        fun main() {
            val entered = CountDownLatch(1)
            val release = CountDownLatch(1)
            val t = thread(start = false, isDaemon = true, name = "worker", priority = 7) {
                println(Thread.currentThread().name)
                println(Thread.currentThread().isDaemon)
                println(Thread.currentThread().priority)
                entered.countDown()
                release.await()
            }
            println(t.name)
            println(t.isAlive)
            t.start()
            println(entered.await(5L, TimeUnit.SECONDS))
            println(t.isAlive)
            release.countDown()
            t.join()
            println(t.isAlive)
            try {
                t.start()
                error("expected duplicate start rejection")
            } catch (_: IllegalThreadStateException) {
                check(!t.isAlive)
            }
            val firstUnstarted = thread(start = false) {}
            val secondUnstarted = thread(start = false) {}
            check(firstUnstarted.id != secondUnstarted.id)
            check(firstUnstarted.name != secondUnstarted.name)
            check(Thread.activeCount() >= 1)
            val periodic = CountDownLatch(1)
            val oneShot = CountDownLatch(1)
            var defaultTimerName = false
            val timer = timer(daemon = true, period = 1000L) {
                defaultTimerName = Thread.currentThread().name.startsWith("Timer-")
                periodic.countDown()
            }
            println(periodic.await(5L, TimeUnit.SECONDS))
            println(defaultTimerName)
            timer.schedule(0L) { oneShot.countDown() }
            println(oneShot.await(5L, TimeUnit.SECONDS))
            timer.cancel()
            try {
                thread(start = false, priority = 11) { }
            } catch (_: IllegalArgumentException) {
                println("invalid priority")
            }
            val failing = thread(name = "failing") { throw IllegalStateException("failure") }
            failing.join()
            println("survived")
            thread {
                Thread.sleep(100L)
                println("non-daemon finished")
            }
            println("main finished")
        }
        """
        try withTemporaryFile(contents: source) { inputPath in
            let outputPath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: outputPath) }
            let context = try runCodegenPipeline(inputPath: inputPath, moduleName: "ConcurrentThread", outputPath: outputPath, optLevel: .O0, allowDefaultStdlibLibrary: false, stdlibLibraryPath: artifactPath, prepareTestStdlibCache: false)
            try assertNoDiagnosticErrors(context)
            try LinkPhase().run(context)
            let result = try CommandRunner.run(executable: outputPath, arguments: [], timeout: 20)
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stderr.contains("Exception in thread \"failing\" java.lang.IllegalStateException: failure"))
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "worker\nfalse\nworker\ntrue\n7\ntrue\ntrue\nfalse\ntrue\ntrue\ntrue\ninvalid priority\nsurvived\nmain finished\nnon-daemon finished\n")
        }
    }

    @Test
    func testThreadIsRunnableThroughStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("kuu_4283_thread_runnable.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "ThreadRunnable",
            expected: "true\ntrue\nthread\nother\nthread-body\ntrue\nfalse\nthread-body\ndone\ntrue\n",
            optLevel: .O0,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false,
            requireNoDiagnosticErrors: true,
            timeout: 20
        )
    }
}

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testJavaThreadLocalInitialValueAndGet(sourceMode: Bool) throws {
        let artifact = sourceMode ? nil : try Self.buildStdlibArtifact()
        for (caseName, expected) in [
            ("java_thread_local_initial_value.kt", "value\nvalue\n"),
            ("java_thread_local_contracts.kt", "value\nvalue\nvalue\n1\nprotected\nnull\nnull\n1\nfallback\nfallback\n1\nnull\ndirect\ndirect\n42\n42\n42\nreset\n"),
        ] where !sourceMode || caseName == "java_thread_local_initial_value.kt" {
            let source = try diffCaseSource(caseName, file: #filePath)
            try withTemporaryFile(contents: source) { path in
                let output = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                defer { removeTestExecutable(atPath: output) }
                let options = CompilerOptions(
                    moduleName: "JavaThreadLocalConsumer", inputs: [path],
                    outputPath: output, emit: .executable,
                    target: defaultTargetTriple(), optLevel: OptimizationLevel.O0,
                    includeStdlib: sourceMode, stdlibLibraryPath: artifact,
                    allowDefaultStdlibLibrary: false
                )
                let ctx = CompilationContext(
                    options: options, sourceManager: SourceManager(),
                    diagnostics: DiagnosticEngine(), interner: StringInterner()
                )
                try runToKIR(ctx)
                try LoweringPhase().run(ctx)
                try CodegenPhase().run(ctx)
                try LinkPhase().run(ctx)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == expected)
                let sema = try #require(ctx.sema)
                let owner = try #require(ctx.symbol("java.lang.ThreadLocal"))
                let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
                let expectedReturn = sema.types.make(.typeParam(TypeParamType(
                    symbol: parameter, nullability: .platformType
                )))
                for method in ["get", "initialValue"] {
                    let fq = ["java", "lang", "ThreadLocal", method].map(ctx.interner.intern)
                    let symbol = try #require(sema.symbols.lookup(fqName: fq))
                    let signature = try #require(sema.symbols.functionSignature(for: symbol))
                    #expect(signature.returnType == expectedReturn)
                }
            }
        }
        if let artifact {
            for (source, code) in [
                ("fun probe(local: ThreadLocal<String>) { local.initialValue() }", "KSWIFTK-SEMA-0041"),
                ("class Local : ThreadLocal<String>() { override fun initialValue(): Int = 1 }", "KSWIFTK-SEMA-OVERRIDE-RETURN"),
                ("class Local : ThreadLocal<String>() { private override fun initialValue(): String = null!! }", "KSWIFTK-SEMA-0478"),
            ] {
                try withTemporaryFile(contents: source) { path in
                    let ctx = makeCompilationContext(
                        inputs: [path], includeStdlib: false, stdlibLibraryPath: artifact,
                        allowDefaultStdlibLibrary: false
                    )
                    try? runSema(ctx)
                    #expect(ctx.diagnostics.diagnostics.contains {
                        $0.severity == .error && $0.code == code
                    }, "Expected \(code), got: \(ctx.diagnostics.diagnostics)")
                }
            }
        }
    }
}
