#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func localFunctionDefaultParametersDoNotNullCheckDefaultedArguments(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("localFunctionDefaults.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("localFunctionDefaults.out"), encoding: .utf8)
        let library = try ownStdlibRuntime()
        try assertJVMOutput(source, expected: expected, mode: mode, classpath: [library.path], useJarLauncher: false)
    }
}
#endif
