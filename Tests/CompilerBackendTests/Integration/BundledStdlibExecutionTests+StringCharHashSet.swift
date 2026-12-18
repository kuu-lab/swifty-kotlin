import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testStringCharToHashSetPreservesCharacterValues() throws {
        try compileAndRunKotlin(
            try diffCaseSource("string_char_to_hashset.kt", file: #filePath),
            expectedOutput: "[a, b]\n[a, b]\n[a, b]\n",
            moduleName: "StringCharToHashSet",
            allowDefaultStdlibLibrary: false
        )
    }
}
