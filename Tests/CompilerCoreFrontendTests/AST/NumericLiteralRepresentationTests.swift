#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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
