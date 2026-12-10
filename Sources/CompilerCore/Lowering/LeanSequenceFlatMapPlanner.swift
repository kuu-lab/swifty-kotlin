enum LeanSequenceFlatMapPlanner {
    enum Operation: UInt8 {
        case flatMap = 0
        case flatMapIndexed = 1
    }

    enum CallbackForm: UInt8 {
        case packedFunctionValue = 0
        case expandedCalleeEnvironment = 1
    }

    enum Action: UInt8 {
        case preserve = 0
        case unpackPackedFunctionValue = 1
        case useExpandedCalleeEnvironment = 2
    }

    struct Plan: Equatable {
        let action: Action
        let resultIsSequence: Bool
    }

    static func plan(
        operation: Operation,
        callbackForm: CallbackForm,
        receiverIsSequence: Bool,
        receiverIsArray: Bool,
        isSequenceStdlibFunction: Bool
    ) -> Plan? {
        guard let encoded = LeanParser.sequenceFlatMapPlan(
            operation: operation.rawValue,
            callbackForm: callbackForm.rawValue,
            receiverIsSequence: receiverIsSequence ? 1 : 0,
            receiverIsArray: receiverIsArray ? 1 : 0,
            isSequenceStdlibFunction: isSequenceStdlibFunction ? 1 : 0
        ),
              let action = Action(rawValue: encoded.action),
              encoded.resultIsSequence <= 1
        else {
            return nil
        }
        return Plan(action: action, resultIsSequence: encoded.resultIsSequence == 1)
    }

    static func authoritativePlan(
        operation: Operation,
        callbackForm: CallbackForm,
        receiverIsSequence: Bool,
        receiverIsArray: Bool,
        isSequenceStdlibFunction: Bool
    ) -> Plan {
        requireLeanResult(plan(
            operation: operation,
            callbackForm: callbackForm,
            receiverIsSequence: receiverIsSequence,
            receiverIsArray: receiverIsArray,
            isSequenceStdlibFunction: isSequenceStdlibFunction
        ))
    }
}
