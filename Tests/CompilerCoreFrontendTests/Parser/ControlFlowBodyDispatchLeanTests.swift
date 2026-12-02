@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
