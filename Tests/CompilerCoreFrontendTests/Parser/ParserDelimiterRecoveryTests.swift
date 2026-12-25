#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct UnclosedStatementDelimiterLeanTests {

    @Test
    func multilineParenthesizedExpressionStillFormsOneStatement() throws {
        let source = """
        fun main() {
            foo(
                1
            )
            val x = 2
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.severity == .error })
        #expect(!ast.files.isEmpty)
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ParserBalancedRecoveryTests {}

extension ParserBalancedRecoveryTests {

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

extension ParserBalancedRecoveryTests {
    @Test(arguments: [
        ("", false, 0),
        ("", true, 0),
        ("} next val value", false, 1),
        ("}\n} next", false, 1),
        ("}", false, 1),
        ("} next", true, 0),
        ("val value", false, 0),
        (";", true, 0),
        ("junk\nnext", true, 1),
        ("junk\nnext", false, 2),
        ("junk ; next", true, 1),
        ("junk ; next", false, 3),
        ("junk } next", true, 1),
        ("junk } next", false, 3),
        ("junk catch e", true, 1),
        ("junk finally {}", true, 1),
        ("junk else next", true, 1),
        ("junk enum class Entry", false, 2),
        ("junk companion object Member", false, 2),
        ("junk\nprivate val value", false, 2),
        ("junk import path", false, 1),
    ])
    func recoveryStopsAtExpectedToken(source: String, inBlock: Bool, skipped: Int) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()

        parser.skipToSynchronizationPoint(inBlock: inBlock, into: &children, range: &range)

        #expect(parser.stream.index == skipped)
        #expect(parser.stream.peek() == lexed.tokens[skipped])
        #expect(children.count == skipped)
        if skipped == 0 {
            #expect(range.value == nil)
            #expect(lexed.diagnostics.diagnostics.isEmpty)
        } else {
            #expect(range.value == SourceRange(start: lexed.tokens[0].range.start, end: lexed.tokens[skipped - 1].range.end))
            #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0006"])
            #expect(lexed.diagnostics.diagnostics.map(\.message) == ["Skipped \(skipped) unexpected token(s)."])
        }
    }
}
#endif
