#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension TypeArgumentsLeanParityTests {
    @Test
    func balancedDelimiterScanMatchesLegacyAcceptanceAndStopPosition() throws {
        let fixtures: [(source: String, open: Symbol, close: Symbol)] = [
            ("((value)) tail", .lParen, .rParen),
            ("(value { nested) tail", .lParen, .rParen),
            ("(value] nested)", .lParen, .rParen),
            ("[value [nested]] tail", .lBracket, .rBracket),
            ("{ value { nested } } tail", .lBrace, .rBrace),
            ("<Outer<Inner>> tail", .lessThan, .greaterThan),
            ("(unclosed", .lParen, .rParen),
        ]

        for fixture in fixtures {
            let lexed = lex(fixture.source)
            for includesEOF in [false, true] {
                let tokens = includesEOF ? lexed.tokens : Array(lexed.tokens.dropLast())
                for startIndex in 0 ... tokens.count {
                    let open = TokenKind.symbol(fixture.open)
                    let close = TokenKind.symbol(fixture.close)
                    let expected = legacyBalancedDelimiterScan(
                        in: tokens, from: startIndex, open: open, close: close
                    )
                    let actual = try #require(LeanParser.scanBalancedDelimiter(
                        in: tokens,
                        from: startIndex,
                        open: open,
                        close: close,
                        diagnostics: lexed.diagnostics
                    ))
                    let context = Comment(rawValue: "\(fixture.source), start=\(startIndex), eof=\(includesEOF)")
                    #expect(actual == expected, context)
                }
            }
            #expect(lexed.diagnostics.diagnostics.isEmpty, Comment(rawValue: fixture.source))
        }
    }
}

private func legacyBalancedDelimiterScan(
    in tokens: [Token], from startIndex: Int, open: TokenKind, close: TokenKind
) -> LeanParser.BalancedDelimiterScan {
    guard tokens.indices.contains(startIndex), tokens[startIndex].kind == open else {
        return .missingOpen
    }

    var depth = 0
    var index = startIndex
    while index < tokens.count {
        if tokens[index].kind == open {
            depth += 1
        } else if tokens[index].kind == close {
            depth -= 1
            if depth == 0 {
                return .matched(closeIndex: index)
            }
        }
        index += 1
    }
    return .exhausted(endIndex: index)
}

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

extension TypeArgumentsLeanParityTests {
    @Test
    func lookaheadContracts() {
        let angles: [(String, Int)] = [
            ("< T < U > > tail", 6),
            ("< ( > ) [ > ] { > } > tail", 11),
            ("< T < U >", 5),
            ("< T >", 3),
        ]
        for (source, end) in angles {
            let (parser, offset) = lookaheadParser(source)
            #expect(parser.offsetPastTypeArguments(from: offset) == offset + end)
        }

        let parens: [(String, Int?, Int)] = [
            ("( ( T ) ) tail", nil, 5),
            ("( T )", 3, 3),
            ("( T )", 2, 0),
            ("( T", 2, 0),
            ("( T", 3, 2),
            ("( T )", 0, 0),
            ("( T )", -1, 0),
        ]
        for (source, limit, end) in parens {
            let (parser, offset) = lookaheadParser(source)
            #expect(parser.offsetPastBalancedGroup(
                from: offset, maxDistance: limit
            ) == offset + end)
        }

        let annotations: [(String, Int?)] = [
            ("@ A tail", 2),
            ("@ field : a . B < T > ( ( 1 ) ) tail", 14),
            ("@ : T", nil),
            ("@ field :", nil),
            ("@ A (", 3),
            ("@ A < T", 4),
        ]
        for (source, end) in annotations {
            let (parser, offset) = lookaheadParser(source)
            #expect(parser.offsetPastAnnotationPrefix(from: offset) == end.map { offset + $0 })
        }

        let defaults: [(String, Bool)] = [
            ("< T > ( x )", true),
            ("< T > { x }", true),
            ("< T > x", false),
            ("< T , , U > ( x )", false),
            ("< T", false),
            ("< " + String(repeating: "T ", count: 4094) + "> ( x )", true),
            ("< " + String(repeating: "T ", count: 4095) + "> ( x )", false),
        ]
        for (source, starts) in defaults {
            let (parser, _) = lookaheadParser(source, advanceToInput: true)
            #expect(LeanParser.valueParameterDefaultStartsTypeArguments(parser) == starts)
            parser.lastConsumedToken = nil
            #expect(!LeanParser.valueParameterDefaultStartsTypeArguments(parser))
        }
    }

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

    private func lookaheadParser(_ source: String, advanceToInput: Bool = false) -> (KotlinParser, Int) {
        let lexed = lex("prefix anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()
        if advanceToInput {
            parser.lastConsumedToken = parser.stream.advance()
        }
        return (parser, advanceToInput ? 0 : 1)
    }
}

@Suite
struct ParserNestingDepthTests {
    @Test("Structured syntax at the shared nesting limit parses")
    func structuredSyntaxAtLimitParses() {
        let source = String(repeating: "if (true) ", count: KotlinParser.maxNestingDepth - 1) + "1"
        let parsed = parse(source)

        #expect(!parsed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0013" })
    }

    @Test(arguments: [
        ("", false, 0),
        ("", true, 0),
        (";", true, 1),
        ("; next", true, 1),
        ("} next", true, 1),
        ("val next", false, 1),
        ("\nnext val value", true, 1),
        ("junk\nnext", true, 1),
        ("junk\nnext", false, 2),
        ("junk } next", true, 1),
        ("junk catch next", true, 1),
        ("} junk val next", false, 2),
    ])
    func nestingLimitRecoveryStopsAtExpectedToken(source: String, inBlock: Bool, skipped: Int) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.recoverFromNestingLimit(inBlock: inBlock, kind: .block)

        #expect(parser.stream.index == skipped)
        #expect(parser.stream.peek() == lexed.tokens[skipped])
        #expect(parser.arena.node(node).kind == .block)
        #expect(parser.arena.children(of: node).count == skipped)
        #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0013"])
    }

    @Test("Excess structured nesting reports once and resumes at the next declaration")
    func excessStructuredNestingReportsOnceAndResumes() {
        let deepIf = String(repeating: "if (true) ", count: KotlinParser.maxNestingDepth + 16) + "1"
        let parsed = parse(deepIf + "\nfun afterDepthLimit() = 1\n")

        let depthDiagnostics = parsed.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0013" }
        let functionCount = parsed.arena.nodes.filter { $0.kind == .funDecl }.count

        #expect(depthDiagnostics.count == 1)
        #expect(functionCount == 1)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test
    func parserPolicyKeywordEncodingsMatchDeclarationAndLoopGrammar() {
        let parser = makePolicyParser("")
        let loops: Set<Keyword> = [.for, .while, .do]
        let modifiers: Set<Keyword> = [
            .public, .private, .internal, .protected, .open, .abstract, .sealed, .data, .annotation,
            .inner, .expect, .actual, .const, .lateinit, .override, .final, .crossinline, .noinline,
            .tailrec, .inline, .suspend, .operator, .infix, .external, .value, .vararg,
        ]
        let declarations = modifiers.union([.class, .object, .interface, .fun, .val, .var, .typealias, .enum, .package, .companion])
        let companionNames = modifiers.union([.catch, .companion, .constructor, .dynamic, .enum, .finally, .import, .reified])
        for keyword in Keyword.allCases {
            let input = Comment(rawValue: keyword.rawValue)
            let kind = TokenKind.keyword(keyword)
            #expect(LeanParser.isLoopStart(parser, kind: kind) == loops.contains(keyword), input)
            #expect(LeanParser.isBareDeclarationStart(parser, kind: kind) == declarations.contains(keyword), input)
            #expect(LeanParser.isCompanionObjectName(parser, kind: kind) == companionNames.contains(keyword), input)
            #expect(LeanParser.canStartTypeName(parser, after: kind) == (keyword == .in), input)
        }
        for soft in SoftKeyword.allCases {
            let input = Comment(rawValue: soft.rawValue)
            let kind = TokenKind.softKeyword(soft)
            #expect(!LeanParser.isLoopStart(parser, kind: kind), input)
            #expect(LeanParser.isBareDeclarationStart(parser, kind: kind) == (soft == .context), input)
            #expect(LeanParser.isCompanionObjectName(parser, kind: kind) == (soft != .when), input)
            #expect(LeanParser.canStartTypeName(parser, after: kind) == (soft == .out), input)
        }
        let typeNameSymbols: Set<Symbol> = [.colon, .dot, .questionDot, .lessThan, .comma, .lParen, .arrow]
        for symbol in Symbol.allCases {
            let input = Comment(rawValue: symbol.rawValue)
            #expect(LeanParser.canStartTypeName(parser, after: .symbol(symbol)) == typeNameSymbols.contains(symbol), input)
            #expect(LeanParser.isBareDeclarationStart(parser, kind: .symbol(symbol)) == (symbol == .at), input)
        }
        #expect(!LeanParser.canStartTypeName(parser, after: nil))
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [
        ("@Ann A", false), ("@Ann fun f() {}", true), ("context(x: Int) fun f() {}", true),
        ("context()", false), ("constructor() {}", true), ("private val x = 1", true),
        ("private context()", true), ("private name", false), ("import p.A", false),
    ])
    func parserPolicyEnumDeclarationDispatch(source: String, expected: Bool) {
        #expect(LeanParser.enumBodyStartsDeclaration(makePolicyParser(source)) == expected)
    }

    @Test
    func parserPolicyConstructorTailLeavesBoundaryAndEOF() {
        let cases: [(String, TokenKind)] = [
            ("\n: this(f(a; b)) {}", .symbol(.lBrace)),
            (": super(1); fun next() {}", .keyword(.fun)),
            (": super(1)\n;", .symbol(.semicolon)),
            ("\nthis(1) }", .symbol(.rBrace)),
            ("\nfun next() {}", .keyword(.fun)),
            (": this(f(1", .eof),
            ("", .eof),
        ]
        for (source, expected) in cases {
            let parser = makePolicyParser(source)
            let end = LeanParser.constructorTailCount(parser)
            #expect(end < parser.stream.tokens.count, Comment(rawValue: source))
            #expect(parser.stream.peek(end).kind == expected, Comment(rawValue: source))
            #expect(parser.stream.index == 0)
        }
    }

    @Test(arguments: [
        ("when", true), ("when (call(x))", true), ("when (x) + y", false),
        ("call(x)", false), ("foo(", false), ("`when` (x)", false),
    ])
    func parserPolicyWhenSubjectWalksBackOverParentheses(source: String, expected: Bool) throws {
        let parser = makePolicyParser(source)
        let last = try #require(parser.stream.tokens.last)
        let tokens = parser.stream.tokens.dropLast().map { SyntaxChild.token(parser.arena.appendToken($0)) }
        let detached = SyntaxChild.node(parser.arena.appendNode(kind: .statement, range: last.range, []))
        #expect(LeanParser.consumedTokensEndWithWhenSubject(parser, children: tokens + [detached]) == expected)
    }

    private func makePolicyParser(_ source: String) -> KotlinParser {
        let lexed = lex(source)
        return KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
    }
}
#endif
