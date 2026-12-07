@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension TypeArgumentsLeanParityTests {
    private struct ControlFlowBodyFixture: Sendable {
        let source: String
        var inBlock = false
        let stopIndex: Int
        let cst: String
        var diagnostics: [String] = []
    }

    // Snapshots captured with the Swift body dispatch.
    private static let controlFlowBodyFixtures: [ControlFlowBodyFixture] = [
        .init(
            source: "if (x) { a } else if (y) b\nval after = 0",
            stopIndex: 13,
            cst: """
                ifExpr@0..26[if statement@3..6[( x )] block@7..12[{ statement@9..10[a] }] else ifExpr@18..26[if \
                statement@21..24[( y )] b]]
                """
        ),
        .init(
            source: "when (x) { 0 -> try a catch (e: E) b finally { c }; else -> d }\nval after = 0",
            stopIndex: 25,
            cst: """
                whenExpr@0..63[when statement@5..8[( x )] block@9..63[{ \
                whenEntry@11..50[whenConditionList@11..12[whenCondition@11..12[0]] -> tryExpr@16..50[try a catch \
                statement@28..34[( e : E )] b finally block@45..50[{ statement@47..48[c] }]]] ; \
                whenEntry@52..61[else -> d] }]]
                """
        ),
        .init(
            source: "when (x) { 0 -> (a, b), 1 -> c, else -> d }\nval after = 0",
            stopIndex: 21,
            cst: """
                whenExpr@0..43[when statement@5..8[( x )] block@9..43[{ \
                whenEntry@11..22[whenConditionList@11..12[whenCondition@11..12[0]] -> ( a , b )] , \
                whenEntry@24..30[whenConditionList@24..25[whenCondition@24..25[1]] -> c] , whenEntry@32..41[else \
                -> d] }]]
                """
        ),
        .init(
            source: "if (x) for (i in xs) { a } else while (x) do { b } while (y)\nval after = 0",
            stopIndex: 26,
            cst: """
                ifExpr@0..60[if statement@3..6[( x )] loopStmt@7..26[for statement@11..20[( i in xs )] \
                block@21..26[{ statement@23..24[a] }]] else loopStmt@32..60[while statement@38..41[( x )] \
                loopStmt@42..60[do block@45..50[{ statement@47..48[b] }] while statement@57..60[( y )]]]]
                """
        ),
        .init(
            source: "if (x) if (y) a else b\nnext()",
            inBlock: true,
            stopIndex: 11,
            cst: "ifExpr@0..22[if statement@3..6[( x )] ifExpr@7..22[if statement@10..13[( y )] a else b]]"
        ),
        .init(
            source: "if (x) `if`(y)\nval after = 0",
            stopIndex: 8,
            cst: "ifExpr@0..14[if statement@3..6[( x )] `if` ( y )]"
        ),
        .init(
            source: "if x\nval after = 0",
            stopIndex: 2,
            cst: "ifExpr@0..4[if x]",
            diagnostics: [
                "error KSWIFTK-PARSE-0004@3..4 Expected parenthesized condition after 'if'.",
            ]
        ),
        .init(
            source: "if (x\nval after = 0",
            stopIndex: 3,
            cst: "ifExpr@0..5[if statement@3..5[( x]]",
            diagnostics: [
                "warning KSWIFTK-PARSE-0004@6..9 Unterminated '(' group.",
                "error KSWIFTK-PARSE-0004@6..9 Expected then branch after 'if' condition.",
            ]
        ),
        .init(
            source: "if (x) else\nval after = 0",
            stopIndex: 5,
            cst: "ifExpr@0..11[if statement@3..6[( x )] else]",
            diagnostics: [
                "error KSWIFTK-PARSE-0004@7..11 Expected then branch after 'if' condition.",
                "error KSWIFTK-PARSE-0004@12..15 Expected branch after 'else'.",
            ]
        ),
        .init(
            source: "if (x) {",
            inBlock: true,
            stopIndex: 5,
            cst: "ifExpr@0..8[if statement@3..6[( x )] block@7..8[{]]",
            diagnostics: [
                "error KSWIFTK-PARSE-0026@8..8 Expected '}' to close block.",
            ]
        ),
        .init(
            source: "if",
            inBlock: true,
            stopIndex: 1,
            cst: "ifExpr@0..2[if]",
            diagnostics: [
                "error KSWIFTK-PARSE-0004@2..2 Expected parenthesized condition after 'if'.",
                "error KSWIFTK-PARSE-0004@2..2 Expected then branch after 'if' condition.",
            ]
        ),
        .init(
            source: "if (x) }",
            inBlock: true,
            stopIndex: 4,
            cst: "ifExpr@0..6[if statement@3..6[( x )]]",
            diagnostics: [
                "error KSWIFTK-PARSE-0004@7..8 Expected then branch after 'if' condition.",
            ]
        ),
    ]

    @Test
    func controlFlowBodyDispatchMatchesLegacyTokenKinds() throws {
        let lexed = lex("name `if` 1")
        let eof = try #require(lexed.tokens.last)
        let kinds = Keyword.allCases.map(TokenKind.keyword)
            + SoftKeyword.allCases.map(TokenKind.softKeyword)
            + Symbol.allCases.map(TokenKind.symbol)
            + lexed.tokens.map(\.kind)
            + [.missing(expected: .symbol(.lBrace)), .missing(expected: .symbol(.rParen))]

        for kind in kinds {
            let legacy: LeanParser.ControlFlowBodyDispatch = switch kind {
            case .symbol(.lBrace): .block
            case .keyword(.if): .ifStatement
            case .keyword(.when): .whenStatement
            case .keyword(.try): .tryStatement
            case .keyword(.for), .keyword(.while), .keyword(.do): .loop
            default: .inlineBody
            }
            let token = Token(kind: kind, range: eof.range)
            #expect(LeanParser.controlFlowBodyDispatch(token, diagnostics: lexed.diagnostics) == legacy)
        }
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: controlFlowBodyFixtures)
    private func controlFlowBodyPreservesLegacyCSTDiagnosticsAndStop(_ fixture: ControlFlowBodyFixture) throws {
        let source = fixture.source
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseStatement(inBlock: fixture.inBlock)

        let bytes = Array(source.utf8)
        func spell(_ range: SourceRange) -> String {
            String(decoding: bytes[range.start.offset ..< range.end.offset], as: UTF8.self)
        }
        func cst(_ id: NodeID) throws -> String {
            let node = parser.arena.node(id)
            let children = try parser.arena.children(of: id).map { child in
                switch child {
                case let .node(childID): try cst(childID)
                case let .token(tokenID): spell(try #require(parser.arena.token(tokenID)).range)
                }
            }
            return "\(node.kind)@\(node.range.start.offset)..\(node.range.end.offset)[\(children.joined(separator: " "))]"
        }

        let tree = try cst(node)
        let diagnostics = lexed.diagnostics.diagnostics.map { diagnostic in
            let range = diagnostic.primaryRange.map { "\($0.start.offset)..\($0.end.offset)" } ?? "-"
            return "\(diagnostic.severity) \(diagnostic.code)@\(range) \(diagnostic.message)"
        }
        let stopIndex = parser.stream.index
        #expect(parser.arena.tokens == Array(lexed.tokens.prefix(stopIndex)))
        #expect(tree == fixture.cst)
        #expect(diagnostics == fixture.diagnostics)
        #expect(stopIndex == fixture.stopIndex)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("while (ready(x))", true), ("loop@ while (ready)", true),
        ("do { work() } while (ready(x))", false), ("loop@ do { work() } while (ready)", false),
        ("do work() while (ready)", false), ("consume({ do work() while (again) }); while (ready)", true),
        ("if (ready)", true), ("when (value)", true), ("for (x in xs)", true), ("catch (e: E)", true),
        ("use(ready)", false), ("while (ready", false),
    ])
    func controlFlowConditionTokenTail(source: String, expected: Bool) {
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        #expect(KotlinParser.endsWithControlFlowCondition(tokens, diagnostics: lexed.diagnostics) == expected)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [false, true])
    func controlFlowConditionKeepsDoAcrossBodyNode(labeledDo: Bool) throws {
        let source = labeledDo ? "loop@ do while (ready)" : "while (ready)"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children = lexed.tokens.dropLast().map { SyntaxChild.token(parser.arena.appendToken($0)) }
        let range = try #require(lexed.tokens.last).range
        let body = SyntaxChild.node(parser.arena.appendNode(kind: .block, range: range, []))
        children.insert(body, at: labeledDo ? 3 : 0)

        #expect(parser.endsWithControlFlowCondition(children) == !labeledDo)
        #expect(parser.stream.index == 0)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [
        ("while (ready())\n    work()\n    after()", true),
        ("do { work() } while (ready())\n    after()", false),
        ("loop@ do { work() } while (ready())\n    after()", false),
    ])
    func controlFlowConditionPreservesFollowingASTStatement(source: String, standalone: Bool) throws {
        let (ast, context) = try buildASTModule(from: "fun test() {\n" + source + "\n}", includeStdlib: false)
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: context.interner))
        guard case let .block(statements, _) = function.body else {
            Issue.record("Expected a block body")
            return
        }
        try #require(statements.count == 2)
        guard case let .call(afterCallee, _, _, _) = ast.arena.expr(statements[1]),
              case let .nameRef(afterName, _) = ast.arena.expr(afterCallee)
        else {
            Issue.record("Expected the call following the loop")
            return
        }
        #expect(context.interner.resolve(afterName) == "after")

        switch ast.arena.expr(statements[0]) {
        case let .whileExpr(_, body, _, _):
            #expect(standalone)
            guard case let .call(workCallee, _, _, _) = ast.arena.expr(body),
                  case let .nameRef(workName, _) = ast.arena.expr(workCallee)
            else {
                Issue.record("Expected the next line to be the loop body")
                return
            }
            #expect(context.interner.resolve(workName) == "work")
        case .doWhileExpr:
            #expect(!standalone)
        default:
            Issue.record("Expected the first statement to be a loop")
        }
    }

    @Test(arguments: [64, 65])
    func controlFlowConditionSyntaxTailHonorsTokenLimit(count: Int) {
        let source = "while (" + String(repeating: "value ", count: count - 3) + ")"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let children = lexed.tokens.dropLast().map { SyntaxChild.token(parser.arena.appendToken($0)) }

        #expect(children.count == count)
        #expect(parser.endsWithControlFlowCondition(children) == (count == 64))
        #expect(parser.stream.index == 0)
    }
}

@Suite
struct EmptyControlFlowConditionTests {
    @Test
    func rejectsEmptyControlFlowConditionsWithoutCascading() throws {
        let source = """
        val r = if () 1 else 2
        val choice = when () { else -> 1 }
        fun main() {
            if () println(1)
            if () { println(1) } else { println(2) }
            while () println(1)
            do { println(1) } while ()
        }
        """
        let ctx = makeContextFromSource(source)
        try runFrontend(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == Array(repeating: "KSWIFTK-PARSE-0001", count: 6))
        #expect(errors.allSatisfy { $0.message == "Expected expression." })
    }

    @Test
    func keepsValidControlFlowConditions() throws {
        let source = """
        val result = when { else -> 1 }
        fun main() {
            if (true) println(1)
            while (false) println(1)
            do { println(1) } while (false)
        }
        """
        let ctx = makeContextFromSource(source)
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct IfStatementSyntaxTests {
    @Test
    func incompleteElseIfWithoutConditionAndThenBranchIsRejected() {
        let parsed = parse("if (true) { } else if")
        let errors = parsed.diagnostics.diagnostics.filter { $0.severity == .error }

        #expect(errors.map(\.code) == ["KSWIFTK-PARSE-0004", "KSWIFTK-PARSE-0004"])
        #expect(errors.map(\.message) == [
            "Expected parenthesized condition after 'if'.",
            "Expected then branch after 'if' condition.",
        ])
    }

    @Test
    func incompleteElseIfWithoutThenBranchIsRejected() {
        let parsed = parse("if (false) { } else if (true)")
        let errors = parsed.diagnostics.diagnostics.filter { $0.severity == .error }

        #expect(errors.map(\.code) == ["KSWIFTK-PARSE-0004"])
        #expect(errors.map(\.message) == ["Expected then branch after 'if' condition."])
    }

    @Test
    func completeElseIfChainRemainsAccepted() {
        let parsed = parse("if (true) { } else if (false) { } else { }")

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.filter { $0.kind == .ifExpr }.count == 2)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: ["for (i in xs) use(i)", "while (ready) work()", "do work() while (ready)"])
    func loopKeywordsStillDispatchToLoopStatements(source: String) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseStatement(inBlock: false)

        #expect(parser.arena.node(node).kind == .loopStmt)
        #expect(parser.stream.peek().kind == .eof)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct DoBodyScanLeanTests {
    @Test
    func shortDoBodyInLargeFileLeavesFollowingStatements() throws {
        let source = "fun demo() { do println(1) while (true); " + String(repeating: "1;", count: 2100) + " }"
        let (ast, _) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ast.arena.exprs.contains { if case .doWhileExpr = $0 { true } else { false } })
    }

    @Test
    func bridgeBasicConsumption() throws {
        // words [x, while] → consume 1
        let result = try #require(LeanParser.doBodyScan([2, 0, 8]))
        #expect(result == 1)
    }

    @Test
    func bridgeEOFStop() throws {
        let result = try #require(LeanParser.doBodyScan([2, 0, 0]))
        #expect(result == 2)
    }

    @Test
    func bridgeFirstWhileConsumed() throws {
        // while as first token does not stop an empty body
        let result = try #require(LeanParser.doBodyScan([2, 8, 0]))
        #expect(result == 2)
    }

    @Test
    func bridgeNestedWhileHidden() throws {
        // [lbrace, while, rbrace, while] → stops at index 3
        let result = try #require(LeanParser.doBodyScan([4, 5, 8, 6, 8]))
        #expect(result == 3)
    }

    @Test
    func bridgeSemicolonStopsAfterConsume() throws {
        // [x, semi, x] → 2
        let result = try #require(LeanParser.doBodyScan([3, 0, 16, 0]))
        #expect(result == 2)
    }

    @Test
    func bridgeStopOracleFirstToken() throws {
        // [stop, x] → 0 consumed
        let result = try #require(LeanParser.doBodyScan([2, 32, 0]))
        #expect(result == 0)
    }

    @Test
    func doWhileWithBracelessBodyParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do println(1) while (true)
        }
        """, includeStdlib: false)
        let hasDoWhile = ast.arena.exprs.contains {
            if case .doWhileExpr = $0 { return true }
            return false
        }
        #expect(hasDoWhile)
    }

    @Test
    func doWhileWithBracedBodyUnaffected() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do {
                println(1)
                println(2)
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
    func doWhileMultilineBracelessBodyParses() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do
                println(1)
            while (true)
        }
        """, includeStdlib: false)
        let hasDoWhile = ast.arena.exprs.contains {
            if case .doWhileExpr = $0 { return true }
            return false
        }
        #expect(hasDoWhile)
    }

    @Test
    func plainWhileLoopUnaffected() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            while (true) {
                println(1)
            }
        }
        """, includeStdlib: false)
        let hasWhile = ast.arena.exprs.contains {
            if case .whileExpr = $0 { return true }
            return false
        }
        #expect(hasWhile)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("; a ; ; b ;", "a b"),
        ("; f(a ; b) ;", "f(a ; b)"),
        ("{ f(); { g(); h() }; i() } ;", "{ f(); { g(); h() }; i() }"),
        ("f({ a; b }, c; d); e", "f({ a; b }, c; d) e"),
        ("; a[b; c]; d", "a[b; c] d"),
        ("x < y; z", "x < y z"),
        ("; ;", ""),
    ])
    func delegateSemicolonFilterKeepsNestedTokensInOrder(source: String, expected: String) {
        let lexed = lex("by \(source)")
        let filtered = LeanParser.filterDelegateExpressionSemicolons(
            lexed.tokens.dropFirst().dropLast(), diagnostics: lexed.diagnostics
        )
        #expect(filtered?.map(\.kind) == lex("by \(expected)").tokens.dropFirst().dropLast().map(\.kind))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func delegateSemicolonsPreserveBlockStatementsAndClassBody() throws {
        let (ast, context) = try buildASTModule(
            from: "class Box : I by if (ready) { first(); second() } else { third() } { fun member() = 1 }",
            includeStdlib: false
        )
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let delegate = try #require(box.superTypeEntries.first?.delegateExpression)
        guard case let .ifExpr(_, thenExpr, _, _) = ast.arena.expr(delegate),
              case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(thenExpr)
        else {
            Issue.record("Expected an if expression with a block in the delegate")
            return
        }
        #expect(statements.count + (trailingExpr == nil ? 0 : 1) == 2)
        #expect(box.memberFunctions.count == 1)
        assertExpectedDiagnostics([], in: context)
    }

    @Test
    func delegateSemicolonLeavesFollowingClassSeparate() throws {
        let (ast, context) = try buildASTModule(
            from: "class Box(d: I) : I by d; class Next", includeStdlib: false
        )
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let expression = try #require(box.superTypeEntries.first?.delegateExpression)
        guard case let .nameRef(name, _) = ast.arena.expr(expression) else {
            Issue.record("Expected a reference to the delegate")
            return
        }
        #expect(context.interner.resolve(name) == "d")
        #expect(firstClassDecl(named: "Next", in: ast, interner: context.interner) != nil)
        assertExpectedDiagnostics([], in: context)
    }

    @Test
    func delegateSemicolonInsideParenthesizedSuffixIsRetained() {
        // Semicolons nested in parentheses are part of the expression tokens and must
        // survive filtering so downstream validation can act on faithful input.
        let lexed = lex("by (d;).next()")
        let filtered = LeanParser.filterDelegateExpressionSemicolons(
            lexed.tokens.dropFirst().dropLast(), diagnostics: lexed.diagnostics
        )
        #expect(filtered?.map(\.kind) == lexed.tokens.dropFirst().dropLast().map(\.kind))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

}

@Suite
struct ForLoopVariableSyntaxTests {
    @Test(arguments: ["var", "val"])
    func declarationModifiersAreRejected(modifier: String) throws {
        let source = "fun main() { for (\(modifier) i in 1..3) {} }"
        let parsed = parse(source)
        let diagnostic = try #require(parsed.diagnostics.diagnostics.first)

        #expect(parsed.diagnostics.diagnostics.count == 1)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0021")
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "A for-loop variable cannot be declared with 'val' or 'var'.")
        let range = try #require(diagnostic.primaryRange)
        #expect(String(decoding: Array(source.utf8)[range.start.offset ..< range.end.offset], as: UTF8.self) == modifier)
    }

    @Test(arguments: [
        "for (i in 1..3) {}",
        "for (i: Int in 1..3) {}",
    ])
    func implicitAndTypedLoopVariablesRemainValid(loop: String) {
        let parsed = parse("fun main() { \(loop) }")

        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}
