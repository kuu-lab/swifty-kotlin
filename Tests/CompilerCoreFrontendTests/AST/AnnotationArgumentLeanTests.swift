@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AnnotationArgumentLeanTests {
    @Test(arguments: [
        (#"@Marker("" + "a+b" + "") class Subject"#, [#""\u0061\u002b\u0062""#]),
        (#"@Marker(`message` = $$"a$x" + $$$"""b\q""") class Subject"#,
         [#"message="\u0061\u0024\u0078\u0062\u005c\u0071""#]),
        ("@Marker(\"\"\"A\r\nB\r\"\"\" + \"C\\t\") class Subject",
         [#""\u0041\u000a\u0042\u000a\u0043\u0009""#]),
        (#"@Marker(message = "\uD800" + "\uDC00" + "\uDFFF") class Subject"#,
         [#"message="\ud800\udc00\udfff""#]),
        (#"@Marker("a" +, $$"value $$name" + "!", ("b" + "c")) class Subject"#,
         [#""a"+"#, #"$$"value $$name"+"!""#, #"("b"+"c")"#]),
        (#"@Marker(, ], }, discarded < 1, last, ) class Subject"#,
         ["]", "}", "discarded<1", "last"]),
        ("@Marker([incomplete, second) class Subject", ["[incomplete,second"]),
    ])
    func annotationArgumentsAndClosingPosition(source: String, expected: [String]) throws {
        let (tokens, interner, diagnostics) = lex(source)
        #expect(!diagnostics.hasError)
        try checkAnnotation(tokens, interner: interner, arguments: expected)
    }

    @Test
    func nestedRangesAndSeparatorsAcrossChunks() throws {
        let nested = Array(repeating: "call([a,b],{a,b->a})", count: 11).joined(separator: ",")
        let first = "nested=outer(\(nested))"
        let arguments = [first] + (0 ..< 40).map { "value\($0)" }
        let (tokens, interner, diagnostics) = lex("@Marker(\(arguments.joined(separator: ", ")),,) class Subject")
        #expect(!diagnostics.hasError)
        try checkAnnotation(tokens, interner: interner, arguments: arguments)
    }

    @Test(arguments: [
        (#"@Marker("x" + "y", pending"#, [#""\u0078\u0079""#]),
        ("@Marker(pending", []),
        ("@Marker(", []),
    ])
    func unterminatedArgumentsConsumeInputAndKeepOnlyCompletedRanges(source: String, expected: [String]) throws {
        let (tokens, interner, _) = lex(source)
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        #expect(parsed.nextIndex == tokens.endIndex)
        #expect(parsed.annotation.arguments == expected)
        #expect(parsed.annotation.constructionTokens == Array(tokens.dropFirst()))
    }

    @Test
    func mismatchedMultiDollarQuotesPreserveLiteralTokenText() throws {
        let (original, interner, diagnostics) = lex(#"@Marker($$"left" + "right", tail) class Subject"#)
        #expect(!diagnostics.hasError)
        var tokens = original
        let quote = try #require(tokens.lastIndex { $0.kind == .multiDollarStringQuote(dollarCount: 2) })
        tokens[quote] = Token(kind: .multiDollarStringQuote(dollarCount: 3), range: tokens[quote].range)
        try checkAnnotation(tokens, interner: interner, arguments: [#"$$"left"+"right""#, "tail"])
    }

    @Test
    func missingTokensPreserveArgumentTextAndClosingPosition() throws {
        let (original, interner, _) = lex(#"@Marker("left" + "right", tail) class Subject"#)
        var tokens = original
        let plus = try #require(tokens.firstIndex { $0.kind == .symbol(.plus) })
        tokens[plus] = Token(kind: .missing(expected: .symbol(.plus)), range: tokens[plus].range)
        let missingText = "<missing:\(TokenKind.symbol(.plus))>"
        try checkAnnotation(tokens, interner: interner, arguments: ["\"left\"\(missingText)\"right\"", "tail"])
    }

    private func checkAnnotation(_ tokens: [Token], interner: StringInterner, arguments: [String]) throws {
        let next = try #require(tokens.firstIndex { $0.kind == .keyword(.class) })
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        #expect(parsed.nextIndex == next)
        #expect(parsed.annotation.arguments == arguments)
        #expect(parsed.annotation.constructionTokens == Array(tokens[1 ..< next]))
    }
}
