#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import TestStdlibCache
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [true, false])
    func testReifiedInlineExtensionBinaryOperatorsThroughSourceAndFreshArtifact(
        fromSource: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let artifactPath = fromSource ? nil : try Self.buildStdlibArtifact()
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let source = try diffCaseSource("reified_inline_extension_binary_operator.kt", file: #filePath)
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }

            let options = CompilerOptions(
                moduleName: "KUU2205ReifiedInlineOperatorTokens",
                inputs: [input],
                outputPath: output,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: optLevel,
                includeStdlib: fromSource,
                stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            try assertCompilationSucceeded(
                makeTestDriver().runForTesting(options: options),
                context: "KUU-2205 source/artifact O\(optimization) compilation"
            )

            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "1\n1\n3\n3\n1\n1\n2\n2\n")
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testJavaSerializableDataClassAcrossStdlibSurfaces() throws {
        let source = try diffCaseSource("kt5002_java_io_serializable.kt", file: #filePath)
        let artifact = try Self.buildStdlibArtifact()

        for (surface, library) in [("source", nil), ("fresh artifact", artifact)] as [(String, String?)] {
            do {
                let optimization = TestOptimization.defaultLevel
                try withTemporaryFile(contents: source) { inputPath in
                    let output = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString).path
                    defer { try? FileManager.default.removeItem(atPath: output) }

                    let context = try runCodegenPipeline(
                        inputPath: inputPath,
                        moduleName: "KUU2389Serializable",
                        outputPath: output,
                        optLevel: optimization,
                        allowDefaultStdlibLibrary: false,
                        stdlibLibraryPath: library
                    )
                    try assertNoDiagnosticErrors(context)

                    let sema = try #require(context.sema)
                    let serializable = try #require(context.symbol("java.io.Serializable"))
                    #expect(sema.symbols.symbol(serializable)?.kind == .interface)
                    if library == nil {
                        let isSourceBacked = sema.symbols.isSourceBackedSymbol(serializable)
                        #expect(isSourceBacked)
                    }

                    try LinkPhase().run(context)
                    let result = try CommandRunner.run(executable: output, arguments: [])
                    #expect(result.exitCode == 0, "\(surface), \(optimization): \(result.stderr)")
                    #expect(result.stderr.isEmpty)
                    #expect(result.stdout == "OK", "\(surface), \(optimization): \(result.stdout)")
                }
            }
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testUnitUpperboundLambdaReturnType(useArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel: OptimizationLevel = optimization == 0 ? .O0 : .O2
        let artifactPath = useArtifact ? try testStdlibArtifactPath() : nil
        let source = try diffCaseSource("unit_upperbound_lambda_return_type.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "UnitUpperboundLambdaReturnType",
            expected: "OK\n",
            expectEmptyStderr: true,
            optLevel: optLevel,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
#endif
