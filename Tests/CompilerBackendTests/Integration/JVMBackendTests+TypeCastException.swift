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

                val t: Throwable = TypeCastException("cast")
                println(t is ClassCastException)
                println(t is TypeCastException)
                val c = t as ClassCastException
                println(c.message)
            }
            """
            let expected = "bad type cast\ntrue\ntrue\ncast\n"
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
}
#endif
