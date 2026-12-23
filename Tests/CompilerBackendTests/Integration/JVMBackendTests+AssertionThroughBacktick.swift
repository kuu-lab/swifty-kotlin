#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaAssertionErrorCanBeReceivedAsKotlinAssertionError() throws {
        try withWorkspace { root in
            let javaClasses = root.appendingPathComponent("java-classes", isDirectory: true)
            try FileManager.default.createDirectory(at: javaClasses, withIntermediateDirectories: true)
            let javaSource = root.appendingPathComponent("ErrorFactory.java")
            try """
                package dep;
                public final class ErrorFactory {
                    public static java.lang.AssertionError failure() {
                        return new java.lang.AssertionError("from Java");
                    }
                }
                """.write(to: javaSource, atomically: true, encoding: .utf8)
            let javaCompilation = try javac(["--release", "8", "-d", javaClasses.path, javaSource.path])
            #expect(javaCompilation.exitCode == 0, "\(javaCompilation.stderr)")

            try assertJVMOutputInWorkspace(
                """
                import dep.ErrorFactory

                fun main() {
                    val failure: kotlin.AssertionError = ErrorFactory.failure()
                    println(failure.message)
                }
                """,
                root: root,
                expected: "from Java\n",
                classpath: [javaClasses.path],
                useJarLauncher: false
            )
        }
    }
}

extension JVMBackendTests {
    @Test
    func charsetAvailableCharsetsResolvesAndRunsOnJvm() throws {
        let source = """
        import java.nio.charset.Charset
        import java.util.SortedMap

        fun main() {
            val available: SortedMap<String, Charset> = Charset.availableCharsets()
            println(available.containsKey("UTF-8"))
            println(available["ISO-8859-1"]?.name())
        }
        """
        try assertJVMOutput(source, expected: "true\nISO-8859-1\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test
    func backtickedJvmFunctionNamesPreserveTheirMethodName() throws {
        try withWorkspace { root in
            let jar = root.appendingPathComponent("hello.jar")
            try assertJVMOutputInWorkspace(
                """
            fun `hello world`(): Int = 42
            fun main() { println(`hello world`()) }
            """,
                root: root,
                expected: "42\n", mode: .jvmJar
            )
            let archive = try ZipArchive(data: Data(contentsOf: jar))
            let entry = try #require(archive.entries.first { $0.name == "HelloKt.class" })
            var reader = JVMClassReader(bytes: try archive.contents(of: entry))
            let owner = try reader.read()
            #expect(owner.methods.contains { $0.name == "hello world" && $0.descriptor == "()I" })
        }
    }

    @Test(arguments: ["bad/name", "bad.name", "bad;name", "bad[name"])
    func rejectsBacktickedJvmFunctionNamesWithForbiddenSeparators(name: String) throws {
        let source = "fun `\(name)`(): Int = 7\nfun main() {}"
        try assertJVMDiagnostics(source, code: "KSWIFTK-JVM-0001", expectedExitCode: 1, outputShouldBeAbsent: true)
    }
}
#endif
