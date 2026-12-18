#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func unitLambdaResultIsBoxedForAny() throws {
        try checkUnitObjectResultFixture("unitLambdaObjectResult", mode: .jvmJar)
    }

    @Test
    func unitObjectResultsPreserveEvaluationAndTermination() throws {
        try checkUnitObjectResultFixture("unitObjectResultContracts", mode: .jvmJar)
    }

    private func checkUnitObjectResultFixture(_ name: String, mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent(name + ".kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent(name + ".out"), encoding: .utf8)
        try runRuntimeParity(source, expected: expected, mode: mode)
        
    }
}
#endif
