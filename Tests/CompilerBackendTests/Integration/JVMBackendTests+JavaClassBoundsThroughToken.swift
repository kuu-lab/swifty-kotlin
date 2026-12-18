#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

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
#endif
