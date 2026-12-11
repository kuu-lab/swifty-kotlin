enum LeanIncrementDecrementInference {
    enum Receiver: UInt8 {
        case builtinNumeric = 0
        case otherPrimitive = 1
        case errorType = 2
        case other = 3
    }

    enum OperatorStatus: UInt8 {
        case pending = 0
        case missing = 1
        case diagnosed = 2
        case incompatibleResult = 3
        case compatibleErrorResult = 4
        case compatibleResult = 5
    }

    enum Action: UInt8 {
        case continueCompoundAssignment = 0
        case resolveOperator = 1
        case applyBuiltinValue = 2
        case applyOperatorValue = 3
        case applyOperatorUnit = 4
        case rejectImmutable = 5
        case rejectMissingOperator = 6
        case rejectOperatorResult = 7
        case emitOperatorDiagnostic = 8
    }

    static func decide(
        receiver: Receiver,
        operatorStatus: OperatorStatus,
        isMutable: Bool,
        returnsValue: Bool
    ) -> Action {
        let input = IncrementDecrementInferenceInput(
            receiver: receiver.rawValue,
            operatorStatus: operatorStatus.rawValue,
            isMutable: isMutable ? 1 : 0,
            returnsValue: returnsValue ? 1 : 0
        )
        guard let result = LeanParser.bindings?.scalars.incrementDecrementInference.call(input),
              let action = Action(rawValue: result.action)
        else {
            preconditionFailure("Lean increment and decrement inference failed")
        }
        return action
    }
}
