@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testJavaObjectsCoreHelpersAcrossSourceAndFreshArtifact(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try Self.buildStdlibArtifact() : nil
        let source = try diffCaseSource("java_util_objects_basic.kt", file: #filePath)
        let expected = "true\nfalse\ntrue\nfalse\ntrue\n994\n1\n31\n51\n28830\n[first, last]\nhash stop\n[first, throw]\n1\nnull\nfallback\n1\nvalue:2\n1\nrequireNonNull:null\nmissing\ntrue\nfalse\nfalse\ntrue\n0\n1\n20\n"
        try withTemporaryFile(contents: source) { path in
            for level in [OptimizationLevel.O0, .O2] {
                try assertKotlinExecutableOutput(
                    inputPath: path,
                    moduleName: "JavaObjectsCoreHelpers",
                    expected: expected + "compare-same:0:0\ncompare-distinct:37:1\ncompare-null:0:1\ncompare-null-comparator:0:0\ncompare-distinct-null\ncompare-same-throw:0\ncompare-throw:compare-called\n",
                    expectEmptyStderr: true,
                    optLevel: level,
                    stdlibLibraryPath: artifactPath,
                    allowDefaultStdlibLibrary: false,
                    requireNoDiagnosticErrors: true
                )
            }
        }
    }

    @Test(arguments: [false, true])
    func testJavaObjectsDeepEqualsAcrossSourceAndFreshArtifact(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try Self.buildStdlibArtifact() : nil
        let source = try diffCaseSource("java_util_objects_deep_equals.kt", file: #filePath)
        let expected = "true\nfalse\nfalse\ntrue\ntrue\nfalse\ntrue\nfalse\ntrue\ntrue\ntrue\nfalse\ntrue\ntrue\nfalse\ntrue\ntrue\ntrue\nfalse\nfalse\nfalse\nfalse\nfalse\nfalse\ntrue\nfalse\ntrue\nfalse\ntrue\nfalse\ntrue\nfalse\ntrue\nfalse\ntrue\nfalse\ntrue\nfalse\ntrue\nfalse\nfalse\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\nfalse\ntrue\nfalse\nfalse\nequals\nnested: equals\nequals-null-right:false:[a:null]\nequals-null-left:false:[]\nequals-identity:true:[]\ndeep-equals-null-right:false:[]\nequals-null-throw:equals\n"
        try withTemporaryFile(contents: source) { path in
            for level in [OptimizationLevel.O0, .O2] {
                let output = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: output) }
                let context = try runCodegenPipeline(
                    inputPath: path,
                    moduleName: "JavaObjectsDeepEquals",
                    outputPath: output,
                    optLevel: level,
                    allowDefaultStdlibLibrary: false,
                    stdlibLibraryPath: artifactPath
                )
                try assertNoDiagnosticErrors(context)
                let sema = try #require(context.sema)
                let method = try #require(context.symbol("java.util.Objects.deepEquals"))
                let signature = try #require(sema.symbols.functionSignature(for: method))
                #expect(signature.parameterTypes == [sema.types.nullableAnyType, sema.types.nullableAnyType])
                #expect(signature.returnType == sema.types.booleanType)
                #expect(signature.typeParameterSymbols.isEmpty)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0, "\(useArtifact) \(level): \(result.stderr)")
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == expected, "\(useArtifact) \(level): \(result.stdout)")
            }
        }
    }

    @Test(arguments: [false, true])
    func testJavaObjectsDeepEqualsRejectsInvalidCalls(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try Self.buildStdlibArtifact() : nil
        let invalidCalls = """
        import java.util.Objects
        fun typeArgs() { Objects.deepEquals<Int>(null, null) }
        fun missingArgument() { Objects.deepEquals(null) }
        fun extraArgument() { Objects.deepEquals(null, null, null) }
        fun wrongResult(): String = Objects.deepEquals(null, null)
        """
        let missingImport = "fun missingImport(): Boolean = Objects.deepEquals(null, null)"
        try withTemporaryFile(contents: invalidCalls) { importedPath in
            try withTemporaryFile(contents: missingImport) { unimportedPath in
                let context = makeCompilationContext(
                    inputs: [importedPath, unimportedPath],
                    includeStdlib: !useArtifact,
                    stdlibLibraryPath: artifactPath,
                    allowDefaultStdlibLibrary: false
                )
                do {
                    try runSema(context)
                } catch {
                }
                for (path, lines) in [(importedPath, [2, 3, 4, 5]), (unimportedPath, [1])] {
                    let file = try #require(context.sourceManager.fileID(forPath: path))
                    for line in lines {
                        #expect(context.diagnostics.diagnostics.contains { diagnostic in
                            guard diagnostic.severity == .error,
                                  let range = diagnostic.primaryRange,
                                  range.start.file == file else { return false }
                            return context.sourceManager.lineColumn(of: range.start).line == line
                        }, "Expected rejection at \(path):\(line): \(context.diagnostics.diagnostics)")
                    }
                }
            }
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testJavaUtilArraysThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let source = try diffCaseSource("java_util_arrays.kt", file: #filePath)
        let expected = try diffCaseSource("java_util_arrays.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()

        for libraryPath in [nil, artifactPath] {
            let output = try runJavaUtilArraysConsumer(
                source,
                moduleName: "KUU3055Arrays_\(libraryPath == nil ? "Source" : "Artifact")_\(OptimizationLevel.O0)",
                stdlibLibraryPath: libraryPath,
                optLevel: OptimizationLevel.O0
            )
            #expect(output == expected, "Unexpected output for source: \(libraryPath == nil), optimization: \(OptimizationLevel.O0)")
        }
    }
}

private func runJavaUtilArraysConsumer(
    _ source: String,
    moduleName: String,
    stdlibLibraryPath: String?,
    optLevel: OptimizationLevel
) throws -> String {
    var output = ""
    try withTemporaryFile(contents: source) { inputPath in
        let outputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .path
        defer {
            try? FileManager.default.removeItem(atPath: outputPath)
            try? FileManager.default.removeItem(atPath: outputPath + ".o")
        }

        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: moduleName,
                inputs: [inputPath],
                outputPath: outputPath,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: optLevel,
                includeStdlib: stdlibLibraryPath == nil,
                stdlibLibraryPath: stdlibLibraryPath,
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

        let result = try CommandRunner.run(executable: outputPath, arguments: [])
        guard result.exitCode == 0 else {
            throw TestCompilationFailure(
                description: "Execution failed with exit \(result.exitCode): \(result.stderr)"
            )
        }
        output = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
    }
    return output
}
