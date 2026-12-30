@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct DoWhileScanLeanTests {
    // class encoding: while=1, <=2, >=3, (=4, )=5, [=6, ]=7, {=8, }=9, tmpls=10, tmple=11

    @Test
    func typedDoWhileScanRetainsRelativeStartAndEncodedIndex() {
        let cases: [([UInt64], UInt64, UInt64)] = [
            ([], 0, 0),
            ([0, 1], 0, 2),
            ([1], 0, 0),
            ([1, 0, 1], 0, 3),
            ([0, 8, 1, 9, 1], 0, 5),
            ([0, 8, 1], 0, 0),
            ([0, 2, 1, 3, 1], 0, 5),
            ([0, 3, 1], 0, 3),
            ([0, 10, 1, 11, 1], 0, 5),
            ([0, 0, 1], 1, 3),
            ([0, 1], 1, 0),
            ([0, 1], 2, 0),
        ]
        for (tokens, start, expected) in cases {
            #expect(LeanParser.doWhileScan(tokens: tokens, startIndex: start) == expected)
        }
    }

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
    func typedForHeaderBoundaryPreservesStopAndCommaOffsets() throws {
        let cases: [([UInt64], ForHeaderBoundaryScan.Stop, Int, [Int])] = [
            ([], .eof, 0, []),
            ([bit(0)], .inKeyword, 0, []),
            ([bit(1), bit(0), bit(2), bit(0)], .inKeyword, 3, []),
            ([bit(8), 0, bit(0)], .inKeyword, 2, [0]),
            ([bit(1), bit(8), bit(2), bit(2)], .rparen, 3, []),
            ([bit(2), bit(0)], .rparen, 0, []),
        ]
        for (tokens, stop, offset, commas) in cases {
            let result = try #require(LeanParser.forHeaderBoundary(tokens: tokens))
            #expect(result.stop == stop)
            #expect(result.stopOffset == offset)
            #expect(result.commaOffsets == commas)
        }
    }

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
        ("if", false, "if"),
        ("while", false, "while"),
        ("do { } while", false, "while"),
        ("if x", true, "if"),
        ("while x", true, "while"),
        ("do { } while x", true, "while"),
    ])
    func missingOpeningParenthesisPreservesDiagnosticRange(
        _ source: String, _ hasCurrentToken: Bool, _ keyword: String
    ) throws {
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens,
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0004"
                && $0.message == "Expected parenthesized condition after '\(keyword)'."
        })
        let expectedToken = try #require(hasCurrentToken ? tokens.last : tokens.first)
        #expect(diagnostic.primaryRange == expectedToken.range)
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
        ("for ((a, b", "KSWIFTK-PARSE-0004", "Expected 'in' in 'for' loop header.", false),
        ("for ((a, b) xs) {}", "KSWIFTK-PARSE-0004", "Expected 'in' in 'for' loop header.", true),
        ("for ((a, b) in) {}", "KSWIFTK-PARSE-0001", "Expected expression.", true),
        ("for ((a, b) in xs)", "KSWIFTK-PARSE-0004", "Expected loop body after 'for' header.", false),
    ])
    func failedDestructuringAttemptKeepsFallbackDiagnosticRange(
        _ source: String, _ code: String, _ message: String, _ atClosingParenthesis: Bool
    ) throws {
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == code && $0.message == message
        })
        let expectedToken = try #require(atClosingParenthesis
            ? tokens.last(where: { $0.kind == .symbol(.rParen) })
            : tokens.first)
        #expect(diagnostic.primaryRange == expectedToken.range)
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

#if canImport(Testing)
@Suite
struct CatchParameterParsingTests {
    @Test
    func typedCatchParameterScanRetainsDiagnosticsAndConsumedWidth() throws {
        let cases: [([UInt64], UInt64, UInt64, UInt64, [Bool], Int)] = [
            ([1, 5, 4, 0, 2], 0, 1, 1, [true, true, true, false, false, false, false], 5),
            ([5], 0, 0, 0, [false, false, false, true, false, false, false], 0),
            ([1, 2], 0, 0, 0, [true, false, false, true, false, false, false], 2),
            ([1, 5, 2], 0, 0, 0, [true, true, false, false, true, false, false], 3),
            ([1, 5, 4, 2], 0, 0, 0, [true, true, true, false, false, true, false], 4),
            ([1, 5, 4, 0, 1, 2, 2], 0, 1, 1, [true, true, true, false, false, false, true], 7),
            ([1, 3, 0, 5, 4, 0, 2], 2, 1, 1, [true, true, true, false, false, false, false], 7),
        ]
        for (tokens, annotationWidth, typeWidth, typeSuccess, flags, consumed) in cases {
            let outcome = try #require(LeanParser.catchParameterScan(
                tokens: tokens, annotationWidth: annotationWidth, typeWidth: typeWidth, typeSuccess: typeSuccess
            ))
            #expect([outcome.hasOpenParen, outcome.namePresent, outcome.colonPresent,
                     outcome.diagDeclare, outcome.diagExpectColon, outcome.diagExpectType,
                     outcome.diagExpectClose] == flags)
            #expect(outcome.consumed == consumed)
        }
    }

    @Test(arguments: [
        "try { } catch { }",
        "try { } catch () { }",
        "try { } catch (e) { }",
        "try { } catch (`when`) { }",
        "try { } catch (e, f) { }",
        "try { } catch (e: Exception, f: Exception) { }",
        "try { } catch (e: Exception { }",
        "try { } catch finally { }",
    ])
    func rejectsMalformedCatchParameter(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        _ = parser.parse()

        #expect(lexed.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-PARSE-0028"
        })
    }

    @Test(arguments: [
        "try { } catch (e: Exception) { }",
        "try { } catch (e: Exception) { } finally { }",
        "try { } catch (e: Exception) { } catch (f: Throwable) { }",
        "try { } catch (@Suppress(\"x\") e: Exception) { }",
        "try { } catch (e: Map<K, V>) { }",
    ])
    func acceptsWellFormedCatchParameter(_ source: String) throws {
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

    @Test(arguments: [("e", "e"), ("`when`", "when"), ("`two words`", "two words")])
    func preservesEscapedCatchParameterName(spelling: String, name: String) throws {
        let lexed = lex("try { } catch (\(spelling): Exception) { }")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(tokens: lexed.tokens.dropLast(), interner: lexed.interner,
                                                     astArena: arena, diagnostics: lexed.diagnostics)
        let id = try #require(parser.parse())
        guard case let .tryExpr(_, clauses, _, _) = arena.expr(id) else {
            Issue.record("Expected try expression")
            return
        }
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(clauses.count == 1)
        let clause = try #require(clauses.first)
        #expect(clause.paramName.map { lexed.interner.resolve($0) } == name)
        #expect(clause.paramType != nil)
    }
}

@Suite
struct CatchParameterLongTryTests {
    @Test
    func catchParameterIsParsedBeforeALongCatchBody() throws {
        let body = String(repeating: "a = a + 1\n", count: 1_000)
        let lexed = lex("try { } catch (e: Exception) {\n\(body)}")
        try #require(lexed.tokens.count > 4_096)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parse() != nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        let clauses = arena.exprs.flatMap { expr -> [CatchClause] in
            guard case let .tryExpr(_, catchClauses, _, _) = expr else { return [] }
            return catchClauses
        }
        #expect(clauses.map { $0.paramName.map { lexed.interner.resolve($0) } } == ["e"])
        #expect(clauses.first?.paramType != nil)
    }
}

@Suite
struct EmptyDoWhileBodyTests {
    @Test(arguments: [
        "do while (n++ < 3); while (n++ < 5) {}",
        "do while (n++ < 3);\n while (n++ < 5) {}",
        "do\n while (n++ < 3)\n while (n++ < 5)\n n++",
        "do /* empty */\n\n while (n++ < 3)\n while (n++ < 5) {}",
        "do { n++ } while (n < 3)\n while (n < 5) { n++ }",
        "do {\n n++\n }\n while (n < 3)\n while (n < 5) n++",
        "outer@ do { n++ } while (n < 3)\n while (n < 5) { n++ }",
        "do n++ while (n < 3)\n while (n < 5) { n++ }",
        "do\n n++\n while (n < 3)\n n++\n while (n < 5) { n++ }",
        "run {\n do { n++ } while (n < 3)\n n++\n while (n < 5) { n++ }\n }",
        "run {\n do n++ while (n < 1)\n while (n < 3)\n n++\n }",
        "run {\n do { n++ } while (n < 3)\n while (n < 5) n++\n }",
        "when (n) { 0 -> { do n++ while (n < 3)\n while (n < 5) n++ } }",
        "do { n++ } while (n < 3); while (n < 5) { n++ }",
        "do { n++ } while (n < 3)\n // c\n /* b */\n\n second@ while (n < 5) { n++ }",
    ])
    func emptyDoWhileBodyKeepsTheFollowingLoop(body: String) throws {
        let (ast, context) = try buildASTModule(from: "fun demo() { var n = 0\n \(body) }", includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let counts = loopCounts(in: ast)
        #expect(counts.doWhiles == 1)
        #expect(counts.whiles == 1)
    }

    @Test(arguments: [
        ("do { if (n < 9) while (n < 2) n++ } while (++m < 3)", 1, 1),
        ("do { for (i in 0 until 2) while (n < 2) n++ }\n while (++m < 3)", 1, 1),
        ("do { if (n > 9) n++ else while (n < 2) n++ } while (++m < 3)", 1, 1),
        ("do { inner@ while (n < 2) n++ } while (++m < 3)", 1, 1),
        ("do { do n++ while (n < 2) }\n while (++m < 3)", 2, 0),
    ])
    func bracedNestedDoWhileBodyKeepsTheFollowingLoop(statement: String, doWhiles: Int, whiles: Int) throws {
        let code = "var n = 0\n var m = 0\n \(statement)\n while (n < 6) n++"
        for body in [code, "run {\n \(code)\n }"] {
            let (ast, context) = try buildASTModule(from: "fun demo() { \(body) }", includeStdlib: false)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let counts = loopCounts(in: ast)
            #expect(counts.doWhiles == doWhiles, "\(body)")
            #expect(counts.whiles == whiles + 1, "\(body)")
        }
    }

    @Test(arguments: [
        ("do if (n < 9) while (n < 2) n++\n while (++m < 3)", 1, 1),
        ("do for (i in 0 until 2) while (n < 2) n++\n while (++m < 3)", 1, 1),
        ("do if (n > 9) n++ else while (n < 2) n++\n while (++m < 3)", 1, 1),
        ("do inner@ while (n < 2) n++\n while (++m < 3)", 1, 1),
        ("do if (n < 9) inner@ while (n < 2) n++\n while (++m < 3)", 1, 1),
        ("do @Suppress(\"UNUSED\") while (n < 2) n++\n while (++m < 3)", 1, 1),
        ("do do n++ while (n < 2)\n while (++m < 3)", 2, 0),
        ("do for (i in 0 until 2) do n++ while (n < 2)\n while (++m < 3)", 2, 0),
    ])
    func unbracedLoopInDoBodyNeverDropsAStatement(statement: String, doWhiles: Int, whiles: Int) throws {
        let code = "var n = 0\n var m = 0\n \(statement)\n while (n < 6) n++"
        let (_, rejected) = try buildASTModule(from: "fun demo() { \(code) }", includeStdlib: false)
        #expect(rejected.diagnostics.hasError, "\(code)")

        let (ast, context) = try buildASTModule(from: "fun demo() { run {\n \(code)\n } }", includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let counts = loopCounts(in: ast)
        #expect(counts.doWhiles == doWhiles, "\(code)")
        #expect(counts.whiles == whiles + 1, "\(code)")
    }

    private func loopCounts(in ast: ASTModule) -> (doWhiles: Int, whiles: Int) {
        var doWhiles: Set<String> = []
        var whiles: Set<String> = []
        for expr in ast.arena.exprs {
            if case let .doWhileExpr(_, _, _, range) = expr { doWhiles.insert("\(range.start)") }
            if case let .whileExpr(_, _, _, range) = expr { whiles.insert("\(range.start)") }
        }
        return (doWhiles.count, whiles.count)
    }

    @Test(arguments: [
        ("do while (n++ < 3)", true),
        ("do while (n++ < 3);", true),
        ("do\n /* empty */\n while (n++ < 3)\n n++", true),
        ("do while (n++ < 3); while (n++ < 5);", true),
        ("do ; while (n++ < 3)", false),
        ("do while (n++ < 3) while (n++ < 5)", false),
        ("do while (n++ < 3) {} while (n++ < 5)", false),
    ])
    func validatesJVMEmptyDoWhileBody(body: String, accepted: Bool) throws {
        let context = makeContextFromSource("fun demo() { var n = 0; \(body) }", emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }
}
#endif
