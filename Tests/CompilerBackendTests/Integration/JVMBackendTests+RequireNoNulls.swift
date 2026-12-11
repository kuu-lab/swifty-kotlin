#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func arrayRequireNoNullsMatchesRuntimeParity(mode: EmitMode) throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/array_require_no_nulls.kt"),
            encoding: .utf8
        )

        try withWorkspace { root in
            try runRuntimeParity(source, expected: "[1, 2]\nnull rejected\n", mode: mode, root: root)
        }
    }
}
#endif
