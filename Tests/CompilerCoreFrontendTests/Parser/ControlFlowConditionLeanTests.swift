@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("while (ready(x))", true), ("loop@ while (ready)", true),
        ("do { work() } while (ready(x))", false), ("loop@ do { work() } while (ready)", false),
        ("do work() while (ready)", false), ("consume({ do work() while (again) }); while (ready)", true),
        ("if (ready)", true), ("when (value)", true), ("for (x in xs)", true), ("catch (e: E)", true),
        ("use(ready)", false), ("while (ready", false),
    ])
    func controlFlowConditionTokenTail(source: String, expected: Bool) {
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        #expect(KotlinParser.endsWithControlFlowCondition(tokens, diagnostics: lexed.diagnostics) == expected)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [false, true])
    func controlFlowConditionKeepsDoAcrossBodyNode(labeledDo: Bool) throws {
        let source = labeledDo ? "loop@ do while (ready)" : "while (ready)"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children = lexed.tokens.dropLast().map { SyntaxChild.token(parser.arena.appendToken($0)) }
        let range = try #require(lexed.tokens.last).range
        let body = SyntaxChild.node(parser.arena.appendNode(kind: .block, range: range, []))
        children.insert(body, at: labeledDo ? 3 : 0)

        #expect(parser.endsWithControlFlowCondition(children) == !labeledDo)
        #expect(parser.stream.index == 0)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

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

    @Test(arguments: [64, 65])
    func controlFlowConditionSyntaxTailHonorsTokenLimit(count: Int) {
        let source = "while (" + String(repeating: "value ", count: count - 3) + ")"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let children = lexed.tokens.dropLast().map { SyntaxChild.token(parser.arena.appendToken($0)) }

        #expect(children.count == count)
        #expect(parser.endsWithControlFlowCondition(children) == (count == 64))
        #expect(parser.stream.index == 0)
    }
}
