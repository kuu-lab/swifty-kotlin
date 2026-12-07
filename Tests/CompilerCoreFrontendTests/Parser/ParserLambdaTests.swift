@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension TypeArgumentsLeanParityTests {
    @Test
    func anonymousFunctionLookaheadContracts() {
        let cases = [
            ("fun (x: T) {}", true),
            ("fun <T> (x: T) {}", true),
            ("fun T.(x: T) {}", true),
            ("fun (T).(x: T) {}", true),
            ("fun named(x: T) {}", false),
            ("fun (T).named(x: T) {}", false),
            ("fun <T> (T)?.named(x: T) {}", false),
            ("fun ; (x: T)", false),
            ("fun = (x: T)", false),
            ("val (x: T)", false),
            ("fun", false),
            ("fun " + String(repeating: "T ", count: 197) + ". (", true),
            ("fun " + String(repeating: "T ", count: 198) + ". (", false),
        ]
        for (source, expected) in cases {
            let parser = makeAnonymousLookaheadParser(source)
            #expect(parser.isAnonymousFunctionExpressionStart(at: 1) == expected, "\(source.prefix(100))")
            #expect(parser.stream.index == 1)
            #expect(parser.diagnostics.diagnostics.isEmpty)
        }
    }

    private func makeAnonymousLookaheadParser(_ source: String) -> KotlinParser {
        let lexed = lex("prefix anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()
        return parser
    }
}

@Suite
struct BraceLambdaLookaheadTests {
    @Test
    func lookaheadFindsLambdaBeforeOuterCloseWithoutConsumingTokens() throws {
        let source = "{ value -> { nested } }"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let opening = try #require(parser.current())

        #expect(parser.braceGroupStartsLambdaLiteral())
        #expect(parser.index == tokens.startIndex)
        #expect(parser.current() == opening)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func controlFlowLambdaBodyStopsAtItsOuterClose() throws {
        let source = "if (true) { value -> { nested } } -> tail"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )

        let expression = try #require(parser.parseIfExpression())
        guard case let .ifExpr(_, thenExpr, elseExpr, _) = arena.expr(expression) else {
            Issue.record("Expected an if expression")
            return
        }
        #expect(elseExpr == nil)
        guard case .lambdaLiteral = arena.expr(thenExpr) else {
            Issue.record("Expected an arrow-bearing brace group to parse as a lambda")
            return
        }
        let closingIndex = try #require(tokens.lastIndex { $0.kind == .symbol(.rBrace) })
        #expect(parser.index == closingIndex + 1)
        #expect(parser.current()?.kind == .symbol(.arrow))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func arrowAfterOuterCloseDoesNotTurnBlockIntoLambda() throws {
        let source = "if (true) { value } -> tail"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )

        let expression = try #require(parser.parseIfExpression())
        guard case let .ifExpr(_, thenExpr, elseExpr, _) = arena.expr(expression) else {
            Issue.record("Expected an if expression")
            return
        }
        #expect(elseExpr == nil)
        guard case .blockExpr = arena.expr(thenExpr) else {
            Issue.record("An arrow after the outer brace must remain outside the body")
            return
        }
        let closingIndex = try #require(tokens.firstIndex { $0.kind == .symbol(.rBrace) })
        #expect(parser.index == closingIndex + 1)
        #expect(parser.current()?.kind == .symbol(.arrow))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test(arguments: [false, true])
    func unclosedBraceIsRejectedWithoutMovingLookaheadCursor(includesEOF: Bool) throws {
        let lexed = lex("{ value -> value")
        let tokens = includesEOF ? lexed.tokens[...] : lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )

        #expect(!parser.braceGroupStartsLambdaLiteral())
        #expect(parser.index == tokens.startIndex)
        #expect(parser.current()?.kind == .symbol(.lBrace))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }
}

@Suite struct EmptyLambdaParamTypeLeanTests {
    @Test
    func scannerSkipsNestedArrowAndReturnsFirstTopLevelCandidate() throws {
        let source = "outer(x: -> y): -> z; q: -> r"
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        let arrows = tokens.indices.filter { tokens[$0].kind == .symbol(.arrow) }

        #expect(arrows.count == 3)
        #expect(LeanParser.emptyLambdaParamTypeArrowIndex(in: tokens, diagnostics: lexed.diagnostics) == arrows[1])
    }

    @Test(arguments: ["outer(x: -> y)", "x: Int -> y"])
    func scannerRejectsNestedAndNonAdjacentCandidates(source: String) throws {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())

        #expect(LeanParser.emptyLambdaParamTypeArrowIndex(in: tokens, diagnostics: lexed.diagnostics) == nil)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func emptyLambdaParamTypeKeepsDiagnosticAndParsePosition() throws {
        let source = "{ x: -> x }"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )

        let expression = try #require(parser.parseLambdaLiteral())
        let arrow = try #require(lexed.tokens.first { $0.kind == .symbol(.arrow) })
        let diagnostics = lexed.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0020" }

        #expect(diagnostics.count == 1)
        #expect(diagnostics.first?.primaryRange == arrow.range)
        #expect(parser.index == tokens.endIndex)
        guard case let .lambdaLiteral(params, _, _, range) = arena.expr(expression) else {
            Issue.record("Expected a lambda literal")
            return
        }
        #expect(params.isEmpty)
        #expect(range.start.offset == 0)
        #expect(range.end.offset == source.utf8.count)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test
    func lambdaBodyClosesAfterNestedBracesAndLeavesTheFollower() throws {
        let source = "{ { 1 }(); 2 }"
        let lexed = lex("\(source), next")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let lambda = try #require(parser.parseLambdaLiteral())
        #expect(arena.exprRange(lambda)?.end.offset == source.utf8.count)
        #expect(parser.current()?.kind == .symbol(.comma))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test(arguments: [false, true])
    func unclosedLambdaBodyRewindsToOpeningBrace(includesEOF: Bool) throws {
        let lexed = lex("prefix { { 1 }")
        let tokens = (includesEOF ? lexed.tokens[...] : lexed.tokens.dropLast()).dropFirst()
        let scanned = try #require(LeanParser.scanBraceBody(tokens, rewindIfUnclosed: true,
                                                           diagnostics: lexed.diagnostics))
        #expect(scanned.bodyEnd == tokens.endIndex - (includesEOF ? 1 : 0))
        #expect(scanned.cursor == tokens.startIndex)
        #expect(!scanned.balanced)

        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        #expect(parser.parseLambdaLiteral() == nil)
        #expect(parser.index == tokens.startIndex)
        #expect(arena.exprs.isEmpty)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func unclosedObjectLiteralKeepsItsMembersAndConsumesTheBody() throws {
        let source = "object { fun member() = 1"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let expression = try #require(parser.parseObjectLiteral())
        guard case let .objectLiteral(_, decl?, _) = arena.expr(expression),
              case let .objectDecl(object) = arena.decl(decl)
        else {
            Issue.record("Expected an object literal with a recovered body")
            return
        }
        #expect(object.memberFunctions.count == 1)
        #expect(arena.exprRange(expression)?.end.offset == source.utf8.count)
        #expect(parser.index == tokens.endIndex)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("object : Base {}", true),
        ("object {}", true),
        ("object Name : Base {}", false),
        ("object", false),
        ("`object` {}", false),
    ])
    func objectExpressionStartContracts(source: String, accepts: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        #expect(LeanParser.isObjectExpressionStart(parser) == accepts)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func anonymousObjectBodiesStayWithTheirFunctions() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface Marker
        fun withSupertype() =
            object : Marker {}
        fun withoutSupertype() =
            object {}
        object Named : Marker {}
        """, includeStdlib: false)
        for name in ["withSupertype", "withoutSupertype"] {
            let function = try #require(firstFunDecl(named: name, in: ast, interner: ctx.interner))
            guard case let .expr(body, _) = function.body, case .objectLiteral = ast.arena.expr(body) else {
                Issue.record("Expected an anonymous object expression in \(name)")
                continue
            }
        }
        let objectNames = ast.files.flatMap(\.topLevelDecls).compactMap { id -> String? in
            guard case let .objectDecl(object)? = ast.arena.decl(id) else { return nil }
            return ctx.interner.resolve(object.name)
        }
        #expect(objectNames == ["Named"])
        #expect(ctx.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("in values", true),
        ("!in values", true),
        ("!is Type", true),
        ("!\nis Type", true),
        ("!!", true),
        ("and 1", true),
        ("`and` \"value\"", true),
        ("and field", true),
        ("and private", true),
        ("and -value", true),
        ("and ::target", true),
        ("and\n1", true),
        ("! value", false),
        ("! `in`", false),
        ("is Type", false),
        ("get value", false),
        ("and fun () {}", false),
        ("and +=", false),
        ("and", false),
        ("\nin values", false),
        ("\n!is Type", false),
        ("\n!!", false),
        ("\nand 1", false),
    ])
    func trailingLambdaOperatorContinuationContracts(source: String, accepts: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        #expect(LeanParser.continuesAfterBlock(parser, sawTry: false) == accepts)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("(T).name", nil as Int?, 4 as Int?), ("(T)?.name", nil, 4), ("(T)? .name", nil, 5),
        ("((T) -> U).name", nil, 8), ("(T).name", 3, 4), ("(T).name", 2, nil),
        ("(T).name", 0, nil), ("(T)", nil, nil), ("(T)?", nil, nil),
        ("(T", nil, nil), ("T.name", nil, nil), ("(T).", nil, 4),
    ])
    func parenthesizedReceiverStopsAfterSeparator(source: String, limit: Int?, expected: Int?) {
        let lexed = lex("anchor skip " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()

        let end = parser.offsetAfterParenthesizedReceiver(from: 1, maxDistance: limit)
        #expect(end == expected.map { $0 + 1 })
        #expect(parser.stream.index == 1)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("+ value", false, true),
        ("- value", false, true),
        ("\n+ value", false, false),
        ("\n- value", false, false),
        ("(value)", false, true),
        ("\n(value)", false, false),
        ("\n?.member", false, true),
        ("\n?: fallback", false, true),
        ("\n*= value", false, true),
        ("\nby value", false, true),
        ("\nas Type", false, true),
        ("\nelse {}", false, true),
        ("\ncatch (e: E) {}", true, true),
        ("catch (e: E) {}", false, false),
        ("finally {}", true, true),
        ("\nfinally {}", false, false),
        ("\n< value", false, false),
        ("++;", false, false),
        (";", false, false),
        ("", false, false),
    ])
    func postBlockContinuationContracts(source: String, sawTry: Bool, continues: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        #expect(LeanParser.continuesAfterBlock(parser, sawTry: sawTry) == continues)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct InlineBodyScanLeanTests {
    @Test
    func bridgeEOFConsumption() throws {
        // count=2, flags=0, [x, x] → 2
        #expect(try #require(LeanParser.inlineBodyScan([2, 0, 0, 0])) == 2)
    }

    @Test
    func bridgeElseStopsWithFlag() throws {
        // flags bit1 = stopElse; [x, else] → 1
        #expect(try #require(LeanParser.inlineBodyScan([2, 2, 0, 16])) == 1)
        // without flag → 2
        #expect(try #require(LeanParser.inlineBodyScan([2, 0, 0, 16])) == 2)
    }

    @Test
    func bridgeCommaStopsWithFlag() throws {
        // flags bit3 = stopComma; [x, comma] → 1
        #expect(try #require(LeanParser.inlineBodyScan([2, 8, 0, 64])) == 1)
    }

    @Test
    func bridgeCatchFinallyStopsWithFlag() throws {
        // flags bit2 = stopCF; [x, catch] → 1
        #expect(try #require(LeanParser.inlineBodyScan([2, 4, 0, 32])) == 1)
    }

    @Test
    func bridgeNestedBoundariesConsumed() throws {
        // [lparen, else, rparen, else] with stopElse → 3
        #expect(try #require(LeanParser.inlineBodyScan([4, 2, 1, 16, 2, 16])) == 3)
    }

    @Test
    func bridgeTemplateBoundariesConsumed() throws {
        // [x, tmpls, else, tmple, else] with stopElse → 4
        #expect(try #require(LeanParser.inlineBodyScan([5, 2, 0, 7, 16, 8, 16])) == 4)
    }

    @Test
    func ifElseParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true) println(1) else println(2)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func tryCatchFinallyParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            try println(1) catch (e: Exception) println(2) finally println(3)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func whenEntryBodiesParseEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else -> println(2)
            }
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func multilineIfElseParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true)
                println(1)
            else
                println(2)
        }
        """, includeStdlib: false)
        _ = ast
    }
}
