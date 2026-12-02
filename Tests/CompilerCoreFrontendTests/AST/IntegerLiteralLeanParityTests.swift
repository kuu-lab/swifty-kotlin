#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct IntegerLiteralLeanParityTests {
    @Test(arguments: [
        "0", "2__147_483_647", "2147483648", "0X8000_0000", "0B1001",
        "1L", "0b1l", "0x1uL", "0B1ul", "4294967295u", "4294967296U",
        "9223372036854775807", "9223372036854775808", "9223372036854775808L",
        "0xFFFF_FFFF_FFFF_FFFF", "18446744073709551616", "18446744073709551616L",
        "18446744073709551615UL", "0xFFFF_FFFF_FFFF_FFFFU", "18446744073709551616u",
        "0x1_0000_0000_0000_0000uL", "0x_", "0b", "0B_UL", "0b2",
        "0o17", "1.2e-3L", "1.5U", "1e+U", "1..2",
        String(repeating: "9", count: 512)
    ])
    func lexerTokensMatchLegacyAST(_ spelling: String) throws {
        let lexed = lex("anchor \(spelling); tail")
        try comparePrimary(lexed.tokens.dropFirst(), with: lexed.interner, diagnostics: lexed.diagnostics)
    }

    @Test(arguments: [
        TokenKind.intLiteral("-2147483648"), .intLiteral("-2147483649"),
        .longLiteral("-0X8000_0000_0000_0000L"), .longLiteral("-9223372036854775809L"),
        .longLiteral("-18446744073709551616L"), .longLiteral("-0"), .ulongLiteral("")
    ])
    func signedAndEmptyTokenPayloadsMatchLegacyAST(_ kind: TokenKind) throws {
        let lexed = lex("anchor 0; tail")
        var tokens = lexed.tokens
        tokens[1] = Token(kind: kind, range: tokens[1].range)
        try comparePrimary(tokens.dropFirst(), with: lexed.interner, diagnostics: lexed.diagnostics)
    }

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

    private func comparePrimary(
        _ tokens: ArraySlice<Token>, with interner: StringInterner, diagnostics: DiagnosticEngine
    ) throws {
        let token = try #require(tokens.first)
        let expected = try #require(legacyPrimary(token))
        let lexerDiagnosticCount = diagnostics.diagnostics.count
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: interner, astArena: arena, diagnostics: diagnostics
        )
        let result = parser.parsePrimary().flatMap { arena.expr($0) }
        #expect(result == expected.expr)
        #expect(Array(diagnostics.diagnostics.dropFirst(lexerDiagnosticCount)) == expected.diagnostics)
        let next = tokens.index(after: tokens.startIndex)
        #expect(parser.index == next)
        #expect(parser.current() == tokens[next])
    }

    private func legacyPrimary(_ token: Token) -> (expr: Expr?, diagnostics: [Diagnostic])? {
        let text: String
        let unsigned: Bool
        let forceLong: Bool
        switch token.kind {
        case let .intLiteral(value): (text, unsigned, forceLong) = (value, false, false)
        case let .longLiteral(value): (text, unsigned, forceLong) = (value, false, true)
        case let .uintLiteral(value): (text, unsigned, forceLong) = (value, true, false)
        case let .ulongLiteral(value): (text, unsigned, forceLong) = (value, true, true)
        default: return nil
        }

        let range = token.range
        var spelling = text.replacingOccurrences(of: "_", with: "")
        let negative = !unsigned && spelling.hasPrefix("-")
        if negative { spelling.removeFirst() }
        if unsigned {
            if spelling.uppercased().hasSuffix("UL") {
                spelling = String(spelling.dropLast(2))
            } else if spelling.last == "u" || spelling.last == "U" {
                spelling.removeLast()
            }
        } else if spelling.last == "l" || spelling.last == "L" {
            spelling.removeLast()
        }

        let lower = spelling.lowercased()
        let magnitude: UInt64? = if lower.hasPrefix("0x") {
            UInt64(spelling.dropFirst(2).filter(\.isHexDigit), radix: 16)
        } else if lower.hasPrefix("0b") {
            UInt64(spelling.dropFirst(2).filter { $0 == "0" || $0 == "1" }, radix: 2)
        } else {
            UInt64(spelling.filter(\.isNumber), radix: 10)
        }
        func error(_ code: String, _ message: String) -> [Diagnostic] {
            [Diagnostic(severity: .error, code: code, message: message, primaryRange: range, secondaryRanges: [])]
        }

        if unsigned {
            guard let magnitude else {
                return (nil, error("KSWIFTK-LEX-0003", "Invalid unsigned literal format or overflow."))
            }
            return (forceLong || magnitude > UInt32.max ? .ulongLiteral(magnitude, range) : .uintLiteral(magnitude, range), [])
        }

        let fallback: Expr = forceLong ? .longLiteral(0, range) : .intLiteral(0, range)
        guard let magnitude else {
            return (fallback, error("KSWIFTK-LEX-0002", "Invalid signed literal format or overflow."))
        }
        let value: Int64
        if negative && magnitude == 1 << 63 {
            value = .min
        } else if let positiveValue = Int64(exactly: magnitude) {
            value = negative ? -positiveValue : positiveValue
        } else {
            return (fallback, error("KSWIFTK-LEX-0002", "Signed literal overflow."))
        }
        let expr: Expr = forceLong || Int32(exactly: value) == nil ? .longLiteral(value, range) : .intLiteral(value, range)
        return (expr, [])
    }
}
#endif
