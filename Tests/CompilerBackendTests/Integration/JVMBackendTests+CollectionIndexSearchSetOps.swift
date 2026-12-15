#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func collectionIndexSearchAndSetOperationsResolveThroughDeclarations() throws {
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
        try assertJVMOutput(
            source,
            expected: "1\n2\n2\n3\n2\n[3, 4]\n[1, 2, 3, 4, 5]\n[1, 2]\n[3, 4, 5, 9]\n[p]\n[3, 4]\n",
            moduleName: "IndexSearchSetOps",
            inputName: "Main.kt",
            mainClass: "MainKt",
            useJarLauncher: false,
            javaOptions: ["-Xverify:all"]
        )
    }
}
#endif
