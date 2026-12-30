#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenPipelineDiagnosticsTests {
    private let unresolvedSource = """
        fun main() {
            val value = missingName
        }
        """

    @Test
    func diagnosticErrorFailsThePipelineWithItsCode() throws {
        let error = try #require(#expect(throws: CompilerPipelineError.self) {
            try dumpKIR(unresolvedSource, expectsDiagnosticErrors: false)
        })

        #expect("\(error)".contains("KSWIFTK-SEMA-0022"))
    }

    @Test
    func expectedDiagnosticErrorDoesNotFailThePipeline() throws {
        try dumpKIR(unresolvedSource, expectsDiagnosticErrors: true)
    }

    @Test
    func missingExpectedDiagnosticErrorFailsThePipeline() {
        #expect(throws: CompilerPipelineError.self) {
            try dumpKIR("fun main() {}", expectsDiagnosticErrors: true)
        }
    }

    private func dumpKIR(_ source: String, expectsDiagnosticErrors: Bool) throws {
        let outputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: outputPath + ".kir") }
        try withTemporaryFile(contents: source) { inputPath in
            _ = try runCodegenPipeline(
                inputPath: inputPath,
                moduleName: "CodegenPipelineDiagnostics",
                emit: .kirDump,
                outputPath: outputPath,
                allowDefaultStdlibLibrary: false,
                includeStdlib: false,
                prepareTestStdlibCache: false,
                expectsDiagnosticErrors: expectsDiagnosticErrors
            )
        }
    }
}
#endif
