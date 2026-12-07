#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionArrayOperandsExpandElementsAndRemoveAllMatches(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("collectionArrayOperatorOverloads.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionArrayOperatorOverloads.out"), encoding: .utf8)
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
#endif
