#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func boundedClassTypeVariableKeepsErasedBinding() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let javaSource = """
            package dep;
            public class Box<T extends Number> {
                private T value;
                public Box() {}
                public Box(T initial) { this.value = initial; }
                public void put(T value) { this.value = value; }
                public T get() { return value; }
            }
            """
            try javaSource.write(to: root.appendingPathComponent("Box.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "Box.java"], root: root)
            _ = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)
            let dependency = mode == .jvmJar
                ? root.appendingPathComponent("deps.jar").path
                : root.appendingPathComponent("deps").path
            let source = """
            import dep.Box

            fun main() {
                val b = Box<Int>()
                b.put(41)
                println(b.get())
                val c = Box<Int>(7)
                println(c.get())
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "41\n7\n", mode: .jvmClass, classpath: [dependency], useJarLauncher: false)
        }
    }

    @Test
    func hiddenParentTypeVariablesDoNotLeakIntoChildStub() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let javaSource = """
            package dep;
            interface Hidden<T> { T read(); }
            public interface Visible<T> extends Hidden<String> {}
            """
            try javaSource.write(to: root.appendingPathComponent("Visible.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "Visible.java"], root: root)
            _ = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)
            let dependency = mode == .jvmJar
                ? root.appendingPathComponent("deps.jar").path
                : root.appendingPathComponent("deps").path
            let source = """
            import dep.Visible

            class Impl : Visible<Int> {
                override fun read(): Any = "hello"
            }

            fun main() {
                val v: Visible<Int> = Impl()
                println(v.read())
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "hello\n", mode: .jvmClass, classpath: [dependency], useJarLauncher: false)
        }
    }
}

extension JVMBackendTests {
    @Test
    func importsJavaClassBoundsForPlatformOverrides() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Behavior<V extends Behavior.View> {
                public static class View {}
                public static class Widget extends View {}
                public boolean dependsOn(V child) { return false; }
                public static boolean dispatch(Behavior<Widget> behavior, Widget child) {
                    return behavior.dependsOn(child);
                }
            }
            """.write(to: root.appendingPathComponent("Behavior.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", dependency, "Behavior.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let classpath = [dependency]
            let source = """
            import fixture.Behavior

            class Candidate : Behavior<Behavior.Widget>() {
                override fun dependsOn(child: Behavior.Widget?): Boolean = child == null
            }

            // A Java `V extends View` bound is a platform type — nullable
            // type arguments like `Widget?` must not be rejected.
            fun acceptsNullableBound(b: Behavior<Behavior.Widget?>): Boolean = true

            fun main() {
                println(Behavior.dispatch(Candidate(), null))
                println(Behavior.dispatch(Candidate(), Behavior.Widget()))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "true\nfalse\n")

            let rejected = """
            import fixture.Behavior
            fun invalid() = Behavior<String>()
            """
            let (_, failure, errors) = try m22Build(
                root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath
            )
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error })
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaClassParameterAcceptsKotlinClassLiteral() throws {
        try withWorkspace { root in
            let javaSource = """
                package dep;
                public class Registry {
                    public static String label(Class<?> type) { return type.getSimpleName(); }
                }
                """
            try javaSource.write(to: root.appendingPathComponent("Registry.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "Registry.java"], root: root)
            let source = """
                import dep.Registry

                class Entry
                fun main() {
                    println(Registry.label(Entry::class.java))
                    println(Registry.label(Int::class.java))
                    val entry: Any = Entry()
                    println(Registry.label(entry::class.java))
                }
                """
            let dependencies = root.appendingPathComponent("deps").path
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmClass, classpath: [dependencies])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let classes = root.appendingPathComponent("classes").path
            let result = try java(["-cp", "\(classes):\(dependencies)", "HelloKt"])
            #expect(result.stdout == "Entry\nint\nEntry\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaTimeInstantSatisfiesComparableBound() throws {
        try withWorkspace { root in
            let source = """
            class Box<T : Comparable<T>?>(val v: T?)
            fun main() {
                val b = Box(java.time.Instant.now())
                println(b.v)
            }
            """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar)
            #expect(exitCode == 0, "\(diagnostics.map(\.message))")

            let execution = try java(["-jar", root.appendingPathComponent("hello.jar").path])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout.contains("T"))
            #expect(execution.stdout.hasSuffix("Z\n"))
        }
    }

    @Test
    func javaComparableWildcardSignatureKeepsErasedSupertype() throws {
        try withWorkspace { root in
            try """
            package fixture;
            import java.util.List;
            public class Lower implements Comparable<List<? super String>> {
                @Override public int compareTo(List<? super String> other) { return 0; }
            }
            """.write(to: root.appendingPathComponent("Lower.java"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("javac", ["-d", "java-classes", "Lower.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import fixture.Lower
            fun main() {
                val lower: Lower? = null
                println(lower == null)
            }
            """
            let classpath = [root.appendingPathComponent("java-classes").path]
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: classpath)
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")

            let execution = try java(["-jar", root.appendingPathComponent("hello.jar").path])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\n")
        }
    }

    @Test
    func javaComparableSignatureSurvivesEarlierWildcardSupertype() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public interface Marker<T> {}
            """.write(to: root.appendingPathComponent("Marker.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            import java.util.List;
            public class WildcardFirst implements Marker<List<?>>, Comparable<WildcardFirst> {
                @Override public int compareTo(WildcardFirst other) { return 0; }
                @Override public String toString() { return "wildcard"; }
            }
            """.write(to: root.appendingPathComponent("WildcardFirst.java"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("javac", ["-d", "java-classes", "Marker.java", "WildcardFirst.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import fixture.WildcardFirst
            fun <T : Comparable<T>> identity(value: T): T = value
            fun main() {
                println(identity(WildcardFirst()))
            }
            """
            let classpath = [root.appendingPathComponent("java-classes").path]
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: classpath)
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")

            let execution = try java(["-cp", root.appendingPathComponent("hello.jar").path + ":" + classpath.joined(separator: ":"), "HelloKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "wildcard\n")
        }
    }
}
#endif
