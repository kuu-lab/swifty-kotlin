@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func flowSingleStopsAtSecondValue(artifact: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.CancellationException
            import kotlinx.coroutines.flow.*
            import kotlinx.coroutines.runBlocking

            fun main() = runBlocking<Unit> {
                val upstream: Flow<Int> = flow {
                    try {
                        emit(1)
                        emit(2)
                        error("upstream continued after the second value")
                    } finally {
                        println("finally")
                    }
                }
                try {
                    upstream.single()
                } catch (failure: IllegalArgumentException) {
                    println(failure.message)
                }
                println(flowOf<String?>(null).single() == null)
                try {
                    emptyFlow<Int>().single()
                } catch (failure: NoSuchElementException) {
                    println(failure.message)
                }
                val failure = CancellationException("upstream cancelled")
                try {
                    flow<Int> { emit(1); throw failure }.single()
                } catch (caught: CancellationException) {
                    println(caught === failure)
                }
            }
            """,
            expectedOutput: """
                finally
                Flow has more than one element
                true
                Flow is empty
                true
                """ + "\n",
            moduleName: "FlowSingleEarlyTermination",
            allowDefaultStdlibLibrary: artifact
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func flowHandlesRetainTheirNominalType(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("flow_erased_nominal_type.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "true\ntrue\nfalse\nwrong type\n",
            moduleName: "FlowErasedNominalType",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
