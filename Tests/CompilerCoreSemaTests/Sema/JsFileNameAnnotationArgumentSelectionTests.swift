#if canImport(Testing)
    @testable import CompilerCore
    @testable import CompilerTestSupport
    import Testing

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

        @Test
        func arityDecisionCrossesTheLeanBridge() {
            #expect(LeanParser.jsFileNameArgumentDecision(
                kind: .experimentalMarker, argumentCount: 0, evidence: .uninspected
            ) == .accepted)
            #expect(LeanParser.jsFileNameArgumentDecision(
                kind: .experimentalMarker, argumentCount: 256, evidence: .uninspected
            ) == .markerArity)
            #expect(LeanParser.jsFileNameArgumentDecision(
                kind: .fileName, argumentCount: 257, evidence: .uninspected
            ) == .fileNameArity)
        }
    }
#endif
