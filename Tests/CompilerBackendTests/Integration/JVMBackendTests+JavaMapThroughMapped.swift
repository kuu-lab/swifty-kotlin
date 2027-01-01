#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func mutableMapConditionalRemoveSupportsInheritedCallsAndOptionalOverride() throws {
        try withWorkspace { root in
            let result = try compile("""
            interface InheritedMap : MutableMap<String, Int>
            fun conditional(values: InheritedMap): Boolean = values.remove("key", 2)
            interface OwnMap : MutableMap<String, Int> {
                fun remove(key: String, value: Int): Boolean
            }
            interface OverriddenMap : MutableMap<String, Int> {
                override fun remove(key: String, value: Int): Boolean
                override fun remove(key: String): Int?
            }
            """, root: root)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }

    @Test
    func mutableMapOrdinaryRemoveStillRequiresOverride() throws {
        try assertJVMDiagnostics(
            """
            interface MutableMap {
                fun remove(key: String, value: Int): Boolean
            }
            interface Custom : MutableMap {
                fun remove(key: String, value: Int): Boolean
            }
            interface Parent : kotlin.collections.MutableMap<String, Int> {
                fun remove(key: String, value: String): Boolean
            }
            interface Child : Parent {
                fun remove(key: String, value: String): Boolean
                fun remove(key: String): Int?
            }
            interface Wrong : kotlin.collections.MutableMap<String, Int> {
                override fun remove(key: String, value: String): Boolean
            }
            fun named(map: kotlin.collections.MutableMap<String, Int>) {
                map.remove(key = "a", value = 1)
            }
            """,
            expectedDiagnostics: [
                .error("KSWIFTK-SEMA-OVERRIDE", containing: "'MutableMap'", count: 2),
                .error("KSWIFTK-SEMA-OVERRIDE", containing: "'Parent'"),
                .error("KSWIFTK-SEMA-OVERRIDE-NOTHING", containing: "remove"),
            ],
            forbidICE: true
        )
    }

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

            let fixture = "mutableMapPutAllMetadata.kt"
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let fixtureSource = try String(contentsOf: fixtures.appendingPathComponent(fixture), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("mutableMapPutAllMetadata.out"), encoding: .utf8)
            try fixtureSource.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
            let external = root.appendingPathComponent("mutable-map-putall.jar").path
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", own.path, fixture, "-d", external], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let run = try java(["-Xverify:all", "-cp", external + ":" + own.path, "MutableMapPutAllMetadataKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stderr.isEmpty)
            #expect(run.stdout == expected)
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
