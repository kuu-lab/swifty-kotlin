@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testBackingFieldCaptureAcrossNestedAccessorScopes() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("kuu_2906_backing_field_in_nested_accessor_scopes.kt")
        let surfaces: [(name: String, libraryPath: String?)] = [
            ("source", nil),
            ("fresh .kklib", artifactPath),
        ]
        let expected = "OK\nOK\nOK\nOK\n"

        for surface in surfaces {
            try withTemporaryFile(contents: source) { inputPath in
                let outputPath = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                let context = try runCodegenPipeline(
                    inputPath: inputPath,
                    moduleName: "BackingFieldNestedAccessorCapture",
                    outputPath: outputPath,
                    optLevel: OptimizationLevel.O0,
                    allowDefaultStdlibLibrary: false,
                    stdlibLibraryPath: surface.libraryPath
                )
                let route = "\(surface.name), \(OptimizationLevel.O0)"
                try assertNoDiagnosticErrors(context)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: outputPath, arguments: [])
                #expect(result.exitCode == 0, "\(route): \(result.stderr)")
                #expect(result.stderr.isEmpty, "\(route): \(result.stderr)")
                #expect(result.stdout == expected, "\(route): \(String(reflecting: result.stdout))")
            }
        }
    }
}
