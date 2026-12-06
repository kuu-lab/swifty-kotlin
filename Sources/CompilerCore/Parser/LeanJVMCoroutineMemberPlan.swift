package enum LeanJVMCoroutineMemberPlan {
    package enum Lowering: UInt8, Equatable, Sendable {
        case passThrough = 0
        case startCoroutine = 1
        case createCoroutine = 2
        case unsupportedSuspendFunctionArity = 3
        case continuationContext = 4
        case continuationResume = 5
        case continuationResumeWithException = 6
        case resultGetOrThrow = 7
        case resultIsSuccess = 8
        case resultIsFailure = 9
        case resultExceptionOrNull = 10
    }

    package enum ArgumentEvaluation: UInt8, Equatable, Sendable {
        case none = 0
        case allSupplied = 1
        case single = 2
    }

    package struct Decision: Equatable, Sendable {
        package let lowering: Lowering
        package let evaluateReceiver: Bool
        package let argumentEvaluation: ArgumentEvaluation
    }

    private static func isConsistent(_ decision: Decision) -> Bool {
        switch decision.lowering {
        case .passThrough:
            return decision.argumentEvaluation == .none
        case .startCoroutine, .createCoroutine, .unsupportedSuspendFunctionArity:
            return decision.evaluateReceiver && decision.argumentEvaluation == .allSupplied
        case .continuationContext, .resultGetOrThrow, .resultIsSuccess, .resultIsFailure, .resultExceptionOrNull:
            return decision.evaluateReceiver && decision.argumentEvaluation == .none
        case .continuationResume, .continuationResumeWithException:
            return decision.evaluateReceiver && decision.argumentEvaluation == .single
        }
    }

    package static func decision(
        memberName: String,
        argumentCount: Int,
        hasSuspendFunctionType: Bool,
        suspendFunctionHasReceiver: Bool,
        createCoroutineCalleeValid: Bool,
        isContinuationReceiver: Bool,
        isResultReceiver: Bool
    ) -> Decision? {
        guard argumentCount >= 0,
              let result = LeanParser.jvmCoroutineMemberPlanDecision(
                memberName: memberName,
                argumentCount: UInt64(argumentCount),
                hasSuspendFunctionType: hasSuspendFunctionType,
                suspendFunctionHasReceiver: suspendFunctionHasReceiver,
                createCoroutineCalleeValid: createCoroutineCalleeValid,
                isContinuationReceiver: isContinuationReceiver,
                isResultReceiver: isResultReceiver
              ),
              let lowering = Lowering(rawValue: result.lowering),
              let argumentEvaluation = ArgumentEvaluation(rawValue: result.argumentEvaluation)
        else { return nil }

        let decision = Decision(
            lowering: lowering,
            evaluateReceiver: result.evaluateReceiver,
            argumentEvaluation: argumentEvaluation
        )
        return isConsistent(decision) ? decision : nil
    }
}
