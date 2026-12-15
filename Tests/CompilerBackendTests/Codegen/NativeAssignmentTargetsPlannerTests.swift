#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct NativeAssignmentTargetsPlannerTests {
    @Test
    func preservesFirstOccurrenceAcrossCopyAndThrownResults() {
        let first = KIRExprID(rawValue: 4)
        let thrown = KIRExprID(rawValue: 9)
        let copied = KIRExprID(rawValue: 12)
        let direct = KIRExprID(rawValue: 15)
        let negative = KIRExprID(rawValue: -7)
        let callee = InternedString(rawValue: 0)
        let body: [KIRInstruction] = [
            .nop,
            .call(callee: callee, arguments: [], result: first, canThrow: true, thrownResult: thrown),
            .copy(from: first, to: copied),
            .virtualCall(
                callee: callee,
                receiver: first,
                arguments: [],
                result: direct,
                canThrow: true,
                thrownResult: thrown,
                dispatch: .vtable(slot: 0)
            ),
            .constValue(result: first, value: .unit),
            .unary(op: .unaryPlus, operand: direct, result: negative),
            .loadGlobal(result: copied, symbol: SymbolID(rawValue: 0)),
            .call(callee: callee, arguments: [], result: nil, canThrow: true, thrownResult: first),
            .call(callee: callee, arguments: [], result: first, canThrow: true, thrownResult: first),
        ]

        let plan = LeanNativeAssignmentTargetPlanner.plan(body)
        #expect(plan.firstSeenTargets == [first, thrown, copied, direct, negative])
        #expect(plan.targetsByInstruction == [
            [],
            [first, thrown],
            [copied],
            [direct, thrown],
            [first],
            [negative],
            [copied],
            [first],
            [first, first],
        ])

        let emptyPlan = LeanNativeAssignmentTargetPlanner.plan([])
        #expect(emptyPlan.targetsByInstruction.isEmpty)
        #expect(emptyPlan.firstSeenTargets.isEmpty)
    }
}
#endif
