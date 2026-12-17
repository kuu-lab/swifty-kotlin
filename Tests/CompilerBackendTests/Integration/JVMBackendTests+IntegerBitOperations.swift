#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func integerBitOperationsExecuteFromBundledJVMStdlib() throws {
        try withWorkspace { root in
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let source = try String(contentsOf: fixtures.appendingPathComponent("integerBitOperations.kt"), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("integerBitOperations.out"), encoding: .utf8)
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmJar)
        }
    }
}
#endif
