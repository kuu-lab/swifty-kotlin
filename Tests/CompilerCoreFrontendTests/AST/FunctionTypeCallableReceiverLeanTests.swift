#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct FunctionTypeCallableReceiverLeanTests {
    private func scan(_ kinds: [TokenKind]) throws -> LeanParser.FunctionTypeCallableReceiverScan {
        try #require(LeanParser.functionTypeCallableReceiverScan(tokenKinds: kinds))
    }

    @Test
    func bridgeAcceptsPlainAndNullableFunctionTypeReceivers() throws {
        let plain = try scan([
            .symbol(.lParen), .symbol(.arrow), .symbol(.rParen), .symbol(.doubleColon),
        ])
        #expect(plain.matched)
        #expect(plain.closeIndex == 2)

        let nullable = try scan([
            .symbol(.lParen), .symbol(.arrow), .symbol(.rParen), .symbol(.question), .symbol(.doubleColon),
        ])
        #expect(nullable.matched)
        #expect(nullable.closeIndex == 2)
    }

    @Test
    func bridgeRejectsMissingArrowOrCallableReferenceSeparator() throws {
        #expect(try !scan([
            .symbol(.lParen), .symbol(.rParen), .symbol(.doubleColon),
        ]).matched)
        #expect(try !scan([
            .symbol(.lParen), .symbol(.arrow), .symbol(.rParen),
        ]).matched)
        #expect(try !scan([
            .symbol(.lParen), .symbol(.arrow), .symbol(.rParen), .symbol(.plus),
        ]).matched)
    }

    @Test
    func bridgeSuppressesArrowsInsideTypeArgumentsAndBraces() throws {
        #expect(try !scan([
            .symbol(.lParen), .symbol(.lessThan), .symbol(.arrow), .symbol(.greaterThan),
            .symbol(.rParen), .symbol(.doubleColon),
        ]).matched)
        #expect(try !scan([
            .symbol(.lParen), .symbol(.lBrace), .symbol(.arrow), .symbol(.rBrace),
            .symbol(.rParen), .symbol(.doubleColon),
        ]).matched)

        let nestedTypeArgument = try scan([
            .symbol(.lParen), .symbol(.lessThan), .symbol(.arrow), .symbol(.greaterThan),
            .symbol(.arrow), .symbol(.rParen), .symbol(.doubleColon),
        ])
        #expect(nestedTypeArgument.matched)
        #expect(nestedTypeArgument.closeIndex == 5)
    }

    @Test
    func bridgeTracksNestedParenthesesAndEOF() throws {
        let nested = try scan([
            .symbol(.lParen), .symbol(.lParen), .identifier(InternedString(rawValue: 1)),
            .symbol(.rParen), .symbol(.arrow), .symbol(.rParen), .symbol(.doubleColon),
        ])
        #expect(nested.matched)
        #expect(nested.closeIndex == 5)

        let unterminated = try scan([.symbol(.lParen), .symbol(.arrow)])
        #expect(!unterminated.matched)
        #expect(unterminated.closeIndex == 2)
        #expect(try !scan([]).matched)
        #expect(try !scan([.symbol(.arrow), .symbol(.rParen), .symbol(.doubleColon)]).matched)
    }

    private func parseExpression(_ source: String) throws -> (
        arena: ASTArena, expr: ExprID, parser: BuildASTPhase.ExpressionParser, diagnosticsCount: Int
    ) {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let expr = try #require(parser.parse())
        return (arena, expr, parser, lexed.diagnostics.diagnostics.count)
    }

    @Test
    func functionTypeCallableReferenceKeepsReceiverTypeAST() throws {
        let (arena, expr, parser, diagnosticsCount) = try parseExpression("(Int.() -> String)::baz")
        guard case let .callableRef(receiver, member, _) = arena.expr(expr) else {
            Issue.record("Expected a callable reference")
            return
        }
        #expect(receiver == nil)
        let typeRef = try #require(arena.callableRefReceiverTypeRef(for: expr))
        guard case .functionType = arena.typeRef(typeRef) else {
            Issue.record("Expected a function type receiver")
            return
        }
        #expect(parser.current() == nil)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func rejectedLookaheadFallsBackToParenthesizedValueReceiver() throws {
        let (arena, expr, parser, diagnosticsCount) = try parseExpression("(box)::echo")
        guard case let .callableRef(receiver, _, _) = arena.expr(expr) else {
            Issue.record("Expected a callable reference")
            return
        }
        #expect(receiver != nil)
        #expect(arena.callableRefReceiverTypeRef(for: expr) == nil)
        #expect(parser.current() == nil)
        #expect(diagnosticsCount == 0)
    }
}
#endif
