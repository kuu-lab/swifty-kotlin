#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func collectionExtremaResolveThroughDeclarations() throws {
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
                try { println(emptyList<Int>().max()) } catch (e: NoSuchElementException) { println("NSEE") }
        println(listOf(1.0, Double.NaN, 3.0).min())
        println(setOf(1.0, Double.NaN).minOrNull())
        println(listOf(1.0f, Float.NaN).min())
        println(sequenceOf(1.0, Double.NaN).min())
        }
        """
        try assertJVMOutput(
            source,
            expected: "9\n-1.0\n1.5\nVer(n=5)\na\n5\n5\ncccc\nnull\nyyy\nqq\n3\nNSEE\nNaN\nNaN\nNaN\nNaN\n",
            moduleName: "CollectionExtrema",
            inputName: "Main.kt",
            mainClass: "MainKt",
            useJarLauncher: false,
            javaOptions: ["-Xverify:all"]
        )
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionIndexPropertiesUseKotlinGetters(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                val values = listOf("first", "second")
                val collection: Collection<String> = values
                println(collection.indices)
                println(values.lastIndex)
                for (i in values.indices) println(values[i])
                println(emptyList<String>().indices.isEmpty())
            }
            """, expected: "0..1\n1\nfirst\nsecond\ntrue\n", mode: mode, root: root)
        }
    }
}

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
