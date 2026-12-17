#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func javaSystemCurrentTimeMillis() throws {
        try assertJVM("""
        fun main() {
            val before: Long = System.currentTimeMillis()
            val after: Long = java.lang.System.currentTimeMillis()
            println(before > 0L && after > 0L)
        }
        """, "true\n", mode: .jvmJar)
    }
}
#endif
