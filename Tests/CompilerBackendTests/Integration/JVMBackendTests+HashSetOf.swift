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
                println(hashSetOf(1, 8))
            }
            """, expected: "true\n2\ntrue\ntrue\ntrue\n3\n[8, 1]\n", mode: .jvmJar, root: root)
        }
    }

    @Test
    func hashSetOfFactoriesResolveWithIncludedRuntime() throws {
        let source = """
        fun main() {
            println(hashSetOf<Int>().isEmpty())
            val values = hashSetOf(1, 8)
            println(values)
            println(values is HashSet<*>)
            println(values is MutableSet<*>)
        }
        """

        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmJar, includeJVMRuntime: true)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let execution = try java(["-jar", root.appendingPathComponent("hello.jar").path])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "true\n[8, 1]\ntrue\ntrue\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
