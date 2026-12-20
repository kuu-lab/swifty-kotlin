@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testReferenceArrayFirstNotNullOfOrNullShortCircuits() throws {
        let source = try CompilerTestSupport.diffCaseSource("reference_array_first_not_null.kt", file: #filePath)
        let expected = try CompilerTestSupport.diffCaseSource("reference_array_first_not_null.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        try withTemporaryFile(contents: source) { path in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            let ctx = try runCodegenPipeline(
                inputPath: path, moduleName: "ArrayFirstNotNullIR", emit: .llvmIR, outputPath: output,
                allowDefaultStdlibLibrary: false, stdlibLibraryPath: artifactPath, includeStdlib: false,
                prepareTestStdlibCache: false
            )
            let llvmPath = try #require(ctx.generatedLLVMIRPath)
            defer { try? FileManager.default.removeItem(atPath: llvmPath) }
            let ir = try String(contentsOfFile: llvmPath, encoding: .utf8)
            #expect(!ir.contains("call i64 @__kk_iterable_firstNotNullOfOrNull("))
        }

        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "ArrayFirstNotNull",
                expected: expected,
                expectEmptyStderr: true,
                includeStdlib: path == nil,
                stdlibLibraryPath: path,
                allowDefaultStdlibLibrary: false,
                prepareTestStdlibCache: false,
                requireNoDiagnosticErrors: true
            )
        }
    }

    @Test
    func testReferenceArrayFirstNotNullOfThrowsWhenNoElementMatches() throws {
        let source = try CompilerTestSupport.diffCaseSource("reference_array_first_not_null_of.kt", file: #filePath)
        let expected = try CompilerTestSupport.diffCaseSource("reference_array_first_not_null_of.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        try withTemporaryFile(contents: source) { path in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            let ctx = try runCodegenPipeline(
                inputPath: path, moduleName: "ArrayFirstNotNullOfIR", emit: .llvmIR, outputPath: output,
                allowDefaultStdlibLibrary: false, stdlibLibraryPath: artifactPath, includeStdlib: false,
                prepareTestStdlibCache: false
            )
            let llvmPath = try #require(ctx.generatedLLVMIRPath)
            defer { try? FileManager.default.removeItem(atPath: llvmPath) }
            let ir = try String(contentsOfFile: llvmPath, encoding: .utf8)
            #expect(!ir.contains("call i64 @__kk_iterable_firstNotNullOf("))
        }

        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "ArrayFirstNotNullOf",
                expected: expected,
                expectEmptyStderr: true,
                includeStdlib: path == nil,
                stdlibLibraryPath: path,
                allowDefaultStdlibLibrary: false,
                prepareTestStdlibCache: false,
                requireNoDiagnosticErrors: true
            )
        }
    }
}
