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
}
#endif
