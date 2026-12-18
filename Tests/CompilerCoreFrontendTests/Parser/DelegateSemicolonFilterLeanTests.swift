@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {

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

}
