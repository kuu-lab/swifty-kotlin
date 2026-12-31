@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BacktickedIdentifierRecoveryTests {
    @Test(arguments: [
        ("", "Empty backticked identifier." as String?),
        ("a\nb", "Line break in backticked identifier."),
        ("a\rb", "Line break in backticked identifier."),
        ("a\r\nb", "Line break in backticked identifier."),
        ("when", nil),
        ("two words", nil),
        ("猫", nil),
    ])
    func closedBodyRetainsExactRecoveredTokenAndFollowingSource(body: String, message: String?) {
        let source = "`\(body)` tail"
        let result = lex(source)
        let end = body.utf8.count + 2
        #expect(result.tokens.map(\.kind) == [
            .backtickedIdentifier(result.interner.intern(body)),
            .identifier(result.interner.intern("tail")), .eof,
        ])
        #expect(result.tokens.map { $0.range.start.offset } == [0, end + 1, end + 5])
        #expect(result.tokens.map { $0.range.end.offset } == [end, end + 5, end + 5])
        #expect(result.tokens[1].leadingTrivia == [.spaces(1)])
        expectDiagnostic(result.diagnostics, message: message, range: result.tokens[0].range)
    }

    @Test(arguments: [
        ("", "Empty backticked identifier." as String?),
        ("a\nb", "Line break in backticked identifier."),
        ("a\rb", "Line break in backticked identifier."),
        ("a\r\nb", "Line break in backticked identifier."),
        ("when", nil),
        ("two words", nil),
        ("猫", nil),
    ])
    func templateBodiesKeepRecoveredTokenAndFollowingSource(body: String, message: String?) throws {
        for (prefix, suffix) in [
            ("\"${", "}\" tail"),
            ("\"\"\"${", "}\"\"\" tail"),
            ("$$\"$${", "}\" tail"),
        ] {
            let result = lex(prefix + "`" + body + "`" + suffix)
            let token = try #require(result.tokens.first {
                $0.kind == .backtickedIdentifier(result.interner.intern(body))
            })
            #expect(token.range.start.offset == prefix.utf8.count)
            #expect(token.range.end.offset == prefix.utf8.count + body.utf8.count + 2)
            #expect(result.tokens.dropLast().last?.kind == .identifier(result.interner.intern("tail")))
            #expect(result.tokens.dropLast().last?.range.end.offset == prefix.utf8.count + body.utf8.count + 2 + suffix.utf8.count)
            #expect(result.tokens.filter { $0.kind == .templateExprStart }.count == 1)
            #expect(result.tokens.filter { $0.kind == .templateExprEnd }.count == 1)
            expectDiagnostic(result.diagnostics, message: message, range: token.range)
        }
    }

    @Test
    func missingDelimiterRetainsExistingEOFRecoveryAndOnlyUnterminatedDiagnostic() throws {
        let source = "`a\r\nb\nfun following() = 2"
        let result = lex(source)
        let token = try #require(result.tokens.first)
        #expect(result.tokens.count == 2)
        #expect(token.kind == .backtickedIdentifier(result.interner.intern(String(source.dropFirst()))))
        #expect(token.range.start.offset == 0)
        #expect(token.range.end.offset == source.utf8.count)
        expectDiagnostic(result.diagnostics, message: "Unterminated backticked identifier.", range: token.range)
    }

    private func expectDiagnostic(_ diagnostics: DiagnosticEngine, message: String?, range: SourceRange) {
        let expected = message.map {
            [Diagnostic(severity: .error, code: "KSWIFTK-LEX-0002", message: $0, primaryRange: range, secondaryRanges: [])]
        } ?? []
        #expect(diagnostics.diagnostics == expected)
    }
}
