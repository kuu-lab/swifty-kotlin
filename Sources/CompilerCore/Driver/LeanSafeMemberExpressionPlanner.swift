import Foundation

enum LeanSafeMemberExpressionPlanner {
    struct Plan {
        let usesSafeDispatch: Bool
        let restoresPrimitiveReceiver: Bool
        let allocatesResultSlot: Bool
        let materializesNull: Bool
        let materializesUnitFallback: Bool
    }

    static func authoritativePlan(
        receiverIsPrimitive: Bool,
        receiverIsBoxedPrimitive: Bool,
        resultIsVoidUnit: Bool,
        resultIsUnitReference: Bool,
        discarded: Bool,
        branchCompletesNormally: Bool
    ) -> Plan {
        let input = SafeMemberExpressionPlanInput(
            receiverIsPrimitive: receiverIsPrimitive ? 1 : 0,
            receiverIsBoxedPrimitive: receiverIsBoxedPrimitive ? 1 : 0,
            resultIsVoidUnit: resultIsVoidUnit ? 1 : 0,
            resultIsUnitReference: resultIsUnitReference ? 1 : 0,
            discarded: discarded ? 1 : 0,
            branchCompletesNormally: branchCompletesNormally ? 1 : 0
        )
        let result = requireLeanResult(LeanParser.safeMemberExpressionPlan(input))
        let flags = [
            result.usesSafeDispatch,
            result.restoresPrimitiveReceiver,
            result.allocatesResultSlot,
            result.materializesNull,
            result.materializesUnitFallback,
        ]
        guard flags.allSatisfy({ $0 <= 1 }) else {
            preconditionFailure("Lean safe member expression plan returned an invalid flag.")
        }
        return Plan(
            usesSafeDispatch: result.usesSafeDispatch != 0,
            restoresPrimitiveReceiver: result.restoresPrimitiveReceiver != 0,
            allocatesResultSlot: result.allocatesResultSlot != 0,
            materializesNull: result.materializesNull != 0,
            materializesUnitFallback: result.materializesUnitFallback != 0
        )
    }
}
