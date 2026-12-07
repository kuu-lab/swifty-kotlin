@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("\n: Base", true, false, false, false), ("\nwhere T: Base", true, false, false, false),
        ("\n(value: T)", true, true, false, false), ("\n(value: T)", true, false, false, true),
        ("\nby impl", true, false, true, false), ("\nby impl", true, false, false, true),
        ("\nfun f()", false, false, false, true), ("\nimport p.F", false, false, false, false), ("\n<T>", true, false, false, false),
        ("fun f()", true, false, false, false),
    ])
    func declarationHeaderNewlineKeepsOnlyAllowedContinuations(
        source: String, includeBlock: Bool, classColon: Bool, delegation: Bool, stops: Bool
    ) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        #expect(LeanParser.stopsDeclarationHeaderAtNewline(
            parser, includeBlock: includeBlock, allowsClassHeaderColon: classColon, allowsClassDelegation: delegation
        ) == stops)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("", [Int]()),
        ("// comment\n", []),
        ("import p.A", [1]),
        ("import p.A\nimport p.B", [2]),
        ("import p.A\npackage p", [1]),
        ("import p.A\npackage p\nimport p.B\nimport p.C", [1, 2]),
    ])
    func fileEOFFinalizesImportsWithoutConsumingEOF(source: String, groupSizes: [Int]) {
        let lexed = lex(source)
        for tokens in [lexed.tokens, Array(lexed.tokens.dropLast())] {
            let diagnostics = DiagnosticEngine()
            let parser = KotlinParser(tokens: tokens, interner: lexed.interner, diagnostics: diagnostics)
            let parsed = parser.parseFile()
            let groups = parsed.arena.children(of: parsed.root).compactMap { child -> NodeID? in
                guard case let .node(id) = child, parsed.arena.node(id).kind == .importList else { return nil }
                return id
            }

            #expect(groups.map { parsed.arena.children(of: $0).count } == groupSizes)
            #expect(parser.stream.index == lexed.tokens.count - 1)
            #expect(parser.stream.peek().kind == .eof)
            #expect(!parsed.arena.tokens.contains { $0.kind == .eof })
            #expect(diagnostics.diagnostics.isEmpty)
        }
    }

    @Test
    func fileEOFStopsBeforeLaterTokensAndFinishesPendingImports() throws {
        let lexed = lex("import p.A\nimport p.B\nfun after() {}")
        let stop = try #require(lexed.tokens.firstIndex { $0.kind == .keyword(.fun) })
        var tokens = lexed.tokens
        tokens.insert(try #require(lexed.tokens.last), at: stop)
        let parser = KotlinParser(tokens: tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let parsed = parser.parseFile()
        let groups = parsed.arena.nodes.filter { $0.kind == .importList }

        #expect(parser.stream.index == stop)
        #expect(parser.stream.peek().kind == .eof)
        #expect(groups.map(\.childCount) == [2])
        #expect(!parsed.arena.nodes.contains { $0.kind == .funDecl })
        #expect(!parsed.arena.tokens.contains { $0.kind == .eof })
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("package p\npackage p\n", false),
        ("val x = 1\npackage p\npackage p\n", true),
        ("package p\nval x = 1\npackage p\n", true),
        ("package p\nimport p.Name\npackage p\n", false),
    ])
    func repeatingPackagePreservesImportPlacement(prefix: String, late: Bool) {
        let source = prefix + "import p.Other\nfun after() {}"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let parsed = parser.parseFile()

        #expect(parser.stream.index == lexed.tokens.count - 1)
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        #expect(parsed.arena.nodes.count { $0.kind == .packageHeader } == 2)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
        let diagnostics = lexed.diagnostics.diagnostics
        if late {
            #expect(diagnostics.map(\.code) == ["KSWIFTK-PARSE-0017"])
            #expect(diagnostics.first?.primaryRange?.start.offset == prefix.utf8.count)
        } else {
            #expect(diagnostics.isEmpty)
        }
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("", false, 0),
        ("import p.A", false, 0),
        ("fun f() {}; val x = 1", false, 0),
        ("println(1)", true, 0),
        ("import p.A\nprintln(1)", true, 0),
        ("package p\nprintln(1)", false, 1),
        ("println(1)\npackage p", false, 1),
        ("private package p\nprintln(1)", true, 1),
        ("@file:Suppress(\"unused\") package p\nprintln(1)", true, 1),
        ("private package p\nprintln(1)\npackage q", false, 2),
    ])
    func fileKindDependsOnStatementAndDirectPackage(source: String, script: Bool, packageHeaders: Int) {
        let parsed = parse(source)
        #expect(parsed.arena.node(parsed.root).kind == (script ? .script : .kotlinFile))
        #expect(parsed.arena.nodes.count { $0.kind == .packageHeader } == packageHeaders)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test
    func fileLoopCompletesLongImportRun() {
        let count = 20_000
        let lexed = lex(String(repeating: "import p.Name\n", count: count))
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        let parsed = parser.parseFile()

        #expect(parsed.arena.nodes.filter { $0.kind == .importList }.map(\.childCount) == [Int32(count)])
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        #expect(parser.stream.index == lexed.tokens.count - 1)
        #expect(parser.stream.peek().kind == .eof)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("fun f() {};;", false, 2),
        ("class C {};;\nfun f() {}", false, 2),
        ("package p;;;", false, 2),
        ("fun f() {};;\nprintln(1)", true, 2),
        ("import p;;", true, 0),
    ])
    func separatorTokensPreserveFileClassification(source: String, script: Bool, rawSemicolons: Int) {
        let parsed = parse(source)
        let separators = parsed.arena.children(of: parsed.root).count { child in
            guard case let .token(id) = child else { return false }
            return parsed.arena.token(id)?.kind == .symbol(.semicolon)
        }
        #expect(separators == rawSemicolons)
        #expect(parsed.arena.node(parsed.root).kind == (script ? .script : .kotlinFile))
        #expect(!parsed.arena.tokens.contains { $0.kind == .eof })
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("", [Int](), [String]()),
        ("package p\nfun f() {}", [], []),
        ("import p.A\nimport p.B", [2], []),
        ("import p.A; import p.B;", [2], []),
        ("import p.A\npackage p\nimport p.B\nimport p.C", [1, 2], []),
        ("import p.A\n@file:Suppress(\"unused\") package p\nimport p.B", [1, 1], []),
        ("import p.A\nval x = 1\nimport p.B\nimport p.C", [1, 2], ["KSWIFTK-PARSE-0017", "KSWIFTK-PARSE-0017"]),
        ("import p.A\nval x = 1", [1], []),
        ("import p.A as ;\nimport p.B\npackage p", [2], ["KSWIFTK-PARSE-0005"]),
    ])
    func groupsConsecutiveImports(source: String, sizes: [Int], diagnosticCodes: [String]) throws {
        let parsed = parse(source)
        let groups = parsed.arena.children(of: parsed.root).compactMap { child -> NodeID? in
            guard case let .node(id) = child, parsed.arena.node(id).kind == .importList else { return nil }
            return id
        }
        #expect(groups.map { parsed.arena.children(of: $0).count } == sizes)
        #expect(parsed.diagnostics.diagnostics.map(\.code) == diagnosticCodes)
        for group in groups {
            let children = parsed.arena.children(of: group)
            let headers = children.compactMap { child -> SyntaxNode? in
                guard case let .node(id) = child else { return nil }
                return parsed.arena.node(id)
            }
            #expect(headers.count == children.count)
            #expect(headers.allSatisfy { $0.kind == .importHeader })
            let first = try #require(headers.first)
            let last = try #require(headers.last)
            #expect(parsed.arena.node(group).range == SourceRange(start: first.range.start, end: last.range.end))
        }
    }
}

@Suite
struct ImportPlacementTests {
    @Test
    func bundledStdlibImportsPrecedeDeclarations() {
        let sources = BundledStdlib.bundledStdlibSources()
        #expect(!sources.isEmpty)
        for source in sources {
            let parsed = parse(String(decoding: source.contents, as: UTF8.self))
            #expect(
                !parsed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0017" },
                "Import after a declaration in \(source.path)"
            )
        }
    }

    @Test(arguments: [
        "val x = 1",
        "var x = 1",
        "fun before() {}",
        "class Before",
        "interface Before",
        "object Before {}",
        "typealias Before = Int",
        "@Deprecated(\"old\") fun before() {}",
        "context(value: Int) fun before() {}",
        "println(1)",
    ])
    func importAfterFileBodyIsRejected(body: String) throws {
        let source = "\(body)\nimport kotlin.math.PI\nfun after() {}"
        let parsed = parse(source)
        let diagnostic = try #require(parsed.diagnostics.diagnostics.first)

        #expect(parsed.diagnostics.diagnostics.count == 1)
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0017")
        #expect(diagnostic.message == "Imports are only allowed in the beginning of file.")
        #expect(diagnostic.primaryRange?.start.offset == body.utf8.count + 1)
        #expect(diagnostic.primaryRange?.end.offset == body.utf8.count + 7)
        #expect(parsed.arena.nodes.contains { $0.kind == .funDecl && $0.range.start.offset > body.utf8.count })
    }

    @Test
    func issueReproductionIsRejected() {
        let parsed = parse("""
        package p
        val x = 1
        import kotlin.math.PI
        fun main() { println(x) }
        """)

        #expect(parsed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0017"])
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test(arguments: [
        "val x = 1; import kotlin.math.PI; fun after() {}",
        "import kotlin.math.E\nval x = 1\nimport kotlin.math.PI as circle\nfun after() {}",
        "class Before\nimport kotlin.math.*\nfun after() {}",
        "val x = 1\n@file:Suppress(\"unused\")\nimport kotlin.math.PI\nfun after() {}",
    ])
    func importVariantsAfterDeclarationsAreRejected(source: String) {
        let parsed = parse(source)
        #expect(parsed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0017"])
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test
    func everyLateImportIsDiagnosed() {
        let parsed = parse("""
        val x = 1
        import kotlin.math.PI
        import kotlin.math.E as e
        import kotlin.math.*
        fun after() {}
        """)

        #expect(parsed.diagnostics.diagnostics.map(\.code) == Array(repeating: "KSWIFTK-PARSE-0017", count: 3))
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test(arguments: [
        "",
        "package p\n",
        "@file:Suppress(\"unused\")\n",
        "@file:Suppress(\"unused\")\npackage p\n",
    ])
    func importsBeforeDeclarationsRemainValid(header: String) {
        let parsed = parse("""
        \(header)import kotlin.math.PI
        import kotlin.math.E as e
        import kotlin.math.*
        val x = 1
        fun main() { println(x) }
        """)

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .importHeader } == 3)
        #expect(parsed.arena.nodes.count { $0.kind == .importList } == 1)
    }

    @Test
    func scriptImportsBeforeStatementsRemainValid() {
        let parsed = parse("import kotlin.math.PI\nprintln(PI)")
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.node(parsed.root).kind == .script)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test
    func topLevelSemicolonFilteringMatchesLegacyBraceDepthAndOrder() {
        let sources = [
            "",
            ";",
            "a; b;; c",
            "a { b; c } ; d",
            "a { b; { c; d }; e }; f",
            "a ( b; c ) [ d; e ] < f; g >",
            "a } ; b",
            "a }}; b",
            "a { b; c",
            "a { b }",
        ]

        for source in sources {
            let lexed = lex(source)
            let variants: [ArraySlice<Token>] = [
                lexed.tokens[...],
                lexed.tokens.dropLast(),
                lexed.tokens.dropFirst(),
                lexed.tokens.dropFirst().dropLast(),
            ]
            for tokens in variants {
                let expected = legacyFilterTopLevelSemicolons(tokens)
                let actual = LeanParser.filterTopLevelSemicolons(tokens, diagnostics: lexed.diagnostics)
                #expect(actual == expected)
            }
            assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
        }
    }

    @Test
    func topLevelSemicolonFilteringPreservesExpressionASTAndDiagnostics() throws {
        let source = "if (true) { 1; 2 };"
        let legacyLexed = lex(source)
        let legacyTokens = legacyFilterTopLevelSemicolons(legacyLexed.tokens[...])
        let legacyArena = ASTArena()
        let legacyParser = BuildASTPhase.ExpressionParser(
            tokens: legacyTokens,
            interner: legacyLexed.interner,
            astArena: legacyArena,
            diagnostics: legacyLexed.diagnostics
        )
        _ = legacyParser.parse()

        let leanLexed = lex(source)
        let leanTokens = try #require(LeanParser.filterTopLevelSemicolons(leanLexed.tokens[...], diagnostics: leanLexed.diagnostics))
        let leanArena = ASTArena()
        let leanParser = BuildASTPhase.ExpressionParser(
            tokens: leanTokens,
            interner: leanLexed.interner,
            astArena: leanArena,
            diagnostics: leanLexed.diagnostics
        )
        _ = leanParser.parse()

        #expect(leanTokens == legacyTokens)
        #expect(leanArena.exprs == legacyArena.exprs)
        #expect(leanParser.index == legacyParser.index)
        #expect(leanLexed.diagnostics.diagnostics.map(\.code) == legacyLexed.diagnostics.diagnostics.map(\.code))
        #expect(leanLexed.diagnostics.diagnostics.map(\.primaryRange) == legacyLexed.diagnostics.diagnostics.map(\.primaryRange))
    }

    @Test
    func delegateSemicolonFilteringKeepsSemicolonsInsideGroups() throws {
        let lexed = lex("a ( b; c ) { d; e }; f")
        let semicolons = lexed.tokens.filter { $0.kind == .symbol(.semicolon) }
        let topLevelSemicolon = try #require(semicolons.last)
        let topLevelIndex = try #require(lexed.tokens.firstIndex(of: topLevelSemicolon))
        var expected = lexed.tokens
        expected.remove(at: topLevelIndex)

        let actual = LeanParser.filterDelegateExpressionSemicolons(
            lexed.tokens[...], diagnostics: lexed.diagnostics
        )

        #expect(actual == expected)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    private func legacyFilterTopLevelSemicolons(_ tokens: ArraySlice<Token>) -> [Token] {
        var result: [Token] = []
        result.reserveCapacity(tokens.count)
        var braceDepth = 0
        for token in tokens {
            switch token.kind {
            case .symbol(.lBrace): braceDepth += 1
            case .symbol(.rBrace): braceDepth = max(0, braceDepth - 1)
            default: break
            }
            if token.kind == .symbol(.semicolon), braceDepth == 0 {
                continue
            }
            result.append(token)
        }
        return result
    }
}
