#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu2880AnonymousObjectJavaClassNameMatchesKotlinc() throws {
        let source = """
        interface I { fun f(): String }
        fun main() {
            val o = object : I { override fun f() = "x" }
            println("'${o.javaClass.simpleName}'")
            println("'${o.javaClass.name}'")
        }
        """
        try assertJVMOutput(source, expected: "''\n'HelloKt$main$o$1'\n", mode: .jvmClass)
    }
}

extension JVMBackendTests {
}
#endif
