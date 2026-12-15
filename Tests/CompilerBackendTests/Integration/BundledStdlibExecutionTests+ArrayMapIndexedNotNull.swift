import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testArrayMapIndexedNotNull() throws {
        try compileAndRunKotlin(
            try diffCaseSource("array_map_indexed_not_null.kt", file: #filePath),
            expectedOutput: try diffCaseSource("array_map_indexed_not_null.expected", file: #filePath),
            moduleName: "KUU1891ArrayMapIndexedNotNull",
            allowDefaultStdlibLibrary: false
        )
    }
}
