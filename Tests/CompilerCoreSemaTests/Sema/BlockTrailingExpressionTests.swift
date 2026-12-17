@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BlockTrailingExpressionTests {
    @Test(arguments: [
        ("val declared = 1", false, false),
        ("val (first, second) = box", false, false),
        ("fun named() = 1", false, false),
        ("class Local", false, false),
        ("local = 1", false, false),
        ("box.member = 1", false, false),
        ("nullable?.member = 1", false, false),
        ("box[0] = 1", false, false),
        ("local += 1", false, false),
        ("box[0] += 1", false, false),
        ("box.member += 1", false, false),
        ("create() += 1", false, false),
        ("local = 1; local + 1", true, true),
        ("local = 1; local++", true, true),
        ("local = 1; effect()", true, false),
    ])
    func lambdaAndBranchBlocksAgreeOnTheirTail(body: String, hasTrailingExpression: Bool, hasValue: Bool) throws {
        let elseBody = hasValue ? "0" : ""
        let context = try semaContext(from: """
        class Box {
            var member: Int = 0
            operator fun get(index: Int): Int = member
            operator fun set(index: Int, value: Int) { member = value }
            operator fun plusAssign(value: Int) { member = value }
            operator fun component1(): Int = member
            operator fun component2(): Int = member
        }
        fun create(): Box = Box()
        fun effect() {}
        fun probe(box: Box, nullable: Box?) {
            var local = 0
            val lambda = { \(body) }
            val branch = if (true) { \(body) } else { \(elseBody) }
        }
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let file = try #require(ast.files.first { context.sourceManager.origin(of: $0.fileID) == .user })
        let declaration = try #require(file.topLevelDecls.last)
        guard case let .funDecl(function) = ast.arena.decl(declaration),
              case let .block(statements, _) = function.body,
              statements.count == 3,
              case let .localDecl(_, _, _, lambda?, _, _, _) = ast.arena.expr(statements[1]),
              case let .localDecl(_, _, _, branch?, _, _, _) = ast.arena.expr(statements[2]),
              case let .lambdaLiteral(_, lambdaBody, _, _) = ast.arena.expr(lambda),
              case let .ifExpr(_, thenBody, _, _) = ast.arena.expr(branch)
        else {
            Issue.record("Expected inferred lambda and if initializers")
            return
        }

        let expected = hasValue ? sema.types.intType : sema.types.unitType
        let lambdaType = try #require(sema.bindings.exprType(for: lambda))
        guard case let .functionType(signature) = sema.types.kind(of: lambdaType) else {
            Issue.record("Expected an inferred lambda function type")
            return
        }
        #expect(signature.returnType == expected)
        #expect(sema.bindings.exprType(for: branch) == expected)
        for block in [lambdaBody, thenBody] {
            guard case let .blockExpr(statements, trailing, _) = ast.arena.expr(block) else {
                Issue.record("Expected a block expression")
                continue
            }
            #expect(statements.count == 1)
            #expect((trailing != nil) == hasTrailingExpression)
            #expect(sema.bindings.exprType(for: block) == expected)
            if body == "create() += 1", let statement = statements.first {
                #expect(ast.arena.isCallResultCompoundAssignmentBlock(statement))
            }
        }
    }
}
