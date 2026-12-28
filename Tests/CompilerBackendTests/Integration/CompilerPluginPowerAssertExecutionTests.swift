@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CompilerPluginPowerAssertExecutionTests {

    @Test
    func powerAssertFormatsSubExpressionDiagramAtRuntime() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let wrappedSource = """
        package com.example

        fun main() {
            val a = 1
            val b = 2
            val c = 5
            try {
                require(a + b == c)
            } catch (e: Throwable) {
                println(e.message)
            }
            var n = 17
            val replacement = 18
            val flag = true
            try {
                require(n == (if (flag) { n = replacement; replacement } else replacement))
            } catch (e: Throwable) {
                println(e.message)
            }
        }
        """

        let inputPath = directory.appendingPathComponent("power_assert_exec.kt").path
        let outputPath = directory.appendingPathComponent("power_assert_exec_out").path
        try wrappedSource.write(toFile: inputPath, atomically: true, encoding: .utf8)

        let options = CompilerOptions(
            moduleName: "PowerAssertExec",
            inputs: [inputPath],
            outputPath: outputPath,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: .O0,
            frontendFlags: ["plugin:org.jetbrains.kotlin.powerassert:function=kotlin.require"],
            includeStdlib: false,
            stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

        let result = try CommandRunner.run(executable: outputPath, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        let output = result.stdout
        #expect(output.contains("require(a + b == c)"), "Expected source call line in diagram: \(output)")
        #expect(output.contains("|"), "Expected pipe diagram in output: \(output)")
        #expect(output.contains("3"), "Expected intermediate sum (1 + 2 = 3) in output: \(output)")
        #expect(output.contains("5"), "Expected RHS value (5) in output: \(output)")
        #expect(output.contains("false"), "Expected comparison result (false) in output: \(output)")
        let captureLines = output.split(separator: "\n").map {
            String($0).trimmingCharacters(in: CharacterSet(charactersIn: " |"))
        }
        #expect(output.contains("require(n == (if (flag)"), "Expected second failing comparison: \(output)")
        #expect(captureLines.contains("17"), "Expected the earlier n capture, not the overwritten local: \(output)")
    }

    @Test
    func powerAssertDoesNotCaptureUnevaluatedShortCircuitRightHandSide() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let wrappedSource = """
        package com.example

        fun markRhs(): Boolean {
            rhsEvaluated = true
            return true
        }

        fun main() {
            val lhs = false
            require(lhs && markRhs())
            kotlin.printRhsEvaluated(rhsEvaluated)
        }
        """

        let runtimeShim = """
        package kotlin

        @KsSymbolName("__kk_println_raw")
        external fun powerAssertPrintln(message: String)

        var rhsEvaluated = false

        fun require(value: Boolean) {
            if (!value) powerAssertPrintln("Failed requirement.")
        }

        fun require(value: Boolean, wrongMessage: Int) {
            powerAssertPrintln("wrong message overload")
        }

        fun require(value: Int, lazyMessage: () -> String) {
            powerAssertPrintln("wrong value overload")
        }

        fun require(value: Boolean, lazyMessage: () -> String) {
            if (!value) powerAssertPrintln(lazyMessage())
        }

        fun printRhsEvaluated(evaluated: Boolean) {
            if (evaluated) powerAssertPrintln("rhsEvaluated=true")
            else powerAssertPrintln("rhsEvaluated=false")
        }
        """

        let inputPath = directory.appendingPathComponent("power_assert_short_circuit.kt").path
        let outputPath = directory.appendingPathComponent("power_assert_short_circuit_out").path
        try wrappedSource.write(toFile: inputPath, atomically: true, encoding: .utf8)

        let sourceManager = SourceManager()
        _ = sourceManager.addFile(
            path: "__bundled_power_assert_runtime.kt",
            contents: Data(runtimeShim.utf8),
            origin: .bundledStdlib
        )
        let options = CompilerOptions(
            moduleName: "PowerAssertShortCircuit",
            inputs: [inputPath],
            outputPath: outputPath,
            emit: .executable,
            target: CompilerTestSupport.defaultTargetTriple(),
            optLevel: .O0,
            frontendFlags: ["plugin:org.jetbrains.kotlin.powerassert:function=kotlin.require"],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        let context = CompilationContext(
            options: options,
            sourceManager: sourceManager,
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        try runToLowering(context)
        try assertNoDiagnosticErrors(context)
        try CodegenPhase().run(context)
        try LinkPhase().run(context)

        let result = try CommandRunner.run(executable: outputPath, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        let output = result.stdout
        #expect(output.contains("require(lhs && markRhs())"), "Expected source call line in diagram: \(output)")
        #expect(output.contains("rhsEvaluated=false"), "The short-circuited RHS must not evaluate: \(output)")
        #expect(!output.contains("wrong message overload"))
        #expect(!output.contains("wrong value overload"))
        #expect(!output.contains("true"), "An unevaluated RHS must contribute no captured value: \(output)")
    }

}
