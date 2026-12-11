public enum LeanNativeSymbolRefResolutionPlanner {
    public enum Candidate: UInt8, Sendable {
        case zero = 0
        case parameter = 1
        case internalFunction = 2
        case global = 3
        case externalFunction = 4
    }

    public enum FailureAction: UInt8, Sendable {
        case continueSearch = 1
        case returnZero = 2
    }

    public struct Plan: Equatable, Sendable {
        public let candidate: Candidate
        public let failureAction: FailureAction
    }

    public static func authoritativePlan(
        hasParameter: Bool,
        hasInternalFunction: Bool,
        hasGlobal: Bool,
        hasExternalFunction: Bool
    ) -> Plan {
        let key = (hasParameter ? 1 : 0)
            | (hasInternalFunction ? 2 : 0)
            | (hasGlobal ? 4 : 0)
            | (hasExternalFunction ? 8 : 0)
        guard let plan = plans[UInt8(key)] else {
            preconditionFailure("Lean native symbol reference resolution cache is incomplete")
        }
        return plan
    }

    private static let plans: [UInt8: Plan] = {
        var plans: [UInt8: Plan] = [:]
        for key in UInt8(0) ..< UInt8(16) {
            guard let result = LeanParser.nativeSymbolRefResolution(
                hasParameter: key & 1,
                hasInternalFunction: (key >> 1) & 1,
                hasGlobal: (key >> 2) & 1,
                hasExternalFunction: (key >> 3) & 1
            ),
                  let candidate = Candidate(rawValue: result.candidateCode),
                  let failureAction = FailureAction(rawValue: result.failureActionCode)
            else {
                preconditionFailure("Lean native symbol reference resolution returned an invalid plan")
            }
            plans[key] = Plan(candidate: candidate, failureAction: failureAction)
        }
        return plans
    }()
}
