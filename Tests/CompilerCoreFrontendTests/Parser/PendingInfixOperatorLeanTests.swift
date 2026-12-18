#if canImport(Testing)
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PendingInfixOperatorLeanTests {

    @Test
    func pendingInfixNewlinePreservesFollowingDeclarationAndDiagnostics() {
        let parsed = parse("""
        fun values() {
            val result = left or
                right
            val qualified = receiver.member or
                other
            val called = invoke() or
                next
            val grouped = (left + right) or
                another
            val after = 2
        }
        """)

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .propertyDecl } == 5)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test
    func lambdaBoundaryKeepsPendingInfixRightOperandInCST() throws {
        let source = "fun mask(): Int { return run { 1 } or (2) or\n    4 }"
        let parsed = parse(source)
        #expect(parsed.diagnostics.diagnostics.isEmpty)

        let returnOffset = try #require(parsed.tokens.first { $0.kind == .keyword(.return) }?.range.start.offset)
        let rightOperandOffset = try #require(parsed.tokens.first { $0.kind == .intLiteral("4") }?.range.start.offset)

        func tokenOffsets(in nodeID: NodeID) -> [Int] {
            parsed.arena.children(of: nodeID).flatMap { child in
                switch child {
                case let .token(tokenID):
                    return parsed.arena.token(tokenID).map { [$0.range.start.offset] } ?? []
                case let .node(childID):
                    return tokenOffsets(in: childID)
                }
            }
        }

        let returnStatement = try #require(parsed.arena.nodes.enumerated().first { index, node in
            guard node.kind == .statement else { return false }
            let offsets = tokenOffsets(in: NodeID(rawValue: Int32(index)))
            return offsets.contains(returnOffset) && offsets.contains(rightOperandOffset)
        })
        #expect(returnStatement.element.kind == .statement)
    }

    @Test
    func lambdaBoundaryKeepsPendingInfixRightOperandInAST() throws {
        let (ast, context) = try buildASTModule(
            from: """
            fun mask(): Int {
                return run { 1 } or (2) or
                    4
            }
            """,
            includeStdlib: false
        )
        #expect(context.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "mask", in: ast, interner: context.interner))
        guard case let .block(statements, _) = function.body,
              let returnStatement = statements.first,
              case let .returnExpr(value?, _, _) = ast.arena.expr(returnStatement)
        else {
            Issue.record("Expected a return statement with a value in mask().")
            return
        }
        guard case let .memberCall(_, callee, _, arguments, _) = ast.arena.expr(value) else {
            Issue.record("Expected the final infix call in the return value.")
            return
        }
        #expect(context.interner.resolve(callee) == "or")
        let rightOperand = try #require(arguments.first).expr
        guard case let .intLiteral(value, _) = ast.arena.expr(rightOperand) else {
            Issue.record("Expected 4 as the final infix call's right operand.")
            return
        }
        #expect(value == 4)
    }
}
#endif
