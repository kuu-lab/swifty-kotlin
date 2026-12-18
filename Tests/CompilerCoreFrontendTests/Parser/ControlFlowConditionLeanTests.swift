@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {

    @Test(arguments: [
        ("while (ready())\n    work()\n    after()", true),
        ("do { work() } while (ready())\n    after()", false),
        ("loop@ do { work() } while (ready())\n    after()", false),
    ])
    func controlFlowConditionPreservesFollowingASTStatement(source: String, standalone: Bool) throws {
        let (ast, context) = try buildASTModule(from: "fun test() {\n" + source + "\n}", includeStdlib: false)
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: context.interner))
        guard case let .block(statements, _) = function.body else {
            Issue.record("Expected a block body")
            return
        }
        try #require(statements.count == 2)
        guard case let .call(afterCallee, _, _, _) = ast.arena.expr(statements[1]),
              case let .nameRef(afterName, _) = ast.arena.expr(afterCallee)
        else {
            Issue.record("Expected the call following the loop")
            return
        }
        #expect(context.interner.resolve(afterName) == "after")

        switch ast.arena.expr(statements[0]) {
        case let .whileExpr(_, body, _, _):
            #expect(standalone)
            guard case let .call(workCallee, _, _, _) = ast.arena.expr(body),
                  case let .nameRef(workName, _) = ast.arena.expr(workCallee)
            else {
                Issue.record("Expected the next line to be the loop body")
                return
            }
            #expect(context.interner.resolve(workName) == "work")
        case .doWhileExpr:
            #expect(!standalone)
        default:
            Issue.record("Expected the first statement to be a loop")
        }
    }

}
