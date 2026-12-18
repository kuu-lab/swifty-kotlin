#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionExtremaTests {
    @Test func extremaResolveThroughOverloads() throws {
        let source = """
        data class Ver(val n: Int) : Comparable<Ver> {
            override fun compareTo(other: Ver): Int = n.compareTo(other.n)
        }
        class Bag(val items: List<String>) : Iterable<String> {
            override fun iterator(): Iterator<String> = items.iterator()
        }
        fun main() {
            val bonus = 1
            val words = listOf("aa", "b", "cccc")
            println(listOf(3, 9, 1).max())
            println(listOf(2.5, -1.0, 7.25).minOrNull())
            println(setOf(1.5f, 0.5f).max())
            println(listOf(Ver(2), Ver(5)).max())
            println(Bag(listOf("b", "c", "a")).minOrNull())
            println(sequenceOf(5, 1, 4).max())
            println((1..5).max())
            println(words.maxBy { it.length + bonus })
            println(emptyList<String>().minByOrNull { it.length })
            println(sequenceOf("x", "yyy").maxBy { it.length })
            println(Bag(listOf("p", "qq")).maxBy { it.length })
            println((1..6).maxBy { it % 4 })
            println(mapOf("a" to 3, "b" to 7).minByOrNull { it.value }?.key)
            try { println(emptyList<Int>().max()) } catch (e: NoSuchElementException) { println("NSEE") }
        println(listOf(1.0, Double.NaN, 3.0).min())
        println(setOf(1.0, Double.NaN).minOrNull())
        println(listOf(1.0f, Float.NaN).min())
        println(sequenceOf(1.0, Double.NaN).min())
        }
        """
        try assertKotlinOutput(source, moduleName: "CollectionExtrema", expected: "9\n-1.0\n1.5\nVer(n=5)\na\n5\n5\ncccc\nnull\nyyy\nqq\n3\na\nNSEE\nNaN\nNaN\nNaN\nNaN\n")
    }
}

@Suite
struct CodegenBackendCollectionForEachTests {

    @Test(arguments: [false, true])
    func collectionForEachOnParametersAndMapValuesLinks(allowDefaultStdlibLibrary: Bool) throws {
        let source = """
        fun dump(c: Collection<Int>) {
            c.forEach { println(it) }
        }

        fun main() {
            dump(listOf(1))
            mapOf("a" to 2).values.forEach { println(it) }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionForEach",
            expected: "1\n2\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
#endif
