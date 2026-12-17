#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func inferredMutableCallableReferencesShareFunctionStorage() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("inferredMutableCallableReferences.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("inferredMutableCallableReferences.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: .jvmJar, root: root)
        }
        try repositoryStdlibRuntimeRegression(name: "inferredMutableCallableReferences", mode: .jvmJar)
    }
}
#endif
