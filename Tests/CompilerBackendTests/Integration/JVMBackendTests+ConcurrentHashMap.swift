#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func concurrentMapOwnerProjectionKeepsViewsAndOrdinaryNamesakes() throws {
        try withWorkspace { root in
            try """
            package dep;
            public class WeirdMap<K,V> extends java.util.concurrent.ConcurrentHashMap<K,V> {
                public int get(int key) { return key * 2; }
                public static class Derived<K,V> extends WeirdMap<K,V> {}
            }
            """.write(to: root.appendingPathComponent("WeirdMap.java"), atomically: true, encoding: .utf8)
            try """
            package dep;
            public class Lookalike {
                public String keySet() { return "ordinary-keySet"; }
                public String values() { return "ordinary-values"; }
                public String entrySet() { return "ordinary-entrySet"; }
                public int get(String value) { return value.length(); }
                public String getLabel() { return "bean"; }
            }
            """.write(to: root.appendingPathComponent("Lookalike.java"), atomically: true, encoding: .utf8)
            let dependencies = root.appendingPathComponent("deps")
            let javac = try jvmTool("javac", ["--release", "8", "-d", dependencies.path, "WeirdMap.java", "Lookalike.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let jar = root.appendingPathComponent("deps.jar")
            let packed = try jvmTool("jar", ["cf", jar.path, "-C", dependencies.path, "."], root: root)
            try #require(packed.exitCode == 0, "\(packed.stderr)")
            let source = """
            import dep.WeirdMap
            import dep.Lookalike
            import java.util.concurrent.ConcurrentHashMap
            fun main() {
                val standard = ConcurrentHashMap<String, String>()
                standard.put("z", "std")
                println(standard["z"])
                val map = WeirdMap<String, String>()
                map.put("a", "alpha")
                println(map["a"])
                println(map["missing"] == null)
                println(map.keys.size)
                println(map.values.size)
                println(map.entries.size)
                println(map.size)
                println(map.get(21))
                val derived = WeirdMap.Derived<String, String>()
                println(derived.get(18))
                val plain = Lookalike()
                println(plain.keySet())
                println(plain.values())
                println(plain.entrySet())
                println(plain.get("abc"))
                println(plain.label)
            }
            """
            let expected = "std\nalpha\ntrue\n1\n1\n1\n1\n42\n36\nordinary-keySet\nordinary-values\nordinary-entrySet\n3\nbean\n"
            let runtime = try m11Runtime().components(separatedBy: ":")
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let artifact = mode == .jvmClass ? dependencies.path : jar.path
                try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode,
                    classpath: [artifact] + runtime, javaOptions: ["-Xverify:all"])
            }
            let negative = try compile("""
            import dep.Lookalike
            fun bad(x: Lookalike) { println(x.keys); println(x.entries) }
            """, root: root, classpath: [jar.path] + runtime)
            #expect(negative.0 == 1)
            let errors = negative.1.filter { $0.severity == .error }.map(\.message)
            #expect(errors.contains { $0.contains("keys") })
            #expect(errors.contains { $0.contains("entries") })
        }
    }

    @Test
    func concurrentMapCustomGetKeepsJavaSignature() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let library = try ownStdlibRuntime()
            try """
            package dep;
            public class WeirdMap<K, V> extends java.util.concurrent.ConcurrentHashMap<K, V> {
                public int get(int key) { return key * 2; }
                public static class Derived<K, V> extends WeirdMap<K, V> {}
            }
            """.write(to: root.appendingPathComponent("WeirdMap.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency, "WeirdMap.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let dependencyJar = root.appendingPathComponent("dependency.jar").path
            _ = try jvmTool("jar", ["cf", dependencyJar, "-C", dependency, "."], root: root)

            let source = """
            import dep.WeirdMap

            fun main() {
                val m = WeirdMap<String, String>()
                val index: Int = m.get(21)
                println(index)
                val derived = WeirdMap.Derived<String, String>()
                val inherited: Int = derived.get(18)
                check(inherited == 36)
                val ordinary = java.util.HashMap<String, String>()
                ordinary.put("key", "value")
                check(ordinary["key"] == "value")
            }
            """
            let classpath = [library.path, dependencyJar]
            let result = try compile(source, root: root, mode: .jvmClass, classpath: classpath)
            try #require(result.0 == 0, "\(result.1.map(\.message))")

            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let execution = try java(["-cp", ([artifact] + classpath).joined(separator: ":"), "HelloKt"])
            #expect(execution.stdout == "42\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
