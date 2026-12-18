import Foundation
@testable import CompilerCore
import Testing

@Suite(.serialized)
struct CapturedCallbackExceptionTests {
    @Test
    func capturedCallbacksPropagateExceptionsLikeJVM() throws {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/CapturedCallbackExceptions/captured_callback_exceptions.kt")
        let input = directory.appendingPathComponent("callbacks.kt").path
        try String(contentsOf: fixture, encoding: .utf8).write(toFile: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("callbacks").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "CapturedCallbackExceptions", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(), allowDefaultStdlibLibrary: true
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        let expected = try String(contentsOf: repository.appendingPathComponent(
            "Tests/CompilerBackendTests/Fixtures/CapturedCallbackExceptions/captured_callback_exceptions.expected"), encoding: .utf8)
        #expect(result.stdout == expected)
    }
}
