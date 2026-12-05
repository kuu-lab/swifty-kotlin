enum LeanKlibCallArgumentPlan {
    enum Value {
        case supplied(KlibIrExpression)
        case useDefault
        case emptyVararg
        case missingParameter
        case missingRequired
    }

    private enum Representation: UInt64 {
        case current = 0
        case pre240 = 1
        case legacy = 2
    }

    private enum Action: UInt64 {
        case supplied = 0
        case useDefault = 1
        case emptyVararg = 2
        case missingParameter = 3
        case missingRequired = 4
    }

    static func plan(
        _ access: KlibMemberAccess,
        signature: FunctionSignature?
    ) -> (receivers: [KlibIrExpression], regular: [Value]) {
        let current: [KlibIrExpression?] = access.arguments.map { expression in
            if case .missingExpression = expression.kind { return nil }
            return expression
        }
        let pre240 = access.argumentsPre240
        let legacy = [access.dispatchReceiver, access.extensionReceiver] + access.regularArguments
        var words: [UInt64] = [current, pre240, legacy].joined().map { $0 == nil ? 0 : 1 }
        if let signature {
            let defaults = signature.valueParameterHasDefaultValues
            let varargs = signature.valueParameterIsVararg
            for index in signature.parameterTypes.indices {
                let hasDefault = defaults.indices.contains(index) && defaults[index]
                let isVararg = varargs.indices.contains(index) && varargs[index]
                words.append((hasDefault ? 1 : 0) | (isVararg ? 2 : 0))
            }
        }

        let plan = requireLeanResult(LeanParser.runScan(KlibCallArgumentPlanInput(
            words: words,
            currentCount: UInt64(current.count),
            pre240Count: UInt64(pre240.count),
            legacyCount: UInt64(legacy.count)
        )))
        let arguments: [KlibIrExpression?] = switch requireLeanResult(Representation(rawValue: plan.representation)) {
        case .current: current
        case .pre240: pre240
        case .legacy: legacy
        }
        precondition(plan.receiverCount <= UInt64(arguments.count))
        let receiverCount = Int(plan.receiverCount)
        precondition(plan.actions.count == arguments.count - receiverCount)
        let receivers = arguments.prefix(receiverCount).compactMap { $0 }
        let regular = zip(arguments.dropFirst(receiverCount), plan.actions).map { argument, action -> Value in
            switch requireLeanResult(Action(rawValue: action)) {
            case .supplied: .supplied(requireLeanResult(argument))
            case .useDefault: .useDefault
            case .emptyVararg: .emptyVararg
            case .missingParameter: .missingParameter
            case .missingRequired: .missingRequired
            }
        }
        return (receivers, regular)
    }
}
