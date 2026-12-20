import Testing

extension BundledStdlibExecutionTests {

    @Test
    func testFlowMissingOperatorBoundaries() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kotlinx_coroutines_flow_missing_operators.kt", file: #filePath),
            expectedOutput: """
            [2, 3]
            [2, 3]
            [1, 2, 3]
            []
            []
            negative drop
            constructed
            start
            upstream
            [0, 1]
            start
            upstream
            [0, 1]
            [4]
            start failed
            [1, 2, 3]
            [1, 2, 3]
            [1, 2, 3]
            negative buffer
            2
            2
            null
            no match
            empty
            predicate failed
            [1, 2, 3]
            true
            [9, 1, 2, 3]
            [9, 1, 2]
            true
            [1, null]

            """,
            allowDefaultStdlibLibrary: false
        )
    }
}
