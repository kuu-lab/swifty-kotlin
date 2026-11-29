#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension JVMBackendTests {
    @Test
    func charProgressionIteratorExposesNextChar() throws {
        try withWorkspace { root in
            try runRuntimeParity("""
            fun main() {
                val nextCharIterator = CharProgression.fromClosedRange('a', 'c', 1).iterator()
                println(nextCharIterator.nextChar())
                val nextIterator = CharProgression.fromClosedRange('a', 'c', 1).iterator()
                println(nextIterator.next())
            }
            """, expected: "a\na\n", mode: .jvmJar, root: root)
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
                assertExpectedDiagnostics([
                    .error("KSWIFTK-SEMA-FINAL", containing: "'\(property)' in 'CharProgression'")
                ], in: result.2)
            }
        }
    }
}
#endif
