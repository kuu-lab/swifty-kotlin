enum LeanCollectionHOFRewritePlanner {
    enum Operation: UInt8 {
        case zip = 1
        case zipWithNext = 2
        case unzip = 3
    }

    enum Rewrite: UInt8 {
        case none = 0
        case zip = 1
        case zipTransform = 2
        case unzip = 3
        case zipWithNext = 4
        case zipWithNextTransform = 5
    }

    struct Plan: Equatable {
        let rewrite: Rewrite
        let otherArgumentIndex: Int?
        let transformArgumentIndex: Int?
        let environmentArgumentIndex: Int?
        let synthesizeEnvironment: Bool
        let canThrow: Bool
        let forwardsThrownResult: Bool
        let tracksListResult: Bool
        let copiesResult: Bool
    }

    static func plan(
        operation: Operation,
        argumentCount: Int,
        receiverIsTrackedList: Bool,
        otherIsGenericKotlinArray: Bool,
        hasResult: Bool,
        canThrow: Bool,
        hasThrownResult: Bool
    ) -> Plan {
        precondition((0 ... Int(UInt8.max)).contains(argumentCount))
        guard let result = LeanParser.collectionHOFRewritePlan(CollectionHOFRewriteInput(
            operation: operation.rawValue,
            argumentCount: UInt8(argumentCount),
            receiverIsTrackedList: receiverIsTrackedList ? 1 : 0,
            otherIsGenericKotlinArray: otherIsGenericKotlinArray ? 1 : 0,
            hasResult: hasResult ? 1 : 0,
            canThrow: canThrow ? 1 : 0,
            hasThrownResult: hasThrownResult ? 1 : 0
        )), let rewrite = Rewrite(rawValue: result.rewriteCode) else {
            preconditionFailure("Lean collection HOF rewrite planner is unavailable or returned an invalid plan")
        }
        let actions = result.resultActions
        return Plan(
            rewrite: rewrite,
            otherArgumentIndex: argumentIndex(result.otherArgumentIndex),
            transformArgumentIndex: argumentIndex(result.transformArgumentIndex),
            environmentArgumentIndex: argumentIndex(result.environmentArgumentIndex),
            synthesizeEnvironment: actions & 1 != 0,
            canThrow: result.bridgeCanThrow != 0,
            forwardsThrownResult: result.forwardThrownResult != 0,
            tracksListResult: actions & 2 != 0,
            copiesResult: actions & 4 != 0
        )
    }

    private static func argumentIndex(_ value: UInt8) -> Int? {
        value == .max ? nil : Int(value)
    }
}
