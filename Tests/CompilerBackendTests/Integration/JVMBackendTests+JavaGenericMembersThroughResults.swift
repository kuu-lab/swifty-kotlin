#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaGenericMemberReturnAndSamPreserveTypeArguments() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            public final class Tasks {
                public interface Listener<T> { void accept(T value); }
                public static final class Task<T> {
                    private final T value;
                    public Task(T value) { this.value = value; }
                    public void listen(Listener<? super T> receiver) { receiver.accept(value); }
                }
                public static final class Item { public String getTitle() { return "resolved"; } }
                public static Task<Item> task() { return new Task<>(new Item()); }
                public static String choose(boolean flag) { return "primitive"; }
                public static String choose(Boolean flag) { return flag == null ? "nullable" : "boxed"; }
            }
            """.write(to: root.appendingPathComponent("Tasks.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency, "Tasks.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency, library.path]
            let source = """
            import fixture.Tasks
            fun main() = Tasks.task().listen { item -> println(item.title) }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "resolved\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaBoundedGenericResultUsesTheErasedMethodDescriptor() throws {
        try withWorkspace { root in
            let sources = [
                "View": "public class View {}",
                "Label": """
                    public class Label extends View {
                        public String title() { return "label"; }
                    }
                    """,
                "Lookup": """
                    public class Lookup {
                        @SuppressWarnings("unchecked")
                        public <T extends View> T find(int id) { return (T) new Label(); }
                    }
                    """,
            ]
            for (name, source) in sources {
                try ("package dep;\n" + source).write(
                    to: root.appendingPathComponent(name + ".java"), atomically: true, encoding: .utf8
                )
            }
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps"] + sources.keys.sorted().map { $0 + ".java" }, root: root)
            let dependencies = root.appendingPathComponent("deps").path
            let source = """
                import dep.Label
                import dep.Lookup

                fun main() {
                    val lookup = Lookup()
                    val explicit = lookup.find<Label>(1)
                    val inferred: Label = lookup.find(2)
                    println(explicit.title())
                    println(inferred.title())
                }
                """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmClass, classpath: [dependencies])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let classes = root.appendingPathComponent("classes").path
            let result = try java(["-cp", "\(classes):\(dependencies)", "HelloKt"])
            #expect(result.stdout == "label\nlabel\n")
        }
    }
}
#endif
