#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct InlineExpansionBudgetLeanTests {
    private func function(symbol: Int32, bodyCount: Int = 0) -> KIRFunction {
        let interner = StringInterner()
        return KIRFunction(
            symbol: SymbolID(rawValue: symbol), name: interner.intern("f\(symbol)"), params: [],
            returnType: TypeSystem().unitType,
            body: Array(repeating: .nop, count: bodyCount), isSuspend: false, isInline: false
        )
    }

    @Test
    func reentryIsRejectedAfterAncestryChargingAndLeavePermitsReentry() {
        let arena = KIRArena()
        let budget = InlineExpansionBudget(arena: arena, limits: .init(work: 20))
        let target = function(symbol: 7)

        #expect(budget.enter(target, arena: arena, isInline: true))
        #expect(budget.work == 1)
        #expect(!budget.enter(target, arena: arena, isInline: true))
        #expect(budget.work == 2)
        #expect(budget.ancestry.map(\.rawValue) == [7])

        budget.leave()
        #expect(budget.ancestry.isEmpty)
        #expect(budget.inlineSymbols.contains(target.symbol))
        #expect(budget.enter(target, arena: arena))
        #expect(budget.work == 3)
    }

    @Test
    func depthInstructionAndOutputLimitsAreEnforced() {
        let arena = KIRArena()
        var nestingLimits = InlineExpansionBudget.Limits()
        nestingLimits.nesting = 0
        #expect(!InlineExpansionBudget(arena: arena, limits: nestingLimits).enter(function(symbol: 1), arena: arena))

        var instructionLimits = InlineExpansionBudget.Limits()
        instructionLimits.instructions = 1
        let instructionBudget = InlineExpansionBudget(arena: arena, limits: instructionLimits)
        #expect(!instructionBudget.enter(function(symbol: 2, bodyCount: 2), arena: arena))
        #expect(instructionBudget.permitsOutput(1, arena: arena))
        #expect(!instructionBudget.permitsOutput(2, arena: arena))
        #expect(instructionBudget.permitsAdditional(1, outputCount: 0, arena: arena))
        #expect(!instructionBudget.permitsAdditional(2, outputCount: 0, arena: arena))
        #expect(!instructionBudget.permitsAdditional(0, outputCount: 2, arena: arena))
    }

    @Test
    func workAndExpressionBoundariesMatchTheBudgetContract() {
        let arena = KIRArena()
        let budget = InlineExpansionBudget(arena: arena, limits: .init(work: 3, expressions: 0))
        #expect(budget.consumeWork(3, arena: arena))
        #expect(!budget.consumeWork(1, arena: arena))
        #expect(budget.work == 3)

        let expressionBudget = InlineExpansionBudget(arena: arena, limits: .init(expressions: 0))
        _ = arena.appendExpr(.temporary(0))
        #expect(!expressionBudget.consumeWork(1, arena: arena))
        #expect(!expressionBudget.permitsOutput(0, arena: arena))
        #expect(!expressionBudget.permitsAdditional(0, outputCount: 0, arena: arena))
    }

    @Test
    func leanBridgeReturnsVerifiedBudgetDecisions() throws {
        let enterInput: [UInt64] = [
            1, 20, 100, 200, 128,
            0, 0, 0, 7, 0, 1, 0, 0, 0,
        ]
        let enterResult = try #require(LeanInlineExpansionBudget.evaluate(enterInput))
        #expect(enterResult == [1, 1, 1])

        let reentryInput: [UInt64] = [
            1, 20, 100, 200, 128,
            1, 1, 0, 7, 0, 1, 0, 0, 1,
            7,
        ]
        let reentryResult = try #require(LeanInlineExpansionBudget.evaluate(reentryInput))
        #expect(reentryResult == [0, 2, 1])

        let additionalInput: [UInt64] = [
            4, 20, 1, 1, 128,
            0, 0, 0, 0, 0, 0, 0, 2, 0,
        ]
        let additionalResult = try #require(LeanInlineExpansionBudget.evaluate(additionalInput))
        #expect(additionalResult == [0])
    }
}
#endif
