import Foundation
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct EnumConstructorPropertyArtifactTests {
    @Test
    func importedEnumConstructorPropertiesUseStableHelpersAndExecute() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()

        let producerInput = directory.appendingPathComponent("producer.kt").path
        let producerOutput = directory.appendingPathComponent("EnumProps").path
        try """
        package enumprops
        enum class Color(val rgb: Int, var label: String) {
            RED(16711680, "red"), GREEN(65280, "green");
            fun readRgb(): Int = rgb
            fun readLabel(): String = label
        }
        fun exposed(): Color = Color.RED
        fun renameExposed(next: String) { Color.RED.label = next }
        fun describe(): String = Color.RED.readLabel() + ":" + Color.RED.readRgb().toString()
        """.write(toFile: producerInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "EnumProps",
            inputs: [producerInput],
            outputPath: producerOutput,
            emit: .library,
            target: defaultTargetTriple(),
            stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: false
        )))

        let consumerInput = directory.appendingPathComponent("consumer.kt").path
        let consumerOutput = directory.appendingPathComponent("consumer").path
        try """
        import enumprops.*
        fun main() {
            val color = exposed()
            println(color.rgb)
            println(color.label)
            renameExposed("crimson")
            println(color.label)
            color.label = "scarlet"
            println(describe())
        }
        """.write(toFile: consumerInput, atomically: true, encoding: .utf8)
        let consumer = makeCompilationContext(
            inputs: [consumerInput],
            moduleName: "EnumPropsConsumer",
            emit: .executable,
            outputPath: consumerOutput,
            searchPaths: [producerOutput + ".kklib"],
            includeStdlib: true,
            stdlibLibraryPath: stdlib
        )
        try runToLowering(consumer)
        try assertNoDiagnosticErrors(consumer)

        let module = try #require(consumer.kir)
        let calleeNames = findAllKIRFunctions(in: module).flatMap(\.body).compactMap { instruction -> String? in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
            return consumer.interner.resolve(callee)
        }
        let stableCallees = [
            EnumPropertyHelperNames.getterPrefix + "rgb",
            EnumPropertyHelperNames.getterPrefix + "label",
            EnumPropertyHelperNames.setterPrefix + "label",
        ]
        for stableCallee in stableCallees {
            #expect(calleeNames.contains(stableCallee), "missing stable helper call \(stableCallee); callees: \(calleeNames)")
        }
        let idBearingCallees = calleeNames.filter { callee in
            (callee.hasPrefix(EnumPropertyHelperNames.getterPrefix)
                || callee.hasPrefix(EnumPropertyHelperNames.setterPrefix))
                && !stableCallees.contains(callee)
        }
        #expect(idBearingCallees.isEmpty, "ID-bearing placeholders survived lowering: \(idBearingCallees)")

        try CodegenPhase().run(consumer)
        try LinkPhase().run(consumer)
        let result = try CommandRunner.run(executable: consumerOutput, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stdout == "16711680\nred\ncrimson\nscarlet:16711680\n")
        #expect(result.stderr.isEmpty)
    }
}
