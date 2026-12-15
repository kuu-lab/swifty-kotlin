import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testSortedOrder() throws {
        try compileAndRunKotlin(
            try diffCaseSource("stdlib_is_sorted.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "StdlibSortedOrder",
            allowDefaultStdlibLibrary: false
        )
    }
}
