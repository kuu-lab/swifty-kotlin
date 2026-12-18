import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testListOfStringJoinToStringDispatchesCharSequenceLength() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                println(listOf("A", "B").joinToString("|"))
            }
            """,
            expectedOutput: "A|B\n",
            moduleName: "KUU2430ListStringJoinToString"
        )
    }

    @Test(arguments: [true, false])
    func testSortedResultJoinToStringBindsIterableExtension(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            fun main() {
                println(listOf(0.0, -0.0, 2.0).sorted().joinToString(","))
                val s = listOf(3.0, 1.0, 2.0).sorted()
                println(s.joinToString(","))
                println(listOf("b", "a").sorted().joinToString(","))
            }
            """,
            expectedOutput: "-0.0,0.0,2.0\n1.0,2.0,3.0\na,b\n",
            moduleName: "KUU3257SortedJoinToString",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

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

extension BundledStdlibExecutionTests {
    @Test
    func testNullableStringPlusAndCompoundAssignRenderNullLiteral() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                var local: String? = null
                local += 42
                println(local)

                val nullableLeft: String? = null
                println(nullableLeft + 42)

                val nullableRight: String? = null
                println("prefix" + nullableRight)
            }
            """,
            expectedOutput: "null42\nnull42\nprefixnull\n"
        )
    }
}
