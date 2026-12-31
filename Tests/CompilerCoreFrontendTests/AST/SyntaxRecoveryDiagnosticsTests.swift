@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct WhenSubjectBodyRecoveryTests {
    @Test(arguments: [("when (x)", false), ("when ((x))", false), ("when (x) }", true)])
    func completedSubjectRequiresBodyAtBoundary(source: String, inBlock: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseStatement(inBlock: inBlock)
        #expect(parser.arena.node(node).kind == .whenExpr)
        #expect(parser.stream.peek().kind == (inBlock ? .symbol(.rBrace) : .eof))
        let diagnostics = parser.diagnostics.diagnostics
        #expect(diagnostics.count == 1)
        #expect(diagnostics.first?.code == "KSWIFTK-PARSE-0004")
        #expect(diagnostics.first?.severity == .error)
        #expect(diagnostics.first?.message == "Expected '{' to start 'when' body.")
        #expect(diagnostics.first?.primaryRange == parser.stream.peek().range)
        let subjectEnd = lexed.tokens.last(where: { $0.kind == .symbol(.rParen) })?.range.end
        #expect(parser.arena.node(node).range.end == subjectEnd)
    }

    @Test(arguments: ["when (x", "when ((x)"])
    func incompleteSubjectRetainsOnlyGroupWarning(_ source: String) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseStatement(inBlock: false)
        #expect(parser.arena.node(node).kind == .whenExpr)
        #expect(parser.stream.atEOF())
        let diagnostics = parser.diagnostics.diagnostics
        #expect(diagnostics.count == 1)
        #expect(diagnostics.first?.code == "KSWIFTK-PARSE-0004")
        #expect(diagnostics.first?.severity == .warning)
        #expect(diagnostics.first?.message == "Unterminated '(' group.")
    }

    @Test
    func completedSubjectLeavesOwnerBraceInWholeFile() {
        let lexed = lex("fun demo() { when ((x)) }")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseFile()
        #expect(parser.stream.atEOF())
        #expect(parser.diagnostics.diagnostics.map(\.message) == ["Expected '{' to start 'when' body."])
        #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens.dropLast().last?.range)
    }

    @Test
    func balancedSubjectAndBodyRemainValid() {
        let lexed = lex("when ((x)) {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseStatement(inBlock: false)
        #expect(parser.arena.node(node).kind == .whenExpr)
        #expect(parser.stream.atEOF())
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct StrayAtSignParsingTests {
    @Test
    func duplicateAtSignAfterLabelIsRejected() throws {
        let source = "fun main() { x@@ }"
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-PARSE-0001"
        }, "Expected a syntax diagnostic for the second '@': \(context.diagnostics.diagnostics)")
    }
}

#if canImport(Testing)
@Suite
struct FunModifierAfterFunKeywordTests {
    @Test
    func rejectsModifierWrittenAfterFunKeyword() throws {
        let ctx = makeContextFromSource("""
        fun infix f(x: Int) = x
        fun main() { println(f(1)) }
        """, includeStdlib: false)
        try runFrontend(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0002" }
        #expect(errors.count == 1)
        #expect(errors.first?.message == "Expecting '('.")
    }

    @Test
    func keepsValidInfixDeclaration() throws {
        let ctx = makeContextFromSource("""
        infix fun Int.f(x: Int) = this + x
        fun main() { println(1 f 2) }
        """, includeStdlib: false)
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
#endif

#if canImport(Testing)
@Suite
struct DoubleElseParsingTests {
    @Test(arguments: [
        "if (a) 1 else 2 else 3",
        "if (a) { } else { } else { }",
        "if (a) 1 else 2; else 3",
        "if (a) if (b) 1 else 2 else 3 else 4",
    ])
    func rejectsSecondElseBranch(_ source: String) throws {
        let diagnostics = expressionParserDiagnostics(from: source)
        let diagnostic = try #require(diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0018" && $0.message == "Unexpected 'else' after if expression."
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "if (a) 1 else 2",
        "if (a) { } else { }",
        "if (a) 1 else if (b) 2 else 3",
        "if (a) if (b) 1 else 2 else 3",
        "if (a) { if (b) 1 else 2 } else 3",
    ])
    func acceptsSingleElseAndElseIfChains(_ source: String) {
        let diagnostics = expressionParserDiagnostics(from: source)
        #expect(diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct DuplicateFunKeywordParsingTests {
    @Test(arguments: [
        "fun tailrec fun tr(n: Int): Int = n",
        "fun private fun g() {}",
        "fun inline fun h() {}",
    ])
    func rejectsSecondFunKeywordBeforeFunctionName(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0002"
        }

        #expect(diagnostics.count >= 1)
        #expect(diagnostics.first?.severity == .error)
    }

    @Test
    func newlineSeparatedFunctionsStillRejectWithoutParseError() throws {
        let context = try semaContext(from: "fun tailrec\nfun tr(n: Int): Int = n", expecting: [.anySeverity("KSWIFTK-SEMA-0009", atLeast: true)], includeStdlib: false)

        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0009" })
        assertNoDiagnostic("KSWIFTK-PARSE-0002", in: context)
    }

    @Test
    func normalFunctionsAndLocalFunctionsStayValid() throws {
        let source = """
        tailrec fun tr(n: Int): Int = if (n <= 0) 0 else tr(n - 1)
        private fun g() = 1
        fun outer() {
            fun inner() {}
        }
        """
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        assertNoDiagnostic("KSWIFTK-PARSE-0002", in: context)
        #expect(!context.diagnostics.hasError)
    }
}

@Suite
struct UnclosedDelimiterParsingTests {
    @Test(arguments: [
        ("{", false),
        ("{ A", false),
        ("{ A, B   ", false),
        ("{ A; fun f() {}   ", false),
        ("{}", true),
        ("{ A, B }", true),
        ("{ A; fun f() {} }", true),
    ])
    func enumBodyRangeAndUnclosedDiagnosticUseLastConsumedToken(source: String, closed: Bool) throws {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseEnumBody()
        let end = try #require(lexed.tokens.dropLast().last).range.end
        let range = parser.arena.node(node).range
        #expect(parser.arena.node(node).kind == .block)
        #expect(range.start.offset == 0)
        #expect(range.end == end)
        #expect(parser.stream.peek().kind == .eof)

        let unclosed = lexed.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0026" }
        #expect(unclosed.count == (closed ? 0 : 1))
        if !closed {
            let diagnostic = try #require(unclosed.first)
            #expect(diagnostic.severity == .error)
            #expect(diagnostic.primaryRange == SourceRange(start: end, end: end))
        }
        #expect(lexed.diagnostics.diagnostics.count == unclosed.count)
    }

    @Test(arguments: [
        "fun <T, V, R> compose(f: (V) -> R, g: (T) -> V): (T) -> R = { f(g(it) }",
        "fun f(x: Int) = x\nfun main() { println(f(21 }",
        "fun f(x: Int) = x\nfun main() {\n    val y = f(21\n}",
        "fun main() { val b = { println(1 }\n}",
        "fun main() { println(\"a\".trim( }",
        "fun main() { println(listOf<Int>( }",
    ])
    func reportsUnclosedCallParenthesis(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0015" && $0.severity == .error
        })
    }

    @Test(arguments: [
        "fun main() {\n    if (true) { println(\"a\")\n}",
        "fun main() {",
        "class C {\n    fun f() {}\n",
        "enum class E {\n    A, B;\n",
        "fun main() { run { println(1) }",
    ])
    func reportsUnclosedBlockAtEndOfFile(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0026" && $0.severity == .error
        })
    }

    @Test(arguments: [
        ("{", false, false),
        ("{ work()", false, false),
        ("{ run {}   ", false, false),
        ("{ fun f() {}   ", true, false),
        ("{ work() }", false, true),
        ("{ fun f() {} }", true, true),
    ])
    func blockRangeAndUnclosedDiagnosticUseLastConsumedToken(
        source: String, isClassBody: Bool, closed: Bool
    ) throws {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseBlock(isClassBody: isClassBody)
        let end = try #require(lexed.tokens.dropLast().last).range.end
        let range = parser.arena.node(node).range
        #expect(range.start.offset == 0)
        #expect(range.end == end)
        #expect(parser.stream.peek().kind == .eof)

        let unclosed = lexed.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0026" }
        #expect(unclosed.count == (closed ? 0 : 1))
        if !closed {
            let diagnostic = try #require(unclosed.first)
            #expect(diagnostic.severity == .error)
            #expect(diagnostic.primaryRange == SourceRange(start: end, end: end))
        }
    }

    @Test(arguments: [
        "fun f(x: Int) = x\nfun main() { println(f(21)) }",
        "fun main() {\n    if (true) { println(\"a\") }\n}",
        "fun main() { val b = { println(1) }\n    b() }",
        "class C {\n    fun f() {}\n}\nfun main() { C().f() }",
        "enum class E { A, B; }\nfun main() { println(E.A) }",
        "fun main() { run { println(1) } }",
    ])
    func acceptsBalancedDelimiters(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0015" || $0.code == "KSWIFTK-PARSE-0026"
        })
    }
}
#endif

#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct UnclosedStatementDelimiterLeanTests {

    @Test
    func multilineParenthesizedExpressionStillFormsOneStatement() throws {
        let source = """
        fun main() {
            foo(
                1
            )
            val x = 2
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.severity == .error })
        #expect(!ast.files.isEmpty)
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ParserBalancedRecoveryTests {}

extension ParserBalancedRecoveryTests {

    @Test
    func balancedGroupContracts() {
        let cases: [(source: String, parameters: Bool, whenSubject: Bool, consumed: Int, warning: Bool)] = [
            ("( a [ 1 { 2 } ] ) tail", false, false, 9, false),
            ("(\nval subject: T = value ) tail", false, true, 8, false),
            ("( x: Any =\nfun () {}\nfun after() {}", true, false, 10, true),
            ("( x: Int\nval after = 1", true, false, 4, true),
            ("( [ )", false, false, 3, true),
            ("missing", false, false, 0, false),
        ]
        for fixture in cases {
            let lexed = lex("prefix anchor " + fixture.source)
            let parser = groupParser(lexed.tokens, interner: lexed.interner)
            let start = parser.stream.index
            let node = parser.parseBalancedGroup(
                opening: .lParen, closing: .rParen,
                allowsValueParameters: fixture.parameters, allowsWhenSubjectVariable: fixture.whenSubject
            )
            let end = start + fixture.consumed
            #expect(parser.stream.index == end, "\(fixture.source)")
            #expect(parser.arena.node(node).kind == .statement)
            #expect(parser.arena.tokens == Array(lexed.tokens[start..<end]))
            #expect(parser.diagnostics.diagnostics.map(\.code) == (fixture.warning ? ["KSWIFTK-PARSE-0004"] : []))
            if fixture.warning {
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[end].range)
            }
        }
    }

    private func groupParser(_ tokens: [Token], interner: StringInterner) -> KotlinParser {
        let parser = KotlinParser(tokens: tokens, interner: interner, diagnostics: DiagnosticEngine())
        _ = parser.stream.advance()
        parser.lastConsumedToken = parser.stream.advance()
        return parser
    }

}

extension ParserBalancedRecoveryTests {
    @Test(arguments: [
        ("", false, 0),
        ("", true, 0),
        ("} next val value", false, 1),
        ("}\n} next", false, 1),
        ("}", false, 1),
        ("} next", true, 0),
        ("val value", false, 0),
        (";", true, 0),
        ("junk\nnext", true, 1),
        ("junk\nnext", false, 2),
        ("junk ; next", true, 1),
        ("junk ; next", false, 3),
        ("junk } next", true, 1),
        ("junk } next", false, 3),
        ("junk catch e", true, 1),
        ("junk finally {}", true, 1),
        ("junk else next", true, 1),
        ("junk enum class Entry", false, 2),
        ("junk companion object Member", false, 2),
        ("junk\nprivate val value", false, 2),
        ("junk import path", false, 1),
    ])
    func recoveryStopsAtExpectedToken(source: String, inBlock: Bool, skipped: Int) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()

        parser.skipToSynchronizationPoint(inBlock: inBlock, into: &children, range: &range)

        #expect(parser.stream.index == skipped)
        #expect(parser.stream.peek() == lexed.tokens[skipped])
        #expect(children.count == skipped)
        if skipped == 0 {
            #expect(range.value == nil)
            #expect(lexed.diagnostics.diagnostics.isEmpty)
        } else {
            #expect(range.value == SourceRange(start: lexed.tokens[0].range.start, end: lexed.tokens[skipped - 1].range.end))
            #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0006"])
            #expect(lexed.diagnostics.diagnostics.map(\.message) == ["Skipped \(skipped) unexpected token(s)."])
        }
    }
}
#endif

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
