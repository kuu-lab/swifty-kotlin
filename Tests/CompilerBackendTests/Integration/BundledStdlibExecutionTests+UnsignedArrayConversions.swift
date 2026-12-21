import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testUIntArrayViewRendersSignedBackingAsUnsigned() throws {
        try compileAndRunKotlin(
            try diffCaseSource("uint_array_view_signed_print.kt", file: #filePath),
            expectedOutput: """
            view=4294967295, 4
            elem=4294967295
            elemToInt=-1
            elemPlus=4294967295
            copy=4294967295, 4
            copyElem=4294967295
            4294967295, 2147483648, 0, 2147483647
            4294967295;2147483648;0;2147483647
            4294967295
            2147483648
            4294967295
            2147483648
            [4294967295, 2147483648]
            [4294967295, 2147483648, 0, 2147483647]
            -1
            -2147483648
            4294967294
            -2, 7, 0, 2147483647
            4294967294, 7, 0, 2147483647
            18446744073709551615

            """,
            moduleName: "KUU1937UIntArrayViewRendering",
            allowDefaultStdlibLibrary: false
        )
    }
}
