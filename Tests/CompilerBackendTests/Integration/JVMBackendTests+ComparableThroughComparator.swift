#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func comparableCoerceInLinksKotlinAndJvmCallers() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            fun precompiled(): String = "b".coerceIn("c", null)
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.precompiled
            data class Rank(val value: Int) : Comparable<Rank> {
                override fun compareTo(other: Rank): Int = value.compareTo(other.value)
            }
            fun main() {
                println(precompiled())
                println(Rank(1).coerceIn(Rank(2), Rank(4)).value)
                println(Rank(3).coerceIn(null, null).value)
                println(Rank(5).coerceIn(null, Rank(4)).value)
                println(5L.coerceIn(1L, 4L))
                try {
                    Rank(3).coerceIn(Rank(4), Rank(2))
                } catch (_: IllegalArgumentException) {
                    println("rejected")
                }
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "c\n2\n3\n4\n4\nrejected\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func officialKotlinConsumerUsesComparatorAliasAndNullOrderFactories() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val comparator: Comparator<String> = compareBy { it.length }
                println(listOf("bbb","a","cc").sortedWith(comparator))
                val first: Comparator<String?> = nullsFirst<String>()
                val last: Comparator<String?> = nullsLast<String>()
                println(first.compare(null, "a"))
                println(last.compare(null, "a"))
                val sam: Comparator<Int> = Comparator { a, b -> b - a }
                println(sam.compare(1, 2))
            }
            """
            try source.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "[a, cc, bbb]\n-1\n1\n1\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func bundledKotlinComparatorSAMImplementsJDKInterface() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let compiled = try compile("""
            fun describe(c: Comparator<Int>, a: Int, b: Int) = c.compare(a, b)
            fun main() {
                val c = Comparator<Int> { a, b -> b - a }
                println(describe(c, 1, 2))
                println(describe(c, 2, 1))
                println(describe(c, 5, 5))
                val byLength: Comparator<String> = Comparator { a, b -> a.length - b.length }
                println(byLength.compare("ab", "abc"))
                println(byLength.compare("abc", "a"))
            }
            """, root: root, mode: mode)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")

            let classes = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let listing = mode == .jvmJar
                ? try jvmTool("jar", ["tf", classes.path], root: root).stdout
                : (try? FileManager.default.contentsOfDirectory(atPath: classes.path))?.joined(separator: "\n") ?? ""
            let samName = listing.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { $0.contains("$SAM") && $0.hasSuffix(".class") }
                .map { String($0.dropLast(".class".count)) }
            let wrapper = try #require(samName, "no $SAM wrapper class in \(listing)")
            let inspection = try javap(["-cp", classes.path, wrapper])
            #expect(inspection.stdout.contains("implements java.util.Comparator"), "\(inspection.stdout)")
        }
    }
}
#endif
