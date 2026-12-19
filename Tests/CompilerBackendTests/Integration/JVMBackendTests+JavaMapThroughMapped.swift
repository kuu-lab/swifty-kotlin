#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaMapFieldAcceptsReadOnlyAssignmentAndKeepsMutableReads() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            public class Store {
                public java.util.Map<String, Integer> entries = new java.util.LinkedHashMap<>();
            }
            """.write(to: root.appendingPathComponent("Store.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Store.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Store
                            fun main() {
                                val store = Store()
                                val assigned: Map<String, Int> = mutableMapOf()
                                store.entries = assigned
                                store.entries.put("one", 1)
                                println(assigned["one"])
                            }
                            """,
                root: root,
                expected: "1\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [own.path, classes],
                mainClass: "MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaListSubinterfacesShareKotlinListNominal() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public interface Items<T> extends java.util.List<T> {}
            """.write(to: root.appendingPathComponent("Items.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public final class Strings extends java.util.AbstractList<String> implements Items<String> {
                public int size() { return 1; }
                public String get(int index) { return "ok"; }
                public static Items<String> value() { return new Strings(); }
            }
            """.write(to: root.appendingPathComponent("Strings.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Items.java", "Strings.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Items
                            import fixture.Strings
                            import java.util.*
                            fun first(items: Items<String>): String = items[0]
                            fun asList(items: Items<String>): List<String> = items
                            fun main() {
                                val items = Strings.value()
                                println(first(items))
                                println(asList(items)[0])
                            }
                            """,
                root: root,
                expected: "ok\nok\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [classes],
                mainClass: "MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}
#endif
