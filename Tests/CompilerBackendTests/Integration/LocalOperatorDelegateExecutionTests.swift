@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct LocalOperatorDelegateExecutionTests {
    @Test
    func localOperatorWinsOverOuterExtension() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlinSources(
            [diffCaseSource("local_operator_delegate_priority.kt")],
            expectedOutput: "2\n", moduleName: "KUU2023LocalOperatorPriority",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func localOnlyAndConventionControls() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlinSources(
            [diffCaseSource("local_operator_delegate_controls.kt")],
            expectedOutput: "3\n1\n4\n1\n9\n8\n13\n14\n", moduleName: "KUU2023LocalOperatorControls",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func capturedOperatorsAcrossDirectAndNestedAccesses() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlinSources(
            [diffCaseSource("local_operator_delegate_captures.kt")],
            expectedOutput: "40\n50\n52\n52\n52\n40\n40\n1\n2\n2\n", moduleName: "KUU2023LocalOperatorCaptures",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }
}
