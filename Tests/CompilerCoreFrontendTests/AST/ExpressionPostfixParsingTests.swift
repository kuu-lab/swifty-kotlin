@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct ASTExpressionParsingTests {
    @Test
    func precedenceAndElvisAssociativityShapeASTs() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun multiplicationWins() = 1 + 2 * 3
        fun elvisChainsRight() = a ?: b ?: c
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let multiplication = try #require(topLevelFunction(named: "multiplicationWins", in: ast, interner: ctx.interner))
        guard case let .expr(multiplicationBody, _) = multiplication.body,
              case let .binary(.add, _, multiplicationRHS, _) = ast.arena.expr(multiplicationBody),
              case let .binary(.multiply, _, _, _) = ast.arena.expr(multiplicationRHS)
        else {
            Issue.record("Expected `*` to bind inside the right operand of `+`")
            return
        }

        let elvis = try #require(topLevelFunction(named: "elvisChainsRight", in: ast, interner: ctx.interner))
        guard case let .expr(elvisBody, _) = elvis.body,
              case let .binary(.elvis, _, elvisRHS, _) = ast.arena.expr(elvisBody),
              case let .binary(.elvis, _, _, _) = ast.arena.expr(elvisRHS)
        else {
            Issue.record("Expected Elvis chaining to remain right associative")
            return
        }
    }

    @Test
    func modifierKeywordRemainsAvailableAsInfixRHS() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test() = 0 or value
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case let .memberCall(_, callee, _, args, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected the modifier-like identifier to remain a valid infix RHS")
            return
        }
        #expect(ctx.interner.resolve(callee) == "or")
        #expect(args.count == 1)
    }

    @Test
    func indexedAccessParsesSingleAndMultipleIndices() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun single() = values[1]
        fun multiple() = values[row, column]
        fun trailingComma() = values[row,]
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        for (name, count) in [("single", 1), ("multiple", 2), ("trailingComma", 1)] {
            let function = try #require(topLevelFunction(named: name, in: ast, interner: ctx.interner))
            guard case let .expr(body, _) = function.body,
                  case let .indexedAccess(_, indices, _) = ast.arena.expr(body)
            else {
                Issue.record("Expected indexed access for \(name)")
                continue
            }
            #expect(indices.count == count, Comment(rawValue: name))
        }
    }
}

#if canImport(Testing)
@Suite
struct PostfixExpressionParsingTests {

    @Test
    func suffixStartPredicateAcceptsOnlySupportedTokens() {
        let lexed = lex("x")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: [], interner: lexed.interner,
            astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        #expect(parser.isPostfixSuffixStart(.symbol(.lParen)))
        #expect(parser.isPostfixSuffixStart(.symbol(.lBrace)))
        #expect(parser.isPostfixSuffixStart(.symbol(.lBracket)))
        #expect(parser.isPostfixSuffixStart(.symbol(.plusPlus)))
        #expect(parser.isPostfixSuffixStart(.symbol(.minusMinus)))
        #expect(parser.isPostfixSuffixStart(.symbol(.bangBang)))
        #expect(parser.isPostfixSuffixStart(.symbol(.doubleColon)))
        #expect(parser.isPostfixSuffixStart(.symbol(.dot)))
        #expect(parser.isPostfixSuffixStart(.symbol(.questionDot)))
        #expect(parser.isPostfixSuffixStart(.symbol(.lessThan)))
        #expect(!parser.isPostfixSuffixStart(.symbol(.question)))
        #expect(!parser.isPostfixSuffixStart(.symbol(.semicolon)))
        #expect(!parser.isPostfixSuffixStart(.symbol(.at)))
        #expect(!parser.isPostfixSuffixStart(lexed.tokens[0].kind))
        #expect(!parser.isPostfixSuffixStart(.eof))
    }

    private func parseExpression(_ source: String) throws -> (arena: ASTArena, expr: ExprID, diagnosticsCount: Int) {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let expr = try #require(parser.parse())
        #expect(parser.current() == nil)
        return (arena, expr, lexed.diagnostics.diagnostics.count)
    }

    @Test
    func invocationDispatchBuildsCallAST() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo(1)")
        guard case let .call(_, typeArgs, args, _) = arena.expr(expr) else {
            Issue.record("Expected a call expression")
            return
        }
        #expect(typeArgs.isEmpty)
        #expect(args.count == 1)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func indexedDispatchBuildsIndexedAccessAST() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo[1]")
        guard case let .indexedAccess(_, indices, _) = arena.expr(expr) else {
            Issue.record("Expected an indexed access")
            return
        }
        #expect(indices.count == 1)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func memberAndSafeMemberDispatchBuildMemberASTs() throws {
        let (memberArena, memberExpr, memberDiagnostics) = try parseExpression("foo.bar")
        guard case .memberCall = memberArena.expr(memberExpr) else {
            Issue.record("Expected a member access")
            return
        }
        #expect(memberDiagnostics == 0)

        let (safeArena, safeExpr, safeDiagnostics) = try parseExpression("foo?.bar")
        guard case .safeMemberCall = safeArena.expr(safeExpr) else {
            Issue.record("Expected a safe member access")
            return
        }
        #expect(safeDiagnostics == 0)
    }

    @Test
    func typeArgumentCandidateStillBuildsExplicitCallAST() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo<Int>(1)")
        guard case let .call(_, typeArgs, args, _) = arena.expr(expr) else {
            Issue.record("Expected an explicitly typed call")
            return
        }
        #expect(typeArgs.count == 1)
        #expect(args.count == 1)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func trailingAndLabeledTrailingLambdaDispatchBuildCallASTs() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo { 1 }")
        guard case let .call(_, _, args, _) = arena.expr(expr) else {
            Issue.record("Expected a trailing-lambda call")
            return
        }
        #expect(args.count == 1)
        #expect(args.first?.isTrailingLambda == true)
        #expect(diagnosticsCount == 0)

        let (labeledArena, labeledExpr, labeledDiagnostics) = try parseExpression("foo label@ { 1 }")
        guard case let .call(_, _, labeledArgs, _) = labeledArena.expr(labeledExpr) else {
            Issue.record("Expected a labeled trailing-lambda call")
            return
        }
        #expect(labeledArgs.count == 1)
        #expect(labeledArgs.first?.isTrailingLambda == true)
        #expect(labeledDiagnostics == 0)
    }

    @Test
    func nullableTypeReceiverAndCallableReferenceStillParse() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("Array<Int>?::class")
        guard case .callableRef = arena.expr(expr) else {
            Issue.record("Expected a nullable type callable reference")
            return
        }
        #expect(diagnosticsCount == 0)
    }
}
#endif
