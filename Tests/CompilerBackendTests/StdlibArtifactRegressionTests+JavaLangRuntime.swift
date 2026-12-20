@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testAvailableProcessorsAcrossStdlibSurfaces() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("java_runtime_available_processors.kt", file: #filePath)
        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { try? FileManager.default.removeItem(atPath: outputBase) }

            let context = CompilationContext(
                options: CompilerOptions(
                    moduleName: "KUU2362Runtime",
                    inputs: [userPath],
                    outputPath: outputBase,
                    emit: .executable,
                    target: defaultTargetTriple(),
                    optLevel: .O0,
                    includeStdlib: false,
                    stdlibLibraryPath: artifactPath,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )

            try runToKIR(context)
            try assertNoDiagnosticErrors(context)
            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
            try LinkPhase().run(context)

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.exitCode == 0, "Execution failed: \(result.stderr)")
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "OK\n")
        }
    }
}
