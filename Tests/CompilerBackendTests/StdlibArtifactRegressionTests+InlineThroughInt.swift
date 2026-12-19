@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testConsumeEachLambdaSuspendsAndReturnsNonLocally() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.channels.*

        suspend fun relay(input: Channel<Int>, output: Channel<Int>): Int {
            var last: Int? = null
            input.consumeEach {
                if (it < 0) return last ?: -1
                output.send(it * 10)
                last = it
            }
            return last ?: 0
        }

        fun main() = runBlocking {
            val input = Channel<Int>(10)
            val output = Channel<Int>(10)
            input.send(1)
            input.send(2)
            input.send(-1)
            println(relay(input, output))
            println(output.receive())
            println(output.receive())
            println(input.isClosedForReceive)

            val single = Channel<Int>(10)
            single.send(5)
            single.close()
            launch {
                single.consumeEach {
                    if (it == 5) return@launch
                    println("unreached element")
                }
                println("unreached after loop")
            }.join()
            println("done")
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "InlineConsumeEach",
            expected: "2\n10\n20\ntrue\ndone\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            requireNoDiagnosticErrors: true
        )
    }
}

extension StdlibArtifactRegressionTests {
    @Test(arguments: [true, false])
    func testIntStreamLazinessThroughSourceAndFreshArtifact(fromSource: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let artifactPath = fromSource ? nil : try Self.buildStdlibArtifact()
        let source = try diffCaseSource("java_intstream_lazy_short_circuit.kt", file: #filePath)
        let inputPath = directory.appendingPathComponent("main.kt").path
        try source.write(toFile: inputPath, atomically: true, encoding: .utf8)

        let outputPath = directory.appendingPathComponent("intstream-laziness").path
        let options = CompilerOptions(
            moduleName: "KUU3647IntStreamLaziness",
            inputs: [inputPath],
            outputPath: outputPath,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            includeStdlib: fromSource,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

        let result = try CommandRunner.run(executable: outputPath, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == """
        before=0
        first=65
        after=1
        ordered-before=0,0
        ordered=5
        ordered-after=3,2
        any=true,calls=2
        empty=0,calls=0
        exception-before=0
        exception=thrown
        exception-after=2
        boxed-before=0
        boxed-any=true
        boxed-after=1
        object-before=0
        object-any=true
        object-after=1
        parent-reuse=illegal
        derived-count=2
        terminal-reuse=illegal

        """)
    }
}
