import Foundation

enum LeanIterableElementDefaultLambdaShape: UInt8 {
    case none = 0
    case intToElement = 1
}

enum LeanIterableElementSourceBindPolicy: UInt8 {
    case none = 0
    case listThenIterable = 1
}

struct LeanIterableElementPlan: Equatable {
    let applies: Bool
    let arityAccepted: Bool
    let expectedArgumentCount: Int
    let defaultLambdaShape: LeanIterableElementDefaultLambdaShape
    let nullableElementResult: Bool
    let wrapResultForSafeCall: Bool
    let sourceBindPolicy: LeanIterableElementSourceBindPolicy
    let unmarkHOFArgumentsAfterBind: Bool
}

extension LeanParser {
    /// Lean owns the callee spelling, receiver eligibility, arity, callback
    /// shape, nullability, and source-binding policy. Swift materializes the
    /// referenced types and performs every inference or binding side effect.
    static func iterableElementPlan(
        calleeName: String,
        isSequenceReceiver: Bool,
        isCollectionReceiver: Bool,
        isIterableReceiver: Bool,
        argumentCount: Int,
        safeCall: Bool
    ) -> LeanIterableElementPlan? {
        guard argumentCount >= 0, let result = runScan(IterableElementPlanInput(
            calleeName: [UInt8](calleeName.utf8),
            isSequenceReceiver: isSequenceReceiver,
            isCollectionReceiver: isCollectionReceiver,
            isIterableReceiver: isIterableReceiver,
            argumentCount: UInt64(argumentCount),
            safeCall: safeCall
        )), result.expectedArgumentCount <= UInt64(Int.max),
              let defaultLambdaShape = LeanIterableElementDefaultLambdaShape(rawValue: result.defaultLambdaShape),
              let sourceBindPolicy = LeanIterableElementSourceBindPolicy(rawValue: result.sourceBindPolicy)
        else {
            return nil
        }
        return LeanIterableElementPlan(
            applies: result.applies,
            arityAccepted: result.arityAccepted,
            expectedArgumentCount: Int(result.expectedArgumentCount),
            defaultLambdaShape: defaultLambdaShape,
            nullableElementResult: result.nullableElementResult,
            wrapResultForSafeCall: result.wrapResultForSafeCall,
            sourceBindPolicy: sourceBindPolicy,
            unmarkHOFArgumentsAfterBind: result.unmarkHOFArgumentsAfterBind
        )
    }
}
