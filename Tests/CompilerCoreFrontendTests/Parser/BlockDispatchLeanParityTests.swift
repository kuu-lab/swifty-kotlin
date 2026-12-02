#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BlockDispatchLeanParityTests {
    private struct CorpusCase: Decodable {
        let source: String
    }

    private static let oraclePath = ProcessInfo.processInfo.environment["KSWIFTK_TYPE_ARGUMENTS_ORACLE"]

    @Test(.enabled(if: oraclePath != nil))
    func existingCorpusMatchesLegacySwift() throws {
        let path = try #require(Self.oraclePath)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let cases = try JSONDecoder().decode([CorpusCase].self, from: data)
        try #require(cases.count == 791)

        for fixture in cases {
            let source = "{\n" + fixture.source + "\n} tail"
            compareBlock(source, isClassBody: false)
            compareBlock(source, isClassBody: true)
        }
        print("Compared \(cases.count) corpus cases in both class and executable blocks.")
    }

    @Test(arguments: [
        ("{} val after = 1", false),
        ("{", false),
        ("missing", false),
        ("{ fun first() {} fun second() {} } tail", true),
        ("{ fun first(): Unit companion object {} } tail", true),
        ("{ val first = 1; @Anno constructor() : this(0) }", true),
        ("{ constructor() {} }", true),
        ("{ constructor(); constructor@ for (value in values) {} }", false),
        ("{ constructor@ for (value in values) {} }", true),
        ("{ work() val sameLine = 1\nval nextLine = 2; val afterSemicolon = 3 }", false),
        ("{ object : Base {}; fun (x: Int) = x\nfun named() {} }", false),
        ("{ @Anno fun (x: Int) = x\n@Anno val named = 1 }", false),
        ("{ context(x: T) fun named() {}\ncontext(x) }", false),
        ("{ @Anno(\nval next = 1\n} tail", false),
        ("{ if (flag) { val nested = 1 } else { object {} }", false),
    ])
    func sameLineAndRecoveryCasesMatchLegacySwift(source: String, isClassBody: Bool) {
        compareBlock(source, isClassBody: isClassBody)
    }

    @Test
    func prefixBudgetDiagnosticMatchesLegacySwift() {
        let prefix = String(repeating: "@Anno ", count: KotlinParser.declarationLookaheadWorkLimit + 1)
        compareBlock("{ " + prefix + "val item = 1 } tail", isClassBody: false)
    }

    @Test(arguments: [
        ("", 0, false),
        ("} tail", 0, false),
        ("junk } tail", 1, false),
        ("junk", 1, false),
        ("junk\nval tail = 1", 1, false),
        ("; tail", 0, true),
        ("else tail", 0, true),
    ])
    func recoveryPlanPreservesBoundaries(source: String, skippedCount: Int, forceAdvance: Bool) throws {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let plan = try #require(LeanParser.blockRecovery(parser))

        #expect(plan.skippedCount == skippedCount)
        #expect(plan.forceAdvance == forceAdvance)
        #expect(parser.stream.index == 0)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    private func compareBlock(_ source: String, isClassBody: Bool) {
        let lexed = lex(source)
        let legacy = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        let migrated = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        let expected = legacy.parseLegacyBlock(isClassBody: isClassBody)
        let actual = migrated.parseBlock(isClassBody: isClassBody)
        let input = Comment(rawValue: source.prefix(160).debugDescription)

        #expect(actual == expected, input)
        #expect(migrated.arena.nodes == legacy.arena.nodes, input)
        #expect(migrated.arena.children == legacy.arena.children, input)
        #expect(migrated.arena.tokens == legacy.arena.tokens, input)
        #expect(migrated.diagnostics.diagnostics == legacy.diagnostics.diagnostics, input)
        #expect(migrated.stream.index == legacy.stream.index, input)
        #expect(migrated.stream.peek() == legacy.stream.peek(), input)
    }
}

// The previous Swift block loop is the parity reference. It shares the
// subparsers so the comparison isolates the block dispatch and recovery.
private extension KotlinParser {
    func parseLegacyBlock(isClassBody: Bool = false) -> NodeID {
        guard enterNesting() else {
            return recoverFromNestingLimit(inBlock: true, kind: .block)
        }
        defer { leaveNesting() }

        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        guard consumeIfSymbol(.lBrace, into: &children, range: &range) else {
            return arena.appendNode(kind: .block, range: range.value ?? invalidRange, children)
        }

        var atBlockStart = true
        var closed = false

        while !stream.atEOF() {
            let token = stream.peek()
            if case .symbol(.rBrace) = token.kind {
                _ = consumeToken(into: &children, range: &range)
                closed = true
                break
            }
            if isLabelStart {
                children.append(.node(parseStatement(inBlock: true)))
                atBlockStart = false
                continue
            }
            if isClassBody,
               token.kind == .keyword(.constructor) || token.kind == .softKeyword(.constructor)
            {
                children.append(.node(parseConstructorDeclaration()))
                atBlockStart = false
                continue
            }
            let precededBySemicolon = lastConsumedToken?.kind == .symbol(.semicolon)
            let precededByBlockClose = lastConsumedToken?.kind == .symbol(.rBrace)
            let startsCompanionMember = isClassBody && token.kind == .keyword(.companion)
                && stream.peek(1).kind == .keyword(.object)
            let hasDeclarationPrefix: Bool
            if token.kind == .softKeyword(.context)
                || (!isClassBody && token.kind == .symbol(.at))
            {
                hasDeclarationPrefix = declarationPrefixVerdict(at: 0) == .declaration
            } else {
                hasDeclarationPrefix = true
            }
            let isAnonymousFunction = isAnonymousFunctionExpressionStart()
            if isDeclarationStart(token.kind), hasDeclarationPrefix, !LeanParser.isObjectExpressionStart(self),
               !isAnonymousFunction,
               hasLeadingNewline(token) || atBlockStart || precededBySemicolon || precededByBlockClose || startsCompanionMember
            {
                children.append(.node(parseDeclaration(isLocal: !isClassBody)))
                atBlockStart = false
            } else if !shouldStopStatementBefore(token, inBlock: true) {
                children.append(.node(parseStatement(inBlock: true)))
                atBlockStart = false
            } else {
                let before = stream.index
                skipToSynchronizationPoint(inBlock: true, into: &children, range: &range)
                if stream.index == before, !stream.atEOF() {
                    _ = consumeToken(into: &children, range: &range)
                }
                atBlockStart = false
            }
        }

        if !closed {
            reportUnclosedBlock(lastRange: range.value)
        }
        return arena.appendNode(kind: .block, range: range.value ?? invalidRange, children)
    }
}
#endif
