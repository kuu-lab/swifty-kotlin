import Testing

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
