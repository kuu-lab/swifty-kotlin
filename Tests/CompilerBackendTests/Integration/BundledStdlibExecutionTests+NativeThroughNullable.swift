@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func testNativeConcurrentTopLevelFunctionsExecuteThroughSourceWrappers(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        try compileAndRunKotlin(
            """
            @file:Suppress("DEPRECATION_ERROR")
            @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)

            import kotlin.native.concurrent.TransferMode
            import kotlin.native.concurrent.atomicLazy
            import kotlin.native.concurrent.freeze
            import kotlin.native.concurrent.waitForMultipleFutures
            import kotlin.native.concurrent.withWorker

            fun main() {
                println(atomicLazy { 40 + 2 }.value)
                println("stable".freeze())
                val result = withWorker("ksp-1216", true) {
                    val future = execute(TransferMode.SAFE, { 35 }) { input -> input + 7 }
                    println(waitForMultipleFutures(listOf(future), 1000).size)
                    future.result
                }
                println(result)
            }
            """,
            expectedOutput: "42\nstable\n1\n42\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func testNestedObjectValuesAreMaterializedForAccess(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(kotlin.native.runtime.NativeRuntimeApi::class)
            import kotlin.native.runtime.GC

            fun main() {
                GC.MainThreadFinalizerProcessor.batchSize = 5uL
                println(GC.MainThreadFinalizerProcessor.batchSize)

                val processor = GC.MainThreadFinalizerProcessor
                processor.batchSize = 7uL
                println(processor.batchSize)
            }
            """,
            expectedOutput: "5\n7\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func resultNothingCanReturnConcreteFallback(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("result_nothing_get_or_else.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "-2\nonf boom\n-4\n",
            moduleName: "ResultNothingFallback",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func nullableErasedUpperBoundsPreserveNullAndCheckValues(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("nullable_erased_upper_bound.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "null\n7\nwrong type\nnull\nnull\n1\n3\n",
            moduleName: "NullableErasedUpperBound",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
