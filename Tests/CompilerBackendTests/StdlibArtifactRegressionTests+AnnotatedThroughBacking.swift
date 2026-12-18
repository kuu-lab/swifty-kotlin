@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testAnnotatedObjectLiteralPropertyAcrossStdlibSurfaces(
        useArtifact: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let artifact = useArtifact ? try Self.buildStdlibArtifact() : nil
        let source = try diffCaseSource("annotated_object_literal_property.kt", file: #filePath)

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU2198AnnotatedObjectLiteralProperty",
            expected: "0\n1\n2\n3\n4\n",
            expectEmptyStderr: true,
            optLevel: optLevel,
            stdlibLibraryPath: artifact,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testAnonymousObjectOuterRun(useArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let artifact = useArtifact ? try Self.buildStdlibArtifact() : nil
        let cases = [
            ("anonymous_object_outer_run.kt", "1\n1\n2\n"),
            ("anonymous_object_outer_run_controls.kt", "1\n1\n2\n1\n1\n2\n3\n4\n5\n4\n7\n21\n6\n"),
        ]
        for (file, expected) in cases {
            let source = try diffCaseSource(file, file: #filePath)
            try assertKotlinExecutableOutput(
                source,
                moduleName: "AnonymousObjectOuterRun",
                expected: expected,
                expectEmptyStderr: true,
                optLevel: optLevel,
                stdlibLibraryPath: artifact,
                allowDefaultStdlibLibrary: false,
                timeout: 10
            )
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testReferenceArrayToListCopiesWhileAsListAliases() throws {
        let source = try diffCaseSource("reference_array_tolist_snapshot.kt", file: #filePath)
        let expected = try diffCaseSource("reference_array_tolist_snapshot.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()

        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "ReferenceArraySnapshot",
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
    func testGetterBackingFieldCaptureAcrossStdlibSurfaces() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("kuu_2250_getter_field_lambda_capture.kt")
        let surfaces: [(name: String, libraryPath: String?)] = [
            ("source", nil),
            ("fresh .kklib", artifactPath),
        ]
        let expected = "OK\nOK\nOK\nOK\nO\nOK\nmember\n"

        for surface in surfaces {
            do {
                let optLevel = TestOptimization.defaultLevel
                try withTemporaryFile(contents: source) { inputPath in
                    let outputPath = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString).path
                    let context = try runCodegenPipeline(
                        inputPath: inputPath,
                        moduleName: "GetterBackingFieldLambdaCapture",
                        outputPath: outputPath,
                        optLevel: optLevel,
                        allowDefaultStdlibLibrary: false,
                        stdlibLibraryPath: surface.libraryPath
                    )
                    let route = "\(surface.name), \(optLevel)"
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
}
