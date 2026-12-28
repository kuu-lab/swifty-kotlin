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

#if canImport(Testing)
@Suite
struct RawStringLineEndingNormalizationTests {
    private func parseExpression(_ source: String) throws
        -> (expr: ExprID, arena: ASTArena, interner: StringInterner)
    {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )
        let expr = try #require(parser.parse())
        return (expr, arena, lexed.interner)
    }

    @Test
    func rawStringCRLFNormalizesToLF() throws {
        let (expr, arena, interner) = try parseExpression("\"\"\"line1\r\nline2\"\"\"")
        guard case let .stringLiteral(id, _) = arena.expr(expr) else {
            Issue.record("Expected .stringLiteral")
            return
        }
        let value = interner.resolve(id)
        #expect(value == "line1\nline2")
    }

    @Test
    func rawStringCRNormalizesToLF() throws {
        let (expr, arena, interner) = try parseExpression("\"\"\"line1\rline2\"\"\"")
        guard case let .stringLiteral(id, _) = arena.expr(expr) else {
            Issue.record("Expected .stringLiteral")
            return
        }
        let value = interner.resolve(id)
        #expect(value == "line1\nline2")
    }

    @Test
    func rawStringLFUnchanged() throws {
        let (expr, arena, interner) = try parseExpression("\"\"\"line1\nline2\"\"\"")
        guard case let .stringLiteral(id, _) = arena.expr(expr) else {
            Issue.record("Expected .stringLiteral")
            return
        }
        let value = interner.resolve(id)
        #expect(value == "line1\nline2")
    }

    @Test
    func rawStringMixedLineEndings() throws {
        let (expr, arena, interner) = try parseExpression("\"\"\"a\r\nb\rc\nd\"\"\"")
        guard case let .stringLiteral(id, _) = arena.expr(expr) else {
            Issue.record("Expected .stringLiteral")
            return
        }
        let value = interner.resolve(id)
        #expect(value == "a\nb\nc\nd")
    }

    @Test
    func rawStringNormalizationPreservesOtherUTF8Bytes() throws {
        let content = "漢\r\n👩‍💻e\u{301}\u{0085}\u{2028}\u{2029}\0\r\r\n終"
        let (expr, arena, interner) = try parseExpression("\"\"\"\(content)\"\"\"")
        guard case let .stringLiteral(id, _) = arena.expr(expr) else {
            Issue.record("Expected .stringLiteral")
            return
        }
        let expected = "漢\n👩‍💻e\u{301}\u{0085}\u{2028}\u{2029}\0\n\n終"
        #expect(interner.resolve(id).utf8.elementsEqual(expected.utf8))
    }

    @Test
    func annotationConcatenationNormalizesRawStringCRLF() throws {
        let (tokens, interner, diagnostics) = lex("@Marker(\"\"\"漢\r\n字\"\"\" + \"\\r\") class Subject")
        #expect(!diagnostics.hasError)
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        let argument = try #require(parsed.annotation.arguments.first)
        let literal = try #require(extractKotlinStringLiteralContent(argument))
        #expect(decodeKotlinStringEscapes(literal.content) == "漢\n字\r")
    }

    @Test
    func rawStringTemplateCRLFNormalizes() throws {
        let source = "\"\"\"line1\r\n${x}\r\nline3\"\"\""
        let (expr, arena, interner) = try parseExpression(source)
        guard case let .stringTemplate(parts, _) = arena.expr(expr) else {
            Issue.record("Expected .stringTemplate")
            return
        }
        guard case let .literal(firstID) = parts[0] else {
            Issue.record("Expected first part to be literal")
            return
        }
        let firstValue = interner.resolve(firstID)
        #expect(firstValue == "line1\n")
    }

    @Test
    func regularStringEscapeNotAffected() throws {
        let (expr, arena, interner) = try parseExpression("\"a\\r\\nb\"")
        guard case let .stringLiteral(id, _) = arena.expr(expr) else {
            Issue.record("Expected .stringLiteral")
            return
        }
        let value = interner.resolve(id)
        #expect(value == "a\r\nb")
    }

    @Test
    func multiDollarRawStringCRLFNormalizes() throws {
        let (expr, arena, interner) = try parseExpression("$$\"\"\"line1\r\nline2\"\"\"")
        guard case let .stringLiteral(id, _) = arena.expr(expr) else {
            Issue.record("Expected .stringLiteral")
            return
        }
        let value = interner.resolve(id)
        #expect(value == "line1\nline2")
    }
}
#endif

#if canImport(Testing)
struct ThisTemplateParsingTests {
    @Test(arguments: [#""$this""#, #""""$this""""#, #""${this}""#])
    func thisInterpolationIsAReceiverExpression(source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics)
        let id = try #require(parser.parse())
        guard case let .stringTemplate(parts, _) = arena.expr(id), let part = parts.first,
              case let .expression(receiver) = part, case .thisRef(label: nil, _) = arena.expr(receiver) else {
            Issue.record("Expected receiver interpolation, not an unresolved local named this.")
            return
        }
        #expect(!lexed.diagnostics.hasError)
    }
}

@Suite
struct EmptyStringTemplateParsingTests {
    @Test(arguments: [#""${}""#, #""${ }""#, "\"\"\"${}\"\"\"", #""${"${}"}""#])
    func emptyTemplateExpressionIsRejected(_ source: String) {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )

        _ = parser.parse()
        #expect(lexed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0004" })
    }

    @Test(arguments: [#""$""#, #""$x""#, #""${x}""#, #""a${x}b""#])
    func nonEmptyTemplateFormsStayAccepted(_ source: String) {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parse() != nil)
        #expect(!lexed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0004" })
    }
}
#endif

#if canImport(Testing)
import Foundation

@Suite
struct IntegerLiteralASTTests {
    @Test(arguments: ["2147483648", "0X8000_0000", "0b10000000000000000000000000000000"])
    func prefixMinusStillFoldsIntMinimum(_ magnitude: String) throws {
        let lexed = lex("anchor -\(magnitude); tail")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropFirst(), interner: lexed.interner, astArena: arena,
            diagnostics: lexed.diagnostics
        )
        let id = try #require(parser.parse())
        let range = SourceRange(start: lexed.tokens[1].range.start, end: lexed.tokens[2].range.end)
        #expect(arena.expr(id) == .intLiteral(Int64(Int32.min), range))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(parser.index == 3)
        #expect(parser.current() == lexed.tokens[3])
    }

    @Test
    func adjacentNegativeLiteralKeepsItsUnaryNode() throws {
        let lexed = lex("-2147483649; tail")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let id = try #require(parser.parse())
        guard case let .unaryExpr(.unaryMinus, operand, _) = arena.expr(id) else {
            Issue.record("Expected a unary minus expression")
            return
        }
        #expect(arena.expr(operand) == .longLiteral(2147483649, lexed.tokens[1].range))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(parser.index == 2)
        #expect(parser.current() == lexed.tokens[2])
    }
}
#endif

#if canImport(Testing)
@Suite
struct TrailingDotNumericLiteralTests {
    private func parseDiagnosticCodes(_ source: String) -> [String] {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        return lexed.diagnostics.diagnostics.map(\.code)
    }

    @Test(arguments: ["println(1.)", "1.", "x."])
    func rejectsDotWithoutMember(_ source: String) {
        #expect(parseDiagnosticCodes(source).contains("KSWIFTK-PARSE-0023"))
    }

    @Test(arguments: ["println(.5)", "1.5", "1.toString()", "x.y"])
    func acceptsValidForms(_ source: String) {
        #expect(!parseDiagnosticCodes(source).contains("KSWIFTK-PARSE-0023"))
    }
}
#endif
