@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing

@Suite(.serialized)
struct LocalClassOuterPropertyReferenceExecutionTests {
    @Test
    func boundPrivateSetterPropertyReferenceFromLocalClassRuns() throws {
        try compileAndRunKotlin(
            """
            class C {
                var value: String = "fail"
                    private set

                fun bar(): String {
                    class D { fun foo() = this@C::value }
                    val r = D().foo()
                    r.set("OK")
                    return r.get()
                }
            }
            fun main() { println(C().bar()) }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU3380LocalClassOuterPropertyReference"
        )
    }
}

@Suite(.serialized)
struct LocalFunctionLocalClassChainTests {
    @Test
    func localFunctionForwardsLocalClassCaptures() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            diffCaseSource("kuu_2931_local_function_local_class_chain.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU2931LocalFunctionLocalClassChain",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: "",
            requireNoCompilerDiagnostics: true
        )
    }
}

@Suite(.serialized)
struct MutexFactoryExecutionTests {
    private let expectedOutput = "false\ntrue\nfalse\nfalse\ntrue\nfalse\ntrue\nfalse\nfalse\nowner-mismatch\ntrue\ntrue\nrelease\nacquired\nfalse\n"

    @Test(arguments: [false, true])
    func initialStateFromSourceAndStdlibLibrary(fromSource: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("mutex_initial_locked.kt", file: #filePath),
            expectedOutput: expectedOutput,
            moduleName: "KUU2055MutexFactory",
            allowDefaultStdlibLibrary: !fromSource,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }

    @Test
    func initialStateAcrossIndependentProducerConsumer() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: optimization))
        let producerInput = directory.appendingPathComponent("producer.kt").path
        let producer = directory.appendingPathComponent("MutexFactoryProducer").path
        let source = try diffCaseSource("mutex_initial_locked.kt", file: #filePath)
        try ("package mutexfactory\n" + source.replacingOccurrences(of: "fun main()", with: "fun verifyMutexFactory()"))
            .write(toFile: producerInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "MutexFactoryProducer", inputs: [producerInput], outputPath: producer, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: false
        )))
        try FileManager.default.removeItem(atPath: producerInput)

        let consumerInput = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try "import mutexfactory.verifyMutexFactory\nfun main() { verifyMutexFactory() }\n"
            .write(toFile: consumerInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "MutexFactoryConsumer", inputs: [consumerInput], outputPath: output, emit: .executable,
            searchPaths: [producer + ".kklib"], target: defaultTargetTriple(), optLevel: level,
            stdlibLibraryPath: stdlib, allowDefaultStdlibLibrary: false
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expectedOutput)
        #expect(result.stderr.isEmpty)
    }
}
