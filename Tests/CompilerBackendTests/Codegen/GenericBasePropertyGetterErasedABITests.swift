#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct GenericBasePropertyGetterErasedABITests {
    private func source(_ filename: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent("Tests/SharedFixtures/Kotlin/\(filename).kt"),
            encoding: .utf8
        )
    }

    @Test(arguments: [0, 2], [true, false])
    func publicFixtureMinimalReproAndControlsPreserveGetterABI(
        optimization: Int,
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try assertKotlinOutput(
            source("kuu_2311_generic_base_property_getter"),
            moduleName: "KUU2311GetterABI",
            expected: "OK|OK|generic|non-generic",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [0, 2])
    func publicFixtureEmitsTheErasedGenericGetterCallInLLVMIR(optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let source = """
        open class GenericBase<T>(open val value: T)
        class StringDerived : GenericBase<String>("O") {
            override val value: String get() = super.value
        }
        fun readValue(value: GenericBase<String>): String = value.value
        """
        try withTemporaryFile(contents: source) { inputPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: outputBase + ".ll") }
            let context = try runCodegenPipeline(
                inputPath: inputPath,
                moduleName: "KUU2311GetterABIIR",
                emit: .llvmIR,
                outputPath: outputBase,
                optLevel: optLevel,
                allowDefaultStdlibLibrary: false,
                includeStdlib: false,
                prepareTestStdlibCache: false
            )
            #expect(!context.diagnostics.hasError, "diagnostics: \(context.diagnostics.diagnostics)")
            let llvmPath = try #require(context.generatedLLVMIRPath)
            let ir = try String(contentsOfFile: llvmPath, encoding: .utf8)
            let hasIndirectWordReturn = ir.split(separator: "\n").contains { line in
                line.contains("call") && line.contains("i64") && !line.contains("@")
            }
            #expect(hasIndirectWordReturn, "generic vtable getter must use its erased word return ABI")
        }
    }
}
#endif
