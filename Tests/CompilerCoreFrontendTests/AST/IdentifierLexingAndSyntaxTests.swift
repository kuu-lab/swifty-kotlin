@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct BacktickedIdentifierLeanTests {
    private let file = FileID(rawValue: 13)
    private let interner = StringInterner()

    @Test
    func distinguishesEmptyClosedBodyFromOpeningBacktickAtEOF() throws {
        for (source, message) in [("``", "Empty backticked identifier."), ("`", "Unterminated backticked identifier.")] {
            let bytes = Data(source.utf8)
            let end = bytes.count
            let diagnostics = DiagnosticEngine()
            let tokens = KotlinLexer(file: file, source: bytes, interner: interner, diagnostics: diagnostics).lexAll()
            #expect(tokens == [
                Token(kind: .backtickedIdentifier(interner.intern("")), range: range(0, end)),
                Token(kind: .eof, range: range(end, end)),
            ])
            #expect(diagnostics.diagnostics == [backtickedDiagnostic(message, range(0, end))])
        }
    }

    private func range(_ start: Int, _ end: Int) -> SourceRange {
        SourceRange(start: SourceLocation(file: file, offset: start), end: SourceLocation(file: file, offset: end))
    }

    private func backtickedDiagnostic(_ message: String, _ range: SourceRange) -> Diagnostic {
        Diagnostic(
            severity: .error, code: "KSWIFTK-LEX-0002",
            message: message, primaryRange: range, secondaryRanges: []
        )
    }
}

@Suite
struct LexerIdentifierClassificationTests {
    @Test
    func templateIdentifierStartsKeepNonStartingBytesLiteral() throws {
        for (open, close, dollars) in [("\"", "\"", "$"), ("\"\"\"", "\"\"\"", "$"), ("$$\"", "\"", "$$")] {
            let literal = dollars + "1-"
            let name = "猫"
            let result = lex(open + literal + dollars + name + close)
            #expect(result.diagnostics.diagnostics.isEmpty)
            let token = try #require(result.tokens.first { token in
                if case .stringSegment = token.kind { return true }
                return false
            })
            #expect(token.kind == .stringSegment(result.interner.intern(literal)))
            #expect(token.range.start.offset == open.utf8.count)
            #expect(token.range.end.offset == open.utf8.count + literal.utf8.count)
            let identifier = try #require(result.tokens.first { $0.kind == .identifier(result.interner.intern(name)) })
            #expect(identifier.range.start.offset == open.utf8.count + literal.utf8.count + dollars.utf8.count)
            #expect(identifier.range.end.offset == identifier.range.start.offset + name.utf8.count)
            #expect(result.tokens.filter { $0.kind == .templateSimpleNameStart }.count == 1)
        }
    }

    @Test
    func repeatedNamesKeepTheirClassificationTriviaAndRanges() {
        let (tokens, interner, diagnostics) = lex("when by item\n\twhen by item")
        let expectedKinds: [TokenKind] = [.keyword(.when), .softKeyword(.by), .identifier(interner.intern("item"))]
        #expect(tokens.map(\.kind) == expectedKinds + expectedKinds + [.eof])
        #expect(tokens.map { $0.range.start.offset } == [0, 5, 8, 14, 19, 22, 26])
        #expect(tokens.map { $0.range.end.offset } == [4, 7, 12, 18, 21, 26, 26])
        #expect(tokens.map(\.leadingTrivia) == [[], [.spaces(1)], [.spaces(1)], [.newline, .tabs(1)], [.spaces(1)], [.spaces(1)], []])
        #expect(!diagnostics.hasError)
    }

    @Test
    func keywordSpellingRemainsAnIdentifierInBackticksAndSimpleTemplates() {
        let (tokens, interner, diagnostics) = lex("when by `when` `by` \"$when$by\" when by")
        let whenID = interner.intern("when")
        let byID = interner.intern("by")
        #expect(tokens.map(\.kind) == [
            .keyword(.when), .softKeyword(.by),
            .backtickedIdentifier(whenID), .backtickedIdentifier(byID),
            .stringQuote, .templateSimpleNameStart, .identifier(whenID),
            .templateSimpleNameStart, .identifier(byID), .stringQuote,
            .keyword(.when), .softKeyword(.by), .eof,
        ])
        #expect(!diagnostics.hasError)
    }

    @Test
    func dollarIsRejectedOutsideStringTemplates() {
        let result = lex("""
        val a$b = 1
        val $x = 2
        val `$x` = 3
        val text = "$a$b"
        """)
        let aID = result.interner.intern("a")
        let bID = result.interner.intern("b")
        let xID = result.interner.intern("x")
        let escapedDollarID = result.interner.intern("$x")
        let textID = result.interner.intern("text")

        #expect(result.tokens.map(\.kind) == [
            .keyword(.val), .identifier(aID), .identifier(bID), .symbol(.assign), .intLiteral("1"),
            .keyword(.val), .identifier(xID), .symbol(.assign), .intLiteral("2"),
            .keyword(.val), .backtickedIdentifier(escapedDollarID), .symbol(.assign), .intLiteral("3"),
            .keyword(.val), .identifier(textID), .symbol(.assign),
            .stringQuote, .templateSimpleNameStart, .identifier(aID),
            .templateSimpleNameStart, .identifier(bID), .stringQuote, .eof,
        ])
        #expect(result.diagnostics.diagnostics.map(\.code) == [
            "KSWIFTK-LEX-0001", "KSWIFTK-LEX-0001",
        ])
    }

    @Test
    func repeatedIdentifiersUseTheirOwnInterner() {
        let firstInterner = StringInterner()
        let secondInterner = StringInterner()
        secondInterner.preload(["seed", "another"])
        var identifiers: [InternedString] = []
        for interner in [firstInterner, secondInterner] {
            let tokens = lex("item item", interner: interner).tokens
            let expected = interner.intern("item")
            #expect(tokens.map(\.kind) == [.identifier(expected), .identifier(expected), .eof])
            identifiers.append(expected)
        }
        #expect(identifiers[0] != identifiers[1])
    }
}

extension LexerIdentifierClassificationTests {

    @Test
    func preservesDiagnosticsAndUTF8ByteBoundaries() throws {
        var source = Data("when\u{0000}by\u{0024}猫😀9; café cafe\u{301}; \"\u{0024}when ${by}\"; val".utf8)
        source.append(contentsOf: [0xFF, 0x80])
        source.append(contentsOf: Data(" in!".utf8))
        source.append(contentsOf: Data(String(repeating: "x", count: 65_536).utf8))
        let result = try compareLexers(source)
        #expect(result.diagnostics.map(\.code) == ["KSWIFTK-LEX-0001", "KSWIFTK-LEX-0001"])
        let names = result.interner.snapshotValues().map { Array($0.utf8) }
        #expect(names.contains(Array("café".utf8)))
        #expect(names.contains(Array("cafe\u{301}".utf8)))
        #expect(names.contains(Array("val��".utf8)))
        #expect(result.tokens.last?.range.end.offset == source.count)
        #expect(result.tokens.dropLast().last.map { $0.range.end.offset - $0.range.start.offset } == 65_536)
    }

    private func compareLexers(_ source: Data) throws -> (
        tokens: [Token], interner: StringInterner, diagnostics: [Diagnostic]
    ) {
        let file = FileID(rawValue: 0)
        let lean = KotlinLexer(file: file, source: source, interner: StringInterner(), diagnostics: DiagnosticEngine())
        let tokens = lean.lexAll()
        let diagnostics = lean.diagnostics.diagnostics

        let uncached = KotlinLexer(
            file: file, source: source, interner: StringInterner(), diagnostics: DiagnosticEngine()
        )
        var uncachedTokens: [Token] = []
        while uncached.offset < uncached.byteCount() {
            uncached.identifierIDs.removeAll(keepingCapacity: true)
            let trivia = uncached.consumeTrivia()
            uncachedTokens.append(contentsOf: uncached.scanNextTokens(leadingTrivia: trivia))
        }
        uncachedTokens.append(contentsOf: uncached.lexAll())
        #expect(tokens == uncachedTokens)
        #expect(diagnostics == uncached.diagnostics.diagnostics)
        #expect(lean.interner.snapshotValues().map { Array($0.utf8) }
            == uncached.interner.snapshotValues().map { Array($0.utf8) })
        return (tokens, lean.interner, diagnostics)
    }
}

@Suite
struct LexerLeanUnavailableFallbackTests {
    @Test(arguments: ["?:: !!isx !!is !!in_ !!in ===", "\"${+}\"", "$$\"$${+}\""])
    func unavailableSymbolRecognizerReportsLeanDiagnostic(source: String) {
        let diagnostics = DiagnosticEngine()
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: Data(source.utf8),
            interner: StringInterner(), diagnostics: diagnostics,
            symbolRecognizer: { _, _, _, _, _, _ in nil }
        )
        let tokens = lexer.lexAll()
        #expect(tokens.map(\.kind) == [.eof])
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LEX-0008"])
    }
}

@Suite
struct LexerPrefixMatchingTests {
    @Test(arguments: [
        ("====", [Symbol.tripleEqual, .assign]),
        ("!===", [Symbol.notTripleEqual, .assign]),
        ("!!=", [Symbol.bangBang, .assign]),
        ("..<=..", [Symbol.dotDotLt, .assign, .dotDot]),
        ("???...", [Symbol.questionQuestion, .questionDot, .dotDot]),
        ("->--=-", [Symbol.arrow, .minusMinus, .assign, .minus]),
        (":::", [Symbol.doubleColon, .colon]),
        ("&", [Symbol.amp]),
        (".", [Symbol.dot]),
        ("?", [Symbol.question]),
    ])
    func adjacentSymbolsKeepLongestMatchAndByteRanges(source: String, expected: [Symbol]) {
        let (tokens, _, diagnostics) = lex(source)
        #expect(tokens.map(\.kind) == expected.map { .symbol($0) } + [.eof])
        #expect(!diagnostics.hasError)
        var start = 0
        for (token, symbol) in zip(tokens, expected) {
            let end = start + symbol.rawValue.utf8.count
            #expect(token.range.start.offset == start)
            #expect(token.range.end.offset == end)
            #expect(token.leadingTrivia.isEmpty)
            #expect(token.trailingTrivia.isEmpty)
            start = end
        }
        #expect(tokens.last?.range.start.offset == source.utf8.count)
        #expect(tokens.last?.range.end.offset == source.utf8.count)
    }

    @Test
    func dollarRunsUseByteOffsetsWithoutAdvancingTheLexer() {
        let source = Data("é$$$x$$".utf8)
        let lexer = KotlinLexer(file: FileID(rawValue: 0), source: source, interner: StringInterner(), diagnostics: DiagnosticEngine())
        for (position, expected) in [(-1, 0), (0, 0), (1, 0), (2, 3), (3, 2), (4, 1), (5, 0), (6, 2), (7, 1), (8, 0), (9, 0)] {
            #expect(lexer.countConsecutiveDollars(at: position) == expected)
            #expect(lexer.offset == 0)
        }
        #expect(lexer.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func prefixComparisonHandlesUTF8AndEndOfInput() {
        let source = "xé🙂//"
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: Data(source.utf8),
            interner: StringInterner(), diagnostics: DiagnosticEngine()
        )
        #expect(lexer.starts(with: "é🙂", at: 1))
        #expect(!lexer.starts(with: "é🙂", at: 2))
        #expect(lexer.starts(with: "//", at: 7))
        #expect(!lexer.starts(with: "//", at: 8))
        #expect(!lexer.starts(with: "/", at: 9))
        #expect(lexer.starts(with: "", at: 9))
        #expect(!lexer.starts(with: "", at: 10))
        #expect(!lexer.starts(with: "x", at: -1))
    }

    @Test
    func specialSymbolPrioritiesPreserveTokenRanges() {
        let result = lex("?:: !!is !!in !!island !!in42")
        let symbols = result.tokens.filter { token in
            if case .symbol = token.kind { return true }
            return false
        }

        #expect(symbols.map(\.kind) == [
            .symbol(.question), .symbol(.doubleColon), .symbol(.bang), .symbol(.bang),
            .symbol(.bang), .symbol(.bang), .symbol(.bangBang), .symbol(.bangBang),
        ])
        #expect(symbols.map(\.range.start.offset) == [0, 1, 4, 5, 9, 10, 14, 23])
        #expect(symbols.map(\.range.end.offset) == [1, 3, 5, 6, 10, 11, 16, 25])
        #expect(!result.diagnostics.hasError)
    }

    @Test
    func unmatchedSymbolRecognitionDoesNotAdvanceOffset() {
        let lexer = KotlinLexer(
            file: FileID(rawValue: 0), source: Data("é".utf8),
            interner: StringInterner(), diagnostics: DiagnosticEngine()
        )

        #expect(lexer.symbolKind() == nil)
        #expect(lexer.offset == 0)
        #expect(lexer.symbolKind() == nil)
        #expect(lexer.offset == 0)
    }

}

#if canImport(Testing)
@Suite
struct BacktickedNullIdentifierTests {
    @Test
    func literalAndEscapedIdentifierRemainDistinct() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun main() {
            val `null` = 14
            println(`null`)
            println(`null` + 1)
            println(null)
        }
        """, includeStdlib: false)
        let nullName = KnownCompilerNames(interner: ctx.interner).null
        let references = ast.arena.exprs.filter {
            guard case let .nameRef(name, _) = $0 else { return false }
            return name == nullName
        }
        let literals = ast.arena.exprs.filter {
            if case .nullLiteral = $0 { return true }
            return false
        }
        #expect(references.count == 2)
        #expect(literals.count == 1)
    }

    @Test
    func escapedIdentifierBindsToVariable() throws {
        let (_, ctx) = try buildASTModule(from: """
        fun read(`null`: Int): Int = `null` + 1
        fun literal(): Int? = null
        """, includeStdlib: false)
        try SemaPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let nullName = KnownCompilerNames(interner: ctx.interner).null
        var referenceCount = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .nameRef(name, _) = expr,
                  name == nullName else { continue }
            referenceCount += 1
            let id = ExprID(rawValue: Int32(index))
            #expect(sema.bindings.identifierSymbols[id] != nil)
            #expect(sema.bindings.exprType(for: id) == sema.types.intType)
        }
        #expect(referenceCount == 1)
    }

    @Test
    func whenVariableAndLiteralHaveDistinctConditionKeys() throws {
        let (_, ctx) = try buildASTModule(from: """
        fun choose(value: Int?, `null`: Int): Int = when (value) {
            `null` -> 1
            null -> 2
            else -> 3
        }
        """, includeStdlib: false)
        try SemaPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let conditions = try #require(ast.arena.exprs.compactMap { expr -> [ExprID]? in
            guard case let .whenExpr(_, branches, _, _) = expr else { return nil }
            return branches.flatMap(\.conditions)
        }.first)
        #expect(conditions.count == 2)
        let keys = conditions.map {
            whenConditionKey(for: $0, subject: nil, ast: ast, sema: sema)
        }
        _ = try #require(keys[0])
        _ = try #require(keys[1])
        #expect(keys[0] != keys[1])
    }

    @Test
    func undeclaredEscapedNullIsUnresolved() throws {
        let (_, ctx) = try buildASTModule(from: "fun read(): Int? = `null`", includeStdlib: false)
        try SemaPhase().run(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0022" })
    }
}

@Suite
struct HardKeywordIdentifierTests {
    @Test(arguments: [Keyword.class, .fun, .when, .as, .in, .is])
    func hardKeywordsAreNotSimpleIdentifierNames(_ keyword: Keyword) {
        let kind = TokenKind.keyword(keyword)
        #expect(!kind.isLabelName)
        #expect(!TypeRefParserCore.isDeclarationNameToken(kind))
        #expect(!TypeRefParserCore.isTypeLikeNameToken(kind))
    }

    @Test(arguments: [Keyword.class, .fun, .when])
    func bareHardKeywordDoesNotParseAsANameReference(_ keyword: Keyword) {
        let result = lex(keyword.rawValue)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: result.tokens.dropLast(),
            interner: result.interner,
            astArena: ASTArena(),
            diagnostics: result.diagnostics
        )

        #expect(parser.parse() == nil)
    }

    @Test(arguments: ["class", "fun", "when"])
    func localVariableRequiresBackticks(_ keyword: String) throws {
        try withTemporaryFile(contents: "fun main() { val \(keyword) = 5 }") { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(context)

            #expect(context.diagnostics.hasError, "Expected unquoted hard keyword '\(keyword)' to be rejected")
        }
    }

    @Test
    func importIsLegalIdentifierInsideBlocks() throws {
        let source = """
        fun apply(f: (Int) -> Int, v: Int): Int = f(v)
        fun named(import: Int): Int = import + 1
        fun main(): Int {
            val import = 20
            val g: (Int) -> Int = { import -> import + 1 }
            return import + named(import) + apply({ x -> x * 2 }, 3) + g(1)
        }
        """
        let context = try semaContext(from: source, includeStdlib: false)

        #expect(!context.diagnostics.hasError, "Expected 'import' to stay usable as an identifier inside blocks: \(context.diagnostics.diagnostics)")
    }

    @Test
    func topLevelImportRemainsAnImportDirective() throws {
        let (ast, ctx) = try buildASTModule(from: """
        import kotlin.collections.listOf
        fun main() = 0
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let file = try #require(ast.files.first)
        #expect(file.imports.count == 1)
        #expect(file.topLevelDecls.count == 1)
    }

    @Test
    func backtickedHardKeywordsRemainLegalVariableNames() throws {
        let source = """
        fun main(): Int {
            val `class` = 5
            val `fun` = 1
            val `when` = 3
            return `class` + `fun` + `when`
        }
        """
        let context = try semaContext(from: source, includeStdlib: false)

        #expect(!context.diagnostics.hasError, "Backticked hard keywords should remain valid: \(context.diagnostics.diagnostics)")
    }
}

@Suite
struct DeclarationNameQuestionParsingTests {
    @Test(arguments: [
        "val x? = 5",
        "var x? = 5",
        "fun main() { val x? = 5 }",
        "class Box { val x? = 5 }",
        "val x?: Int",
        "fun f(x?: Int) {}",
        "fun f(x? : Int) {}",
        "class Box(x?: Int)",
    ])
    func rejectsQuestionMarkImmediatelyAfterDeclarationName(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0019"
        }

        #expect(diagnostics.count == 1)
        #expect(diagnostics.first?.severity == .error)
    }

    @Test
    func nullableTypeAndReceiverQuestionMarksRemainValid() throws {
        let source = """
        val value: Int? = null
        fun f(value: Int?) {}
        val String?.label: Int get() = 1
        """
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0019" })
    }
}
#endif
