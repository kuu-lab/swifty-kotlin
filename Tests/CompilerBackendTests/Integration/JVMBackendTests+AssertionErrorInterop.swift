#if canImport(Testing)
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

            let result = try compile("""
                import dep.ErrorFactory

                fun main() {
                    val failure: kotlin.AssertionError = ErrorFactory.failure()
                    println(failure.message)
                }
                """, root: root, mode: .jvmJar, classpath: [javaClasses.path])
            #expect(result.0 == 0, "\(result.1.map(\.message))")

            let application = root.appendingPathComponent("hello.jar")
            let execution = try java(["-cp", application.path + ":" + javaClasses.path, "HelloKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "from Java\n")
        }
    }
}
#endif
