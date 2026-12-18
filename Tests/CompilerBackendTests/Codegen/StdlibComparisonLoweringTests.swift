import Testing

@Suite
struct StdlibComparisonLoweringTests {
    @Test
    func floatingPointExtremaPreserveNaNAndSignedZero() throws {
        let source = """
        fun main() {
            println(minOf(Float.NaN, 1.0f))
            println(maxOf(1.0, Double.NaN))
            println(minOf(0.0f, -0.0f))
            println(maxOf(-0.0, 0.0))
            println(maxOf(1.0f, 2.0f, Float.NaN))
            println(minOf(1.0, Double.NaN, 2.0))
            println(maxOf(-0.0f, 0.0f, -0.0f))
            println(minOf(0.0, 0.0, -0.0))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StdlibComparisonFloatingPoint",
            expected: "NaN\nNaN\n-0.0\n0.0\nNaN\nNaN\n0.0\n-0.0\n",
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }

    @Test
    func equalComparisonsKeepTheFirstValueInArgumentOrder() throws {
        let source = """
        class Tied(val id: Int) : Comparable<Tied> {
            override fun compareTo(other: Tied): Int {
                println("natural $id ${other.id}")
                return 0
            }
        }

        fun main() {
            val a = Tied(1)
            val b = Tied(2)
            val c = Tied(3)
            val d = Tied(4)
            val order = Comparator<Tied> { left, right ->
                println("comparator ${left.id} ${right.id}")
                0
            }
            println(minOf(a, b).id)
            println(maxOf(a, b, c).id)
            println(maxOf(a, b, c, d).id)
            println(minOf(a, b, comparator = order).id)
            println(maxOf(a, b, c, comparator = order).id)
            println(maxOf(a, b, c, d, comparator = order).id)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StdlibComparisonTies",
            expected: """
            natural 1 2
            1
            natural 2 3
            natural 1 2
            1
            natural 1 2
            natural 1 3
            natural 1 4
            1
            comparator 1 2
            1
            comparator 2 3
            comparator 1 2
            1
            comparator 1 2
            comparator 1 3
            comparator 1 4
            1

            """,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }
}
