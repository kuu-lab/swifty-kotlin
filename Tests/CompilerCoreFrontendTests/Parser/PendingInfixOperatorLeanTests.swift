#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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
#endif
