@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RequiresOptInArgumentsLeanTests {
    @Test
    func positionalLevelAndMessageReachWarning() throws {
        try checkOptInDiagnostic(
            annotation: #"@RequiresOptIn("positional message", RequiresOptIn.Level.WARNING)"#,
            severity: .warning,
            suffix: " positional message"
        )
    }

    @Test
    func namedMessageDecodesEscapesInWarning() throws {
        try checkOptInDiagnostic(
            annotation: #"@RequiresOptIn(level = RequiresOptIn.Level.WARNING, message = "say \"hi\"")"#,
            severity: .warning,
            suffix: #" say "hi""#
        )
    }

    @Test
    func namedRawMessagePreservesEscapesInError() throws {
        try checkOptInDiagnostic(
            annotation: ##"""
            @RequiresOptIn(message = $$"""raw\n雪""", level = RequiresOptIn.Level.ERROR)
            """##,
            severity: .error,
            suffix: #" raw\n雪"#
        )
    }

    @Test
    func invalidNamedLevelUsesError() throws {
        try checkOptInDiagnostic(
            annotation: #"@RequiresOptIn("discarded", RequiresOptIn.Level.WARNING, message = "unknown level", level = UNKNOWN)"#,
            severity: .error,
            suffix: " unknown level"
        )
    }

    @Test
    func missingLevelAndMessageUseErrorWithoutSuffix() throws {
        try checkOptInDiagnostic(
            annotation: "@RequiresOptIn",
            severity: .error,
            suffix: ""
        )
    }

    private func checkOptInDiagnostic(
        annotation: String,
        severity: DiagnosticSeverity,
        suffix: String
    ) throws {
        let ctx = try semaContext(
            from: """
            \(annotation)
            annotation class ExperimentalApi

            @ExperimentalApi
            fun unstable(): Int = 1

            fun caller(): Int = unstable()
            """,
            expecting: [ExpectedDiagnostic(severity: severity, code: "KSWIFTK-SEMA-OPT-IN")],
            includeStdlib: false
        )
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
        try #require(diagnostics.count == 1)
        #expect(diagnostics[0].message ==
            "'ExperimentalApi' requires opt-in. Annotate the usage with '@ExperimentalApi' or '@OptIn(ExperimentalApi::class)'." + suffix)
    }
}
