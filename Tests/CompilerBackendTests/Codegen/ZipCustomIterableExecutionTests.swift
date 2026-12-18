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
}
