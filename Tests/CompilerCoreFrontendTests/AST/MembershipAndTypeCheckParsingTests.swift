@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct MembershipAndTypeCheckParsingTests {
    private func parse(_ source: String) throws -> (ASTArena, ExprID) {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena,
            diagnostics: lexed.diagnostics
        )
        let expression = try #require(parser.parse())
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        return (arena, expression)
    }

    private func membershipRHS(_ arena: ASTArena, _ expression: ExprID, negated: Bool) throws -> ExprID {
        switch arena.expr(expression) {
        case let .inExpr(_, rhs, _)?:
            #expect(!negated)
            return rhs
        case let .notInExpr(_, rhs, _)?:
            #expect(negated)
            return rhs
        default:
            Issue.record("Expected membership expression")
            throw CheckShapeMismatch()
        }
    }

    private struct CheckShapeMismatch: Error {}

    @Test(arguments: ["in", "!in"])
    func ordinaryAndWhenMembershipKeepDifferentRHSPrecedence(_ op: String) throws {
        let (ordinary, ordinaryExpression) = try parse("x \(op) xs && ready")
        guard case let .binary(.logicalAnd, lhs, _, _)? = ordinary.expr(ordinaryExpression) else {
            Issue.record("Expected logical-and outside ordinary membership")
            return
        }
        let ordinaryRHS = try membershipRHS(ordinary, lhs, negated: op == "!in")
        guard case .nameRef? = ordinary.expr(ordinaryRHS) else {
            Issue.record("Expected only xs inside ordinary membership")
            return
        }

        let (conditional, whenExpression) = try parse("when (x) { \(op) xs && ready -> 1; else -> 0 }")
        guard case let .whenExpr(_, branches, _, _)? = conditional.expr(whenExpression) else {
            Issue.record("Expected when expression")
            return
        }
        let branch = try #require(branches.first)
        let condition = try #require(branch.conditions.first)
        let whenRHS = try membershipRHS(conditional, condition, negated: op == "!in")
        guard case .binary(.logicalAnd, _, _, _)? = conditional.expr(whenRHS) else {
            Issue.record("Expected logical-and inside the when membership RHS")
            return
        }
    }

    @Test(arguments: ["is", "!is"])
    func ordinaryAndWhenTypeChecksKeepNegation(_ op: String) throws {
        let (ordinary, expression) = try parse("x \(op) Int")
        guard case let .isCheck(_, _, negated, _)? = ordinary.expr(expression) else {
            Issue.record("Expected ordinary type check")
            return
        }
        #expect(negated == (op == "!is"))
        let (conditional, whenExpression) = try parse("when (x) { \(op) Int -> 1; else -> 0 }")
        guard case let .whenExpr(_, branches, _, _)? = conditional.expr(whenExpression) else {
            Issue.record("Expected when expression")
            return
        }
        let branch = try #require(branches.first)
        let condition = try #require(branch.conditions.first)
        guard case let .isCheck(_, _, whenNegated, _)? = conditional.expr(condition) else {
            Issue.record("Expected when type check")
            return
        }
        #expect(whenNegated == negated)
    }

    @Test(arguments: ["is", "!is", "in", "!in"])
    func missingOperandKeepsOperatorDiagnosticRange(_ op: String) throws {
        let lexed = lex(op)
        let arena = ASTArena()
        let tokens = lexed.tokens.dropLast()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena,
            diagnostics: lexed.diagnostics
        )
        let token = try #require(tokens.first)
        let lhs = arena.appendExpr(.nameRef(lexed.interner.intern("x"), token.range))
        let isTypeCheck = op.hasSuffix("is")
        let negated = op.hasPrefix("!")
        let result = isTypeCheck
            ? parser.parseIsCheck(lhs: lhs, token: token, negated: negated)
            : parser.parseInCheck(lhs: lhs, token: token, negated: negated, rhsPrecedence: 0)
        #expect(result == nil)
        #expect(parser.index == tokens.endIndex)
        let expected = isTypeCheck ? "KSWIFTK-PARSE-0005" : "KSWIFTK-PARSE-0001"
        let message = isTypeCheck ? "Expected type after 'is'." : "Expected expression after 'in'."
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == expected && $0.message == message
        })
        #expect(diagnostic.primaryRange == token.range)
    }
}
