#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct EnumBodyLeanParityTests {
    @Test
    func semicolonEndsEntriesAndDispatchDoesNotMoveTheCursor() throws {
        let lexed = lex("; AFTER")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        let separator = try #require(LeanParser.enumBodyDispatch(parser, entryListEnded: false))
        #expect(separator.action == .separator)
        #expect(separator.entryListEnded)
        #expect(parser.stream.index == 0)

        _ = parser.stream.advance()
        let statement = try #require(LeanParser.enumBodyDispatch(parser, entryListEnded: separator.entryListEnded))
        #expect(statement.action == .statement)
        #expect(statement.entryListEnded)
        #expect(parser.stream.index == 1)
    }

    @Test(arguments: [
        ("}", LeanParser.EnumBodyAction.close),
        ("", LeanParser.EnumBodyAction.eof),
    ])
    func closeAndEOFDispatchLeaveRecoveryToSwift(source: String, expected: LeanParser.EnumBodyAction) throws {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let decision = try #require(LeanParser.enumBodyDispatch(parser, entryListEnded: false))

        #expect(decision.action == expected)
        #expect(parser.stream.index == 0)
    }
}

#endif
