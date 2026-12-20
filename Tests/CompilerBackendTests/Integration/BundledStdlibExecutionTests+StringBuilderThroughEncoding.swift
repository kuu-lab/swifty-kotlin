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
