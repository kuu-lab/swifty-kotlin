#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendComparatorCompositionEdgeCasesTests {

    @Test
    func testCodegenCompilesComparatorThenDescending() throws {
        let source = """
        data class Entry(val group: Int, val score: Int)

        fun main() {
            val values = listOf(
                Entry(1, 30),
                Entry(1, 20),
                Entry(2, 10),
                Entry(2, 40),
            )
            // thenDescending { a, b -> ... }: the comparison fn is reversed for the tie-break,
            // so an ascending score comparison becomes a descending tie-break.
            val cmp = compareBy<Entry> { it.group }
                .thenDescending { a, b -> a.score - b.score }
            println(values.sortedWith(cmp).map { "${it.group}:${it.score}" })
        }
        """

        try assertKotlinOutput(source, moduleName: "ComparatorThenDescending", expected: "[1:30, 1:20, 2:40, 2:10]\n")
    }

    @Test
    func testCodegenCompilesComparatorCompositionAndNullOrderingEdgeCases() throws {
        let source = """
        data class Entry(val group: Int, val score: Int)

        fun main() {
            val values = listOf(
                Entry(1, 30),
                Entry(1, 20),
                Entry(2, 10),
                Entry(2, 40),
            )

            val chained = compareBy<Entry> { it.group }
                .thenBy { -it.score }
            println(values.sortedWith(chained).map { "${it.group}:${it.score}" })

            println(values.sortedWith(chained.reversed()).map { "${it.group}:${it.score}" })

            val words = listOf("pear", "fig", "apple")
            println(words.sortedWith(reverseOrder()))

            val nullableValues = listOf(14, null, 3, null, 25, 17, 4)
            println(nullableValues.sortedWith(compareBy<Int?> { it }.nullsFirst()))
            println(nullableValues.sortedWith(compareBy<Int?> { it }.nullsLast()))
            println(nullableValues.sortedWith(nullsFirst(compareBy<Int> { it })))
            println(nullableValues.sortedWith(nullsLast(compareBy<Int> { it })))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ComparatorCompositionEdgeCases",
            expected:
                """
                [1:30, 1:20, 2:40, 2:10]
                [2:10, 2:40, 1:20, 1:30]
                [pear, fig, apple]
                [null, null, 3, 4, 14, 17, 25]
                [3, 4, 14, 17, 25, null, null]
                [null, null, 3, 4, 14, 17, 25]
                [3, 4, 14, 17, 25, null, null]
                """
                + "\n"
        )
    }
}
#endif
