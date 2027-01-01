#if canImport(Testing)
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func ownedCollectionIndexingExportsPropertyReferences() throws {
        let own = try ownStdlibLibrary().path
        try withWorkspace { root in
            try """
            import kotlin.collections.indices as positions
            import kotlin.collections.lastIndex as end
            import kotlin.reflect.KProperty1

            fun main() {
                val list: List<String> = java.util.Arrays.asList("a", "b", "c")
                val collection: Collection<String> = java.util.Arrays.asList("a", "b")
                val last: KProperty1<List<String>, Int> = List<String>::end
                val range: KProperty1<Collection<String>, IntRange> = Collection<String>::positions
                println(list.end)
                println(collection.positions.last)
                println(last.get(list))
                println(range.get(collection).last)
            }
            """.write(to: root.appendingPathComponent("Aliases.kt"), atomically: true, encoding: .utf8)
            let jar = root.appendingPathComponent("consumer.jar").path
            let compile = try jvmTool("kotlinc", [
                "-no-stdlib", "-no-reflect", "-classpath", own, "Aliases.kt", "-d", jar,
            ], root: root)
            try #require(compile.exitCode == 0, "\(compile.stderr)")
            let run = try java(["-Xverify:all", "-cp", jar + ":" + own, "AliasesKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "2\n1\n2\n1\n")
            #expect(run.stderr.isEmpty)
        }
    }

    @Test
    func ownedCollectionIndexingMatchesPropertyDescriptors() throws {
        let own = try ownStdlibLibrary().path
        let official = try m11Runtime()
        for (classpath, owner) in [
            (own, "kotlin.collections.CollectionsKt"),
            (official, "kotlin.collections.CollectionsKt__CollectionsKt"),
        ] {
            let abi = try javap(["-s", "-classpath", classpath, owner])
            try #require(abi.exitCode == 0, "\(abi.stderr)")
            let lines = abi.stdout.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            var methods = [
                ("getIndices(java.util.Collection<?>);", "(Ljava/util/Collection;)Lkotlin/ranges/IntRange;"),
                ("getLastIndex(java.util.List<? extends T>);", "(Ljava/util/List;)I"),
            ]
            if classpath == own {
                methods += [
                    ("indices(java.util.Collection<?>);", "(Ljava/util/Collection;)Lkotlin/ranges/IntRange;"),
                    ("indices(java.util.List<? extends T>);", "(Ljava/util/List;)Lkotlin/ranges/IntRange;"),
                    ("lastIndex(java.util.List<? extends T>);", "(Ljava/util/List;)I"),
                ]
            }
            for (name, descriptor) in methods {
                let signatures = lines.indices.filter { lines[$0].hasSuffix(" " + name) }
                try #require(signatures.count == 1, "\(name) in \(owner)")
                let index = signatures[0]
                #expect(lines[index].hasPrefix("public static "))
                try #require(index + 1 < lines.count)
                #expect(lines[index + 1] == "descriptor: " + descriptor)
            }
        }
    }
}
#endif
