@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testEnumValueOfCallableReferenceFromSource() throws {
        let source = """
        enum class E {
            ENTRY;
            fun label(): String = "entry"
        }

        enum class Shadowed {
            ENTRY, OTHER;
            companion object {
                fun valueOf(name: String): Shadowed = OTHER
                fun valueOf(code: Int): Shadowed = OTHER
            }
        }

        class Plain(val value: Int) {
            companion object {
                fun from(value: Int): Plain = Plain(value)
            }
        }

        fun box(): String {
            val fromName: (String) -> E = E::valueOf
            val label: (E) -> String = E::label
            val generated: (String) -> Shadowed = Shadowed::valueOf
            val fromCode: (Int) -> Shadowed = Shadowed::valueOf
            val explicitCompanion: (String) -> Shadowed = Shadowed.Companion::valueOf
            val ordinaryCompanion: (Int) -> Plain = Plain.Companion::from
            return if (
                fromName("ENTRY") == E.ENTRY
                    && label(E.ENTRY) == "entry"
                    && generated("ENTRY") == Shadowed.ENTRY
                    && fromCode(1) == Shadowed.OTHER
                    && explicitCompanion("ENTRY") == Shadowed.OTHER
                    && Shadowed.valueOf(value = "ENTRY") == Shadowed.ENTRY
                    && Shadowed.valueOf(name = "ENTRY") == Shadowed.OTHER
                    && enumValueOf<Shadowed>("ENTRY") == Shadowed.ENTRY
                    && ordinaryCompanion(17).value == 17
                    && E.valueOf("ENTRY") == E.ENTRY
            ) "OK" else "FAIL"
        }

        fun main() { print(box()) }
        """

        let surfaces: [(name: String, libraryPath: String?)] = [
            ("source stdlib", nil),
        ]
        for (surface, libraryPath) in surfaces {
            let output = try runEnumCallableReference(
                source,
                moduleName: "KUU2305EnumCallableReference_\(surface)_0",
                stdlibLibraryPath: libraryPath,
                optLevel: OptimizationLevel.O0
            )
            #expect(
                output == "OK",
                "Unexpected output using \(surface) at \(OptimizationLevel.O0): \(String(reflecting: output))"
            )
        }
    }

}

private func runEnumCallableReference(
    _ source: String,
    moduleName: String,
    stdlibLibraryPath: String?,
    optLevel: OptimizationLevel,
    issueLabel: String = "KUU-2305"
) throws -> String {
    var output = ""
    try withTemporaryFile(contents: source) { inputPath in
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .path
        defer { removeTestExecutable(atPath: outputBase) }

        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: moduleName,
                inputs: [inputPath],
                outputPath: outputBase,
                emit: .executable,
                target: TargetTriple.hostDefault(),
                optLevel: optLevel,
                includeStdlib: stdlibLibraryPath == nil,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: false
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )

        do {
            try runToKIR(context)
        } catch {
            throw CompilerPipelineError.invalidInput(
                "\(issueLabel) frontend failed: \(error); diagnostics: \(context.diagnostics.diagnostics)"
            )
        }
        do {
            try LoweringPhase().run(context)
        } catch {
            throw CompilerPipelineError.invalidInput(
                "\(issueLabel) lowering failed: \(error); diagnostics: \(context.diagnostics.diagnostics)"
            )
        }
        do {
            try CodegenPhase().run(context)
        } catch {
            throw CompilerPipelineError.invalidInput(
                "\(issueLabel) codegen failed: \(error); diagnostics: \(context.diagnostics.diagnostics)"
            )
        }
        do {
            try LinkPhase().run(context)
        } catch {
            throw CompilerPipelineError.invalidInput(
                "\(issueLabel) link failed: \(error); diagnostics: \(context.diagnostics.diagnostics)"
            )
        }
        #expect(
            !context.diagnostics.hasError,
            "Compilation failed: \(context.diagnostics.diagnostics)"
        )

        let result = try CommandRunner.run(executable: outputBase, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        output = result.stdout
    }
    return output
}

extension StdlibArtifactRegressionTests {
    @Test
    func testReifiedEnumValuesEscapingLambda() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try Self.buildStdlibArtifact()
        let optLevel = try #require(OptimizationLevel(rawValue: 0))
        let source = try diffCaseSource("enum_values_reified_escaping_lambda.kt", file: #filePath)
        let split = try #require(source.range(of: "enum class E"))
        let producerSource = String(source[..<split.lowerBound])
        let consumerSource = "package app\nimport fixture.*\n" + String(source[split.lowerBound...])
        let producerPath = directory.appendingPathComponent("Factory.kt").path
        let producerOutput = directory.appendingPathComponent("ReifiedCapture").path
        try producerSource.write(toFile: producerPath, atomically: true, encoding: .utf8)

        func context(inputs: [String], moduleName: String, emit: EmitMode, output: String,
                     libraries: [String] = []) -> CompilationContext {
            CompilationContext(
                options: CompilerOptions(
                    moduleName: moduleName, inputs: inputs, outputPath: output, emit: emit,
                    searchPaths: libraries, target: defaultTargetTriple(), optLevel: optLevel,
                    includeStdlib: false, stdlibLibraryPath: stdlib,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
        }

        let producer = context(inputs: [producerPath], moduleName: "ReifiedCapture", emit: .library,
                               output: producerOutput)
        try runToLowering(producer)
        try assertNoDiagnosticErrors(producer)
        let module = try #require(producer.kir)
        #expect(findAllKIRFunctions(in: module).contains { function in
            function.body.contains { instruction in
                guard case let .call(nil, callee, _, _, _, _, _, _) = instruction else { return false }
                return producer.interner.resolve(callee) == "__kk_enum_values_for_token"
            }
        })
        try CodegenPhase().run(producer)
        #expect(FileManager.default.fileExists(atPath: producerOutput + ".kklib/manifest.json"))

        for importedProducer in [false, true] {
            let path = directory.appendingPathComponent(importedProducer ? "Consumer.kt" : "Source.kt").path
            try (importedProducer ? consumerSource : source).write(toFile: path, atomically: true, encoding: .utf8)
            let output = directory.appendingPathComponent(importedProducer ? "consumer" : "source").path
            let consumer = context(
                inputs: [path], moduleName: "ReifiedCaptureConsumer", emit: .executable, output: output,
                libraries: importedProducer ? [producerOutput + ".kklib"] : []
            )
            try runToLowering(consumer)
            try assertNoDiagnosticErrors(consumer)
            try CodegenPhase().run(consumer)
            try LinkPhase().run(consumer)
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "stderr: \(result.stderr)")
            #expect(result.stdout == "[A, B]\n[X, Y, Z]\nA\n0\n[A, B]\ncount:3\n[mapped:2]\n[A, B]\n",
                    "artifact=\(true), O\(0), importedProducer=\(importedProducer)")
        }
    }
}
