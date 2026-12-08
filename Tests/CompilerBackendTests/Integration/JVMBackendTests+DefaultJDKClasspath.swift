#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func resolvesDefaultJDKModuleClassesAndRunsJavaConsumer(mode: EmitMode) throws {
        try withWorkspace { root in
            let source = """
            import java.math.BigInteger
            import java.nio.ByteBuffer
            import java.sql.Date
            import java.time.LocalDate
            import java.util.Base64

            fun main() {
                println(BigInteger("123").add(BigInteger("1")))
                println(Base64.getEncoder().encodeToString(byteArrayOf(65, 66)))
                val date = LocalDate.of(2024, 2, 28).plusDays(1)
                println(date)
                println(Date.valueOf(date))
                val buffer = ByteBuffer.allocate(4)
                buffer.putInt(42)
                buffer.flip()
                println(buffer.int)
            }
            """
            let expected = "124\nQUI=\n2024-02-29\n2024-02-29\n42\n"
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode)

            let consumerSource = root.appendingPathComponent("JdkConsumer.java")
            let consumerClasses = root.appendingPathComponent("consumer", isDirectory: true)
            try FileManager.default.createDirectory(at: consumerClasses, withIntermediateDirectories: true)
            try """
            public final class JdkConsumer {
                public static void main(String[] args) {
                    HelloKt.main(args);
                }
            }
            """.write(to: consumerSource, atomically: true, encoding: .utf8)
            let compilation = try javac([
                "-classpath", artifact.path,
                "-d", consumerClasses.path,
                consumerSource.path,
            ])
            #expect(compilation.exitCode == 0, "\(compilation.stderr)")
            guard compilation.exitCode == 0 else { return }
            let consumer = try java([
                "-classpath", artifact.path + ":" + consumerClasses.path,
                "JdkConsumer",
            ])
            #expect(consumer.exitCode == 0, "\(consumer.stderr)")
            #expect(consumer.stdout == expected)
            #expect(consumer.stderr.isEmpty)
        }
    }

    @Test
    func rejectsMissingJDKTypeFromDefaultClasspath() throws {
        try assertJVMDiagnostics("import java.math.NoSuchBigInteger\nfun main() { println(NoSuchBigInteger.ZERO) }", code: "KSWIFTK-SEMA-UNRESOLVED-IMPORT", severity: .error)
    }
}
#endif
