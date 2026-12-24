#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func collectionMaxOfFamilyResolvesThroughDeclarations() throws {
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
                try { println(emptyList<Int>().maxOf { it }) } catch (e: NoSuchElementException) { println("NSEE") }
        }
        """
        try assertJVMOutput(
            source,
            expected: "6\naa\nnull\nNaN\nNaN\nNaN\n0.5\n-1\n3\nNaN\nnull\n3\nNSEE\n",
            moduleName: "CollectionMaxOf",
            inputName: "Main.kt",
            mainClass: "MainKt",
            useJarLauncher: false,
            javaOptions: ["-Xverify:all"]
        )
    }
}

extension JVMBackendTests {
}
#endif
