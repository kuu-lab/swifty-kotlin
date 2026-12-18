#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedJavaEnumUsesPhysicalValuesAndValueOf() throws {
        try withWorkspace { root in
            try """
            package fixture;
            enum Topic { NONE, HARDWARE }
            """.write(to: root.appendingPathComponent("Topic.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Topic.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            package fixture
                            fun main() {
                                println(Topic.values().size)
                                println(Topic.valueOf("HARDWARE") == Topic.HARDWARE)
                                println(Topic.values()[0] == Topic.NONE)
                            }
                            """,
                root: root,
                expected: "2\ntrue\ntrue\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [classes],
                mainClass: "fixture.MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaGenericArrayAndFieldRetainElementTypes() throws {
        try withWorkspace { root in
            try """
            package fixture;
            import java.lang.reflect.Array;
            import java.util.Collections;
            import java.util.List;
            public class Lookup<T> {
                public final T binding;
                public final List<Item> items = Collections.singletonList(new Item());
                public Lookup(T binding) { this.binding = binding; }
                public static class Item {
                    public String label() { return "item"; }
                }
                public static Lookup<Item> create() { return new Lookup<>(new Item()); }
                public <U> U[] spans(Class<U> klass, U value) {
                    U[] result = (U[]) Array.newInstance(klass, 1);
                    result[0] = value;
                    return result;
                }
            }
            """.write(to: root.appendingPathComponent("Lookup.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Lookup.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Lookup
            fun main() {
                val holder = Lookup.create()
                println(holder.binding.label())
                println(holder.items[0].label())
                val spans = holder.spans(String::class.java, "span")
                val item: String = spans[0]
                println(item)
            }
            """
            let stdlib = try ownStdlibLibrary()
            let classpath = [classes, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "item\nitem\nspan\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaGenericBeanAccessorsKeepTheSharedTypeParameter() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Box<T> {
                private T value;
                public T getValue() { return value; }
                public void setValue(T value) { this.value = value; }
            }
            """.write(to: root.appendingPathComponent("Box.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Box.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Box
            class TextBox : Box<String>()
            fun main() {
                val box = TextBox()
                box.value = "typed"
                val value: String? = box.value
                println(value)
                box.value = null
                println(box.value == null)
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "typed\ntrue\n", moduleName: "M22", inputName: "Main.kt", classpath: [classes], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
