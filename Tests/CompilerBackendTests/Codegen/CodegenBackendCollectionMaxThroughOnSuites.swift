#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionMaxOfTests {
    @Test func maxOfFamilyResolvesThroughLambdaReturnTypeOverloads() throws {
        let source = """
        data class P(val n: Int)
        class Bag(val items: List<String>) : Iterable<String> {
            override fun iterator(): Iterator<String> = items.iterator()
        }
        fun main() {
            val bonus = 2
            val words = listOf("aa", "b", "cccc")
            println(words.maxOf { it.length + bonus })
            println(words.minOf { it })
            println(emptyList<String>().minOfOrNull { it.length })
            println(listOf(1.0, Double.NaN, 3.0).minOf { it })
            println(listOf(1.0, Double.NaN).minOfOrNull { it })
            println(listOf(1, 2).minOf { if (it == 1) Double.NaN else 0.5 })
            println(listOf(2, 7).minOf { it.toFloat() / 4 })
            println(setOf(3, 1, 2).maxOf { -it })
            println(Bag(listOf("x", "yyy")).maxOf { it.length })
            println(sequenceOf(1.5, Double.NaN).maxOf { it })
            println(sequenceOf<Int>().maxOfOrNull { it })
            println(listOf(P(1), P(3)).maxOf(P::n))
            println(words.minOf(String::length))
            try { println(emptyList<Int>().maxOf { it }) } catch (e: NoSuchElementException) { println("NSEE") }
        }
        """
        try assertKotlinOutput(source, moduleName: "CollectionMaxOf", expected: "6\naa\nnull\nNaN\nNaN\nNaN\n0.5\n-1\n3\nNaN\nnull\n3\n1\nNSEE\n")
    }
}

@Suite
struct CodegenBackendCollectionNoneEdgeCasesTests {

    @Test
    func codegenCollectionNoneEdgeCases() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3)
            println(values.none())
            println(values.none { it > 3 })
            println(values.none { it == 2 })

            val emptyValues = emptyList<Int>()
            println(emptyValues.none())

            val array = arrayOf(1, 2, 3)
            println(array.none())
            println(array.none { it < 0 })

            val map = mapOf("a" to 1, "b" to 2)
            println(map.none { it.value > 2 })
            println(map.none { it.key == "a" })

            val set = setOf(1, 2, 3)
            println(set.none())
            println(set.none { it == 4 })
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionNoneEdgeCases", expected: "false\ntrue\nfalse\ntrue\nfalse\ntrue\ntrue\nfalse\nfalse\ntrue\n")
    }
}

@Suite
struct CodegenBackendCollectionOnEachEdgeCasesTests {

    @Test
    func testCodegenCollectionOnEachRunsActionAndReturnsReceiver() throws {
        let source = """
        fun consume(values: List<Int>) {
            var trace = ""
            val returned = values.onEach { trace += "$it;" }
            println(trace)
            println(returned)
        }

        fun main() {
            val values = listOf(1, 2, 3)
            var localTrace = ""
            val localReturned = values.onEach { localTrace += "${it * 10};" }
            println(localTrace)
            println(localReturned)
            consume(values)
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionOnEachEdgeCases", expected: "10;20;30;\n[1, 2, 3]\n1;2;3;\n[1, 2, 3]\n")
    }
}
#endif
