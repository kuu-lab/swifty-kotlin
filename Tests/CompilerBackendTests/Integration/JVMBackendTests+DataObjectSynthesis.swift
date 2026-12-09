#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func dataObjectSynthesisFollowsInheritedJVMDescriptors(mode: EmitMode) throws {
        try withWorkspace { root in
            let external = """
            package dep;
            public class External {
                public int hashCode(int salt) { return salt; }
                @Override public final int hashCode() { return 71; }
                public final boolean equals(String other) { return "external".equals(other); }
            }
            """
            let intermediate = """
            package dep;
            public class Intermediate extends External {}
            """
            try external.write(to: root.appendingPathComponent("External.java"), atomically: true, encoding: .utf8)
            try intermediate.write(to: root.appendingPathComponent("Intermediate.java"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["--release", "8", "-d", "deps", "External.java", "Intermediate.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let jar = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)
            try #require(jar.exitCode == 0, "\(jar.stderr)")
            let dependency = root.appendingPathComponent("deps.jar").path

            let source = """
            import dep.Intermediate

            open class Base {
                fun equals(other: String): Boolean = other == "overload"
                final override fun toString(): String = "source final"
            }
            open class Mid: Base() {
                open fun toString(format: Int): String = "format"
            }
            data object Child: Mid() {
                fun hashCode(salt: Int): Int = salt
            }
            data object Foreign: Intermediate()

            fun main() {
                val child: Any = Child
                println(child == Child)
                println(Child.equals("overload"))
                println(child.hashCode())
                println(Child.hashCode(7))
                println(child)
                val foreign: Any = Foreign
                println(foreign == Foreign)
                println(Foreign.equals("external"))
                println(foreign.hashCode())
                println(foreign)
            }
            """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: mode, classpath: [dependency])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let classpath = output + ":" + dependency
            let execution = try java(["-cp", classpath, "HelloKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\ntrue\n65078524\n7\nsource final\ntrue\ntrue\n71\nForeign\n")

            let child = try javap(["-s", "-classpath", classpath, "Child"])
            try #require(child.exitCode == 0, "\(child.stderr)")
            #expect(child.stdout.contains("descriptor: (Ljava/lang/Object;)Z"))
            #expect(child.stdout.contains("descriptor: (I)I"))
            #expect(child.stdout.contains("descriptor: ()I"))
            #expect(!child.stdout.contains("descriptor: ()Ljava/lang/String;"))

            let foreign = try javap(["-s", "-classpath", classpath, "Foreign"])
            try #require(foreign.exitCode == 0, "\(foreign.stderr)")
            #expect(foreign.stdout.contains("descriptor: (Ljava/lang/Object;)Z"))
            #expect(!foreign.stdout.contains("descriptor: ()I"))
            #expect(foreign.stdout.contains("descriptor: ()Ljava/lang/String;"))
        }
    }
}
#endif
