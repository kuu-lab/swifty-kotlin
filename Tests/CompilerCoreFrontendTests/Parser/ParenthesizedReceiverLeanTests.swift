@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
