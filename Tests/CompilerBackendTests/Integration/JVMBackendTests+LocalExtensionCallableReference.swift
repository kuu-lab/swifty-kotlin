#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func unboundLocalExtensionReferenceReceivesExactlyOneReceiver() throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                fun String.label(): String = this
                val reference = String::label
                println(reference("O"))
            }
            """, expected: "O\n", mode: .jvmJar, root: root)
        }
    }
}
#endif
