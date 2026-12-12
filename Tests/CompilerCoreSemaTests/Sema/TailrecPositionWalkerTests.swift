#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct TailrecPositionWalkerTests {
    private enum Call: Equatable {
        case candidate(ExprID)
        case nonTail(ExprID, inTry: Bool)
    }

    private let arena = ASTArena()
    private let name = InternedString(rawValue: 1)
    private let range = SourceRange(
        start: SourceLocation(file: FileID(rawValue: 0), offset: 0),
        end: SourceLocation(file: FileID(rawValue: 0), offset: 0)
    )

    private func call(callee: ExprID? = nil, arguments: [ExprID] = []) -> ExprID {
        let callee = callee ?? arena.appendExpr(.nameRef(name, range))
        return arena.appendExpr(.call(
            callee: callee, typeArgs: [], args: arguments.map { CallArgument(expr: $0) }, range: range
        ))
    }

    private func returning(_ value: ExprID? = nil, label: InternedString? = nil) -> ExprID {
        arena.appendExpr(.returnExpr(value: value, label: label, range: range))
    }

    private func calls(
        in root: ExprID,
        includeLabeledReturns: Bool = false,
        inlineLambdaArguments: Set<ExprID> = []
    ) -> [Call] {
        var calls: [Call] = []
        TailrecPositionWalker.visit(
            root, in: arena, isValuePosition: true,
            includeLabeledReturns: includeLabeledReturns,
            inlineLambdaArguments: inlineLambdaArguments,
            onCandidate: { calls.append(.candidate($0)) },
            onSelfCall: { calls.append(.nonTail($0, inTry: $1)) }
        )
        return calls
    }

    @Test
    func preservesVisitOrderAndEarlyReturnsInOperands() {
        let condition = call()
        let callee = call()
        let argument = call()
        let earlyResult = call()
        let left = call()
        let right = call()
        let thenCall = call(callee: callee, arguments: [argument, returning(earlyResult)])
        let fallback = arena.appendExpr(.binary(op: .elvis, lhs: left, rhs: right, range: range))
        let branch = arena.appendExpr(.ifExpr(
            condition: condition, thenExpr: thenCall, elseExpr: fallback, range: range
        ))
        let block = arena.appendExpr(.blockExpr(
            statements: [returning(), ExprID(rawValue: -1)], trailingExpr: branch, range: range
        ))

        #expect(calls(in: block) == [
            .nonTail(condition, inTry: false),
            .candidate(thenCall),
            .nonTail(callee, inTry: false),
            .nonTail(argument, inTry: false),
            .candidate(earlyResult),
            .nonTail(left, inTry: false),
            .candidate(right),
        ])
    }

    @Test(arguments: [false, true])
    func limitsReturnsAcrossNestedBodiesAndTryRegions(includeLabeledReturns: Bool) {
        let inlineResult = call()
        let inlineLambda = arena.appendExpr(.lambdaLiteral(
            params: [], body: returning(inlineResult, label: name), range: range
        ))
        let wrapper = call(arguments: [inlineLambda])
        let lambdaResult = call()
        let ordinaryLambda = arena.appendExpr(.lambdaLiteral(
            params: [], body: returning(lambdaResult), range: range
        ))
        let localResult = call()
        let localFunction = arena.appendExpr(.localFunDecl(
            name: name, valueParams: [], returnType: nil,
            body: .expr(returning(localResult), range), isSuspend: false, range: range
        ))
        let tryResult = call()
        let catchResult = call()
        let finallyResult = call()
        let tryBody = arena.appendExpr(.blockExpr(
            statements: [localFunction], trailingExpr: returning(tryResult), range: range
        ))
        let tryExpr = arena.appendExpr(.tryExpr(
            body: tryBody,
            catchClauses: [CatchClause(body: returning(catchResult), range: range)],
            finallyExpr: returning(finallyResult), range: range
        ))
        let trailing = call()
        let block = arena.appendExpr(.blockExpr(
            statements: [wrapper, ordinaryLambda, tryExpr], trailingExpr: trailing, range: range
        ))

        #expect(calls(in: block, includeLabeledReturns: includeLabeledReturns, inlineLambdaArguments: [inlineLambda]) == [
            .nonTail(wrapper, inTry: false),
            includeLabeledReturns ? .candidate(inlineResult) : .nonTail(inlineResult, inTry: false),
            .nonTail(lambdaResult, inTry: false),
            .nonTail(localResult, inTry: true),
            .nonTail(tryResult, inTry: true),
            .nonTail(catchResult, inTry: true),
            .nonTail(finallyResult, inTry: true),
            .candidate(trailing),
        ])
    }
}
#endif
