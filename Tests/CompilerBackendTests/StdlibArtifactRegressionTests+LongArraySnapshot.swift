@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testLongArrayToListPreservesExtremesAndCopiesStorage() throws {
        let source = try CompilerTestSupport.diffCaseSource("longarray_tolist_snapshot.kt", file: #filePath)
        let expected = try CompilerTestSupport.diffCaseSource("longarray_tolist_snapshot.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()

        try withTemporaryFile(contents: source) { path in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            let ctx = try runCodegenPipeline(
                inputPath: path, moduleName: "LongArraySnapshotIR", emit: .llvmIR, outputPath: output,
                allowDefaultStdlibLibrary: false, stdlibLibraryPath: artifactPath, includeStdlib: false,
                prepareTestStdlibCache: false
            )
            let llvmPath = try #require(ctx.generatedLLVMIRPath)
            defer { try? FileManager.default.removeItem(atPath: llvmPath) }
            let ir = try String(contentsOfFile: llvmPath, encoding: .utf8)
            #expect(ir.contains("call i64 @kk_fn_toList_"))
            #expect(!ir.contains("call i64 @__kk_longArray_toList("))
        }

        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "LongArraySnapshot",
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
