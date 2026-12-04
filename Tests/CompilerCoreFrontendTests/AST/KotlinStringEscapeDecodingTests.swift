@testable import CompilerCore
@testable import CompilerTestSupport
import RuntimeABI
import Testing

@Suite
struct KotlinStringEscapeDecodingTests {
    private static let legacyCases: [(String, String)] = [
        (#"\n\t\r\"\'\\\$\b"#, "\n\t\r\"'\\$\u{08}"),
        (#"\u0000\u00aF\uFfFf"#, "\0\u{AF}\u{FFFF}"),
        (#"\u+041\u-000\u-001"#, "A\0" + #"\u-001"#),
        ("end\\", "end\\"),
        (#"\q\u12\u12xz\n"#, "q" + #"\u12\u12xz"# + "\n"),
        (#"\u1\t2"#, #"\u1"# + "\t2"),
        (#"\\u0041\u005cn"#, #"\u0041\n"#),
        ("\\\u{0301}n", "\\\u{0301}n"),
        ("\\n\u{0301}\\e\u{0301}\\👩‍💻", "n\u{0301}e\u{0301}👩‍💻"),
        ("\\u0\u{0301}041\\u００４１\\\r\n", "\\u0\u{0301}041\\u００４１\r\n"),
    ]

    @Test(arguments: legacyCases)
    func matchesLegacyUTF8(input: String, expected: String) {
        #expect(decodeKotlinStringEscapes(input).utf8.elementsEqual(expected.utf8))
    }

    @Test
    func pairsOnlyAdjacentHighAndLowEscapes() {
        let input = #"\uD800\uDC00\uDBFF\uDFFF\uDC00\uD800\uD800\uDFFF\uDBFF\u12\n"# + "\u{E800}"
        let decoded = decodeKotlinStringEscapes(input)
        let expected = "\u{10000}\u{10FFFF}"
            + KotlinStringSurrogateEncoding.fromUTF16CodeUnits([0xDC00, 0xD800])
            + "\u{103FF}"
            + KotlinStringSurrogateEncoding.fromUTF16CodeUnits([0xDBFF])
            + "\\u12\n\u{E800}\u{E800}"
        #expect(decoded.utf8.elementsEqual(expected.utf8))
    }

    @Test
    func decodesLiteralAndTemplateSegmentsThroughAST() throws {
        let literal = #""\uD800\uDC00\n\uE800\uDFFF""#
        let expectedLiteral = "\u{10000}\n" + KotlinStringSurrogateEncoding.fromUTF16CodeUnits([0xE800, 0xDFFF])
        let template = #""\u0041${name}\t\uDBFF\uDFFF""#
        for (source, expected) in [(literal, [expectedLiteral]), (template, ["A", "\t\u{10FFFF}"])] {
            let lexed = lex(source)
            let arena = ASTArena()
            let parser = BuildASTPhase.ExpressionParser(
                tokens: lexed.tokens.dropLast(),
                interner: lexed.interner,
                astArena: arena,
                diagnostics: lexed.diagnostics
            )
            let expression = try #require(parser.parse())
            #expect(!lexed.diagnostics.hasError)
            let segments: [InternedString]
            switch arena.expr(expression) {
            case let .stringLiteral(id, _):
                segments = [id]
            case let .stringTemplate(parts, _):
                segments = parts.compactMap { part in
                    guard case let .literal(id) = part else { return nil }
                    return id
                }
            default:
                Issue.record("Expected a string expression")
                return
            }
            #expect(segments.map { Array(lexed.interner.resolve($0).utf8) } == expected.map { Array($0.utf8) })
        }
    }

    @Test
    func foldsEscapedAnnotationOperands() throws {
        let (tokens, interner, diagnostics) = lex(#"@Marker(message = "\uD800" + "\uDC00\n\uE800" + "\uDFFF") class Subject"#)
        #expect(!diagnostics.hasError)
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        let argument = try #require(parsed.annotation.arguments.first)
        let value = SemaAnnotationArgument.value(argument, parameterName: "message")
        let literal = try #require(extractKotlinStringLiteralContent(value))
        let decoded = decodeKotlinStringEscapes(literal.content)
        #expect(KotlinStringSurrogateEncoding.utf16CodeUnits(decoded) == [0xD800, 0xDC00, 0x000A, 0xE800, 0xDFFF])
    }
}
