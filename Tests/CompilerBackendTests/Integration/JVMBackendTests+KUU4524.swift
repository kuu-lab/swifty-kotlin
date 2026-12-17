#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu4524JavaWildcardClassReceiverCompilesAndRuns() throws {
        try withWorkspace { root in
            let classJava = root.appendingPathComponent("java/lang/Class.java")
            try FileManager.default.createDirectory(at: classJava.deletingLastPathComponent(), withIntermediateDirectories: true)
            try """
            package java.lang;
            public class Class<T> { }
            """.write(to: classJava, atomically: true, encoding: .utf8)

            let typesJava = root.appendingPathComponent("dep/Types.java")
            try FileManager.default.createDirectory(at: typesJava.deletingLastPathComponent(), withIntermediateDirectories: true)
            try """
            package dep;
            public final class Types {
                public static Class<?> type() { return Types.class; }
            }
            """.write(to: typesJava, atomically: true, encoding: .utf8)

            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "java/lang/Class.java", "dep/Types.java"], root: root)
            let dependency = root.appendingPathComponent("deps.jar")
            _ = try jvmTool("jar", ["cf", dependency.path, "-C", "deps", "."], root: root)

            let source = """
            import dep.Types
            fun <T> Class<T>.render(): String = "ok"
            fun main() { println(Types.type().render()) }
            """
            let classpath = dependency.path
            try assertJVMOutputInWorkspace(source, root: root, expected: "ok\n", mode: .jvmJar, classpath: [classpath], useJarLauncher: false)
        }
    }
}
#endif
