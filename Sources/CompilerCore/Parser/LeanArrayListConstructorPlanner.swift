import Foundation

enum LeanArrayListConstructorPlanner {
    enum Action: UInt8, Equatable, Sendable {
        case empty = 0
        case collectionCopy = 1
        case initialCapacity = 2
    }

    struct Decision: Equatable, Sendable {
        let dropSyntheticReceiver: Bool
        let action: Action
    }

    static func authoritativeDecision(
        argumentCount: Int,
        signatureParameterCount: Int,
        hasResolvedConstructor: Bool,
        signatureParameterIsCollection: Bool,
        firstArgumentIsCollection: Bool,
        secondArgumentIsCollection: Bool
    ) -> Decision {
        guard let argumentCount = UInt64(exactly: argumentCount),
              let signatureParameterCount = UInt64(exactly: signatureParameterCount),
              let result = LeanParser.arrayListConstructorPlanDecision(
                  argumentCount: argumentCount,
                  signatureParameterCount: signatureParameterCount,
                  hasResolvedConstructor: hasResolvedConstructor ? 1 : 0,
                  signatureParameterIsCollection: signatureParameterIsCollection ? 1 : 0,
                  firstArgumentIsCollection: firstArgumentIsCollection ? 1 : 0,
                  secondArgumentIsCollection: secondArgumentIsCollection ? 1 : 0
              ),
              result.dropSyntheticReceiver <= 1,
              let action = Action(rawValue: result.action)
        else {
            preconditionFailure("LeanArrayListConstructorPlanner did not return a valid decision")
        }
        return Decision(dropSyntheticReceiver: result.dropSyntheticReceiver == 1, action: action)
    }
}
