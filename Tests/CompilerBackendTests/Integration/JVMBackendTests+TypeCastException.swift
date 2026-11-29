#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func typeCastExceptionCanBeConstructedAndCaught(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let classpath = runtime.split(separator: ":").map(String.init)
            let source = """
            fun main() {
                try {
                    throw TypeCastException("bad type cast")
                } catch (e: TypeCastException) {
                    println(e.message)
                }

                println(TypeCastException().message)
                val t: Throwable = TypeCastException("cast")
                println(t is ClassCastException)
                println(t is TypeCastException)
                val c = t as ClassCastException
                println(c.message)
            }
            """
            let expected = "bad type cast\nnull\ntrue\ntrue\ncast\n"
            let compiled = try compile(source, root: root, mode: mode, classpath: classpath)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")

            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let candidate = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(candidate.stdout == expected)
            #expect(candidate.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["-Xcontext-parameters", "hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(reference.stdout == expected)
            #expect(reference.stderr.isEmpty)
        }
    }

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
            let compiled = try compile(source, root: root, mode: .jvmJar, includeJVMRuntime: true)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")

            let artifactURL = root.appendingPathComponent("hello.jar")
            let artifact = try ZipArchive(data: Data(contentsOf: artifactURL))
            let typeCastException = try #require(artifact.entries.first { $0.name == "kotlin/TypeCastException.class" })
            var reader = JVMClassReader(bytes: Array(try artifact.contents(of: typeCastException)))
            let generatedClass = try reader.read()
            #expect(generatedClass.superclass == "java/lang/ClassCastException")
            #expect(Set(generatedClass.methods.filter { $0.name == "<init>" }.map(\.descriptor)) == Set([
                "()V", "(Ljava/lang/String;)V",
            ]))

            let candidate = try java(["-jar", artifactURL.path])
            #expect(candidate.exitCode == 0)
            #expect(candidate.stdout == expected)
            #expect(candidate.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["-Xcontext-parameters", "hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            let reference = try java(["-jar", root.appendingPathComponent("reference.jar").path])
            #expect(reference.exitCode == 0)
            #expect(reference.stdout == expected)
            #expect(reference.stderr.isEmpty)
        }
    }
}
#endif
