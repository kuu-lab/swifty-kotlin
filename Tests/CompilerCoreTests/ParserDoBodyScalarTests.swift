@testable import CompilerCore
import Testing

@Suite
struct ParserDoBodyScalarTests {
    @Test func terminatorsAndNewlineContinuationsUseTheExistingPolicies() throws {
        let loc = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: loc, end: loc)
        let vectors: [(TokenKind, TokenKind, Bool, Bool, Bool)] = [
            (.symbol(.rBrace), .eof, false, true, true),
            (.eof, .eof, true, true, true),
            (.symbol(.rParen), .eof, true, false, false),
            (.symbol(.comma), .eof, true, false, false),
            (.symbol(.dot), .eof, true, false, false),
            (.keyword(.while), .symbol(.lParen), true, false, true),
            (.identifier(StringInterner().intern("label")), .symbol(.at), false, false, true),
        ]
        for (kind, next, newline, stops, splits) in vectors {
            let facts = try #require(LeanParser.doBodyTokenFacts(
                Token(kind: kind, range: range), next: Token(kind: next, range: range),
                hasLeadingNewline: newline
            ))
            #expect(facts.stops == stops)
            #expect(facts.splits == splits)
        }
    }
}
