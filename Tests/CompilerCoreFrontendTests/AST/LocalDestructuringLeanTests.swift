@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalDestructuringLeanTests {
    @Test
    func preservesSourceOrderAndLayoutInTheFunctionBody() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun sample(pair: Pair<Int, Int>) {
            val (_, second) = pair;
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
        let plan = try #require(LeanParser.scanLocalDestructuring(
            tokens, startIndex: 0, interner: parsed.interner, diagnostics: parsed.diagnostics
        ))
        #expect(plan == .init(opening: 1, closing: 23, initializerStart: 25, entries: [
            .init(name: nil, property: nil, isMutable: nil),
            .init(name: 6, property: nil, isMutable: nil),
            .init(name: 10, property: 17, isMutable: nil),
            .init(name: 19, property: nil, isMutable: nil),
        ]))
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
