#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func annotatedSourcePreservesOperandsTypesAndControlFlow(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("annotationSourceGrammar.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("annotationSourceGrammar.out"), encoding: .utf8)
        try assertJVMOutput(source, expected: expected, mode: mode, runtimeClasspath: m11Runtime().components(separatedBy: ":"), useJarLauncher: false)
    }
}
#endif
