#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func hashSetOfFactoriesLinkAgainstOwnStdlib() throws {
        try withWorkspace { root in
            try runRuntimeParity("""
            fun main() {
                val empty = hashSetOf<Int>()
                println(empty.isEmpty())

                val values = hashSetOf(1, 2, 2)
                println(values.size)
                println(values is HashSet<*>)
                println(values is MutableSet<*>)
                println(values.add(3))
                println(values.size)
            }
            """, expected: "true\n2\ntrue\ntrue\ntrue\n3\n", mode: .jvmJar, root: root)
        }
    }
}
#endif
