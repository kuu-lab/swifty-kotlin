#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func m22MapFactoriesAndConversions() throws {
        let mode: EmitMode = .jvmClass
        let declarationsSource = #"""
        fun exerciseMapAPI(map: Map<String, Int>, comparator: kotlin.Comparator<String>) {
            val linked: java.util.LinkedHashMap<String, Int> = linkedMapOf()
            val linkedWithPairs: java.util.LinkedHashMap<String, Int> = linkedMapOf(Pair("b", 2), Pair("a", 1))
            val sorted: java.util.SortedMap<String, Int> = sortedMapOf()
            val sortedWithPairs: java.util.SortedMap<String, Int> = sortedMapOf(Pair("b", 2), Pair("a", 1))
            val sortedWithComparator: java.util.SortedMap<String, Int> = sortedMapOf(comparator)
            val sortedWithComparatorAndPairs: java.util.SortedMap<String, Int> = sortedMapOf(comparator, Pair("b", 2))
            val mutable: MutableMap<String, Int> = map.toMutableMap()
            val snapshot: Map<String, Int> = map.toMap()
            val sortedCopy: java.util.SortedMap<String, Int> = map.toSortedMap()
            val sortedCopyWithComparator: java.util.SortedMap<String, Int> = map.toSortedMap(comparator)
        }
        """#

        try withWorkspace { root in
            let declarations = try m22Build(
                root: root,
                sources: [("surface.kt", declarationsSource)],
                name: mode == .jvmJar ? "surface.jar" : "surface-classes",
                mode: .jvmClass
            )
            try #require(
                declarations.1 == 0,
                "Bundled declaration diagnostics: \(declarations.2.map { "\($0.code): \($0.message)" })"
            )

        }
    }
}

extension JVMBackendTests {
    @Test
    func mapOperatorsCopyEntriesWithoutAccessOrderMutation() throws {
        let source = """
        import fixture.MapOracle
        fun plusPair() {
            val source = MapOracle.fresh() as Map<String, Int>
            println(source + ("d" to 4))
            println(source)
        }
        fun plusMap() {
            val source = MapOracle.fresh() as Map<String, Int>
            val extra = MapOracle.fresh() as Map<String, Int>
            println(source + extra)
            println(source); println(extra)
        }
        fun minusKey() {
            val source = MapOracle.fresh() as Map<String, Int>
            println(source - "b")
            println(source)
        }
        fun minusKeys() {
            val source = MapOracle.fresh() as Map<String, Int>
            println(source - listOf("a", "c"))
            println(source)
        }
        fun main() {
            plusPair(); plusMap(); minusKey(); minusKeys()
        }
        """
        let expected = "{a=1, b=2, c=3, d=4}\n{a=1, b=2, c=3}\n{a=1, b=2, c=3}\n{a=1, b=2, c=3}\n{a=1, b=2, c=3}\n{a=1, c=3}\n{a=1, b=2, c=3}\n{b=2}\n{a=1, b=2, c=3}\n"
        try withWorkspace { root in
            let fixture = """
            package fixture;
            import java.util.LinkedHashMap;
            import java.util.Map;
            public final class MapOracle {
                public static Object fresh() {
                    Map<String, Integer> result = new LinkedHashMap<>(16, 0.75f, true);
                    result.put("a", 1);
                    result.put("b", 2);
                    result.put("c", 3);
                    return result;
                }
            }
            """
            try fixture.write(to: root.appendingPathComponent("MapOracle.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-d", root.path, "MapOracle.java"], root: root)
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmClass, classpath: [root.path, library.path], useJarLauncher: false)
            _ = try jvmTool("kotlinc", ["hello.kt", "-classpath", root.path, "-d", "official.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("official.jar").path + ":" + root.path + ":" + library.path, "HelloKt"])
            #expect(reference.stdout == expected)
            #expect(reference.stderr.isEmpty)
        }
    }
}
#endif
