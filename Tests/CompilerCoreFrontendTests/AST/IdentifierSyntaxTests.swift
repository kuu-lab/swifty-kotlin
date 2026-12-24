#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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
