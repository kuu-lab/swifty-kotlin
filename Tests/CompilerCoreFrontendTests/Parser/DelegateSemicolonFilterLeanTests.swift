@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("; a ; ; b ;", "a b"),
        ("; f(a ; b) ;", "f(a ; b)"),
        ("{ f(); { g(); h() }; i() } ;", "{ f(); { g(); h() }; i() }"),
        ("f({ a; b }, c; d); e", "f({ a; b }, c; d) e"),
        ("; a[b; c]; d", "a[b; c] d"),
        ("x < y; z", "x < y z"),
        ("; ;", ""),
    ])
    func delegateSemicolonFilterKeepsNestedTokensInOrder(source: String, expected: String) {
        let lexed = lex("by \(source)")
        let filtered = LeanParser.filterDelegateExpressionSemicolons(
            lexed.tokens.dropFirst().dropLast(), diagnostics: lexed.diagnostics
        )
        #expect(filtered?.map(\.kind) == lex("by \(expected)").tokens.dropFirst().dropLast().map(\.kind))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func delegateSemicolonsPreserveBlockStatementsAndClassBody() throws {
        let (ast, context) = try buildASTModule(
            from: "class Box : I by if (ready) { first(); second() } else { third() } { fun member() = 1 }",
            includeStdlib: false
        )
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let delegate = try #require(box.superTypeEntries.first?.delegateExpression)
        guard case let .ifExpr(_, thenExpr, _, _) = ast.arena.expr(delegate),
              case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(thenExpr)
        else {
            Issue.record("Expected an if expression with a block in the delegate")
            return
        }
        #expect(statements.count + (trailingExpr == nil ? 0 : 1) == 2)
        #expect(box.memberFunctions.count == 1)
        assertExpectedDiagnostics([], in: context)
    }

    @Test
    func delegateSemicolonLeavesFollowingClassSeparate() throws {
        let (ast, context) = try buildASTModule(
            from: "class Box(d: I) : I by d; class Next", includeStdlib: false
        )
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let expression = try #require(box.superTypeEntries.first?.delegateExpression)
        guard case let .nameRef(name, _) = ast.arena.expr(expression) else {
            Issue.record("Expected a reference to the delegate")
            return
        }
        #expect(context.interner.resolve(name) == "d")
        #expect(firstClassDecl(named: "Next", in: ast, interner: context.interner) != nil)
        assertExpectedDiagnostics([], in: context)
    }

    @Test
    func delegateSemicolonInsideParenthesizedSuffixIsRetained() {
        // Semicolons nested in parentheses are part of the expression tokens and must
        // survive filtering so downstream validation can act on faithful input.
        let lexed = lex("by (d;).next()")
        let filtered = LeanParser.filterDelegateExpressionSemicolons(
            lexed.tokens.dropFirst().dropLast(), diagnostics: lexed.diagnostics
        )
        #expect(filtered?.map(\.kind) == lexed.tokens.dropFirst().dropLast().map(\.kind))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

}
