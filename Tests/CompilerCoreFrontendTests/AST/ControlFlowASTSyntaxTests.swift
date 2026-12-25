@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct DoWhileScanLeanTests {
    // class encoding: while=1, <=2, >=3, (=4, )=5, [=6, ]=7, {=8, }=9, tmpls=10, tmple=11

    @Test
    func doWhileLoopParses() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do {
                println(1)
            } while (true)
        }
        """, includeStdlib: false)
        let hasDoWhile = ast.arena.exprs.contains {
            if case .doWhileExpr = $0 { return true }
            return false
        }
        #expect(hasDoWhile)
    }

    @Test
    func nestedWhileInBodyDoesNotEndDoLoop() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do
                while (false) { println(1) }
            while (true)
        }
        """, includeStdlib: false)
        let hasDoWhile = ast.arena.exprs.contains {
            if case .doWhileExpr = $0 { return true }
            return false
        }
        #expect(hasDoWhile)
    }
}

@Suite
struct ForHeaderBoundaryLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }

    @Test
    func validDestructuringAndTypedHeadersParseWithoutCommaDiagnostics() throws {
        for source in [
            "for (i in x) { }",
            "for ((i, j) in x) { }",
            "for (m: Map<K, List<V>> in x) { }",
            "for (m: Map<in K, V> in x) { }",
            "for (f: (Int, Int) -> Unit in x) { }",
        ] {
            let lexed = lex(source)
            let parser = BuildASTPhase.ExpressionParser(
                tokens: lexed.tokens.dropLast(),
                interner: lexed.interner,
                astArena: ASTArena(),
                diagnostics: lexed.diagnostics
            )
            #expect(parser.parse() != nil, "\(source)")
            #expect(lexed.diagnostics.diagnostics.isEmpty, "\(source): \(lexed.diagnostics.diagnostics)")
        }
    }

    @Test
    func recoveryHeaderReportsOuterCommaOncePerComma() throws {
        let lexed = lex("for (i, j in x) { }")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        let commaErrors = lexed.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0004" && $0.message == "Unexpected ',' in 'for' loop header."
        }
        #expect(commaErrors.count == 1, "\(lexed.diagnostics.diagnostics)")
    }
}

#if canImport(Testing)
@Suite
struct ControlFlowParenthesisRequirementTests {
    private func parse(_ source: String) -> (expr: ExprID?, diagnostics: DiagnosticEngine) {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        return (parser.parse(), lexed.diagnostics)
    }

    @Test(arguments: [
        ("if x > 5 { }", "Expected parenthesized condition after 'if'."),
        ("while x < 5 { }", "Expected parenthesized condition after 'while'."),
        ("for x in 1..5 { }", "Expected parenthesized loop header after 'for'."),
        ("do { } while x < 5", "Expected parenthesized condition after 'while'."),
        ("loop@ while x < 5 { }", "Expected parenthesized condition after 'while'."),
        ("loop@ for x in 1..5 { }", "Expected parenthesized loop header after 'for'."),
    ])
    func rejectsMissingOpeningParenthesis(_ source: String, _ message: String) throws {
        let result = parse(source)
        let diagnostic = try #require(result.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0004" && $0.message == message
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        ("do { }", "Expected 'while' after 'do' block."),
        ("for (x) { }", "Expected 'in' in 'for' loop header."),
        ("for (x in) { }", "Expected expression."),
        ("if (x > 5) { } else", "Expected branch after 'else'."),
        ("while (x < 5", "Expected ')' after 'while' condition."),
        ("for (x in 1..5", "Expected ')' after 'for' loop header."),
        ("if (x > 5", "Expected ')' after 'if' condition."),
    ])
    func rejectsOtherMalformedControlFlow(_ source: String, _ message: String) throws {
        let result = parse(source)
        let diagnostic = try #require(result.diagnostics.diagnostics.first {
            $0.message == message
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "if (x > 5) { } else { }",
        "while (x < 5) { }",
        "for (x in 1..5) { }",
        "for ((a, b) in pairs) { }",
        "do { } while (x < 5)",
        "while (x < 5);",
        "if (x > 5) 1 else 2",
        "if (x > 5) { } else if (x > 1) { }",
    ])
    func acceptsWellFormedControlFlow(_ source: String) throws {
        let result = parse(source)
        #expect(result.expr != nil)
        #expect(result.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct ForLoopCommaVariableParsingTests {
    @Test(arguments: [
        "for (i, j in x) { }",
        "for (i, j, k in x) { }",
        "for (i, in x) { }",
        "for (i: Int, j in x) { }",
        "for (i: Map<K, V>, j in x) { }",
    ])
    func rejectsCommaSeparatedLoopVariables(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        _ = parser.parse()

        #expect(lexed.diagnostics.diagnostics.contains {
            $0.severity == .error
                && $0.code == "KSWIFTK-PARSE-0004"
                && $0.message == "Unexpected ',' in 'for' loop header."
        })
    }

    @Test(arguments: [
        "for (i in x) { }",
        "for ((i, j) in x) { }",
        "for ((i, j, k) in x) { }",
        "for (i: Int in x) { }",
        "for (m: Map<K, V> in x) { }",
        "for (m: Map<K, List<V>> in x) { }",
        "for (f: (Int, Int) -> Unit in x) { }",
    ])
    func acceptsValidLoopHeaders(_ source: String) throws {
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

@Suite
struct LoopElseParsingTests {
    private func parse(_ source: String) -> DiagnosticEngine {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        return lexed.diagnostics
    }

    @Test(arguments: [
        "while (a) f() else g()",
        "while (a) { } else { }",
        "while (a) f(); else g()",
        "for (i in xs) f() else g()",
        "do { } while (a) else g()",
    ])
    func rejectsElseAfterLoop(_ source: String) throws {
        let diagnostics = parse(source)
        let diagnostic = try #require(diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0018" && $0.message == "Unexpected 'else' after if expression."
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "while (a) f()",
        "while (a) if (b) 1 else 2",
        "for (i in xs) f()",
        "do { } while (a)",
        "if (a) while (b) f() else g()",
        "if (a) for (i in xs) f() else g()",
        "if (a) do { } while (b) else g()",
    ])
    func acceptsLoopsAndDanglingElseBinding(_ source: String) {
        let diagnostics = parse(source)
        #expect(diagnostics.diagnostics.isEmpty)
    }
}
#endif
