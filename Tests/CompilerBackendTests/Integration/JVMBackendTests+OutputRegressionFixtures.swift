#if canImport(Testing)
import Foundation
import Testing

extension JVMBackendTests {
    private enum OutputRegressionFixture: String {
        case memberExtensionProperties = "MemberExtensionProperties"
        case multilinePostfix = "MultilinePostfix"
        case resultMapInference = "ResultMapInference"
        case whenSubjectNarrowing = "WhenSubjectNarrowing"
    }

    private func checkOutputRegressionFixture(
        _ fixture: OutputRegressionFixture,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws {
        let fixtureDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOutputRegressions")
        let base = fixtureDirectory.appendingPathComponent(fixture.rawValue)
        let source = try String(contentsOf: base.appendingPathExtension("kt"), encoding: .utf8)
        let expected = try String(contentsOf: base.appendingPathExtension("out"), encoding: .utf8)
        try assertJVMOutput(
            source,
            expected: expected,
            runtimeClasspath: m11Runtime().components(separatedBy: ":"),
            useJarLauncher: false,
            sourceLocation: sourceLocation
        )
    }

    @Test
    func memberExtensionPropertiesKeepBothReceivers() throws {
        try checkOutputRegressionFixture(.memberExtensionProperties)
    }

    @Test
    func jvmPostfixCallsPreserveMultilineStatementBoundaries() throws {
        try checkOutputRegressionFixture(.multilinePostfix)
    }

    @Test
    func resultMapPreservesUnconstrainedLambdaResult() throws {
        try checkOutputRegressionFixture(.resultMapInference)
    }

    @Test
    func whenSubjectRetainsFlowThroughNullAndTypeConditions() throws {
        try checkOutputRegressionFixture(.whenSubjectNarrowing)
    }
}
#endif
