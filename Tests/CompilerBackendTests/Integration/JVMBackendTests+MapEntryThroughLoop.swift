#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaGetOrDefaultBridgeReturnsDefaultForIncompatibleKey() throws {
        let mode: EmitMode = .jvmClass
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let source = """
            class StringMap : MutableMap<String, String> by mutableMapOf() {
                override fun getOrDefault(key: String, defaultValue: String): String {
                    println("override:$key")
                    return "mapped:$key"
                }
            }
            """
            let compilation = try compile(source, root: root, mode: .jvmClass, classpath: runtime.components(separatedBy: ":"))
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")

            let javaSource = """
            import java.util.Map;

            public final class JavaConsumer {
                public static void main(String[] args) {
                    Map map = new StringMap();
                    System.out.println(map.getOrDefault(123, "fallback"));
                    System.out.println(map.getOrDefault("present", "fallback"));
                }
            }
            """
            let javaFile = root.appendingPathComponent("JavaConsumer.java")
            try javaSource.write(to: javaFile, atomically: true, encoding: .utf8)
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let javaClasspath = [artifact, runtime].joined(separator: ":")
            let javaCompilation = try javac(["--release", "8", "-cp", javaClasspath, "-d", root.path, javaFile.path])
            try #require(javaCompilation.exitCode == 0, "\(javaCompilation.stderr)")

            let execution = try java(["-cp", [artifact, root.path, runtime].joined(separator: ":"), "JavaConsumer"])
            #expect(execution.stdout == "fallback\noverride:present\nmapped:present\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}

#endif
