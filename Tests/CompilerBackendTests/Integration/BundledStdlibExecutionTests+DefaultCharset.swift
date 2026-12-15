import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testCharsetForNameFirstAccess() throws {
        try compileAndRunKotlin(
            try diffCaseSource("charset_forname_first.kt", file: #filePath),
            expectedOutput: "UTF-8\nISO-8859-1\né\n",
            allowDefaultStdlibLibrary: false,
            expectedStderr: ""
        )
    }

    @Test
    func testDefaultCharsetMinimalReproducer() throws {
        try compileAndRunKotlin(
            try diffCaseSource("charset_default.kt", file: #filePath),
            expectedOutput: "UTF-8\n",
            allowDefaultStdlibLibrary: false,
            expectedStderr: ""
        )
    }

    @Test
    func testDefaultCharsetRoundtrip() throws {
        try compileAndRunKotlin(
            try diffCaseSource("charset_default_roundtrip.kt", file: #filePath),
            expectedOutput: "UTF-8\ntrue\ntrue\ntrue\ntrue\nUTF-8\n"
                + "[104, -61, -87, -26, -105, -91, -26, -100, -84, -16, -97, -104, -128]\ntrue\n"
                + String(repeating: "hé日本😀\n", count: 4) + "true\nhé日本😀\n"
                + "ISO-8859-1\n[-23]\né\nUTF-16BE\n",
            allowDefaultStdlibLibrary: false,
            expectedStderr: ""
        )
    }
}
