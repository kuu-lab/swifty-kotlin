#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AnnotationHeadLeanTests {
    @Test(arguments: SoftKeyword.useSiteTargets.map(\.rawValue) + ["`field`"])
    func preservesUseSiteTargetAndConstructionRange(_ spelling: String) throws {
        let source = "prefix @\(spelling):pkg.`Nested`.private<Int>(1) suffix"
        let (tokens, interner, _) = lex(source)
        let start = 1
        let expectedTarget = spelling == "`field`" ? "field" : spelling
        let allowed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: start, interner: interner, allowUseSiteTarget: true
        ))
        let rejected = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: start, interner: interner, allowUseSiteTarget: false
        ))

        #expect(allowed.annotation.name == "pkg.Nested.private")
        #expect(allowed.annotation.arguments == ["1"])
        #expect(allowed.annotation.useSiteTarget == expectedTarget)
        #expect(allowed.invalidUseSiteTargetRange == nil)
        #expect(allowed.nextIndex == tokens.count - 2)
        #expect(allowed.annotation.constructionTokens == Array(tokens[(start + 3)..<allowed.nextIndex]))
        #expect(rejected.annotation.name == allowed.annotation.name)
        #expect(rejected.annotation.arguments == allowed.annotation.arguments)
        #expect(rejected.annotation.useSiteTarget == nil)
        #expect(rejected.invalidUseSiteTargetRange == tokens[start + 1].range)
        #expect(rejected.nextIndex == allowed.nextIndex)
        #expect(rejected.annotation.constructionTokens == allowed.annotation.constructionTokens)
    }

    @Test(arguments: [
        ("@context:Ignored", "context", 2),
        ("@unknown:Ignored", "unknown", 2),
        ("@field.Name.", "field.Name", 4),
        ("@pkg.(1)", "pkg", 2),
        ("@pkg.`contains.dot`.get", "pkg.contains.dot.get", 6),
    ] as [(String, String, Int)])
    func stopsBeforeUnrecognizedQualification(_ source: String, _ name: String, _ end: Int) throws {
        let (tokens, interner, _) = lex(source)
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: false
        ))

        #expect(parsed.annotation.name == name)
        #expect(parsed.nextIndex == end)
        #expect(parsed.annotation.constructionTokens == Array(tokens[1..<end]))
        #expect(parsed.annotation.useSiteTarget == nil)
        #expect(parsed.invalidUseSiteTargetRange == nil)
    }

    @Test(arguments: ["", "Name", "@", "@field:", "@get:.", "@42"])
    func rejectsMissingAnnotationName(_ source: String) {
        let (tokens, interner, _) = lex(source)
        #expect(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: false
        ) == nil)
    }

    @Test
    func typeUseSiteDiagnosticHighlightsTheTargetToken() throws {
        let lexed = lex("@First @receiver:pkg.Second Int")
        let arena = ASTArena()
        let result = try #require(TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena,
            options: .declaration, diagnostics: lexed.diagnostics
        ))
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first)
        #expect(lexed.diagnostics.diagnostics.count == 1)
        #expect(diagnostic.code == "KSWIFTK-PARSE-TYPE-ANNOTATION")
        #expect(diagnostic.primaryRange == lexed.tokens[3].range)
        #expect(result.consumed == lexed.tokens.count - 1)
        guard case let .annotated(_, annotations) = arena.typeRef(result.ref) else {
            Issue.record("Expected an annotated type")
            return
        }
        #expect(annotations.map(\.name) == ["First", "pkg.Second"])
    }
}
#endif
