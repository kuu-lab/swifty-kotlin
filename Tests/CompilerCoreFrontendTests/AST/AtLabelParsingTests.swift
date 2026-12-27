@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct AtLabelParsingTests {
    @Test(arguments: [
        ("break@outer", "break", "outer"),
        ("continue@context", "continue", "context"),
        ("return@outer 1", "return", "outer"),
        ("this@outer", "this", "outer"),
        ("super<Base>@outer", "super", "outer"),
    ])
    func primaryExpressionsKeepLabelAndFullRange(
        _ source: String, _ kind: String, _ label: String
    ) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let tokens = lexed.tokens.dropLast()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let id = try #require(parser.parsePrimary())
        let expression = try #require(arena.expr(id))
        let name: InternedString?
        switch expression {
        case let .breakExpr(value, _): name = value; #expect(kind == "break")
        case let .continueExpr(value, _): name = value; #expect(kind == "continue")
        case let .returnExpr(value, target, _):
            name = target
            #expect(kind == "return")
            #expect(value != nil)
        case let .thisRef(value, _): name = value; #expect(kind == "this")
        case let .superRef(qualifier, value, _):
            name = value
            #expect(kind == "super")
            #expect(qualifier == lexed.interner.intern("Base"))
        default:
            Issue.record("Expected a labeled primary expression")
            return
        }
        #expect(name == lexed.interner.intern(label))
        #expect(parser.index == tokens.endIndex)
        let first = try #require(tokens.first)
        let last = try #require(tokens.last)
        #expect(arena.exprRange(id) == SourceRange(start: first.range.start, end: last.range.end))
    }

    @Test(arguments: ["@", "@1", "outer", ""])
    func invalidAtLabelDoesNotConsumeTokens(_ source: String) {
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        let before = parser.index
        let label = parser.consumeAtLabel()
        #expect(label?.name == nil)
        #expect(parser.index == before)
    }
}
