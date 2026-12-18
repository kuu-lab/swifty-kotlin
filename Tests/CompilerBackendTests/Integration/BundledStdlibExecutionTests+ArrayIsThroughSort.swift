@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testArrayIsArrayOfMatchesComponentAssignability() throws {
        try assertKotlinOutput(
            """
            inline fun <reified T : Any> checkReified(a: Array<*>): Boolean = a.isArrayOf<T>()

            fun viaWith(a: Array<*>): Boolean = with(a) { isArrayOf<Int>() }

            fun main() {
                val ints = arrayOf(1, 2)
                val strs = arrayOf("a", "b")
                val anys: Array<Any> = arrayOf<Any>(1, "x")
                println(ints.isArrayOf<Int>())
                println(ints.isArrayOf<String>())
                println(ints.isArrayOf<Number>())
                println(ints.isArrayOf<CharSequence>())
                println(ints.isArrayOf<Any>())
                println(strs.isArrayOf<String>())
                println(strs.isArrayOf<CharSequence>())
                println(anys.isArrayOf<Any>())
                println(anys.isArrayOf<Int>())
                println(viaWith(ints))
                println(viaWith(strs))
                val maybeInts: Array<Int>? = ints
                val noInts: Array<Int>? = null
                println(maybeInts?.isArrayOf<Int>())
                println(noInts?.isArrayOf<Int>())
                println(checkReified<Int>(ints))
                println(checkReified<String>(ints))
                val star: Array<*> = strs
                println(star.isArrayOf<CharSequence>())
                println(star.isArrayOf<Int>())
            }
            """,
            moduleName: "ArrayIsArrayOfComponentCheck",
            expected: "true\nfalse\ntrue\nfalse\ntrue\ntrue\ntrue\ntrue\nfalse\ntrue\nfalse\ntrue\nnull\ntrue\ntrue\ntrue\nfalse\n"
        )
    }
}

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

extension BundledStdlibExecutionTests {
    @Test
    func testArrayMaxByExecution() throws {
        try compileAndRunKotlin(
            try diffCaseSource("array_max_by.kt", file: #filePath),
            expectedOutput: try diffCaseSource("array_max_by.expected", file: #filePath),
            moduleName: "KUU2045ArrayMaxBy",
            allowDefaultStdlibLibrary: false,
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func testArraySortBySortedByDescendingAndMinusElement(
        useStdlibLibrary: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            """
            fun main() {
                val values: Array<out Int> = arrayOf(1, 2)
                values.sortBy { -it }
                println(values.toList())
                println(arrayOf(2, 1).sortedByDescending { it })
                println(arrayOf(1, 2).minusElement(1))

                val duplicates = arrayOf(1, 2, 1)
                println(duplicates.minusElement(1))
                println(duplicates.toList())
                println(arrayOf("a", "bb", "c").sortedByDescending { if (it.length == 1) null else it.length })
            }
            """,
            expectedOutput: "[2, 1]\n[2, 1]\n[2]\n[2, 1]\n[1, 2, 1]\n[bb, a, c]\n",
            moduleName: "KUU3050ArraySortAndMinusElement",
            allowDefaultStdlibLibrary: useStdlibLibrary,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
