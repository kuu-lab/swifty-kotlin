@testable import CompilerCore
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

extension BundledStdlibExecutionTests {
    @Test
    func testStringCodePointAtExecution() throws {
        try compileAndRunKotlin(
            try diffCaseSource("string_code_point_at.kt", file: #filePath),
            expectedOutput: """
                65
                0
                769
                128512
                56832
                55296
                120
                56320
                1114111
                57343
                55296
                65536
                65535
                56320
                55296
                128512
                65
                128512
                66
                NoSuchElementException
                StringIndexOutOfBoundsException
                StringIndexOutOfBoundsException
                StringIndexOutOfBoundsException
                StringIndexOutOfBoundsException
                StringIndexOutOfBoundsException
                StringIndexOutOfBoundsException
                55357
                0
                """ + "\n",
            moduleName: "KUU2038StringCodePointAt",
            allowDefaultStdlibLibrary: false,
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testStringEncodingDefaultIndicesAndBounds() throws {
        try compileAndRunKotlin(
            try diffCaseSource("string_encoding_default_indices.kt", file: #filePath),
            expectedOutput: "FGHI\ncalls:1\nFGHI\nBCDE\nDEFG\nBCDEFGHI\n0\n0\n0\né中Z\nAé中\nZ\nA😀\n"
                + "negative-start\npast-end\ninvalid-end\nreversed-range\nnegative-end\n"
                + "outside-before-reversed\nnegative-before-reversed\n",
            moduleName: "KUU1766StringEncodingDefaults",
            allowDefaultStdlibLibrary: false
        )
    }
}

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
