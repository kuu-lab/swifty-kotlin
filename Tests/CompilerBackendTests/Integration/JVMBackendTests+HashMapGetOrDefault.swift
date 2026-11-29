#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func hashMapGetOrDefaultResolvesOnConcreteReceiver(mode: EmitMode) throws {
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
        """, "10\n-1\nnull\n9\n", mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func delegatedGetOrDefaultUsesOverriddenGet(mode: EmitMode) throws {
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
        """, "1\n1\n20\n20\n", mode: mode, classpath: runtime.components(separatedBy: ":"))
    }
}
#endif
