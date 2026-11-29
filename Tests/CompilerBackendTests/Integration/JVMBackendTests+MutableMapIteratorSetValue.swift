#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func mutableMapIteratorEntrySetValueWritesThroughToMap() throws {
        try withWorkspace { root in
            try runRuntimeParity("""
            fun main() {
                val map: MutableMap<String, Int> = mutableMapOf("key" to 1)
                val entry = map.iterator().next()
                println(entry.setValue(42))
                println(entry.value)
                println(map["key"])
            }
            """, expected: "1\n42\n42\n", mode: .jvmJar, root: root)
        }
    }
}
#endif
