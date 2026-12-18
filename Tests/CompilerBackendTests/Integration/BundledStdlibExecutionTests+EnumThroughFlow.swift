@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testEnumEntryHashCodeMatchesJvmBehavior() throws {
        try compileAndRunKotlin(
            try diffCaseSource("enum_entry_hashcode.kt", file: #filePath),
            expectedOutput: "OK\nstable=true\nnotOrdinal=true\nerased=true\nplainStable=true\nplainDistinct=true\nexplicit=12345\n",
            moduleName: "KUU2413EnumEntryHashCode",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testExplicitImportBeatsSamePackageDeclarationWithLambda(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlinSources(
            [
                """
                package lib.internal
                fun <T> unsafeFlow(block: () -> T): T = block()
                """,
                """
                package app
                import lib.internal.unsafeFlow as flow
                fun <T> flow(block: () -> T): T = TODO("same-package declaration must not win")
                fun use(): Int = flow { 42 }
                fun main() { println(use()) }
                """,
            ],
            expectedOutput: "42\n",
            moduleName: "KUU4213ExplicitImportLambdaPriority",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func flowBufferResolvesDefaultsAndValidation(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("flow_buffer_capacity_validation.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "default=[1, 2]\nzero=[1, 2]\ntwo=[1, 2]\nbuffered=[1, 2]\nconflated=accepted\ndrop-latest=accepted\ndefault-overflow=accepted\nnegative=rejected\nnegative-overflow=rejected\nconflated-overflow=rejected\nowner=-3\nuser-flow=-3\n",
            moduleName: "FlowBufferCapacityValidation",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testFlowOwnershipAcrossBranchCopiesAndAsyncCapture(artifact: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.async
            import kotlinx.coroutines.flow.*
            import kotlinx.coroutines.runBlocking

            fun main() = runBlocking {
                val stream = flowOf(1, 2)
                val alias = stream
                for (index in 0 until 2) {
                    val selected = if (index == 0) alias else stream
                    selected.collect { println(it) }
                }
                val captured = flowOf(3, 4)
                async { captured.collect { println(it) } }.await()
            }
            """,
            expectedOutput: "1\n2\n1\n2\n3\n4\n",
            moduleName: "FlowOwnershipAcrossAsyncCapture",
            allowDefaultStdlibLibrary: artifact
        )
    }
}
