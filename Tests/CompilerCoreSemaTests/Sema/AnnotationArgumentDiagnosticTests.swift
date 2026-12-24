@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

#if canImport(Testing)
    struct JsFileNameAnnotationArgumentSelectionTests {
        @Test
        func selectsArgumentDiagnosticsForResolvedAnnotations() throws {
            let diagnostics = try semaContext(
                from: [
                    """
                    package kotlin.js
                    @Target(AnnotationTarget.FILE)
                    annotation class JsFileName(val name: String)
                    annotation class ExperimentalJsFileName
                    """,
                    """
                    @file:kotlin.js.JsFileName(name = FILE_NAME)
                    package filenames
                    const val FILE_NAME = "Resolved"
                    const val NUMBER = 42
                    """,
                    """
                    @file:FileName(name = ALIASED_NUMBER)
                    package wrongconstant
                    import kotlin.js.JsFileName as FileName
                    import filenames.NUMBER as ALIASED_NUMBER
                    class WrongConstant
                    """,
                    """
                    @file:kotlin.js.JsFileName(name = false)
                    package wrongliteral
                    class WrongLiteral
                    """,
                    """
                    @file:kotlin.js.JsFileName("a", "b")
                    package wrongarity
                    class WrongArity
                    """,
                    """
                    @file:kotlin.js.ExperimentalJsFileName("unexpected")
                    package wrongmarker
                    class WrongMarker
                    """,
                    """
                    @file:kotlin.js.JsFileName(fileName())
                    package nonconstant
                    fun fileName(): String = "dynamic"
                    """,
                ],
                expecting: [
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-TYPE", containing: "expected String, got Int."),
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-TYPE", containing: "expected String."),
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-ARITY", containing: "'JsFileName' requires"),
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-ARITY", containing: "'ExperimentalJsFileName' does not accept"),
                    .error("KSWIFTK-SEMA-ANNOTATION-TARGET", containing: "'kotlin.js.ExperimentalJsFileName' is not applicable"),
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST", containing: "must be a compile-time constant."),
                ],
                includeStdlib: false
            ).errorDiagnostics

            #expect(Set(diagnostics.map(\.message)) == [
                "Argument type mismatch for 'JsFileName.name': expected String, got Int.",
                "Argument type mismatch for 'JsFileName.name': expected String.",
                "Annotation 'JsFileName' requires exactly one String argument.",
                "Annotation 'ExperimentalJsFileName' does not accept arguments.",
                "Annotation 'kotlin.js.ExperimentalJsFileName' is not applicable to the file.",
                "Annotation argument for 'JsFileName.name' must be a compile-time constant.",
            ])
        }

    }
#endif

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
