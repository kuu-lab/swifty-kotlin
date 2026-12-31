#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ConsecutiveIncDecParsingTests {
    @Test(arguments: [
        "x++ ++x",
        "x-- --x",
        "x++ --x",
        "x-- ++x",
        "x++++x",
        "x++ ++",
        "5++",
        "f()++",
        "a[i]++ ++x",
    ])
    func rejectsStrayIncrementDecrementAfterExpression(_ source: String) {
        let lexed = lex(source)
        let parser = makeLexedExpressionParser(lexed)

        _ = parser.parse()

        #expect(lexed.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0018" && $0.severity == .error
        }, "Expected KSWIFTK-PARSE-0018 for \(source), got: \(lexed.diagnostics.diagnostics.map(\.message))")
    }

    @Test(arguments: [
        "++x ++x",
        "++ ++x",
    ])
    func rejectsPrefixIncDecWithNonVariableOperand(_ source: String) {
        let lexed = lex(source)
        let parser = makeLexedExpressionParser(lexed)

        _ = parser.parse()

        #expect(lexed.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0001" && $0.severity == .error
        }, "Expected KSWIFTK-PARSE-0001 for \(source), got: \(lexed.diagnostics.diagnostics.map(\.message))")
    }

    @Test(arguments: [
        "x++",
        "++x",
        "x--",
        "--x",
        "a[i]++",
        "++a[i]",
        "x++ + +x",
        "x+++x",
        "x - -y",
        "(x)++",
    ])
    func acceptsValidIncDecForms(_ source: String) {
        let lexed = lex(source)
        let parser = makeLexedExpressionParser(lexed)

        #expect(parser.parse() != nil)
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty,
                "Expected no diagnostics for \(source), got: \(lexed.diagnostics.diagnostics.map(\.message))")
    }

    @Test(arguments: [
        "fun main() { var x = 0; x++ ++x; println(x) }",
        "fun main() { var x = 0; x-- --x; println(x) }",
        "fun main() { var x = 0; ++x ++x; println(x) }",
    ])
    func rejectsConsecutiveIncDecStatement(_ source: String) throws {
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runFrontend(ctx)
            let errors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(!errors.isEmpty,
                    "Expected a diagnostic for \(source), got none")
        }
    }

    @Test(arguments: [
        "fun main() { var x = 0; x++; ++x; println(x) }",
        "fun main() { var x = 0; x++\n ++x\n println(x) }",
        "fun main() { var x = 0; val y = x++ + +x; println(y) }",
    ])
    func acceptsSeparatedIncDecStatements(_ source: String) throws {
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runFrontend(ctx)
            let errors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(errors.isEmpty,
                    "Expected no errors for \(source), got: \(errors.map(\.message))")
        }
    }
}

@Suite
struct PrefixBangBangParsingTests {
    @Test(arguments: ["!!true", "!(!true)", "! !true", "!false"])
    func parsesPrefixNotForms(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)

        #expect(parser.parse() != nil)
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func adjacentPrefixNotIsTwoUnaryOperators() throws {
        let lexed = lex("!!true")
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)

        let expression = try #require(parser.parse())
        guard case let .unaryExpr(.not, inner, outerRange) = arena.expr(expression),
              case let .unaryExpr(.not, operand, innerRange) = arena.expr(inner),
              case let .boolLiteral(value, operandRange) = arena.expr(operand)
        else {
            Issue.record("Expected adjacent prefix `!!` to produce two unary-not expressions")
            return
        }

        #expect(value)
        #expect(outerRange.start.offset == 0)
        #expect(outerRange.end.offset == 6)
        #expect(innerRange.start.offset == 1)
        #expect(innerRange.end.offset == 6)
        #expect(operandRange.start.offset == 2)
        #expect(operandRange.end.offset == 6)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func postfixBangBangRemainsNullAssertion() throws {
        let lexed = lex("value!!")
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)

        let expression = try #require(parser.parse())
        guard case let .nullAssert(operand, range) = arena.expr(expression),
              case let .nameRef(name, _) = arena.expr(operand)
        else {
            Issue.record("Expected postfix `!!` to remain a null assertion")
            return
        }

        #expect(name == lexed.interner.intern("value"))
        #expect(range.start.offset == 0)
        #expect(range.end.offset == 7)
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct AdjacentBangBangIsInParsingTests {
    @Test(arguments: [
        "5 !!is Int",
        "5 !!in listOf(5)",
    ])
    func rejectsBangBangAdjacentToNegatedOperator(_ source: String) {
        let lexed = lex(source)
        let parser = makeLexedExpressionParser(lexed)

        _ = parser.parse()

        #expect(lexed.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0018" && $0.severity == .error
        }, "Expected KSWIFTK-PARSE-0018 for \(source), got: \(lexed.diagnostics.diagnostics.map(\.message))")
    }

    @Test(arguments: [
        "5!! is Int",
        "5 !! is Int",
        "5!! in listOf(5)",
        "5 !! in listOf(5)",
    ])
    func acceptsNullAssertionSeparatedFromNegatedOperator(_ source: String) {
        let lexed = lex(source)
        let parser = makeLexedExpressionParser(lexed)

        #expect(parser.parse() != nil)
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty,
                "Expected no diagnostics for \(source), got: \(lexed.diagnostics.diagnostics.map(\.message))")
    }

    @Test
    func doesNotSplitNullAssertionBeforeLongerIdentifier() {
        let lexed = lex("5!!island")

        #expect(lexed.tokens.map(\.kind) == [
            .intLiteral("5"),
            .symbol(.bangBang),
            .identifier(lexed.interner.intern("island")),
            .eof,
        ])
    }
}

@Suite
struct QuestionMarkExpressionParsingTests {
    @Test(arguments: [
        "y ?",
        "y ?= 1",
        "y ? = 1",
        "f() ? g()",
        "1 ? 2",
    ])
    func rejectsBareQuestionMarkAfterExpression(_ source: String) throws {
        let lexed = lex(source)
        let parser = makeLexedExpressionParser(lexed)

        _ = parser.parse()

        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0018"
        })
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "Unexpected token after expression.")
    }

    @Test(arguments: [
        "? = 1",
        "? 1",
    ])
    func rejectsLeadingQuestionMark(_ source: String) throws {
        let lexed = lex(source)
        let parser = makeLexedExpressionParser(lexed)

        #expect(parser.parse() == nil)
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0001"
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "a ?: b",
        "x?.y",
        "x?.y?.z",
        "a as? Int",
        "a is Int?",
        "x ?: y ?: z",
        "f(x) ?: g(y)",
    ])
    func acceptsLegalQuestionMarkForms(_ source: String) throws {
        let lexed = lex(source)
        let parser = makeLexedExpressionParser(lexed)

        #expect(parser.parse() != nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
#endif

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
