import Foundation

extension LeanParser {
    enum WhenSiblingExpectation: UInt8 {
        case initial = 0
        case allCurrent = 1
        case excludingCurrent = 2
    }

    enum WhenSiblingAttempts: UInt8 {
        case skip = 0
        case primary = 1
        case primaryThenJoined = 2
    }

    private static let whenSiblingRetryGate = WhenSiblingRetryGateScalar(resolve: resolveFeatureSymbol)
    private static let whenSiblingRetryExpectation = WhenSiblingRetryExpectationScalar(resolve: resolveFeatureSymbol)
    private static let whenSiblingRetryAttempts = WhenSiblingRetryAttemptsScalar(resolve: resolveFeatureSymbol)
    private static let whenSiblingRetryFinish = WhenSiblingRetryFinishScalar(resolve: resolveFeatureSymbol)

    static func allowsWhenSiblingRetry(hasExpectedType: Bool) -> Bool {
        requireLeanResult(whenSiblingRetryGate?.call(WhenSiblingRetryGateInput(
            hasExpectedType: hasExpectedType ? 1 : 0
        ))).willPlan != 0
    }

    static func planWhenSiblingRetry(
        types: [TypeID], errorType: TypeID, nothingType: TypeID, isRetriable: (Int) -> Bool
    ) -> (siblings: IndexSet, retries: [Int]) {
        // The low bit marks a retriable body; the upper bits preserve the TypeID bit pattern.
        let branches = types.indices.map { index in
            let type = UInt64(UInt32(bitPattern: types[index].rawValue))
            return (type << 1) | (isRetriable(index) ? 1 : 0)
        }
        let plan = requireLeanResult(runScan(WhenSiblingRetryPlanInput(
            branches: branches,
            errorType: UInt64(UInt32(bitPattern: errorType.rawValue)),
            nothingType: UInt64(UInt32(bitPattern: nothingType.rawValue))
        ), capacityBoost: types.count))
        let siblingCount = Int(plan.siblingCount)
        return (
            IndexSet(plan.positions.prefix(siblingCount).lazy.map(Int.init)),
            plan.positions.dropFirst(siblingCount).map(Int.init)
        )
    }

    static func whenSiblingExpectation(siblingCount: Int, includesCurrent: Bool) -> WhenSiblingExpectation {
        let result = requireLeanResult(whenSiblingRetryExpectation?.call(WhenSiblingRetryExpectationInput(
            siblingCount: UInt64(siblingCount), includesCurrent: includesCurrent ? 1 : 0
        )))
        return requireLeanResult(WhenSiblingExpectation(rawValue: result.source))
    }

    static func whenSiblingAttempts(wasError: Bool, conforms: Bool, hasErrors: Bool) -> WhenSiblingAttempts {
        let result = requireLeanResult(whenSiblingRetryAttempts?.call(WhenSiblingRetryAttemptsInput(
            wasError: wasError ? 1 : 0, conforms: conforms ? 1 : 0, hasErrors: hasErrors ? 1 : 0
        )))
        return requireLeanResult(WhenSiblingAttempts(rawValue: result.candidates))
    }

    static func finishWhenSiblingRetry(
        adopted: Bool, hasErrors: Bool, isNothing: Bool
    ) -> (restoreErrors: Bool, addSibling: Bool) {
        let result = requireLeanResult(whenSiblingRetryFinish?.call(WhenSiblingRetryFinishInput(
            adopted: adopted ? 1 : 0, hasErrors: hasErrors ? 1 : 0, isNothing: isNothing ? 1 : 0
        )))
        return (result.restoreErrors != 0, result.addSibling != 0)
    }
}
