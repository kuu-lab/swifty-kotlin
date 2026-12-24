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

extension JVMBackendTests {
    @Test
    func javaGenericSignaturesRetainNestedPrimitiveArrayComponents() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package interop;
            import java.util.*;
            public final class ArraysApi {
                public static List<int[]> ints() { return Collections.singletonList(new int[]{4, 7}); }
                public static Map<String,long[]> longs() { return Collections.singletonMap("l", new long[]{1234567890123L}); }
                public static List<Integer[]> boxed() { return Collections.singletonList(new Integer[]{3, 9}); }
                public static int sum(List<int[]> arrays) { return arrays.get(0)[0] + arrays.get(1)[0]; }
                public static List<boolean[]> booleans() { return Collections.singletonList(new boolean[]{true,false}); }
                public static List<char[]> chars() { return Collections.singletonList(new char[]{'x','y'}); }
                public static List<int[][]> matrices() { return Collections.singletonList(new int[][]{{1,2},{3,4}}); }
            }
            """.write(to: root.appendingPathComponent("ArraysApi.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependency").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "ArraysApi.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import interop.ArraysApi
            fun main() {
                val ints: List<IntArray> = ArraysApi.ints()
                println(ints[0][1])
                val longs: Map<String, LongArray> = ArraysApi.longs()
                println(longs["l"]!![0])
                val boxed: List<Array<Int>> = ArraysApi.boxed()
                println(boxed[0][1])
                val matrices: List<Array<IntArray>> = ArraysApi.matrices()
                println(matrices[0][1][0])
                println(ArraysApi.sum(listOf(intArrayOf(5),intArrayOf(6))))
                println(ArraysApi.booleans()[0][1])
                println(ArraysApi.chars()[0][0])
            }
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app-classes", mode: .jvmClass, classpath: [classes, own.path])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            for runtime in [own.path, try m11Runtime()] {
                let run = try java(["-Xverify:all", "-cp", [app.path, classes, runtime].joined(separator: ":"), "MainKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stderr.isEmpty)
                #expect(run.stdout == "7\n1234567890123\n9\n3\n11\nfalse\nx\n")
            }
            let rejected = """
            import interop.ArraysApi
            fun invalid() = ArraysApi.sum(listOf(arrayOf(5),arrayOf(6)))
            """
            let (_, failure, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: [classes, own.path])
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0473" })
        }
    }
}
#endif
