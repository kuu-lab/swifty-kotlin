#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func callableReferenceCallByAllowsInapplicableMemberExtensions() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("callableReferenceCallByExtensionContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("callableReferenceCallByExtensionContracts.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: .jvmJar, root: root)
        }
    }
}
#endif
