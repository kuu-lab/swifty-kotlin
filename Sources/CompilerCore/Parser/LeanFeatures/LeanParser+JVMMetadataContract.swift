package enum JVMMetadataContractEffect: Equatable {
    case normalReturn(parameterReference: Int)
    case callsInPlace(parameterReference: Int, invocation: Int)
}

package func jvmMetadataContractEffects(for function: JVMFunction) -> [JVMMetadataContractEffect] {
    let calls = function.callsInPlaceEffects.flatMap { parameter, kind -> [UInt64] in
        let tag: UInt64 = switch kind {
        case .unknown: 0
        case .atMostOnce: 1
        case .exactlyOnce: 2
        case .atLeastOnce: 3
        }
        return [UInt64(parameter), tag]
    }
    let input = JVMMetadataContractInput(
        calls: calls,
        parameterCount: UInt64(function.parameterNames.count),
        condition: function.normalReturnConditionParameter.flatMap(UInt64.init(exactly:)) ?? .max
    )
    // Each pair is a one-based parameter reference and an invocation ordinal.
    // Tag 3 marks the parameter in a normal-return implication.
    let words = requireLeanResult(LeanParser.runScan(input)).effects
    precondition(words.count.isMultiple(of: 2))
    return stride(from: 0, to: words.count, by: 2).map { index in
        let parameter = Int(words[index])
        switch words[index + 1] {
        case 3:
            return .normalReturn(parameterReference: parameter)
        case let invocation:
            precondition(invocation <= 2)
            return .callsInPlace(parameterReference: parameter, invocation: Int(invocation))
        }
    }
}
