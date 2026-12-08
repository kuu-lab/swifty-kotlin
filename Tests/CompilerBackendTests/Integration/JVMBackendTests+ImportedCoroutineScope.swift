#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedCoroutineScopeReusesTheResidualNominal() throws {
        try withWorkspace { root in
            try """
            package kotlinx.coroutines;
            public interface CoroutineScope {
                String marker();
                static CoroutineScope sample() { return () -> "scope"; }
            }
            """.write(to: root.appendingPathComponent("CoroutineScope.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("deps")
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency.path, "CoroutineScope.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import kotlinx.coroutines.CoroutineScope
            fun main() {
                val scope: CoroutineScope = CoroutineScope.sample()
                println(scope.marker())
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "scope\n", moduleName: "M22", inputName: "Main.kt", classpath: [dependency.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
