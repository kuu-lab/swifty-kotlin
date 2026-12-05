package enum LeanJVMResultCompanionCall {
    package enum Lowering: UInt8, Equatable, Sendable {
        case passThrough = 0
        case successCarrier = 1
        case successBoxed = 2
        case failureCarrier = 3
        case failureBoxed = 4

        package var argumentEvaluationCount: UInt8 {
            self == .passThrough ? 0 : 1
        }
    }

    package struct Decision: Equatable, Sendable {
        package let lowering: Lowering
        package let argumentEvaluationCount: UInt8
    }

    package static func decision(
        ownerName: String,
        calleeName: String,
        isResolved: Bool,
        isUserDeclaration: Bool,
        argumentCount: Int,
        stdlibOnly: Bool
    ) -> Decision? {
        guard argumentCount >= 0,
              let result = LeanParser.jvmResultCompanionCallDecision(
                ownerName: ownerName,
                calleeName: calleeName,
                isResolved: isResolved,
                isUserDeclaration: isUserDeclaration,
                argumentCount: UInt64(argumentCount),
                stdlibOnly: stdlibOnly
              ),
              let lowering = Lowering(rawValue: result.lowering),
              result.argumentEvaluationCount == lowering.argumentEvaluationCount
        else { return nil }

        return Decision(lowering: lowering, argumentEvaluationCount: result.argumentEvaluationCount)
    }
}
