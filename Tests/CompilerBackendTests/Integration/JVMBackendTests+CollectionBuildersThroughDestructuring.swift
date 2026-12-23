#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func collectionBuildersPreserveCompletionReturnsAndEscapedReceiverState() throws {
        let mode: EmitMode = .jvmClass
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("collectionBuilderContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionBuilderContracts.out"), encoding: .utf8)
        try withWorkspace { root in
            let own = try ownStdlibLibrary()
            for runtime in [try m11Runtime(), own.path] {
                try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], name: mode == .jvmJar ? "app.jar" : "classes", mode: .jvmClass, classpath: runtime.components(separatedBy: ":"), mainClass: "HelloKt", expected: expected, expectEmptyStderr: true)
            }
        }
    }

    @Test
    func collectionBuilderJavaHelpersAndFrozenViewsMatchKotlin() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionBuilderViews.out"), encoding: .utf8)
        try withWorkspace { root in
            let own = try ownStdlibLibrary()
            _ = try jvmTool("javac", ["-cp", own.path, fixtures.appendingPathComponent("CollectionBuilderViews.java").path, "-d", root.path], root: root)
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + own.path, "CollectionBuilderViews"])
            #expect(result.stdout == expected)
            #expect(result.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func listAndMapEntryDestructuringUsesBundledComponents() throws {
        let mode: EmitMode = .jvmClass
        let source = """
        fun main() {
            val (a, b, c, d, e) = listOf(1, 2, 3, 4, 5)
            val entry = mapOf("a" to 1).entries.first()
            val (key, value) = entry
            println("$a$b$c$d$e$key$value")
        }
        """
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], name: mode == .jvmJar ? "hello.jar" : "classes", mode: .jvmClass, classpath: [library.path], mainClass: "HelloKt", expected: "12345a1\n", expectEmptyStderr: true)
        }
    }
}
#endif
