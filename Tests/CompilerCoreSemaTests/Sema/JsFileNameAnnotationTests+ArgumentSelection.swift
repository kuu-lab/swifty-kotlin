#if canImport(Testing)
    @testable import CompilerCore
    @testable import CompilerTestSupport
    import Testing

    extension JsFileNameAnnotationTests {
        @Test
        func distinguishesResolvedConstantsFromNonStringLiterals() throws {
            let diagnostics = try semaContext(
                from: [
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
                ],
                expecting: [
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-TYPE", containing: "expected String, got Int."),
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-TYPE", containing: "expected String."),
                ]
            ).errorDiagnostics

            #expect(Set(diagnostics.map(\.message)) == [
                "Argument type mismatch for 'JsFileName.name': expected String, got Int.",
                "Argument type mismatch for 'JsFileName.name': expected String.",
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
