#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendComparatorCompositionEdgeCasesTests {

    @Test
    func testCompareBySpreadUsesTheVarargSelectorOverload() throws {
        try assertKotlinOutput("""
            fun main() {
                val values = listOf(13, 21, 12, 11)
                val tens: (Int) -> Comparable<*>? = { it / 10 }
                val units: (Int) -> Comparable<*>? = { it % 10 }
                val decreasingUnits: (Int) -> Comparable<*>? = { -(it % 10) }
                println(values.sortedWith(compareBy<Int>(*arrayOf(tens))))
                println(values.sortedWith(compareBy<Int>(*arrayOf(tens, units))))
                println(values.sortedWith(compareBy<Int>(*arrayOf(tens, units, decreasingUnits))))
            }
            """,
            moduleName: "CompareBySpreadSelectors",
            expected: "[13, 12, 11, 21]\n[11, 12, 13, 21]\n[11, 12, 13, 21]\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [0, 2])
    func testBundledComparatorFactoriesPreserveFunctionCaptures(optimization: Int) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kuu_1283_comparator_factories.kt"
        ), encoding: .utf8)

        try assertKotlinOutput(
            source,
            moduleName: "BundledComparatorFactories",
            expected: "made\n-1\n[1, 2, 3]\n[3, 2, 1]\n[3, 2, 1]\n"
                + "[2, 4, 1, 3]\n[4, 2, 3, 1]\n[2, 4, 1, 3]\n-1\n-1\n",
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [0, 2])
    func testThenComparingBinaryLambda(optimization: Int) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/comparator_then_comparing.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "ComparatorThenComparing",
            expected: "0\n-1\n1\n0\n7\n1\n2\n-2\n0\n9\n-2\n2\n2\n-1\n",
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [0, 2])
    func testCodegenCompareByDataClassDirectCompare(optimization: Int) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kuu_1209_compareby_data_class.kt"
        ), encoding: .utf8)

        try assertKotlinOutput(
            source,
            moduleName: "CompareByDataClassDirectCompare",
            expected: "1\n-1\n1\n-1\n0\n1\n2:0\n1\n4:2\n-1\n-1\n0\n1\n-1\n1\n1\n0\n1\n-1\n0\n"
                + "[1:1, 1:2, 1:2, 2:1]\n[2:1, 1:2, 1:2, 1:1]\n"
                + "[1:1, 1:2, 1:2, 2:1]\n[1:1, 1:2, 1:2, 2:1]\n-1\n1\na,cc,bbb\n",
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [0, 2])
    func testCompareValuesByVarargBoxesCapturedPrimitiveSelectorResult(optimization: Int) throws {
        let source = """
        data class T(val n: String, val a: Int, val c: Int, val d: Int)

        fun main() {
            val t1 = T("x", 1, 1, 1)
            val t2 = T("x", 1, 1, 2)
            var calls = 0
            println(compareValuesBy(t1, t2, { it.n }, { calls++; it.a }, { it.c }, { it.d }))
            println(calls)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CompareValuesByCapturedPrimitiveSelector",
            expected: "-1\n2\n",
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            allowDefaultStdlibLibrary: true
        )
    }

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
