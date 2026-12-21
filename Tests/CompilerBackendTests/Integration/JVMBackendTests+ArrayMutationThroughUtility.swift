#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func arrayMutationsRunOnRepositoryStdlib(precompiled: Bool) throws {
        let library = try ownStdlibLibrary()
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlib/arrayMutationABI.kt")
        try withWorkspace { root in
            let app = root.appendingPathComponent("app.jar")
            if precompiled {
                let compile = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, fixture.path, "-d", app.path], root: root)
                try #require(compile.exitCode == 0, "\(compile.stderr)")
            } else {
                let source = try String(contentsOf: fixture, encoding: .utf8)
                let compile = try m22Build(root: root, sources: [(fixture.lastPathComponent, source)], name: app.lastPathComponent, classpath: [library.path])
                try #require(compile.1 == 0, "\(compile.2.map(\.message))")
            }
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + library.path, "ArrayMutationABIKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "ok\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func jvmArrayFirstOrNullAndLastIndexSupportEnumArrays() throws {
        let library = try ownStdlibLibrary()
        let source = """
        enum class Channel { BLOG, VIDEO }
        fun main() {
            val channels = Channel.values()
            println(channels.firstOrNull { it == Channel.VIDEO })
            println(channels.firstOrNull { false })
            println(channels.lastIndex)
            println(emptyArray<Channel>().lastIndex)
        }
        """
        try assertJVMOutput(source, expected: "VIDEO\nnull\n1\n-1\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }

    @Test
    func arrayFirstOrNullPredicatePreservesShortCircuitAndNullability() throws {
        try runRuntimeParity("""
        private fun accepted(values: Array<out String>): String {
            values.firstOrNull { if (it == "hit") return "non-local"; false }
            return "none"
        }
        fun main() {
            val values: Array<out String?> = arrayOf(null, "hit", "last")
            var calls = 0
            println(values.firstOrNull { calls++; it == null })
            println(calls)
            calls = 0
            println(values.firstOrNull { calls++; it == "hit" })
            println(calls)
            calls = 0
            println(values.firstOrNull { calls++; false })
            println(calls)
            calls = 0
            println(emptyArray<String>().firstOrNull { calls++; true })
            println(calls)
            println(accepted(arrayOf("skip", "hit", "last")))
            println(accepted(arrayOf("skip")))
        }
        """, expected: "null\n1\nhit\n2\nnull\n3\nnull\n0\nnon-local\nnone\n", mode: .jvmClass)
    }
}

extension JVMBackendTests {
    @Test
    func genericArraySortByCompilesAndRuns() throws {
        let source = """
        fun main() {
            val values: Array<out Int> = arrayOf(1, 2)
            values.sortBy { -it }
            println(values.toList())
            println(arrayOf(2, 1).sortedByDescending { it })
            println(arrayOf("a", "bb", "c").sortedByDescending { if (it.length == 1) null else it.length })
        }
        """
        let runtime = try m11Runtime()
        try assertJVMOutput(source, expected: "[2, 1]\n[2, 1]\n[bb, a, c]\n", mode: .jvmClass, runtimeClasspath: runtime.components(separatedBy: ":"), useJarLauncher: false)
    }
}

extension JVMBackendTests {
    @Test
    func m22BundledArraySortByFunctionReferences() throws {
        try withWorkspace { root in
            let library = try m22Build(root: root, name: "kswiftk-stdlib.jar", stdlib: true)
            try #require(library.1 == 0, "\(library.2.map(\.message))")
            let source = #"""
            fun main() {
                val values = arrayOf(1, 2)
                val sort: ((Int) -> Int?) -> Unit = values::sortBy
                sort { -it }
                println(values.toList())

                val sorted: ((Int) -> Int?) -> List<Int> = arrayOf(2, 1)::sortedByDescending
                println(sorted { it })

                val nullable: ((String) -> Int?) -> List<String> = arrayOf("a", "bb", "c")::sortedByDescending
                println(nullable { if (it.length == 1) null else it.length })
            }
            """#
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: [library.0.path], expected: "[2, 1]\n[2, 1]\n[bb, a, c]\n", expectEmptyStderr: true)
        }
    }
}

extension JVMBackendTests {
    @Test
    func arrayUtilitiesRunAgainstRepositoryStdlib() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let fixture = repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/array_utility_ops.kt")
        let expected = try String(
            contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/array_utility_ops.expected"),
            encoding: .utf8
        )
        let source = try String(contentsOf: fixture, encoding: .utf8)

        try withWorkspace { root in
            let implementation = repository.appendingPathComponent("Sources/CompilerCore/Stdlib/jvm/kotlin/collections/ArrayUtilities.kt")
            let implementationJar = root.appendingPathComponent("array-utilities.jar")
            // Put the repository facade before kotlin-stdlib so execution uses this implementation.
            _ = try jvmTool("kotlinc", ["-nowarn", "-Xallow-kotlin-package", implementation.path, "-d", implementationJar.path], root: root)

            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmClass, runtimeClasspath: [implementationJar.path] + runtime.components(separatedBy: ":"), useJarLauncher: false)
        }
    }
}
#endif
