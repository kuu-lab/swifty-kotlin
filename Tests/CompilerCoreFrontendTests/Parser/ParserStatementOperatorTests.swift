@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        (TokenKind.symbol(.dot), true),
        (.symbol(.questionDot), true),
        (.symbol(.questionColon), true),
        (.symbol(.ampAmp), true),
        (.symbol(.barBar), true),
        (.keyword(.else), true),
        (.keyword(.catch), true),
        (.keyword(.finally), true),
        (.keyword(.as), true),
        (.symbol(.plus), false),
        (.symbol(.minus), false),
        (.symbol(.doubleColon), false),
        (.symbol(.comma), false),
        (.symbol(.questionQuestion), false),
        (.symbol(.lParen), false),
        (.symbol(.assign), false),
        (.softKeyword(.by), false),
        (.keyword(.in), false),
        (.eof, false),
    ])
    func leadingNewlineContinuationContracts(kind: TokenKind, continues: Bool) {
        let lexed = lex("anchor")
        let token = Token(kind: kind, range: lexed.tokens[0].range, leadingTrivia: [.newline])

        #expect(LeanParser.continuesExpressionBeforeNewline(token, diagnostics: lexed.diagnostics) == continues)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [
        (".other", true),
        ("?.other", true),
        ("?: 2", true),
        ("&& other", true),
        ("|| other", true),
        ("as Any", true),
        ("+ 2", false),
        ("- 2", false),
    ])
    func leadingNewlineContinuationInPropertyTail(suffix: String, continues: Bool) throws {
        let firstLine = "val sample = 1"
        let source = firstLine + "\n" + suffix
        let parsed = parse(source)
        let property = try #require(parsed.arena.nodes.first { $0.kind == .propertyDecl })

        #expect(property.range.end.offset == (continues ? source.utf8.count : firstLine.utf8.count))
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [
        (TokenKind.softKeyword(.by), true),
        (.keyword(.as), true),
        (.keyword(.else), true),
        (.symbol(.plus), true),
        (.symbol(.minus), true),
        (.symbol(.notTripleEqual), true),
        (.symbol(.slashAssign), true),
        (.symbol(.dotDotLt), true),
        (.symbol(.questionColon), true),
        (.symbol(.doubleColon), true),
        (.keyword(.catch), false),
        (.keyword(.finally), false),
        (.keyword(.in), false),
        (.softKeyword(.where), false),
        (.symbol(.lessThan), false),
        (.symbol(.plusPlus), false),
        (.symbol(.lParen), false),
        (.symbol(.bangBang), false),
        (.eof, false),
    ])
    func newlineContinuationContracts(kind: TokenKind, continues: Bool) {
        let lexed = lex("anchor")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()

        #expect(LeanParser.continuesExpressionAfterNewline(parser, kind: kind) == continues)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct PendingInfixOperatorLeanTests {
    private static let oraclePath = ProcessInfo.processInfo.environment["KSWIFTK_PENDING_INFIX_ORACLE"]
    private static let legacyOracleURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/PendingInfixLegacyOracle.json")

    private struct OracleCase: Decodable {
        let source: String
        let tokenCount: Int
        let accepted: Bool
        let stop: Int
    }

    private struct LegacyOracleCase: Decodable {
        let source: String
        let tokenCount: Int
        let accepted: Bool
        let stop: Int
    }

    @Test(.enabled(if: oraclePath != nil))
    func matchesLeanOracle() throws {
        let path = try #require(Self.oraclePath)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let cases = try JSONDecoder().decode([OracleCase].self, from: data)
        try #require(cases.count == 797)

        for oracleCase in cases {
            let lexed = lex(oracleCase.source)
            let tokens = Array(lexed.tokens.dropLast())
            let source = Comment(rawValue: oracleCase.source.debugDescription)
            try #require(lexed.diagnostics.diagnostics.isEmpty, source)
            try #require(tokens.count == oracleCase.tokenCount, source)

            let flat = try #require(LeanParser.pendingInfixScan(tokens), source)
            #expect(flat.accepted == oracleCase.accepted, source)
            #expect(flat.stopOffset == oracleCase.stop, source)
            #expect(KotlinParser.endsWithPendingInfixOperator(tokens) == oracleCase.accepted, source)

            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
            let children = tokens.map { SyntaxChild.token(parser.arena.appendToken($0)) }
            let syntax = try #require(LeanParser.pendingInfixScan(parser, children: children), source)
            #expect(syntax.accepted == oracleCase.accepted, source)
            #expect(syntax.stopOffset == oracleCase.stop, source)
            #expect(parser.endsWithPendingInfixOperator(children) == oracleCase.accepted, source)
            #expect(parser.diagnostics.diagnostics.isEmpty, source)
        }
    }

    @Test
    func matchesPreviousSwiftOracle() throws {
        let data = try Data(contentsOf: Self.legacyOracleURL)
        let cases = try JSONDecoder().decode([LegacyOracleCase].self, from: data)
        try #require(cases.count == 797)

        for legacyCase in cases {
            let lexed = lex(legacyCase.source)
            let tokens = Array(lexed.tokens.dropLast())
            let source = Comment(rawValue: legacyCase.source.debugDescription)
            try #require(tokens.count == legacyCase.tokenCount, source)
            let scan = try #require(LeanParser.pendingInfixScan(tokens), source)
            #expect(scan.accepted == legacyCase.accepted, source)
            #expect(scan.stopOffset == legacyCase.stop, source)
        }
    }

    @Test
    func syntaxChildrenStopAtThePreviousNode() {
        let lexed = lex("a b or")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        let beforeNode = SyntaxChild.token(parser.arena.appendToken(lexed.tokens[0]))
        let node = parser.arena.appendNode(kind: .statement, range: lexed.tokens[0].range, [])
        let afterNode = lexed.tokens.dropFirst().dropLast().map { SyntaxChild.token(parser.arena.appendToken($0)) }
        let children = [beforeNode, .node(node)] + afterNode

        #expect(KotlinParser.endsWithPendingInfixOperator(lexed.tokens.dropLast()) == false)
        #expect(parser.endsWithPendingInfixOperator(children))
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func pendingInfixNewlinePreservesFollowingDeclarationAndDiagnostics() {
        let parsed = parse("""
        fun values() {
            val result = left or
                right
            val qualified = receiver.member or
                other
            val called = invoke() or
                next
            val grouped = (left + right) or
                another
            val after = 2
        }
        """)

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .propertyDecl } == 5)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test
    func lambdaBoundaryKeepsPendingInfixRightOperandInCST() throws {
        let source = "fun mask(): Int { return run { 1 } or (2) or\n    4 }"
        let parsed = parse(source)
        #expect(parsed.diagnostics.diagnostics.isEmpty)

        let returnOffset = try #require(parsed.tokens.first { $0.kind == .keyword(.return) }?.range.start.offset)
        let rightOperandOffset = try #require(parsed.tokens.first { $0.kind == .intLiteral("4") }?.range.start.offset)

        func tokenOffsets(in nodeID: NodeID) -> [Int] {
            parsed.arena.children(of: nodeID).flatMap { child in
                switch child {
                case let .token(tokenID):
                    return parsed.arena.token(tokenID).map { [$0.range.start.offset] } ?? []
                case let .node(childID):
                    return tokenOffsets(in: childID)
                }
            }
        }

        let returnStatement = try #require(parsed.arena.nodes.enumerated().first { index, node in
            guard node.kind == .statement else { return false }
            let offsets = tokenOffsets(in: NodeID(rawValue: Int32(index)))
            return offsets.contains(returnOffset) && offsets.contains(rightOperandOffset)
        })
        #expect(returnStatement.element.kind == .statement)
    }

    @Test
    func lambdaBoundaryKeepsPendingInfixRightOperandInAST() throws {
        let (ast, context) = try buildASTModule(
            from: """
            fun mask(): Int {
                return run { 1 } or (2) or
                    4
            }
            """,
            includeStdlib: false
        )
        #expect(context.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "mask", in: ast, interner: context.interner))
        guard case let .block(statements, _) = function.body,
              let returnStatement = statements.first,
              case let .returnExpr(value?, _, _) = ast.arena.expr(returnStatement)
        else {
            Issue.record("Expected a return statement with a value in mask().")
            return
        }
        guard case let .memberCall(_, callee, _, arguments, _) = ast.arena.expr(value) else {
            Issue.record("Expected the final infix call in the return value.")
            return
        }
        #expect(context.interner.resolve(callee) == "or")
        let rightOperand = try #require(arguments.first).expr
        guard case let .intLiteral(value, _) = ast.arena.expr(rightOperand) else {
            Issue.record("Expected 4 as the final infix call's right operand.")
            return
        }
        #expect(value == 4)
    }
}

@Suite
struct StatementKindLeanTests {
    @Test
    func bridgeControlKindsPreserved() throws {
        // if=1 when=2 try=3 preserved regardless of children
        #expect(try #require(LeanParser.statementKind([1, 0])) == 1)
        #expect(try #require(LeanParser.statementKind([2, 2, 1, 2])) == 2)
        #expect(try #require(LeanParser.statementKind([3, 1, 0])) == 3)
    }

    @Test
    func bridgeCallCandidateWithParenStaysCall() throws {
        // callExpr candidate (4) with lParen child bit (2) → 4
        #expect(try #require(LeanParser.statementKind([4, 2, 0, 2])) == 4)
    }

    @Test
    func bridgeCallCandidateWithBlockStaysCall() throws {
        #expect(try #require(LeanParser.statementKind([4, 1, 1])) == 4)
    }

    @Test
    func bridgeCallCandidateWithoutParensCollapses() throws {
        #expect(try #require(LeanParser.statementKind([4, 2, 0, 0])) == 0)
        #expect(try #require(LeanParser.statementKind([4, 0])) == 0)
    }

    @Test
    func bridgeOtherLeadingIsStatement() throws {
        #expect(try #require(LeanParser.statementKind([0, 1, 3])) == 0)
    }

    @Test
    func functionCallParsesAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            println(1)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func trailingLambdaCallParsesAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            run {
                println(1)
            }
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func bareIdentifierStatementParsesAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            val x = 1
            x
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func ifWhenTryStatementsParseAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true) println(1)
            when (1) {
                1 -> println(1)
                else -> println(2)
            }
            try {
                println(1)
            } catch (e: Exception) {
                println(2)
            }
        }
        """, includeStdlib: false)
        _ = ast
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        (TokenKind.eof, true, true),
        (.symbol(.rBrace), true, true),
        (.symbol(.at), false, true),
        (.keyword(.val), false, true),
        (.keyword(.fun), false, true),
        (.keyword(.object), false, true),
        (.keyword(.private), false, true),
        (.keyword(.enum), false, true),
        (.keyword(.import), false, true),
        (.keyword(.return), false, true),
        (.keyword(.companion), false, false),
        (.keyword(.throw), false, false),
        (.keyword(.else), false, false),
        (.softKeyword(.context), false, false),
        (.symbol(.semicolon), false, false),
        (.symbol(.lBrace), false, false),
    ])
    func statementStopContracts(kind: TokenKind, always: Bool, afterTopLevelNewline: Bool) {
        let lexed = lex("anchor")
        for inBlock in [false, true] {
            for newline in [false, true] {
                let token = Token(kind: kind, range: lexed.tokens[0].range, leadingTrivia: newline ? [.newline] : [])
                let expected = always || (!inBlock && newline && afterTopLevelNewline)
                #expect(LeanParser.shouldStopStatementBefore(
                    token, inBlock: inBlock, hasLeadingNewline: newline, diagnostics: lexed.diagnostics
                ) == expected)
            }
        }
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: ["context", "annotation", "modifier"])
    func exhaustedTopLevelLookaheadRecoversThroughParseFile(prefix: String) throws {
        let work = KotlinParser.declarationLookaheadWorkLimit
        let exhausted = switch prefix {
        case "context": "context(" + String(repeating: "x, ", count: work) + "x)"
        case "annotation": "@Tag(" + String(repeating: "1, ", count: work) + "1)"
        default: String(repeating: "private\n", count: work + 1)
        }
        let source = exhausted + "\nfun after() {}"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let parsed = parser.parseFile()
        let root = parsed.arena.node(parsed.root)
        let functions = parsed.arena.children(of: parsed.root).compactMap { child -> NodeID? in
            guard case let .node(id) = child, parsed.arena.node(id).kind == .funDecl else { return nil }
            return id
        }
        #expect(functions.count == 1)
        let function = try #require(functions.first)
        let keywordOffsets = parsed.arena.children(of: function).compactMap { child -> Int? in
            guard case let .token(id) = child,
                  let token = parsed.arena.token(id), token.kind == .keyword(.fun)
            else { return nil }
            return token.range.start.offset
        }

        #expect(root.kind == .script)
        #expect(keywordOffsets == [exhausted.utf8.count + 1])
        #expect(lexed.diagnostics.diagnostics.count { $0.code == "KSWIFTK-PARSE-0007" } == 1)
        #expect(!lexed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0032" })
        #expect(parser.stream.index == lexed.tokens.count - 1)
        #expect(parser.stream.peek().kind == .eof)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("junk fun next", 0, 0, 1 as Int?, false),
        ("junk\nval next", 0, 0, 1, false),
        ("junk", 0, 0, 1, false),
        ("} fun next", 0, 0, 1, false),
        ("fun next", 0, 0, 0, true),
        ("val next", 0, 0, 0, true),
        ("anchor fun next", 1, 1, 0, true),
        ("anchor fun next", 0, 1, nil, false),
        ("anchor", 0, 1, nil, false),
        ("", 0, 0, 0, false),
    ])
    func topLevelRecoverySelectsOnlyRequiredAction(
        source: String, before: Int, after: Int, skipped: Int?, forceAdvance: Bool
    ) {
        let lexed = lex(source)
        for tokens in [lexed.tokens, Array(lexed.tokens.dropLast())] {
            let parser = KotlinParser(tokens: tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            for _ in 0..<after {
                _ = parser.stream.advance()
            }
            let plan = LeanParser.topLevelRecovery(parser, before: before)
            #expect(plan?.skippedCount == skipped)
            #expect((plan?.forceAdvance ?? false) == forceAdvance)
            #expect(parser.stream.index == after)
            #expect(parser.arena.tokens.isEmpty)
        }
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func extraneousTopLevelBraceRecoversBeforeNextDeclaration() throws {
        let source = "}\nfun after() {}"
        let parsed = parse(source)
        let nodes = parsed.arena.children(of: parsed.root).compactMap { child -> SyntaxNode? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id)
        }
        #expect(nodes.map(\.kind) == [.statement, .funDecl])
        #expect(nodes.first?.range.end.offset == 1)
        #expect(nodes.last?.range.start.offset == 2)
        let diagnostic = try #require(parsed.diagnostics.diagnostics.first)
        #expect(parsed.diagnostics.diagnostics.count == 1)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0006")
        #expect(diagnostic.message == "Skipped 1 unexpected token(s).")
        #expect(diagnostic.primaryRange == parsed.tokens[0].range)
        #expect(!parsed.arena.tokens.contains { $0.kind == .eof })
    }
}
