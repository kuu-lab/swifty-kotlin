#if canImport(Testing)
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {

    @Test
    func balancedGroupContracts() {
        let cases: [(source: String, parameters: Bool, whenSubject: Bool, consumed: Int, warning: Bool)] = [
            ("( a [ 1 { 2 } ] ) tail", false, false, 9, false),
            ("(\nval subject: T = value ) tail", false, true, 8, false),
            ("( x: Any =\nfun () {}\nfun after() {}", true, false, 10, true),
            ("( x: Int\nval after = 1", true, false, 4, true),
            ("( [ )", false, false, 3, true),
            ("missing", false, false, 0, false),
        ]
        for fixture in cases {
            let lexed = lex("prefix anchor " + fixture.source)
            let parser = groupParser(lexed.tokens, interner: lexed.interner)
            let start = parser.stream.index
            let node = parser.parseBalancedGroup(
                opening: .lParen, closing: .rParen,
                allowsValueParameters: fixture.parameters, allowsWhenSubjectVariable: fixture.whenSubject
            )
            let end = start + fixture.consumed
            #expect(parser.stream.index == end, "\(fixture.source)")
            #expect(parser.arena.node(node).kind == .statement)
            #expect(parser.arena.tokens == Array(lexed.tokens[start..<end]))
            #expect(parser.diagnostics.diagnostics.map(\.code) == (fixture.warning ? ["KSWIFTK-PARSE-0004"] : []))
            if fixture.warning {
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[end].range)
            }
        }
    }

    private func groupParser(_ tokens: [Token], interner: StringInterner) -> KotlinParser {
        let parser = KotlinParser(tokens: tokens, interner: interner, diagnostics: DiagnosticEngine())
        _ = parser.stream.advance()
        parser.lastConsumedToken = parser.stream.advance()
        return parser
    }

}
#endif
