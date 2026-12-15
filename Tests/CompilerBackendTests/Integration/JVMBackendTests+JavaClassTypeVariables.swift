#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func weakReferenceGetPreservesClassTypeArgument(mode: EmitMode) throws {
        let source = """
        import java.lang.ref.WeakReference

        fun main() {
            val typed: WeakReference<String> = WeakReference("typed")
            val value: String? = typed.get()
            println(value?.length)
            val payload = "hello"
            val inferred = WeakReference(payload)
            println(inferred.get()?.length)
            typed.clear()
            println(typed.get() == null)
        }
        """
        try assertJVMOutput(source, expected: "5\n5\ntrue\n", mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func boundedClassTypeVariableKeepsErasedBinding(mode: EmitMode) throws {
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
            try assertJVMOutputInWorkspace(source, root: root, expected: "41\n7\n", mode: mode, classpath: [dependency], useJarLauncher: false)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func hiddenParentTypeVariablesDoNotLeakIntoChildStub(mode: EmitMode) throws {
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
            try assertJVMOutputInWorkspace(source, root: root, expected: "hello\n", mode: mode, classpath: [dependency], useJarLauncher: false)
        }
    }
}
#endif
