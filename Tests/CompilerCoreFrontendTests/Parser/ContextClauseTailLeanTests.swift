@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("context(x: (T) -> U)", nil as Int?, true), ("context()", nil, true),
        ("value.context(x)", nil, false), ("value?.context(x)", nil, false),
        ("`context`(x)", nil, false), ("context(x", nil, false),
        ("context(x) + y", nil, false), ("(x)", nil, false),
        ("context(x)", 0, true), ("context(x)", 1, false), ("context(x)", 4, false),
    ])
    func contextClauseTailRequiresACompleteUnqualifiedClause(
        source: String, nodeIndex: Int?, expected: Bool
    ) throws {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children = lexed.tokens.dropLast().map { SyntaxChild.token(parser.arena.appendToken($0)) }
        if let nodeIndex {
            let range = try #require(lexed.tokens.last).range
            children.insert(.node(parser.arena.appendNode(kind: .statement, range: range, [])), at: nodeIndex)
        }
        #expect(LeanParser.consumedTokensEndWithContextClause(parser, children: children) == expected)
        #expect(parser.stream.index == 0)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
