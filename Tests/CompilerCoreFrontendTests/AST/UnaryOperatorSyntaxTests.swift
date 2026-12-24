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
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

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
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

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
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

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
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parse() != nil)
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func adjacentPrefixNotIsTwoUnaryOperators() throws {
        let lexed = lex("!!true")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )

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
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )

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
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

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
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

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
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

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
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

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
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parse() != nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
#endif
