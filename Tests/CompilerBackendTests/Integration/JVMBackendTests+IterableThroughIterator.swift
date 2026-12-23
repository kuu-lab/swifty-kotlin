#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
}

extension JVMBackendTests {
    @Test
    func iterablePredicatesMatchKotlinStdlib() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("iterablePredicates.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("iterablePredicates.out"), encoding: .utf8)
        try withWorkspace { root in
            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmClass, runtimeClasspath: runtime.components(separatedBy: ":"), useJarLauncher: false)

            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(reference.stdout == expected)
            #expect(reference.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func iteratorCursorContractsUseRepositoryStdlib() throws {
        try repositoryStdlibRuntimeRegression(name: "iteratorForUsesCursor")
    }
}
#endif
