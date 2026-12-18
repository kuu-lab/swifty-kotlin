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
