#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct PendingInfixOperatorLeanTests {
    private static let oraclePath = ProcessInfo.processInfo.environment["KSWIFTK_PENDING_INFIX_ORACLE"]

    private struct OracleCase: Decodable {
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
}
#endif
