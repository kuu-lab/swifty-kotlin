#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LexerParserEdgeCaseTests {
    @Test
    func testFrontendPhasesBuildASTForMixedDeclarations() throws {
        let source = """
        package demo
        import demo.util.*

        public inline suspend fun hello(name: String) = "hi" + name
        val answer = 42
        var status = 1
        class C<T>(x: T)
        interface I
        object O
        typealias Alias = String
        enum class Colors { Red, Green }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runFrontend(ctx)

            #expect(ctx.syntaxTree != nil)
            #expect(!(ctx.tokens.isEmpty))

            let ast = try #require(ctx.ast)
            #expect(ast.files.count == 1)
            #expect(ast.declarationCount >= 6)
            #expect(!(ctx.diagnostics.hasError))
        }
    }

    @Test
    func testParserCoversRareDeclarationEnumAndMissingNameBranches() {
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        var offset = 0

        func token(_ kind: TokenKind, leadingNewline: Bool = false) -> Token {
            defer { offset += 1 }
            return makeToken(
                kind: kind,
                start: offset,
                end: offset + 1,
                leadingTrivia: leadingNewline ? [.newline] : []
            )
        }

        let tokens: [Token] = [
            token(.keyword(.public)),
            token(.keyword(.package)),
            token(.identifier(interner.intern("pkg"))),
            token(.symbol(.semicolon)),

            token(.keyword(.private), leadingNewline: true),
            token(.keyword(.import)),
            token(.identifier(interner.intern("pkg"))),
            token(.symbol(.dot)),
            token(.symbol(.star)),
            token(.symbol(.semicolon)),

            token(.keyword(.companion), leadingNewline: true),
            token(.keyword(.class)),
            token(.identifier(interner.intern("CompanionHost"))),
            token(.symbol(.semicolon)),

            token(.keyword(.object), leadingNewline: true),
            token(.identifier(interner.intern("StandaloneObject"))),

            token(.keyword(.class), leadingNewline: true),
            token(.symbol(.lessThan)),
            token(.identifier(interner.intern("T"))),
            token(.symbol(.greaterThan)),
            token(.symbol(.lBrace)),
            token(.symbol(.rBrace)),

            token(.keyword(.val), leadingNewline: true),
            token(.symbol(.lBrace)),
            token(.symbol(.rBrace)),

            token(.keyword(.typealias), leadingNewline: true),
            token(.symbol(.assign)),
            token(.identifier(interner.intern("AliasTarget"))),

            token(.keyword(.fun), leadingNewline: true),
            token(.identifier(interner.intern("top"))),
            token(.symbol(.lParen)),
            token(.symbol(.rParen)),
            token(.symbol(.lBrace)),
            token(.symbol(.rBrace)),

            token(.keyword(.enum), leadingNewline: true),
            token(.identifier(interner.intern("NoBody"))),
            token(.symbol(.assign)),
            token(.intLiteral("1")),

            token(.keyword(.enum), leadingNewline: true),
            token(.keyword(.class)),
            token(.identifier(interner.intern("E"))),
            token(.symbol(.lBrace)),
            token(.identifier(interner.intern("A"))),
            token(.symbol(.lParen)),
            token(.intLiteral("1")),
            token(.symbol(.rParen)),
            token(.symbol(.comma)),
            token(.keyword(.fun)),
            token(.identifier(interner.intern("f"))),
            token(.symbol(.lParen)),
            token(.symbol(.rParen)),
            token(.symbol(.assign)),
            token(.intLiteral("1")),
            token(.symbol(.semicolon)),
            token(.intLiteral("2")),
            token(.symbol(.rBrace)),
            token(.eof),
        ]

        let parser = KotlinParser(tokens: tokens, interner: interner, diagnostics: diagnostics)
        let parsed = parser.parseFile()

        let kinds = Set(parsed.arena.nodes.map(\.kind))
        #expect(kinds.contains(.packageHeader))
        #expect(kinds.contains(.importHeader))
        #expect(kinds.contains(.classDecl))
        #expect(kinds.contains(.objectDecl))
        #expect(kinds.contains(.propertyDecl))
        #expect(kinds.contains(.typeAliasDecl))
        #expect(kinds.contains(.funDecl))
        #expect(kinds.contains(.enumEntry))
        #expect(kinds.contains(.block))
        #expect(kinds.contains(.statement))

        assertHasDiagnostic("KSWIFTK-PARSE-0002", in: diagnostics.diagnostics)
    }

    @Test
    func testParserKeepsFollowingDeclarationAfterBrokenFunctionHeader() throws {
        let source = """
        fun ()
        fun good(): Int = 1
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runFrontend(ctx)

            let ast = try #require(ctx.ast)
            #expect(ast.arena.declarations().count == 2)
            #expect(topLevelFunction(named: "good", in: ast, interner: ctx.interner) != nil)
        }
    }

    @Test
    func testParserUsesScriptRootForTopLevelStatementsOnly() {
        let parsed = parse(
            """
            1 + 2
            """
        )
        #expect(parsed.arena.node(parsed.root).kind == .script)
    }

    @Test
    func testSemaCollectsNestedTypeAliasSymbolsInClassAndObject() throws {
        let source = """
        class Box {
            typealias Elem = Int
        }
        object Holder {
            typealias Value = String
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let all = sema.symbols.allSymbols()
        func hasNestedTypeAlias(_ name: String, nestedIn parent: String) -> Bool {
            all.contains { symbol in
                symbol.kind == .typeAlias &&
                    ctx.interner.resolve(symbol.name) == name &&
                    symbol.fqName.count >= 2 &&
                    ctx.interner.resolve(symbol.fqName[symbol.fqName.count - 2]) == parent
            }
        }

        #expect(hasNestedTypeAlias("Elem", nestedIn: "Box"))
        #expect(hasNestedTypeAlias("Value", nestedIn: "Holder"))
    }

    @Test
    func testExpressionBodyParsesReturnIfTryWithoutTypeDiagnostics() throws {
        let source = """
        fun demo(flag: Boolean): Int = if (flag) return 1 else try { 2 } catch (e: Throwable) { 3 }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runToKIR(ctx)
            #expect(!(ctx.diagnostics.hasError))
        }
    }

    @Test
    func testUnaryExpressionsParseAndTypeCheckWithoutErrors() throws {
        let source = """
        fun demo(x: Int): Int = if (!false) -x + +x else 0
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runToKIR(ctx)
            #expect(!(ctx.diagnostics.hasError))
        }
    }

    @Test
    func testComparisonAndLogicalExpressionsParseAndTypeCheckWithoutErrors() throws {
        let source = """
        fun demoA(x: Int): Int = if (x != 0 && x < 10 || x >= 100) 1 else 2
        fun demoB(x: Int): Int = if (x <= 20 && x > 3) 2 else 3
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runToKIR(ctx)
            #expect(!(ctx.diagnostics.hasError))
        }
    }

    @Test
    func testMultiFileParseBoundaryProducesPerFileASTFiles() throws {
        let fileA = """
        package demo
        fun greet(name: String) = "Hello"
        class Greeter
        """
        let fileB = """
        package demo
        import demo.*
        fun farewell(name: String) = "Bye"
        object Singleton
        """

        try withTemporaryFiles(contents: [fileA, fileB]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runFrontend(ctx)

            let ast = try #require(ctx.ast)
            #expect(ast.files.count == 2)

            #expect(ctx.tokensByFile.count == ast.files.count)
            #expect(ctx.syntaxTrees.count == ast.files.count)

            for (_, fileTokens) in ctx.tokensByFile {
                #expect(fileTokens.last?.kind == .eof)
            }

            let file0 = ast.files[0]
            let file1 = ast.files[1]
            #expect(file0.fileID != file1.fileID)

            let file0DeclNames = topLevelDeclNames(of: file0, in: ast, interner: ctx.interner)
            let file1DeclNames = topLevelDeclNames(of: file1, in: ast, interner: ctx.interner)

            #expect(file0DeclNames.contains("greet"))
            #expect(file0DeclNames.contains("Greeter"))
            #expect(!(file0DeclNames.contains("farewell")))

            #expect(file1DeclNames.contains("farewell"))
            #expect(file1DeclNames.contains("Singleton"))
            #expect(!(file1DeclNames.contains("greet")))
        }
    }

    @Test
    func testMultiFileCrossFileBoundaryDoesNotConcatenateStatements() throws {
        let fileA = """
        fun alpha() = 1
        """
        let fileB = """
        fun beta() = 2
        """

        try withTemporaryFiles(contents: [fileA, fileB]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runFrontend(ctx)

            let ast = try #require(ctx.ast)
            #expect(ast.files.count == 2)

            let allFunNames = ast.arena.declarations().compactMap { decl -> String? in
                guard case let .funDecl(f) = decl else { return nil }
                return ctx.interner.resolve(f.name)
            }
            #expect(allFunNames.contains("alpha"))
            #expect(allFunNames.contains("beta"))

            #expect(ctx.syntaxTrees.count == ast.files.count)
            for (_, cst, root) in ctx.syntaxTrees {
                #expect(cst.node(root).kind == .kotlinFile)
            }

            #expect(!(ctx.diagnostics.hasError))
        }
    }

    @Test
    func testMultiFilePerFileScriptAndKotlinFileDetermination() throws {
        let fileA = """
        fun helper() = 42
        class MyClass
        """
        let fileB = """
        1 + 2
        """

        try withTemporaryFiles(contents: [fileA, fileB]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runFrontend(ctx)

            let ast = try #require(ctx.ast)
            #expect(ast.files.count == 2)
            #expect(ctx.syntaxTrees.count == ast.files.count)

            let rootKinds = ctx.syntaxTrees.map { $0.1.node($0.2).kind }
            #expect(rootKinds.contains(.kotlinFile))
            #expect(rootKinds.contains(.script))

            #expect(ast.files.contains { !$0.scriptBody.isEmpty })

            let kotlinFile = try #require(ast.files.first(where: { $0.scriptBody.isEmpty }))
            let kotlinDeclNames = topLevelDeclNames(of: kotlinFile, in: ast, interner: ctx.interner)
            #expect(kotlinDeclNames.contains("helper"))
            #expect(kotlinDeclNames.contains("MyClass"))

            #expect(!(ctx.diagnostics.hasError))
        }
    }
}
#endif
