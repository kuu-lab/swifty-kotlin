import Foundation

public enum LeanBlockNormalizationPlanner {
    public static func plan(kinds: [UInt8]) -> [Int]? {
        LeanParser.blockNormalizationPlan(kinds: kinds)
    }
}

public enum LeanControlFlowBlockPlanner {
    public static func plan(_ input: [UInt64]) -> [UInt64]? {
        LeanParser.controlFlowBlocks(input)
    }
}

public enum LeanInlineExpansionBudget {
    public static func evaluate(_ input: [UInt64]) -> [UInt64]? {
        LeanParser.inlineBudgetOperation(input)
    }
}

public enum LeanInlineThrowRoutePlanner {
    public enum Kind: UInt64 {
        case other = 0
        case beginGuard = 1
        case endGuard = 2
        case callUnprotected = 3
        case virtualUnprotected = 4
        case rethrow = 5
    }

    public enum Action: UInt64 {
        case pass = 0
        case routeCall = 1
        case routeRethrow = 2
    }

    public static func plan(kinds: [Kind]) -> [Action] {
        planStreaming(kinds: kinds)
    }

    // Keep the existing count-prefixed wire format. A lazy instruction-kind
    // collection can now fill it directly without a separate array of kinds.
    static func planStreaming<Kinds: Collection>(kinds: Kinds) -> [Action] where Kinds.Element == Kind {
        let count = kinds.count
        var words: [UInt64] = []
        words.reserveCapacity(count + 1)
        words.append(UInt64(count))
        for kind in kinds {
            words.append(kind.rawValue)
        }
        guard let result = LeanParser.runScan(InlineThrowRouteInput(words: words)),
              result.valid != 0, result.actions.count == count
        else {
            preconditionFailure("LeanInlineThrowRoutePlanner did not return a valid result")
        }
        return result.actions.map { requireLeanResult(Action(rawValue: $0)) }
    }
}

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
              )
        else { return nil }
        let lowering: Lowering = switch result.lowering {
        case .passThrough: .passThrough
        case .startCoroutine: .startCoroutine
        case .createCoroutine: .createCoroutine
        case .unsupportedSuspendFunctionArity: .unsupportedSuspendFunctionArity
        case .continuationContext: .continuationContext
        case .continuationResume: .continuationResume
        case .continuationResumeWithException: .continuationResumeWithException
        case .resultGetOrThrow: .resultGetOrThrow
        case .resultIsSuccess: .resultIsSuccess
        case .resultIsFailure: .resultIsFailure
        case .resultExceptionOrNull: .resultExceptionOrNull
        }
        let argumentEvaluation: ArgumentEvaluation = switch result.argumentEvaluation {
        case .none: .none
        case .allSupplied: .allSupplied
        case .single: .single
        }

        let decision = Decision(
            lowering: lowering,
            evaluateReceiver: result.evaluateReceiver,
            argumentEvaluation: argumentEvaluation
        )
        return isConsistent(decision) ? decision : nil
    }
}

public enum LeanLocalSlotPlanner {
    public enum Decision: Equatable {
        case allocated(Int)
        case rejected
    }

    public static func decide(nextSlot: Int, width: Int) -> Decision {
        guard let rows = LeanParser.runWordBatch([
            LocalSlotAllocationInput(nextSlot: UInt64(nextSlot), width: UInt64(width)),
        ]), let row = rows.first else {
            preconditionFailure("LeanLocalSlotPlanner did not return a valid result")
        }
        guard let next = row.next else { return .rejected }
        return .allocated(Int(next))
    }
}

/// Planner for the definite-initialization merge at loop exits (KUU-4843).
public enum LeanLoopExitInitializationPlanner {
    /// `exitEvidence` carries, per reachable exit, whether the variable is
    /// present with the same symbol and initialized on that exit.
    public static func confirmed(exitEvidence: [Bool]) -> Bool {
        let words = [UInt64(exitEvidence.count)] + exitEvidence.map { $0 ? 1 : UInt64(0) }
        guard let result = LeanParser.runScan(LoopExitInitializationInput(words: words)), result.valid != 0 else {
            preconditionFailure("LeanLoopExitInitializationPlanner did not return a valid result")
        }
        return result.confirmed != 0
    }
}

public enum LeanRuntimePackageRootPlanner {
    public enum Origin: UInt64, Equatable {
        case executable = 0
        case buildTimeSource = 1
        case explicitOverride = 2
    }

    public enum Status: UInt64, Equatable {
        case noPackageFound = 0
        case verified = 1
        case rejected = 2
    }

    public struct Candidate: Equatable {
        public let origin: Origin
        public let status: Status

        public init(origin: Origin, status: Status) {
            self.origin = origin
            self.status = status
        }
    }

    public enum Decision: Equatable {
        case noCandidate
        case selected(Int)
        case firstRejection(Int)
        case explicitNotFound
        case explicitAccepted(Int)
        case explicitRejected(Int)
    }

    public static func searchOrder(includeExecutable: Bool) -> [Origin] {
        let result = requireLeanResult(
            LeanParser.runtimePackageRootPlan(
                [0, includeExecutable ? 1 : 0],
                outputCapacity: 3
            )
        )
        guard let count = result.first, count == UInt64(result.count - 1) else {
            preconditionFailure("Lean runtime package root search order is invalid")
        }
        let origins = result.dropFirst().compactMap(Origin.init(rawValue:))
        guard origins.count == Int(count), origins.allSatisfy({ $0 != .explicitOverride }) else {
            preconditionFailure("Lean runtime package root search order contains an invalid origin")
        }
        return origins
    }

    public static func select(isOverride: Bool, candidates: [Candidate]) -> Decision {
        var input: [UInt64] = [1, isOverride ? 1 : 0, UInt64(candidates.count)]
        input.reserveCapacity(3 + candidates.count * 2)
        for candidate in candidates {
            input.append(candidate.origin.rawValue)
            input.append(candidate.status.rawValue)
        }
        let result = requireLeanResult(
            LeanParser.runtimePackageRootPlan(input, outputCapacity: 2)
        )
        guard result.count == 2, let index = Int(exactly: result[1]) else {
            preconditionFailure("Lean runtime package root selection is invalid")
        }
        switch result[0] {
        case 0: return .noCandidate
        case 1: return .selected(index)
        case 2: return .firstRejection(index)
        case 3: return .explicitNotFound
        case 4: return .explicitAccepted(index)
        case 5: return .explicitRejected(index)
        default: preconditionFailure("Lean runtime package root selection returned an unknown decision")
        }
    }
}

public enum LeanSpillSlotLayoutPlanner {
    /// Assign sequential slot indices to the ordered spilled expressions.
    public static func slots(count: Int) -> [Int64]? {
        guard count >= 0 else { return nil }
        let ids = (0..<count).map { UInt64($0 + 1) }
        let words = [UInt64(count)] + ids
        guard let result = LeanParser.runScan(SpillSlotLayoutInput(words: words)),
              result.valid != 0, result.slots.count == count else {
            return nil
        }
        return result.slots.map { Int64(bitPattern: $0) }
    }

}
