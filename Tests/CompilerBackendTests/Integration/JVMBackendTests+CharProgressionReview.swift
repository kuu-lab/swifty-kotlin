#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func charProgressionIteratorExposesNextChar() throws {
        try withWorkspace { root in
            try runRuntimeParity("""
            fun main() {
                val iterator = CharProgression.fromClosedRange('a', 'c', 1).iterator()
                println(iterator.nextChar())
            }
            """, expected: "a\n", mode: .jvmJar, root: root)
        }
    }

    @Test
    func charProgressionFirstAndLastCannotBeOverridden() throws {
        try withWorkspace { root in
            for property in ["first", "last"] {
                let result = try m22Build(
                    root: root,
                    sources: [(property + ".kt", """
                    class Letters : CharProgression('a', 'z', 1) {
                        override val \(property): Char get() = 'm'
                    }
                    """)],
                    name: property + ".jar"
                )
                #expect(result.1 == 1, "\(property)")
                #expect(result.2.contains { $0.severity == .error && $0.message.contains("final") }, "\(property)")
            }
        }
    }
}
#endif
