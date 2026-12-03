@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct PostfixDispatchLeanMigrationTests {
    @Test(arguments: [
        ("?", LeanPostfixDispatch.questionCallableReference),
        ("<", .typeArguments),
        ("(", .call),
        ("{ }", .trailingLambda),
        ("name@{ }", .labeledTrailingLambda),
        ("[", .indexedAccess),
        ("++", .increment),
        ("--", .decrement),
        ("!!", .nullAssert),
        ("::", .callableReference),
        (".", .memberAccess),
        ("?.", .safeMemberAccess),
        ("+", .stop),
        ("name@", .stop),
    ] as [(String, LeanPostfixDispatch)])
    func tokenStartsAreDispatchedLikeThePreviousSwitch(
        source: String, expected: LeanPostfixDispatch
    ) throws {
        let tokens = lex(source).tokens
        let dispatch = try #require(LeanParser.postfixDispatch(
            current: tokens[safe: 0], next: tokens[safe: 1], second: tokens[safe: 2],
            diagnostics: DiagnosticEngine()
        ))
        #expect(dispatch == expected, Comment(rawValue: source.debugDescription))
    }

    @Test
    func suffixStartMatchesPreviousTokenSet() {
        for kind: TokenKind in [
            .symbol(.lParen), .symbol(.lBrace), .symbol(.lBracket),
            .symbol(.plusPlus), .symbol(.minusMinus), .symbol(.bangBang),
            .symbol(.doubleColon), .symbol(.dot), .symbol(.questionDot),
            .symbol(.lessThan),
        ] {
            #expect(LeanParser.isPostfixSuffixStart(kind, diagnostics: nil))
        }
        for kind: TokenKind in [.symbol(.question), .symbol(.at), .eof] {
            #expect(!LeanParser.isPostfixSuffixStart(kind, diagnostics: nil))
        }
    }

    @Test
    func postfixOperationsUseTheLeanDispatchPath() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test() = foo<Int>(1)[0].bar?.baz!!
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(bodyExpression, _) = function.body else {
            Issue.record("Expected an expression-bodied function")
            return
        }
        guard case let .nullAssert(asserted, _) = ast.arena.expr(bodyExpression),
              case let .safeMemberCall(receiver, callee, _, _, _) = ast.arena.expr(asserted),
              case let .memberCall(indexed, member, _, _, _) = ast.arena.expr(receiver),
              case let .indexedAccess(call, indices, _) = ast.arena.expr(indexed),
              case let .call(_, typeArgs, args, _) = ast.arena.expr(call)
        else {
            Issue.record("Expected the postfix chain to contain index, member, safe member, and null assertion nodes")
            return
        }
        #expect(ctx.interner.resolve(member) == "bar")
        #expect(ctx.interner.resolve(callee) == "baz")
        #expect(indices.count == 1)
        #expect(typeArgs.count == 1)
        #expect(args.count == 1)
    }

    @Test
    func nonSuffixInfixOperatorStopsPostfixParsing() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test() = value + other
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(bodyExpression, _) = function.body,
              case let .binary(op, _, _, _) = ast.arena.expr(bodyExpression)
        else {
            Issue.record("Expected `+` to remain an infix operator rather than a postfix suffix")
            return
        }
        #expect(op == .add)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
