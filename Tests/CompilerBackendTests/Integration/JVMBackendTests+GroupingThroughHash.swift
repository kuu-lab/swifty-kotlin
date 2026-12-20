#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func hashMapGetOrDefaultResolvesOnConcreteReceiver() throws {
        try assertJVM("""
        import java.util.HashMap as JavaHashMap

        fun main() {
            val hm: kotlin.collections.HashMap<String, Int> = JavaHashMap()
            hm.put("present", 10)
            println(hm.getOrDefault("present", -1))
            println(hm.getOrDefault("missing", -1))

            val nullable: kotlin.collections.HashMap<String, Int?> = JavaHashMap()
            nullable.put("present", null)
            println(nullable.getOrDefault("present", 9))
            println(nullable.getOrDefault("missing", 9))
        }
        """, "10\n-1\nnull\n9\n", mode: .jvmClass)
    }

    @Test
    func delegatedGetOrDefaultUsesOverriddenGet() throws {
        let runtime = try m11Runtime()
        try assertJVM("""
        class ReadOnlyMap : Map<String, Int> by mapOf("k" to 1)
        class ReadWriteMap : MutableMap<String, Int> by mutableMapOf("a" to 1)
        class OverridingGet(private val backing: MutableMap<String, Int?>) : MutableMap<String, Int?> by backing {
            override fun get(key: String): Int? = if (key == "override") 20 else backing.get(key)
        }

        fun main() {
            println(ReadOnlyMap()["k"])
            println(ReadWriteMap()["a"])
            val overriding = OverridingGet(mutableMapOf())
            println(overriding.get("override"))
            println(overriding.getOrDefault("override", 9))
        }
        """, "1\n1\n20\n20\n", mode: .jvmClass, classpath: runtime.components(separatedBy: ":"))
    }
}

extension JVMBackendTests {
    @Test
    func precompiledHashMapFactoryReturnsTheHashMapAbi() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            fun main() {
                val values = hashMapOf("x" to 1, null to 2, "x" to 3)
                println(values.javaClass.name)
                println(values["x"])
                println(values[null])
                println(hashMapOf<String, Int>().size)
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "java.util.HashMap\n3\n2\n0\n")
        }
    }
}
#endif
