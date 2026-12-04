#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct EnumBodyLeanParityTests {
    @Test(arguments: [
        "{ FIRST(1), @Tag SECOND(2) { fun label() = 2 }; companion object { fun count() = 2 }; init { count() }; compute() }",
        "{ A, B; private val count = 1; companion object { fun count() = 2 } }",
        "{ A } trailing",
        "{ A, @Tag B(1); companion object { fun count() = 2 }",
    ])
    func enumBodyDispatchMatchesLegacySwift(source: String) {
        let lean = enumBodySnapshot(source, useLegacySwiftDispatch: false)
        let legacy = enumBodySnapshot(source, useLegacySwiftDispatch: true)
        #expect(lean == legacy, Comment(rawValue: source.debugDescription))
    }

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

    private struct EnumBodySnapshot: Equatable {
        let root: SyntaxNode
        let nodes: [SyntaxNode]
        let children: [SyntaxChild]
        let tokens: [Token]
        let parserIndex: Int
        let nextToken: TokenKind
        let diagnostics: [String]
    }

    private func enumBodySnapshot(_ source: String, useLegacySwiftDispatch: Bool) -> EnumBodySnapshot {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let root = useLegacySwiftDispatch
            ? parseEnumBodyWithLegacySwiftDispatch(parser)
            : parser.parseEnumBody()
        return EnumBodySnapshot(
            root: parser.arena.node(root),
            nodes: parser.arena.nodes,
            children: parser.arena.children,
            tokens: parser.arena.tokens,
            parserIndex: parser.stream.index,
            nextToken: parser.stream.peek().kind,
            diagnostics: lexed.diagnostics.diagnostics.map {
                "\($0.code)|\($0.severity)|\($0.message)|\(String(describing: $0.primaryRange))"
            }
        )
    }
}

private func parseEnumBodyWithLegacySwiftDispatch(_ parser: KotlinParser) -> NodeID {
    var children: [SyntaxChild] = []
    var range = RangeAccumulator()
    guard parser.consumeIfSymbol(.lBrace, into: &children, range: &range) else {
        return parser.arena.appendNode(kind: .block, range: range.value ?? parser.invalidRange, children)
    }

    var entryListEnded = false
    var closed = false
    while !parser.stream.atEOF() {
        let token = parser.stream.peek()
        if case .symbol(.rBrace) = token.kind {
            _ = parser.consumeToken(into: &children, range: &range)
            closed = true
            break
        }

        if LeanParser.enumBodyStartsDeclaration(parser) {
            children.append(.node(parser.parseDeclaration()))
            continue
        }
        if !entryListEnded,
           parser.isIdentifierLike(token.kind) || LeanParser.enumEntryStartsAfterLeadingAnnotations(parser)
        {
            children.append(.node(parser.parseEnumEntryDeclaration()))
            continue
        }
        if token.kind == .symbol(.comma) || token.kind == .symbol(.semicolon) {
            if token.kind == .symbol(.semicolon) {
                entryListEnded = true
            }
            _ = parser.consumeToken(into: &children, range: &range)
            continue
        }
        children.append(.node(parser.parseStatement(inBlock: true)))
    }

    if !closed {
        parser.reportUnclosedBlock(lastRange: range.value)
    }
    return parser.arena.appendNode(kind: .block, range: range.value ?? parser.invalidRange, children)
}
#endif
