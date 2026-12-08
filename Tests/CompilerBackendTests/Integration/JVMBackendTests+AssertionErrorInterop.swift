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
#endif
