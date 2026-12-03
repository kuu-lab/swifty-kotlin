#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension ASTModelsTests {

    @Test
    func testASTArenaExprLookup() {
        let r = makeRange(start: 0, end: 5)
        let arena = ASTArena()
        let id0 = arena.appendExpr(.intLiteral(42, r))
        let id1 = arena.appendExpr(.boolLiteral(true, r))

        if case let .intLiteral(val, _) = arena.expr(id0) {
            #expect(val == 42)
        } else {
            Issue.record("Expected .intLiteral from arena.expr()")
        }

        if case let .boolLiteral(val, _) = arena.expr(id1) {
            #expect(val)
        } else {
            Issue.record("Expected .boolLiteral from arena.expr()")
        }
    }

    @Test
    func testASTArenaExprReturnsNilForInvalidID() {
        let arena = ASTArena()
        #expect(arena.expr(ExprID(rawValue: -1)) == nil)
        #expect(arena.expr(ExprID(rawValue: 0)) == nil)
        #expect(arena.expr(ExprID(rawValue: 999)) == nil)
    }

    @Test
    func testASTArenaExprSequentialIDs() {
        let r = makeRange(start: 0, end: 5)
        let arena = ASTArena()
        let id0 = arena.appendExpr(.intLiteral(1, r))
        let id1 = arena.appendExpr(.intLiteral(2, r))
        let id2 = arena.appendExpr(.intLiteral(3, r))
        #expect(id0.rawValue == 0)
        #expect(id1.rawValue == 1)
        #expect(id2.rawValue == 2)
    }

    @Test
    func testASTArenaIndexesCallArgumentParentsAndTracksAppends() {
        let interner = StringInterner()
        let range = makeRange(start: 0, end: 1)
        let arena = ASTArena()
        let body = arena.appendExpr(.intLiteral(1, range))
        let lambda = arena.appendExpr(.lambdaLiteral(params: [], body: body, range: range))
        let otherArgument = arena.appendExpr(.intLiteral(2, range))
        let callee = arena.appendExpr(.nameRef(interner.intern("consume"), range))
        let topLevelCall = arena.appendExpr(.call(
            callee: callee,
            typeArgs: [],
            args: [
                CallArgument(expr: otherArgument),
                CallArgument(expr: lambda),
                CallArgument(expr: lambda)
            ],
            range: range
        ))
        let receiver = arena.appendExpr(.nameRef(interner.intern("receiver"), range))
        let memberCall = arena.appendExpr(.memberCall(
            receiver: receiver,
            callee: interner.intern("consume"),
            typeArgs: [],
            args: [CallArgument(expr: lambda)],
            range: range
        ))
        let safeMemberCall = arena.appendExpr(.safeMemberCall(
            receiver: receiver,
            callee: interner.intern("consume"),
            typeArgs: [],
            args: [CallArgument(expr: lambda)],
            range: range
        ))

        let initialParents = [
            ASTCallArgumentParent(callExprID: topLevelCall, argumentIndex: 1),
            ASTCallArgumentParent(callExprID: memberCall, argumentIndex: 0),
            ASTCallArgumentParent(callExprID: safeMemberCall, argumentIndex: 0)
        ]
        #expect(arena.callArgumentParents(of: lambda) == initialParents)

        let appendedCall = arena.appendExpr(.memberCall(
            receiver: receiver,
            callee: interner.intern("consume"),
            typeArgs: [],
            args: [CallArgument(expr: lambda)],
            range: range
        ))
        #expect(arena.callArgumentParents(of: lambda) == initialParents + [
            ASTCallArgumentParent(callExprID: appendedCall, argumentIndex: 0)
        ])
    }

    @Test
    func testASTArenaExprWithMultipleTypes() {
        let interner = StringInterner()
        let r = makeRange(start: 0, end: 10)
        let arena = ASTArena()
        let intID = arena.appendExpr(.intLiteral(1, r))
        let boolID = arena.appendExpr(.boolLiteral(false, r))
        let strID = arena.appendExpr(.stringLiteral(interner.intern("test"), r))
        let breakID = arena.appendExpr(.breakExpr(range: r))

        if case .intLiteral = arena.expr(intID) {} else { Issue.record("Expected .intLiteral") }
        if case .boolLiteral = arena.expr(boolID) {} else { Issue.record("Expected .boolLiteral") }
        if case .stringLiteral = arena.expr(strID) {} else { Issue.record("Expected .stringLiteral") }
        if case .breakExpr = arena.expr(breakID) {} else { Issue.record("Expected .breakExpr") }
    }
}
#endif
