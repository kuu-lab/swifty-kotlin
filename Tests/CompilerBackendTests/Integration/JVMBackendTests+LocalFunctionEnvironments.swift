#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func localFunctionsPreserveEnvironmentsRecursionAndNormalReturns() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("localFunctionEnvironmentContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("localFunctionEnvironmentContracts.out"), encoding: .utf8)
        try assertJVMOutput(source, expected: expected, mode: .jvmJar, runtimeClasspath: m11Runtime().components(separatedBy: ":"), useJarLauncher: false)
    }
}
#endif
