@testable import CompilerCore
import Foundation

#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendRangeReceiverCollectionMemberTests {

    @Test
    func testCharRangeJoinToStringOverloads() throws {
        let source = """
        fun main() {
            println(('a'..'e').joinToString())
            println(('a'..'e').joinToString("-"))
            println(('a'..'e').joinToString(prefix = "<", postfix = ">") { it.uppercase() })
            val r = 'x'..'z'
            println(r.joinToString(separator = ""))
            val n: CharRange? = 'k'..'m'
            println(n?.joinToString("/"))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharRangeJoinToStringOverloads",
            expected: "a, b, c, d, e\na-b-c-d-e\n<A, B, C, D, E>\nxyz\nk/l/m\n"
        )
    }

    @Test
    func testIntRangeAndProgressionIterableMembers() throws {
        let source = """
        import kotlin.random.Random

        fun main() {
            val r = 1..6
            val p = 1..10 step 3
            println(r.elementAt(2))
            println(p.elementAt(2))
            println(r.indexOf(4))
            println(p.indexOf(7))
            println(r.lastIndexOf(5))
            println(p.lastIndexOf(10))
            println(r.asIterable().toList())
            println(p.asSequence().toList())
            println(r.toSet())
            println(p.toMutableList())
            println(r.joinToString())
            println(p.joinToString("|"))
            println(r.maxOrNull())
            println(p.maxOrNull())
            println(r.sumOf { it * 2 })
            println(p.sumOf { it })
            println(r.zip(p))
            println(r.associateWith { it * it })
            println(p.partition { it % 2 == 0 })
            println(r.takeWhile { it < 4 })
            println(p.dropWhile { it < 5 })
            println(r.distinct())
            println(p.sortedDescending())
            println(r.flatMap { listOf(it, -it) })
            println(p.flatMap { sequenceOf(it, it) })
            println(r.intersect(p))
            println(r.union(p))
            println(r.subtract(p))
            println(p.withIndex().toList())
            println(r.shuffled(Random(1)).size)
            println(r.average())
            println(p.average())
            println(r.count { it % 2 == 0 })
            println(p.count { it > 3 })
            println((0 until 4).sumOf { it.toLong() })
            println((5 downTo 1).takeWhile { it > 2 })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "IntRangeAndProgressionIterableMembers",
            expected: "3\n7\n3\n2\n4\n3\n[1, 2, 3, 4, 5, 6]\n[1, 4, 7, 10]\n[1, 2, 3, 4, 5, 6]\n[1, 4, 7, 10]\n1, 2, 3, 4, 5, 6\n1|4|7|10\n6\n10\n42\n22\n[(1, 1), (2, 4), (3, 7), (4, 10)]\n{1=1, 2=4, 3=9, 4=16, 5=25, 6=36}\n([4, 10], [1, 7])\n[1, 2, 3]\n[7, 10]\n[1, 2, 3, 4, 5, 6]\n[10, 7, 4, 1]\n[1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6]\n[1, 1, 4, 4, 7, 7, 10, 10]\n[1, 4]\n[1, 2, 3, 4, 5, 6, 7, 10]\n[2, 3, 5, 6]\n[IndexedValue(index=0, value=1), IndexedValue(index=1, value=4), IndexedValue(index=2, value=7), IndexedValue(index=3, value=10)]\n6\n3.5\n5.5\n3\n3\n6\n[5, 4, 3]\n"
        )
    }
}
#endif
