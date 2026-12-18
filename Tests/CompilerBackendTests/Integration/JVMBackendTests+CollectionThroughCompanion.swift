#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionSequenceOperandsAreConsumedAsBulkInputs(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("collectionSequenceOperatorOverloads.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionSequenceOperatorOverloads.out"), encoding: .utf8)
        try withWorkspace { root in
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode, classpath: [library.path], useJarLauncher: false)
            _ = try jvmTool("kotlinc", ["hello.kt", "-d", "official.jar"], root: root)
            let foreign = try java(["-Xverify:all", "-cp", root.appendingPathComponent("official.jar").path + ":" + library.path, "HelloKt"])
            #expect(foreign.stdout == expected)
            #expect(foreign.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func collectionTransformsResolveAndRunOnJVM() throws {
        try withWorkspace { root in
            let source = """
            fun main() {
                println(listOf(listOf(1, 2), listOf(3)).flatMap { it })
                println(listOf(1, 2, 3).mapNotNull { if (it > 1) it else null })
                println(listOf(1, null, 3).filterNotNull())
                println(listOf(1, 2, 3).distinctBy { it % 2 })
                println(listOf(1, 2, 3).mapIndexed { i, v -> i * v })
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("Main.kt", source)],
                name: "app.jar"
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            let runtime = try m11Runtime()
            let candidate = try java(["-cp", app.0.path + ":" + runtime, "MainKt"])
            #expect(candidate.stderr.isEmpty)

            _ = try jvmTool(
                "kotlinc",
                ["Main.kt", "-d", "reference.jar"],
                root: root
            )
            let reference = try java([
                "-cp",
                root.appendingPathComponent("reference.jar").path + ":" + runtime,
                "MainKt",
            ])
            #expect(candidate.stdout == reference.stdout)
            #expect(candidate.stdout == "[1, 2, 3]\n[2, 3]\n[1, 3]\n[1, 2]\n[0, 2, 6]\n")
            #expect(reference.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func companionQualifierIsAValueForScopedMemberExtensions() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            interface Token { companion object : Token }
            interface Scope { fun Token.label(): String }
            fun measure(content: Scope.() -> String): String {
                val scope = object : Scope {
                    override fun Token.label(): String = "companion"
                }
                return scope.content()
            }
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import api.Token
            import api.measure
            fun main() { println(measure { Token.label() }) }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "companion\n")
        }
    }
}
#endif
