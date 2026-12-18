#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionGenericSurfaceTests {

    @Test
    func codegenCollectionGenericMembersUseBundledSource() throws {
        let source = """
        fun main() {
            val collection: Collection<Int> = listOf(1, 2, 3)
            println(collection.any())
            println(collection.all { it > 0 })
            println(collection.last())
            println(collection.toList())
            println(collection.size)
            println(collection.isEmpty())
            println(collection.toTypedArray().size)
            println(collection.toCollection(mutableListOf(0)))

            val iterable: Iterable<String> = setOf("x", "y")
            println(iterable.any { it == "y" })
            println(iterable.last())
            println(iterable.toMutableList().size)

            val set: Collection<String> = setOf("p", "q", "r")
            println(set.size)
            println(set.joinToString(prefix = "<", postfix = ">"))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionGenericSurface",
            expected: """
            true
            true
            3
            [1, 2, 3]
            3
            false
            3
            [0, 1, 2, 3]
            true
            y
            2
            3
            <p, q, r>

            """
        )
    }
}

@Suite
struct CodegenBackendCollectionIndexOfLastTests {

    @Test
    func testCodegenListIndexOfLastUsesRuntimeHelper() throws {
        let source = """
        fun main() {
            println(listOf(1, 4, 5, 6).indexOfLast { it % 2 == 0 })
            println(listOf(1, 3, 5).indexOfLast { it % 2 == 0 })
        }
        """

        try assertKotlinOutput(source, moduleName: "ListIndexOfLastRuntime", expected: "3\n-1\n")
    }
}

@Suite
struct CodegenBackendCollectionIndexSearchSetOpsTests {
    @Test func indexSearchAndSetOperationsResolveThroughOverloads() throws {
        let source = """
        class Bag(val items: List<String>) : Iterable<String> {
            override fun iterator(): Iterator<String> = items.iterator()
        }
        fun main() {
            val limit = 4
            val set = setOf("x", "yy", "zzz")
            println(set.indexOfFirst { it.length == 2 })
            println(mutableSetOf(1, 2, 3).indexOfLast { it < limit })
            println((1..5).indexOfFirst { it > 2 })
            println(sequenceOf(1, 2, 3, 2).indexOfLast { it == 2 })
            println(Bag(listOf("p", "q", "p")).indexOfLast { it == "p" })
            val a = listOf(1, 2, 3, 4)
            val b = setOf(3, 4, 5)
            println(a intersect b)
            println(a union b)
            println(a subtract b)
            println(b.union(listOf(9)))
            println(Bag(listOf("p", "q")).subtract(listOf("q")))
            println((1..4).intersect(3..9))
        }
        """
        try assertKotlinOutput(source, moduleName: "IndexSearchSetOps", expected: "1\n2\n2\n3\n2\n[3, 4]\n[1, 2, 3, 4, 5]\n[1, 2]\n[3, 4, 5, 9]\n[p]\n[3, 4]\n")
    }
}
#endif
