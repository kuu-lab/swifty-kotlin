@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AnnotationArgumentListLeanTests {
    @Test
    func typeAnnotationsWithNewlinesAndCommentsPassFrontendValidation() throws {
        let (_, ctx) = try buildASTModule(
            from: """
            annotation class Marker
            typealias AfterNewline = @Marker
                (() -> Unit)?
            typealias AfterComment = @Marker/* gap */(name: Int) -> Unit
            """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        try JVMSourceValidationPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test(arguments: [
        "@Marker (value: Int) -> Unit",
        "@Marker ((Int) -> Int)?",
        "@Marker(val value: Int)",
        "@Marker (var value: Int)",
        "@Marker (val",
        "@Marker(var",
        "@Marker (>() -> Unit)",
    ])
    func typeAnnotationLeavesOpeningParenForTypeParser(_ source: String) throws {
        let parsed = try parseAnnotation(source, typeContext: true)
        #expect(parsed.nextIndex == 2)
        #expect(parsed.annotation.constructionTokens?.count == 1)
        #expect(parsed.annotation.arguments.isEmpty)
    }

    @Test(arguments: [
        ("@Marker((Int) -> Int)", "?"),
        ("@Marker(value: Int)", " -> Unit"),
        ("@Marker (List<() -> Unit>)", " Int"),
        ("@Marker ({ value -> value })", " Int"),
        ("@Marker ([value -> value])", " Int"),
        (#"@Marker ("${value -> value}")"#, " Int"),
        ("@Marker (() -> Unit", ""),
        ("@Marker (", ""),
    ])
    func typeAnnotationConsumesArgumentListAndKeepsItsEnd(_ annotation: String, trailing: String) throws {
        let (tokens, interner, _) = lex(annotation + trailing)
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: Array(tokens.dropLast()), start: 0, interner: interner,
            allowUseSiteTarget: false, typeContext: true
        ))
        let constructionTokens = try #require(parsed.annotation.constructionTokens)
        #expect(constructionTokens.dropFirst().first?.kind == .symbol(.lParen))
        #expect(parsed.nextIndex == tokens.count - lex(trailing).tokens.count)
        #expect(parsed.nextIndex == 1 + constructionTokens.count)
    }

    @Test(arguments: [
        ("@Marker (value: Int) -> Unit", 1),
        ("@Marker(val value: Int)", 1),
        ("@Marker (var value: Int)", 1),
        ("@Marker ((Int) -> Int)?", 1),
    ])
    func declarationAnnotationConsumesTheSameGroup(_ source: String, argumentCount: Int) throws {
        let parsed = try parseAnnotation(source, typeContext: false)
        #expect(parsed.nextIndex > 2)
        #expect(parsed.annotation.arguments.count == argumentCount)
    }

    @Test
    func typeAnnotationCarriesDepthAndLookaheadAcrossBatches() throws {
        let parameters = Array(repeating: "Int", count: 32).joined(separator: ", ")
        let trailingArrow = try parseAnnotation("@Marker (\(parameters)) -> Unit", typeContext: true)
        #expect(trailingArrow.nextIndex == 2)

        let enclosedArrow = try parseAnnotation("@Marker (() -> \(parameters)) Int", typeContext: true)
        #expect(enclosedArrow.nextIndex == 2)

        let withTypeArgument = "@Marker (List<\(parameters), () -> Unit>) Int"
        let shieldedArrow = try parseAnnotation(withTypeArgument, typeContext: true)
        #expect(shieldedArrow.nextIndex == lex(withTypeArgument).tokens.count - 2)

        let incomplete = try parseAnnotation("@Marker (() -> \(parameters)", typeContext: true)
        #expect(incomplete.annotation.constructionTokens?.last?.kind == .eof)
        #expect(incomplete.nextIndex > 64)
    }

    private func parseAnnotation(
        _ source: String, typeContext: Bool
    ) throws -> AnnotationParsingSupport.ParsedAnnotation {
        let (tokens, interner, diagnostics) = lex(source)
        #expect(!diagnostics.hasError)
        return try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: false, typeContext: typeContext
        ))
    }
}
