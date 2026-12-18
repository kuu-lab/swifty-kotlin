#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    // `for` over a concrete JDK map type (LinkedHashMap, HashMap, SortedMap) used to
    // call java/lang/Iterable.iterator and fail with IncompatibleClassChangeError.
    @Test
    func forLoopOverConcreteJDKMapIteratesEntries() throws {
        try runRuntimeParity("""
        fun main() {
            val linked = linkedMapOf("b" to 2, "a" to 1)
            for ((key, value) in linked) println("$key=$value")
            for (entry in linked) println(entry.key + entry.value)
            val hashed = hashMapOf("x" to 1)
            for ((key, value) in hashed) println("$key:$value")
            val sorted = sortedMapOf("z" to 26, "y" to 25)
            for ((key, value) in sorted) println("$key$value")
        }
        """, expected: "b=2\na=1\nb2\na1\nx:1\ny25\nz26\n", mode: .jvmJar)
        
    }

    // The entrySet loop must not replace a user-declared iterator() operator
    // that Sema selected for the concrete map type.
    @Test
    func forLoopOverConcreteJDKMapKeepsUserIteratorOperator() throws {
        try runRuntimeParity("""
        operator fun java.util.LinkedHashMap<String, Int>.iterator(): Iterator<String> =
            listOf("x", "y", "z").iterator()

        operator fun java.util.HashMap<String, Int>.iterator(): Iterator<Int> =
            listOf(10, 20).iterator()

        fun main() {
            val empty = linkedMapOf<String, Int>()
            for (item in empty) println(item)
            for (item in linkedMapOf("a" to 1)) println(item)
            var total = 0
            for (number in hashMapOf("k" to 1)) total += number
            println(total)
        }
        """, expected: "x\ny\nz\nx\ny\nz\n30\n", mode: .jvmJar)
        
    }
}

extension JVMBackendTests {
    @Test
    func concreteJavaMapDefaultUsesItsKotlinExtensionContract() throws {
        let source = """
        import java.util.HashMap
        fun main() {
            val map = HashMap<Int, String>()
            map.put(1, "stored")
            println(map.getOrElse(1, { "unexpected" }))
            println(map.getOrElse(2, { "missing" }))
        }
        """
        try assertJVMOutput(source, expected: "stored\nmissing\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test
    func conditionalNamedArgumentsLeaveFollowingArgumentsForTheCall() throws {
        try withWorkspace { root in
            try runM4("""
            private const val Small = 2601
            private const val Medium = 2602

            class Shape(val seed: Int, val size: Int)

            fun sample(medium: Boolean): Int {
                var padding = 0
                if (medium) padding = 1 else padding = 2
                val shape = Shape(
                    seed = if (medium) Medium else Small,
                    size = if (medium) 322 else 142,
                )
                return shape.seed + shape.size + padding
            }

            fun main() {
                println(sample(false))
                println(sample(true))
            }
            """, expected: "2745\n2925\n", mode: .jvmJar, root: root)
        }
    }
}
#endif
