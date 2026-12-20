import Testing

struct ZipCustomIterableExecutionTests {
    @Test
    func pairZipPreservesCustomIteratorValuesAndStopsAtShorterInput() throws {
        let source = """
        class FixedItems<Marker>(private val pulls: IntArray) : Iterable<String?> {
            override fun iterator(): Iterator<String?> = object : Iterator<String?> {
                private var index = 0
                override fun hasNext(): Boolean = index < 3
                override fun next(): String? {
                    pulls[0] = pulls[0] + 1
                    val value = if (index == 0) null else if (index == 1) "s" else "end"
                    index = index + 1
                    return value
                }
            }
        }

        fun main() {
            val pulls = intArrayOf(0)
            val lhs = listOf(10, 20)
            val rhs = FixedItems<Boolean>(pulls)
            val result: List<Pair<Int, String?>> = lhs.zip(rhs)
            println(result)
            println(pulls[0])
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "ZipCustomIterable",
            expected: "[(10, null), (20, s)]\n2\n"
        )
    }

    @Test
    func stdlibZipOverloadsBindThroughRegularResolution() throws {
        let source = """
        fun main() {
            val a = listOf(1, 2, 3)
            println(a.zip(listOf("x", "y")))
            println(a.zip(arrayOf('p', 'q', 'r')))
            println(a.zip(listOf(10, 20)) { x, y -> x + y })
            println(setOf(1, 2).let { it.zip(it) })
            val pairs: List<Pair<Int, String>> = a.zip(listOf("u"))
            println(pairs)
            println(mutableListOf("m").zip(1..3) { x, y -> x + y })
            println((1..3).zip(listOf(7, 8)) { x, y -> x * y })
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "ZipStdlibOverloads",
            expected: "[(1, x), (2, y)]\n[(1, p), (2, q), (3, r)]\n[11, 22]\n[(1, 1), (2, 2)]\n[(1, u)]\n[m1]\n[7, 16]\n"
        )
    }

    @Test
    func userZipExtensionWithFunctionParameterIsNotShadowedByStdlibZip() throws {
        let source = """
        fun <T> List<T>.zip(f: () -> Int): Int = f() + size
        fun <T> Iterable<T>.zip(f: () -> Int): Int = f() + count()

        fun main() {
            val a = listOf(1, 2, 3)
            println(a.zip { 5 })
            println((1..4).zip { 5 })
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "ZipUserExtensionShadow",
            expected: "8\n9\n"
        )
    }
}
