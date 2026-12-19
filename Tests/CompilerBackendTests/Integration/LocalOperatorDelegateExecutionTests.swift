@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct LocalOperatorDelegateExecutionTests {
    @Test(arguments: [false, true])
    func localOperatorWinsOverOuterExtension(useArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        if useArtifact { TestStdlibCache.shared.prepare() }
        try compileAndRunKotlinSources(
            [diffCaseSource("local_operator_delegate_priority.kt")],
            expectedOutput: "2\n", moduleName: "KUU2023LocalOperatorPriority",
            allowDefaultStdlibLibrary: useArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }

    @Test(arguments: [false, true])
    func localOnlyAndConventionControls(useArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        if useArtifact { TestStdlibCache.shared.prepare() }
        try compileAndRunKotlinSources(
            [diffCaseSource("local_operator_delegate_controls.kt")],
            expectedOutput: "3\n1\n4\n1\n9\n8\n13\n14\n", moduleName: "KUU2023LocalOperatorControls",
            allowDefaultStdlibLibrary: useArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }

    @Test(arguments: [false, true])
    func capturedOperatorsAcrossDirectAndNestedAccesses(useArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        if useArtifact { TestStdlibCache.shared.prepare() }
        try compileAndRunKotlinSources(
            [diffCaseSource("local_operator_delegate_captures.kt")],
            expectedOutput: "40\n50\n52\n52\n52\n40\n40\n1\n2\n2\n", moduleName: "KUU2023LocalOperatorCaptures",
            allowDefaultStdlibLibrary: useArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }
}
