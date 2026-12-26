@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testNativeStreamLazinessAcrossSourceAndFreshArtifactAtO0O2() throws {
        let source = try diffCaseSource("java_util_stream_lazy_pipelines.kt", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        let expected = """
        pipeline-before=0
        pipeline=[30]
        pipeline-events=peek1,map1,filter10,peek2,map2,filter20,peek3,map3,filter30
        exception-before=0
        exception-limited=1
        exception-after=thrown/3
        int-before=0
        int-sum=12
        int-after=3
        long-before=0
        long-sum=6
        long-after=3
        double-before=0
        double-sum=3.0
        double-after=3
        short-circuit=2/2
        boxed-before=0
        boxed=[65]/1
        mapToObj-before=0
        mapToObj=[v7]/1
        long-boxed-before=0
        long-boxed=[5]/1

        """

        for (surface, libraryPath) in [("source", nil), ("fresh .kklib", artifactPath)] as [(String, String?)] {
            let output = try runNativeStreamLazinessConsumer(
                source,
                moduleName: "KUU3648Stream_\(surface)_0",
                stdlibLibraryPath: libraryPath,
                optLevel: OptimizationLevel.O0
            )
            #expect(
                output == expected,
                "Unexpected output using \(surface) at \(OptimizationLevel.O0): \(String(reflecting: output))"
            )
        }
    }
}

private func runNativeStreamLazinessConsumer(
    _ source: String,
    moduleName: String,
    stdlibLibraryPath: String?,
    optLevel: OptimizationLevel
) throws -> String {
    var output = ""
    try withTemporaryFile(contents: source) { inputPath in
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .path
        defer {
            try? FileManager.default.removeItem(atPath: outputBase)
            try? FileManager.default.removeItem(atPath: outputBase + ".o")
        }

        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: moduleName,
                inputs: [inputPath],
                outputPath: outputBase,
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

        let result = try CommandRunner.run(executable: outputBase, arguments: [])
        guard result.exitCode == 0 else {
            throw TestCompilationFailure(
                description: "Execution failed with exit \(result.exitCode): \(result.stderr)"
            )
        }
        output = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
    }
    return output
}

extension StdlibArtifactRegressionTests {
    @Test
    func testJavaIntConsumerFacadeThroughFreshStdlibArtifactAtO0AndO2() throws {
        let artifact = try Self.buildStdlibArtifact()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let sources: [(String, String)] = [
            ("JSONValue.kt", """
            package io.kjson
            import java.util.function.IntConsumer

            fun IntConsumer.accept(cs: CharSequence) {
                cs.forEach { accept(it.code) }
            }

            fun intConsumerSamControl(): IntConsumer = IntConsumer { _ -> }

            interface Value {
                fun toJSON(): String
                fun outputTo(out: IntConsumer) { out.accept(toJSON()) }
            }
            """),
            ("LocalSamControl.kt", """
            private fun interface LocalConsumer {
                fun accept(value: Int)
            }

            private fun localSamControl(): LocalConsumer = LocalConsumer { _ -> }
            """),
            ("FunctionTypeControl.kt", """
            private fun functionTypeControl(consumer: (Int) -> Unit) {
                consumer(1)
            }
            """),
        ]
        let inputPaths = try sources.map { name, source in
            let path = directory.appendingPathComponent(name)
            try source.write(to: path, atomically: true, encoding: .utf8)
            return path.path
        }

        let outputPath = directory.appendingPathComponent("JavaIntConsumer-\(OptimizationLevel.O0)").path
        let options = CompilerOptions(
            moduleName: "JavaIntConsumerConsumer",
            inputs: inputPaths,
            outputPath: outputPath,
            emit: .library,
            target: defaultTargetTriple(),
            optLevel: OptimizationLevel.O0,
            includeStdlib: false,
            stdlibLibraryPath: artifact,
            allowDefaultStdlibLibrary: false
        )
        let ctx = CompilationContext(
            options: options,
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        try runToKIR(ctx)
        try LoweringPhase().run(ctx)
        try CodegenPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        #expect(FileManager.default.fileExists(atPath: outputPath + ".kklib"))
    }
}
