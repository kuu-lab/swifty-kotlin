#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import TestStdlibCache
import Testing

@Suite(.serialized)
struct SiblingLocalFunctionCaptureTests {
    @Test
    func siblingCallsForwardCalleeCapturesFromSource() throws {
        try compileAndRun(
            diffCaseSource("sibling_local_function_captures.kt", file: #filePath),
            library: nil, optimization: 0, target: CompilerTestSupport.defaultTargetTriple()
        )
    }

    @Test
    func siblingCallsForwardCalleeCapturesFromFreshArtifact() throws {
        let source = try diffCaseSource("sibling_local_function_captures.kt", file: #filePath)
        let target = CompilerTestSupport.defaultTargetTriple()
        let artifactDirectory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: artifactDirectory) }
        let library = try StdlibArtifactBuilder.build(
            outputBase: artifactDirectory.appendingPathComponent("stdlib").path,
            target: target
        )
        for optimization in [0, 2] {
            do {
                try compileAndRun(source, library: library, optimization: optimization, target: target)
            } catch {
                Issue.record("Fresh stdlib O\(optimization): \(error)")
            }
        }
    }

    private func compileAndRun(
        _ source: String, library: String?, optimization: Int, target: TargetTriple
    ) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try source.write(toFile: input, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "KUU2328SiblingCapture", inputs: [input], outputPath: output,
            emit: .executable, target: target,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            includeStdlib: library == nil, stdlibLibraryPath: library,
            allowDefaultStdlibLibrary: false
        )
        let route = "\(library == nil ? "source" : "fresh stdlib") O\(optimization)"
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options), context: route)
        let execution = try CommandRunner.run(executable: output, arguments: [])
        #expect(execution.exitCode == 0, "\(route): \(execution.stderr)")
        #expect(execution.stdout == "13.0\n33.0\n33.0\n3.0\n", "\(route): \(execution.stdout)")
        #expect(execution.stderr.isEmpty, "\(route): \(execution.stderr)")
    }
}
#endif
