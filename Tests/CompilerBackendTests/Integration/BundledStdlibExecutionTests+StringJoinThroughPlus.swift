import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testStringMapThenSumUsesListSum() throws {
        try compileAndRunKotlin(
            try diffCaseSource("string_map_then_sum.kt", file: #filePath),
            expectedOutput: "10\n",
            moduleName: "KUU2331StringMapSum",
            allowDefaultStdlibLibrary: false
        )
    }
}
