#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ParserDeclarationHeaderTests {}

extension ParserDeclarationHeaderTests {

    @Test
    func annotatedEnumEntriesAndFollowingMembersStaySeparate() {
        let parsed = parse("""
        enum class Color {
            @A @B(1) RED,
            @pkg.C GREEN;
            @D fun channel() = 1
        }
        """)
        #expect(parsed.arena.nodes.filter { $0.kind == .enumEntry }.count == 2)
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == 1)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}

extension ParserDeclarationHeaderTests {
    @Test(arguments: [
        "fun next()", "object Next {}", "class Next", "interface Next", "val next = 1",
        "var next = 1", "typealias Next = Int",
    ])
    func annotationArgumentRecoveryLeavesNextDeclaration(declaration: String) throws {
        let lexed = lex("@Tag(1\n" + declaration)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        parser.consumeLeadingPrefix(.annotations, into: &children, range: &range)
        let boundary = 4
        let missing = try #require(parser.arena.tokens.last)
        #expect(parser.stream.index == boundary)
        #expect(parser.stream.peek() == lexed.tokens[boundary])
        #expect(Array(parser.arena.tokens.dropLast()) == Array(lexed.tokens.prefix(boundary)))
        #expect(missing.kind == .missing(expected: .symbol(.rParen)))
        #expect(missing.range.start == lexed.tokens[boundary].range.start)
        #expect(missing.range.end == missing.range.start)
        #expect(children.count == boundary + 1)
        #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0001"])
        #expect(parser.diagnostics.diagnostics.first?.primaryRange == missing.range)
    }

    @Test(arguments: [
        "@Tag(\nfun () {})", "@Tag(\nobject : T {})", "@Tag(\nobject {})",
        "@Tag(x::\nclass Name)", "@Tag([\nfun nested()])", "@Tag(1",
    ])
    func annotationArgumentsKeepNestedContentAndLeaveEOF(source: String) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        parser.consumeLeadingPrefix(.annotations, into: &children, range: &range)
        #expect(parser.stream.atEOF())
        #expect(parser.arena.tokens == Array(lexed.tokens.dropLast()))
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func consumingAnnotationArgumentsHandlesNestingBeyondTheLookaheadBudget() {
        let depth = KotlinParser.declarationLookaheadWorkLimit
        let source = "@Tag(" + String(repeating: "[", count: depth) + "1"
            + String(repeating: "]", count: depth) + "\nfun next()"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        parser.consumeLeadingPrefix(.annotations, into: &children, range: &range)
        #expect(parser.stream.index == 4 + 2 * depth)
        #expect(parser.stream.peek().kind == .keyword(.fun))
        #expect(parser.arena.tokens.last?.kind == .missing(expected: .symbol(.rParen)))
        #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0001"])
    }
}

extension ParserDeclarationHeaderTests {
    @Test(arguments: [
        ("@", true), ("context", true), ("private", true), ("package", true), ("enum", true),
        ("val", true), ("object", true), ("import", false), ("constructor", false), ("`context`", false),
    ])
    func bareDeclarationStartPreservesContextualAndDirectiveTokens(source: String, expected: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        #expect(parser.isDeclarationStart(parser.stream.peek().kind) == expected)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension ParserDeclarationHeaderTests {
    @Test(arguments: [
        ("@field: pkg.Tag<Outer<Inner>>> tail", .symbol(.greaterThan)),
        ("@Tag<(>) [>] {>}>> tail", .symbol(.greaterThan)),
        (#"@Tag<"${a > b}">> tail"#, .symbol(.greaterThan)),
        ("@field: <T>> tail", .symbol(.greaterThan)),
        ("@Tag<Outer<Inner>", .eof),
        ("@Tag< (> ", .eof),
        ("@pkg.", .symbol(.dot)),
        ("@field:", .eof),
        ("@field: pkg.Tag<T>(1) > tail", .symbol(.greaterThan)),
    ] as [(String, TokenKind)])
    func declarationAnnotationConsumesExactlyThePrefix(source: String, next: TokenKind) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        parser.consumeLeadingPrefix(.annotations, into: &children, range: &range)
        #expect(parser.stream.peek().kind == next)
        let prefix = Array(lexed.tokens[1..<parser.stream.index])
        #expect(parser.arena.tokens == prefix)
        #expect(children.count == prefix.count)
        #expect(parser.lastConsumedToken == prefix.last)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}

extension ParserDeclarationHeaderTests {
    @Test(arguments: ["context(x: Int) @Ann inline ", "@Ann context(x: Int) inline "])
    func declarationContextCanPrecedeOrFollowAnnotations(prefix: String) {
        let lexed = lex(prefix + "fun f() {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseDeclaration()

        #expect(parser.arena.node(node).kind == .funDecl)
        #expect(parser.arena.tokens.filter { $0.kind == .softKeyword(.context) }.count == 1)
        #expect(parser.stream.index == lexed.tokens.count - 1)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: ["context ", "@Ann context "])
    func declarationContextMissingOpeningKeepsFollowingFunction(prefix: String) throws {
        let lexed = lex(prefix + "fun f() {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let function = try #require(lexed.tokens.first { $0.kind == .keyword(.fun) })
        let node = parser.parseDeclaration()
        let diagnostics = lexed.diagnostics.diagnostics

        #expect(parser.arena.node(node).kind == .funDecl)
        #expect(diagnostics.map(\.code) == ["KSWIFTK-PARSE-0001"])
        #expect(diagnostics.first?.primaryRange == parser.zeroWidthRange(at: function))
        #expect(parser.stream.peek().kind == .eof)
    }

    @Test
    func declarationContextDoesNotRetryAnotherClause() {
        let lexed = lex("@Ann context context")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseDeclaration()

        #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0001"])
        #expect(parser.stream.index == lexed.tokens.count - 1)
        #expect(!parser.arena.tokens.contains { $0.kind == .eof })
    }
}

extension ParserDeclarationHeaderTests {
    @Test
    func declarationDispatchChoosesNodeAfterPrefix() {
        let cases: [(String, SyntaxKind)] = [
            ("@Ann class C", .classDecl),
            ("@Ann object O", .objectDecl),
            ("@Ann interface I", .interfaceDecl),
            ("@Ann fun interface I", .interfaceDecl),
            ("@Ann context(x: Int) fun f() {}", .funDecl),
            ("@Ann val v = 1", .propertyDecl),
            ("@Ann var v = 1", .propertyDecl),
            ("@Ann typealias T = Int", .typeAliasDecl),
            ("@Ann enum class E { A }", .classDecl),
            ("@Ann enum `E` { A }", .classDecl),
            ("@Ann package p", .packageHeader),
            ("@Ann import p.Foo", .importHeader),
            ("@Ann constructor() {}", .constructorDecl),
            ("@Ann companion object", .objectDecl),
            ("@Ann companion { println(1) }", .statement),
            ("@Ann companion @Other object O", .objectDecl),
            ("@Ann enum fun f() {}", .funDecl),
        ]
        for (source, expected) in cases {
            let lexed = lex(source)
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            let node = parser.parseDeclaration()
            let input = Comment(rawValue: source)

            #expect(parser.arena.node(node).kind == expected, input)
            #expect(parser.stream.index == lexed.tokens.count - 1, input)
            #expect(parser.stream.peek().kind == .eof, input)
            #expect(!parser.arena.tokens.contains { $0.kind == .eof }, input)
            #expect(!lexed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0032" }, input)
        }
    }

    @Test(arguments: [
        ("get()", true, false), ("set(value)", true, false), ("@Ann get()", false, true),
        ("@Ann set(value)", false, true), ("@Ann `set`(value)", false, false)
    ])
    func declarationDispatchRecoveryDiagnosesOnlyPrefixedSoftAccessors(head: String, isCall: Bool, diagnoses: Bool) {
        let lexed = lex(head + "\nfun next() {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseDeclaration()

        #expect(parser.arena.node(node).kind == (isCall ? .callExpr : .statement))
        #expect(parser.stream.peek().kind == .keyword(.fun))
        let diagnostics = lexed.diagnostics.diagnostics
        #expect(diagnostics.map(\.code) == (diagnoses ? ["KSWIFTK-PARSE-0002"] : []))
        if diagnoses {
            let accessor = lexed.tokens.first {
                $0.kind == .softKeyword(.get) || $0.kind == .softKeyword(.set)
            }
            #expect(diagnostics.first?.primaryRange == accessor?.range)
        }
    }
}

extension ParserDeclarationHeaderTests {
    @Test(arguments: [
        ("@field: pkg.A<T>((1), [2]) private context(x: T) fun named()", true),
        ("@A(\nfun named()", true),
        ("@field: (", true),
        ("@A(\nfun () {}) identifier", false),
        ("context(x: T) { value }", false),
        ("private object : T {}", false),
        ("private companion()", false),
        ("value suspend fun named()", false),
        ("value class Named", true),
    ])
    func genuineDeclarationPrefixContracts(source: String, declares: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        #expect(parser.declarationPrefixVerdict(at: 1) == (declares ? .declaration : .notDeclaration))
        #expect(parser.stream.index == 0)
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func genuineDeclarationCacheAndBudgetContracts() {
        let value = lex("value suspend fun named()")
        let parser = KotlinParser(tokens: value.tokens, interner: value.interner, diagnostics: value.diagnostics)
        #expect(parser.declarationPrefixVerdict(at: 0) == .notDeclaration)
        #expect(parser.genuineDeclarationLookahead == [0: false, 2: true])
        #expect(parser.declarationPrefixVerdict(at: 1) == .declaration)
        #expect(parser.genuineDeclarationLookahead == [0: false, 1: true, 2: true])

        let label = lex("label@ fun named()")
        let labeled = KotlinParser(tokens: label.tokens, interner: label.interner, diagnostics: label.diagnostics)
        labeled.genuineDeclarationLookahead[0] = true
        #expect(labeled.declarationPrefixVerdict(at: 0) == .notDeclaration)
        #expect(labeled.genuineDeclarationLookahead == [0: true])

        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lexed = lex("anchor @A(" + String(repeating: "1, ", count: limit / 2) + ") fun next()")
        let bounded = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        #expect(bounded.declarationPrefixVerdict(at: 1) == .overBudget)
        #expect(bounded.genuineDeclarationLookahead == [1: true])
        #expect(bounded.declarationPrefixVerdict(at: 1) == .declaration)
        #expect(bounded.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007"])
        #expect(bounded.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[limit + 2].range)
    }
}

extension ParserDeclarationHeaderTests {
    @Test(arguments: [false, true])
    func contextAfterModifiersInGroups(declares: Bool) {
        let source = "(T\nprivate inline context" + (declares ? "(receiver: R) fun next()" : "? )")
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen)

        #expect(parser.modifierDeclarationLookahead == [2: declares, 3: declares, 4: declares])
        if declares {
            #expect(parser.stream.index == 2)
            #expect(parser.arena.tokens == Array(lexed.tokens.prefix(2)))
            #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
            #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[2].range)
        } else {
            #expect(parser.stream.atEOF())
            #expect(parser.diagnostics.diagnostics.isEmpty)
        }
    }

    @Test
    func groupDeclarationLookaheadContracts() {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lexed = lex("( T\n" + String(repeating: "private ", count: limit) + "T )")
        let modifierStart = 2
        let budgetIndex = modifierStart + limit

        let cold = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        _ = cold.parseBalancedGroup(opening: .lParen, closing: .rParen)
        #expect(cold.stream.index == modifierStart)
        #expect(cold.modifierDeclarationLookahead == Dictionary(
            uniqueKeysWithValues: (modifierStart..<budgetIndex).map { ($0, true) }
        ))
        #expect(cold.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0004"])
        #expect(cold.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[budgetIndex].range)
        #expect(cold.diagnostics.diagnostics.last?.primaryRange == lexed.tokens[modifierStart].range)

        let warm = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        warm.modifierDeclarationLookahead[budgetIndex] = false
        _ = warm.parseBalancedGroup(opening: .lParen, closing: .rParen)
        #expect(warm.stream.atEOF())
        #expect(warm.modifierDeclarationLookahead == Dictionary(
            uniqueKeysWithValues: (modifierStart...budgetIndex).map { ($0, false) }
        ))
        #expect(warm.diagnostics.diagnostics.isEmpty)

        let ordinary = lex("( T\nprivate val v )")
        let terminal = KotlinParser(tokens: ordinary.tokens, interner: ordinary.interner, diagnostics: ordinary.diagnostics)
        _ = terminal.parseBalancedGroup(opening: .lParen, closing: .rParen)
        #expect(terminal.stream.index == modifierStart)
        #expect(terminal.modifierDeclarationLookahead == [modifierStart: true, modifierStart + 1: true])
        #expect(terminal.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])

        for (source, closes) in [("(\ncontext: T )", true), ("(\ncontext(x: T) fun f() )", false)] {
            let context = lex(source)
            let parser = KotlinParser(tokens: context.tokens, interner: context.interner, diagnostics: context.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen)
            #expect(parser.stream.atEOF() == closes)
            #expect(parser.diagnostics.diagnostics.isEmpty == closes)
            #expect(parser.modifierDeclarationLookahead.isEmpty)
        }
    }
}

extension ParserDeclarationHeaderTests {
    @Test(arguments: [
        ("", true, 0, ["KSWIFTK-PARSE-0001", "KSWIFTK-PARSE-0003"], [0, 0]),
        ("p as alias;", true, 4, ["KSWIFTK-PARSE-0001"], [0]),
        ("as ;", true, 2, ["KSWIFTK-PARSE-0001", "KSWIFTK-PARSE-0003", "KSWIFTK-PARSE-0005"], [0, 0, 1]),
        (";", false, 1, ["KSWIFTK-PARSE-0001", "KSWIFTK-PARSE-0003"], [0, 0]),
        ("val x", true, 0, ["KSWIFTK-PARSE-0001", "KSWIFTK-PARSE-0003"], [0, 0]),
        ("import ; next", true, 2, ["KSWIFTK-PARSE-0003"], [1]),
        ("import as Alias", true, 3, ["KSWIFTK-PARSE-0003"], [1]),
        ("package\nimport p", false, 1, ["KSWIFTK-PARSE-0003"], [1]),
        ("import\npackage p", true, 1, ["KSWIFTK-PARSE-0003"], [1]),
        ("package", false, 1, ["KSWIFTK-PARSE-0003"], [1]),
    ])
    func headerDeclarationRecoversAtMissingToken(
        source: String, isImport: Bool, consumed: Int, codes: [String], diagnosticTokenIndices: [Int]
    ) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        _ = isImport ? parser.parseImportHeader() : parser.parsePackageHeader()

        #expect(parser.stream.index == consumed)
        #expect(parser.stream.peek() == lexed.tokens[consumed])
        #expect(lexed.diagnostics.diagnostics.map(\.code) == codes)
        #expect(lexed.diagnostics.diagnostics.map(\.primaryRange) == diagnosticTokenIndices.map {
            let at = lexed.tokens[$0].range.start
            return SourceRange(start: at, end: at)
        })
    }
}

extension ParserDeclarationHeaderTests {
    @Test(arguments: [
        ("import p", true, 2, false),
        ("import p;", true, 3, false),
        ("import p;;", true, 3, false),
        ("import p as alias;", true, 5, false),
        ("import p as `as`;", true, 5, false),
        ("import p\nas alias\n;", true, 5, false),
        ("import p as\nprivate;", true, 5, false),
        ("import p as", true, 3, true),
        ("import p as as;", true, 3, true),
        ("import p as .;", true, 3, true),
        ("import p as\nval next", true, 3, true),
        ("import p as ; ;", true, 4, true),
        ("import p as\n;", true, 4, true),
        ("package p as alias;", false, 2, false),
        ("package p;\n;", false, 3, false),
        ("package p", false, 2, false),
    ])
    func headerTailLeavesExpectedToken(source: String, isImport: Bool, consumed: Int, missingAlias: Bool) throws {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let header = isImport ? parser.parseImportHeader() : parser.parsePackageHeader()
        let children = parser.arena.children(of: header).compactMap { child -> Token? in
            guard case let .token(id) = child else { return nil }
            return parser.arena.token(id)
        }

        #expect(parser.stream.index == consumed)
        #expect(parser.stream.peek() == lexed.tokens[consumed])
        if missingAlias {
            let asIndex = try #require(lexed.tokens.firstIndex { $0.kind == .keyword(.as) })
            let missingLocation = lexed.tokens[asIndex + 1].range.start
            let missingRange = SourceRange(start: missingLocation, end: missingLocation)
            var expectedChildren = Array(lexed.tokens.prefix(consumed))
            expectedChildren.insert(Token(kind: .missing(expected: .identifier(.invalid)), range: missingRange), at: asIndex + 1)
            #expect(children == expectedChildren)
            #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0005"])
            #expect(lexed.diagnostics.diagnostics.first?.primaryRange == missingRange)
        } else {
            #expect(children == Array(lexed.tokens.prefix(consumed)))
            #expect(lexed.diagnostics.diagnostics.isEmpty)
        }
    }
}

extension ParserDeclarationHeaderTests {
    @Test(arguments: [
        ("fun next()", .declaration, 0, .keyword(.fun)),
        ("private @A inline @field:pkg.Tag<T>(1) suspend fun next()", .declaration, 17, .keyword(.fun)),
        ("private @A context(x: T) fun next()", .declaration, 3, .softKeyword(.context)),
        ("private @A", .declaration, 3, .eof),
        ("@A @B private C", .annotations, 4, .keyword(.private)),
        ("@receiver:A @`receiver`:B @field:C", .receiver, 8, .symbol(.at)),
    ] as [(String, LeanParser.LeadingPrefixMode, Int, TokenKind)])
    func leadingPrefixStopsAtFirstOtherToken(
        source: String, mode: LeanParser.LeadingPrefixMode, count: Int, next: TokenKind
    ) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        parser.consumeLeadingPrefix(mode, into: &children, range: &range)
        #expect(parser.stream.index == 1 + count)
        #expect(parser.stream.peek().kind == next)
        #expect(parser.arena.tokens == Array(lexed.tokens.dropFirst().prefix(count)))
        #expect(children.count == count)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func leadingPrefixRecoversBeforeDeclarationAndHandlesLargePrefixes() {
        let lexed = lex("private @A(1\nfun next()")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        parser.consumeLeadingPrefix(.declaration, into: &children, range: &range)
        #expect(parser.stream.index == 5)
        #expect(parser.stream.peek().kind == .keyword(.fun))
        #expect(parser.arena.tokens.last?.kind == .missing(expected: .symbol(.rParen)))
        #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0001"])

        let repeats = KotlinParser.declarationLookaheadWorkLimit + 1
        let long = lex(String(repeating: "@A private ", count: repeats))
        let longParser = KotlinParser(tokens: long.tokens, interner: long.interner, diagnostics: long.diagnostics)
        var longChildren: [SyntaxChild] = []
        var longRange = RangeAccumulator()
        longParser.consumeLeadingPrefix(.declaration, into: &longChildren, range: &longRange)
        #expect(longParser.stream.index == 3 * repeats)
        #expect(longParser.stream.atEOF())
        #expect(longChildren.count == 3 * repeats)
        #expect(longParser.diagnostics.diagnostics.isEmpty)
    }
}

extension ParserDeclarationHeaderTests {

    @Test
    func primaryConstructorLookaheadKeepsFollowingDeclarationSeparate() {
        let parsed = parse("""
        class Box @A private @B(1) constructor(val value: Int)
        fun next() = 0
        """)
        #expect(parsed.arena.nodes.filter { $0.kind == .classDecl }.count == 1)
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == 1)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}

extension ParserDeclarationHeaderTests {
    @Test
    func valueParameterPrefixContracts() {
        let cases: [(source: String, end: TokenKind)] = [
            ("@param: pkg.A<T>((1)) private val suspend: T )", .eof),
            ("@A private: T )", .eof),
            ("@A var `when`: T )", .eof),
            ("@param: ( T )", .symbol(.at)),
            ("@ ( T )", .symbol(.at)),
            ("@A( T\nfun next() {}", .symbol(.at)),
            ("@A<T", .symbol(.at)),
            ("@A . : T )", .symbol(.at)),
        ]
        for fixture in cases {
            let lexed = lex("(\n" + fixture.source)
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsValueParameters: true)
            #expect(parser.stream.peek().kind == fixture.end, "\(fixture.source)")
            if fixture.end == .eof {
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                #expect(parser.stream.index == 1)
                #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[1].range)
            }
        }
    }

    @Test
    func valueParameterPrefixBudgetContracts() {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lastDot = 3 + 2 * (limit - 1)
        let cases: [(dots: Int, suffix: String, budgetIndex: Int?, closes: Bool)] = [
            (limit - 2, " p: T )", nil, true),
            (limit - 1, "( (1) ) p: T )", lastDot + 5, false),
            (limit, " p: T )", lastDot, false),
            (limit - 1, "( T\nfun next() {}", nil, false),
        ]
        for fixture in cases {
            let source = "(\n@A" + String(repeating: " . X", count: fixture.dots) + fixture.suffix
            let lexed = lex(source)
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsValueParameters: true)
            if fixture.closes {
                #expect(parser.stream.atEOF())
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                #expect(parser.stream.index == 1)
                let codes = parser.diagnostics.diagnostics.map(\.code)
                if let index = fixture.budgetIndex {
                    #expect(codes == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0004"])
                    #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[index].range)
                } else {
                    #expect(codes == ["KSWIFTK-PARSE-0004"])
                }
                #expect(parser.diagnostics.diagnostics.last?.primaryRange == lexed.tokens[1].range)
            }
        }
    }
}
#endif
