@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalDestructuringLeanTests {
    @Test(arguments: [false, true])
    func preservesSourceOrderAndLayoutInTheFunctionBody(trailingComma: Bool) throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun sample(pair: Pair<Int, Int>) {
            val (_, second\(trailingComma ? "," : "")) = pair;
            val [left = first, right = second] = pair;
            [val item = first, var other = second] = pair;
            done
        }
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "sample", in: ast, interner: ctx.interner))
        guard case let .block(statements, _) = function.body else {
            Issue.record("Expected a block body")
            return
        }
        try #require(statements.count == 4)
        let names: [[String?]] = [[nil, "second"], ["left", "right"], ["item", "other"]]
        let properties: [[String?]] = [[nil, nil], ["first", "second"], ["first", "second"]]
        let flags: [[Bool]] = [[], [], [false, true]]
        for index in names.indices {
            let statement = statements[index]
            guard case let .destructuringDecl(actualNames, false, initializer, _) = ast.arena.expr(statement),
                  case let .nameRef(pair, _) = ast.arena.expr(initializer)
            else {
                Issue.record("Expected a destructuring declaration initialized by pair")
                continue
            }
            #expect(ctx.interner.resolve(pair) == "pair")
            let layout = try #require(ast.arena.destructuringDeclLayout(for: statement))
            #expect(actualNames.map { $0.map(ctx.interner.resolve) } == names[index])
            #expect(layout.properties.map { $0.map(ctx.interner.resolve) } == properties[index])
            #expect(layout.mutableFlags == flags[index])
            #expect(layout.syntax == (index == 0 ? .parentheses : .squareBrackets))
        }
        guard case let .nameRef(done, _) = ast.arena.expr(statements[3]) else {
            Issue.record("Expected the following statement after the initializer")
            return
        }
        #expect(ctx.interner.resolve(done) == "done")
    }

    @Test
    func recoversRepeatedCommasAndIncompleteAliasesAtTheOuterClose() throws {
        let parsed = lex("var (,, _, `_` = _, value<Foo, Bar> = field, incomplete =,,) = pair")
        let tokens = Array(parsed.tokens.dropLast())
        let arena = ASTArena()
        let expr = try #require(BuildASTPhase.parseDestructuringDeclarationStatement(
            from: tokens, interner: parsed.interner, astArena: arena, diagnostics: parsed.diagnostics
        ))
        guard case let .destructuringDecl(names, true, _, _) = arena.expr(expr) else {
            Issue.record("Expected a mutable destructuring declaration")
            return
        }
        #expect(names.map { $0.map(parsed.interner.resolve) } == [nil, "_", "value", "incomplete"])
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: ["val (a, b] = pair", "val [val a = first, b] = pair", "val (a, b) = ;"])
    func rejectsIncompleteLocalDeclarationsWithoutAddingDiagnostics(source: String) {
        let parsed = lex(source)
        let arena = ASTArena()
        #expect(BuildASTPhase.parseDestructuringDeclarationStatement(
            from: Array(parsed.tokens.dropLast()), interner: parsed.interner,
            astArena: arena, diagnostics: parsed.diagnostics
        ) == nil)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func reportsInvalidInitializerAtItsOriginalToken() throws {
        let parsed = lex("val (_, a) = else")
        let tokens = Array(parsed.tokens.dropLast())
        #expect(BuildASTPhase.parseDestructuringDeclarationStatement(
            from: tokens, interner: parsed.interner, astArena: ASTArena(), diagnostics: parsed.diagnostics
        ) == nil)
        let diagnostic = try #require(parsed.diagnostics.diagnostics.first)
        #expect(parsed.diagnostics.diagnostics.count == 1)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0018")
        #expect(diagnostic.primaryRange == tokens.last?.range)
    }
}

#if canImport(Testing)
@Suite
struct LocalInterfaceModifierDiagnosticsTests {
    @Test func annotationAndRepeatedModifiersPreserveDiagnosticOrderAndRanges() throws {
        let source = """
            fun f() { @A(Guard.external) private external inner private interface `Local Action`; companion interface Second }
            """
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = context.diagnostics.diagnostics

        #expect(diagnostics.allSatisfy { $0.severity == .error })
        #expect(diagnostics.map(\.code) == [
            "KSWIFTK-SEMA-0429", "KSWIFTK-SEMA-0401", "KSWIFTK-SEMA-0400", "KSWIFTK-SEMA-0400",
            "KSWIFTK-SEMA-0401", "KSWIFTK-SEMA-0400", "KSWIFTK-SEMA-0429",
        ])
        #expect(diagnostics.map(\.message) == [
            "interface 'Local Action' cannot be local. Try to use an anonymous object or abstract class instead.",
            "modifier 'private' is not applicable inside 'function'.",
            "modifier 'external' is not applicable to 'class'.",
            "modifier 'inner' is not applicable to 'interface'.",
            "modifier 'private' is not applicable inside 'function'.",
            "modifier 'companion' is not applicable to 'interface'.",
            "interface 'Second' cannot be local. Try to use an anonymous object or abstract class instead.",
        ])
        let ranges = try diagnostics.map { diagnostic in
            let range = try #require(diagnostic.primaryRange)
            return range.start.offset..<range.end.offset
        }
        #expect(ranges == [10..<11, 29..<36, 37..<45, 46..<51, 52..<59, 86..<95, 86..<95])
    }
}

@Suite
struct LocalPropertyNewlineLambdaParsingTests {
    @Test
    func superArgumentInlineLambdaKeepsLocalAndLambdaSeparate() throws {
        let (ast, ctx) = try buildASTModule(from: """
        inline fun <T> run(block: () -> T): T = block()
        open class Base(val callback: () -> String)
        class Outer {
            val ok = "OK"
            inner class Inner : Base(
                run {
                    val value = ok
                    { value }
                }
            )
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-PARSE-") })
        let outer = try #require(ast.arena.declarations().compactMap { declaration -> ClassDecl? in
            guard case let .classDecl(classDecl) = declaration,
                  classDecl.name == ctx.interner.intern("Outer")
            else {
                return nil
            }
            return classDecl
        }.first)
        let innerDecl = try #require(outer.nestedClasses.first)
        guard case let .classDecl(inner) = try #require(ast.arena.decl(innerDecl)),
              let superArgument = inner.superTypeEntries.first?.constructorArgs.first?.expr
        else {
            Issue.record("Expected Inner to have a first super-constructor argument")
            return
        }
        guard case let .call(callee, _, runArguments, _) = ast.arena.expr(superArgument) else {
            Issue.record("Expected run call as super argument, got \(String(describing: ast.arena.expr(superArgument)))")
            return
        }
        guard case let .nameRef(runName, _) = ast.arena.expr(callee),
              runName == ctx.interner.intern("run"),
              case let .lambdaLiteral(_, lambdaBody, _, _) = ast.arena.expr(try #require(runArguments.first).expr),
              case let .blockExpr(statements, trailing, _) = ast.arena.expr(lambdaBody)
        else {
            Issue.record("Expected the run argument to be a lambda with a block body")
            return
        }
        guard statements.count == 1,
              case let .localDecl(valueName, _, _, initializer?, _, _, _) = ast.arena.expr(try #require(statements.first)),
              valueName == ctx.interner.intern("value"),
              case let .nameRef(propertyName, _) = ast.arena.expr(initializer),
              propertyName == ctx.interner.intern("ok"),
              case .lambdaLiteral = ast.arena.expr(try #require(trailing))
        else {
            Issue.record("Expected the super argument to retain the local and following lambda as separate expressions")
            return
        }
    }

    @Test
    func callInitializerCanStillReceiveTrailingLambdaAcrossNewline() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun produce(): Int = 1
        fun sample() {
            val value = produce()
            { 42 }
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-PARSE-") })
        let sample = try #require(ast.arena.declarations().compactMap { declaration -> FunDecl? in
            guard case let .funDecl(function) = declaration,
                  function.name == ctx.interner.intern("sample")
            else {
                return nil
            }
            return function
        }.first)
        guard case let .block(statements, _) = sample.body
        else {
            Issue.record("Expected sample to retain its block body")
            return
        }
        guard statements.count == 1,
              case let .localDecl(valueName, _, _, initializer?, _, _, _) = ast.arena.expr(try #require(statements.first)),
              valueName == ctx.interner.intern("value"),
              case let .call(_, _, arguments, _) = ast.arena.expr(initializer)
        else {
            Issue.record("Expected the call initializer and following lambda to remain in one declaration")
            return
        }
        let hasTrailingLambdaArgument = arguments.contains { argument in
            guard argument.isTrailingLambda else { return false }
            if case .lambdaLiteral = ast.arena.expr(argument.expr) {
                return true
            }
            return false
        }
        guard hasTrailingLambdaArgument else {
            Issue.record("Expected the following lambda to remain attached to the call initializer")
            return
        }
    }
}
#endif

#if canImport(Testing)
@Suite
struct ASTDeclarationModifierPrefixLeanTests {

    @Test(arguments: [
        ("name: Int", false, false),
        ("val name: Int", true, false),
        ("var name: Int", true, true),
        ("val val name: Int", true, false),
        ("var var name: Int", true, true),
        ("val var name: Int", true, true),
        ("var val name: Int", true, true),
        ("private var name: Int", true, true),
    ])
    func constructorPropertyFlagsUseBothPrefixMarkers(
        _ source: String, _ isProperty: Bool, _ isMutable: Bool
    ) throws {
        // Direct parameter builder test: even invalid repeated and mixed
        // modifiers retain their original flags for subsequent diagnostics.
        let lexed = lex(source)
        let phase = BuildASTPhase(diagnostics: lexed.diagnostics)
        var parameters: [ValueParamDecl] = []
        phase.appendValueParameter(
            from: Array(lexed.tokens.dropLast()), into: &parameters,
            interner: lexed.interner, astArena: ASTArena(), site: .primaryConstructor
        )
        try #require(parameters.count == 1)
        let parameter = try #require(parameters.first)
        #expect(lexed.interner.resolve(parameter.name) == "name")
        #expect(parameter.isProperty == isProperty)
        #expect(parameter.isMutableProperty == isMutable)
    }

    @Test
    func funInterfaceKeepsPrivateAndFunInTheAST() throws {
        let source = "private fun interface I { fun run() }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let interfaceDecl = try #require(firstInterfaceDecl(named: "I", in: ast, interner: context.interner))
        #expect(interfaceDecl.modifiers == [.private, .funModifier])
        #expect(interfaceDecl.isFunInterface)
    }

    @Test
    func repeatedDeclarationModifierKeepsTheLaterTokenRange() throws {
        let source = "private private fun f() {}"
        let context = try buildASTModule(from: source, includeStdlib: false).1
        let repeated = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0448" }
        #expect(repeated.count == 1)
        let diagnostic = try #require(repeated.first)
        let range = try #require(diagnostic.primaryRange)
        #expect(diagnostic.message == "repeated 'private'.")
        #expect(range.start.offset == 8)
        #expect(range.end.offset == 15)
    }

    @Test
    func overrideRangeSkipsNestedAnnotationTokens() throws {
        let source = "annotation class Ann(val value: Int)\nclass C { @Ann(override) override fun f() {} }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: context.interner))
        let range = try #require(function.overrideKeywordRange)
        let bytes = Array(source.utf8)
        #expect(String(decoding: bytes[range.start.offset..<range.end.offset], as: UTF8.self) == "override")
        #expect(range.start.offset == utf8Offsets(of: "override", in: source).last)
    }

    @Test
    func nestedAnnotationAndContextTokensDoNotEnterTheProductionModifierPrefix() throws {
        let source = """
        @Ann(private, override) internal class C
        context(x: Int) private fun f() {}
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let classDecl = try #require(firstClassDecl(named: "C", in: ast, interner: context.interner))
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: context.interner))
        #expect(classDecl.modifiers == [.internal])
        #expect(function.modifiers == [.private])
    }

    private func utf8Offsets(of needle: String, in source: String) -> [Int] {
        let bytes = Array(source.utf8)
        let needleBytes = Array(needle.utf8)
        guard needleBytes.count <= bytes.count else { return [] }
        return (0...(bytes.count - needleBytes.count)).filter { offset in
            Array(bytes[offset..<(offset + needleBytes.count)]) == needleBytes
        }
    }
}
#endif
