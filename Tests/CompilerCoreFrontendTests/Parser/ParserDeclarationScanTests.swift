#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("@", true),
        ("context", true),
        ("context.member()", true),
        ("private", true),
        ("suspend", true),
        ("value", true),
        ("`context`", false),
        ("`private`", false),
        ("fun", false),
        ("object", false),
        ("constructor", false),
        ("field", false),
        ("", false),
    ])
    func ambiguousDeclarationPrefixContracts(source: String, accepts: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        #expect(LeanParser.isAmbiguousDeclarationPrefix(parser, kind: parser.stream.peek().kind) == accepts)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.genuineDeclarationLookahead.isEmpty)
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
    @Test(arguments: ["fun named()", "class Named", "object {}", "val x = 1", "identifier", ""])
    func genuineBoundarySkipsTheCacheAndScanForOtherTokens(source: String) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        parser.genuineDeclarationLookahead[1] = false
        #expect(LeanParser.isGenuineDeclarationBoundary(parser))
        #expect(parser.genuineDeclarationLookahead == [1: false])
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [
        ("fun () {}", false),
        ("context = value", false),
        ("context(x: T) fun named()", true),
        ("private fun named()", true),
        ("value fun named()", false),
        ("@A fun named()", true),
        ("@A expression", false),
    ])
    func genuineBoundaryScansCandidates(source: String, expected: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        #expect(LeanParser.isGenuineDeclarationBoundary(parser) == expected)
        #expect(parser.genuineDeclarationLookahead[0] == expected)
        #expect(parser.stream.index == 0)
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func overBudgetGenuineDeclarationIsABoundaryAndCachesItsPrefixes() {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lexed = lex(String(repeating: "private ", count: limit) + "fun next()")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        #expect(LeanParser.isGenuineDeclarationBoundary(parser))
        #expect(parser.genuineDeclarationLookahead.count == limit)
        #expect(parser.genuineDeclarationLookahead[0] == true)
        #expect(parser.genuineDeclarationLookahead[limit] == nil)
        #expect(LeanParser.isGenuineDeclarationBoundary(parser))
        #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007"])
        #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[limit].range)
        #expect(parser.stream.index == 0)
    }
}

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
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
#endif
