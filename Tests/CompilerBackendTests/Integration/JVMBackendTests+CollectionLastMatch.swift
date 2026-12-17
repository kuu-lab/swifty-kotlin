#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func collectionLastMatchingElementResolvesThroughDeclarations() throws {
        let source = """
        class Bag(val items: List<String>) : Iterable<String> {
            override fun iterator(): Iterator<String> = items.iterator()
        }
        fun main() {
            val offset = 1
            val list = listOf(3, 8, 5, 10, 7)
            println(list.lastOrNull { it + offset > 6 && it < 10 })
            println(list.findLast { it % 2 == 0 && it > offset })
            val set = setOf("x", "yy", "zzz")
            println(set.lastOrNull { it.length < 3 })
            println(set.findLast { it.startsWith("y") })
            val items: Iterable<Int> = setOf(4, 5, 6)
            println(items.lastOrNull { it < 6 })
            println(Bag(listOf("p", "q", "r")).findLast { it != "r" })
            val seq = sequenceOf(1, 2, 3, 4)
            println(seq.lastOrNull { it < 3 })
            println(seq.findLast { it % 2 == 1 })
            println(emptyList<Int>().lastOrNull { it > 0 })
            val findLastRef: (List<Int>, (Int) -> Boolean) -> Int? = List<Int>::findLast
            println(findLastRef(list) { it < 8 })
            val lastOrNullRef: (Iterable<Int>, (Int) -> Boolean) -> Int? = Iterable<Int>::lastOrNull
            println(lastOrNullRef(items) { it > 0 })
        }
        """
        try assertJVMOutput(
            source,
            expected: "7\n10\nyy\nyy\n5\nq\n2\n3\nnull\n7\n6\n",
            moduleName: "CollectionLastMatch",
            inputName: "Main.kt",
            mainClass: "MainKt",
            useJarLauncher: false,
            javaOptions: ["-Xverify:all"]
        )
    }
}
#endif
