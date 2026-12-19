@testable import CompilerBackend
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

extension StdlibArtifactRegressionTests {
    @Test
    func testObjectLiteralImplicitStringReceiverAcrossStdlibSurfaces() throws {
        let cases = [
            ("object_literal_implicit_string_receiver.kt", "65\n"),
            ("object_literal_nested_string_receiver.kt", "true\n65\n67\n66\n68\nfalse\n69\n70\n74\n72\n90\n75\n76\n1\n"),
        ]
        let artifactPath = try Self.buildStdlibArtifact()
        for (fileName, expected) in cases {
            let source = try diffCaseSource(fileName)
            for (_, libraryPath) in [("source", nil), ("artifact", artifactPath)] {
                do {
                    let optLevel = TestOptimization.defaultLevel
                    try assertKotlinExecutableOutput(
                        source,
                        moduleName: "ObjectLiteralStringReceiver",
                        expected: expected,
                        expectEmptyStderr: true,
                        optLevel: optLevel,
                        stdlibLibraryPath: libraryPath,
                        allowDefaultStdlibLibrary: false,
                        requireNoDiagnosticErrors: true
                    )
                }
            }
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testRegexInfixMatchesThroughSourceAndFreshArtifact(fromSource: Bool) throws {
        let artifactPath = fromSource ? nil : try Self.buildStdlibArtifact()
        let source = try diffCaseSource("regex_infix_matches.kt", file: #filePath)

        try assertKotlinExecutableOutput(
            source,
            moduleName: "TestModule",
            expected: """
            true
            false
            true
            match
            true
            true
            1
            3
            5

            """,
            includeStdlib: fromSource,
            stdlibLibraryPath: artifactPath
        )
    }
}
