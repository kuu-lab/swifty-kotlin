#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func listAndMapEntryDestructuringUsesBundledComponents() throws {
        let source = """
        fun main() {
            val (a, b, c, d, e) = listOf(1, 2, 3, 4, 5)
            val entry = mapOf("a" to 1).entries.first()
            val (key, value) = entry
            println("$a$b$c$d$e$key$value")
        }
        """
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], name: "hello.jar", mode: .jvmJar, classpath: [library.path], mainClass: "HelloKt", expected: "12345a1\n", expectEmptyStderr: true)
        }
    }
}
#endif
