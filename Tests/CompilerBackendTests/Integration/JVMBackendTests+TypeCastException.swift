#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func typeCastExceptionIsPackagedWithJvmRuntime() throws {
        try withWorkspace { root in
            let source = """
            class DerivedTypeCastException(message: String?): TypeCastException(message)

            fun main() {
                println(TypeCastException().message)
                val exception = TypeCastException("cast")
                println(exception.message)
                println(exception is ClassCastException)
                println(exception is TypeCastException)
                println(DerivedTypeCastException("derived").message)
            }
            """
            let expected = "null\ncast\ntrue\ntrue\nderived\n"
            let artifactURL = root.appendingPathComponent("hello.jar")
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmJar, includeJVMRuntime: true)
            let artifact = try ZipArchive(data: Data(contentsOf: artifactURL))
            let typeCastException = try #require(artifact.entries.first { $0.name == "kotlin/TypeCastException.class" })
            var reader = JVMClassReader(bytes: Array(try artifact.contents(of: typeCastException)))
            let generatedClass = try reader.read()
            #expect(generatedClass.superclass == "java/lang/ClassCastException")
            #expect(Set(generatedClass.methods.filter { $0.name == "<init>" }.map(\.descriptor)) == Set([
                "()V", "(Ljava/lang/String;)V",
            ]))

            _ = try jvmTool("kotlinc", ["-Xcontext-parameters", "hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            let reference = try java(["-jar", root.appendingPathComponent("reference.jar").path])
            #expect(reference.exitCode == 0)
            #expect(reference.stdout == expected)
            #expect(reference.stderr.isEmpty)
        }
    }
}
#endif
