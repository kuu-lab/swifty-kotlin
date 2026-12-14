extension LeanParser {
    enum ContractNarrowing {
        case nonNull
        case booleanTrue
        case booleanFalse
        case isType(TypeID)
    }

    private enum ContractNarrowingOpcode: UInt64 {
        case nonNull = 0
        case booleanTrue = 1
        case booleanFalse = 2
        case isType = 3

        init(_ condition: ContractArgumentCondition) {
            switch condition {
            case .nonNull: self = .nonNull
            case .booleanTrue: self = .booleanTrue
            case .booleanFalse: self = .booleanFalse
            case .isType: self = .isType
            }
        }
    }

    private static func contractReturnTag(_ condition: ContractReturnCondition) -> UInt64 {
        switch condition {
        case .normally: 0
        case .returnsTrue: 1
        case .returnsFalse: 2
        case .returnsNull: 3
        case .returnsNotNull: 4
        }
    }

    static func contractImplicationPlan(
        effects: [ContractImplicationEffect],
        result: ContractReturnCondition,
        arguments: [CallArgument],
        parameterMapping: [Int: Int],
        receiver: ExprID?,
        hasReceiverType: Bool
    ) -> [(argument: ExprID, narrowing: ContractNarrowing)]? {
        var words: [UInt64] = []
        words.reserveCapacity(5 * effects.count + 2 * parameterMapping.count)
        for effect in effects {
            words.append(contractReturnTag(effect.returnCondition))
            switch effect.target {
            case let .valueParameter(index):
                words.append(0)
                words.append(UInt64(truncatingIfNeeded: index))
            case .extensionReceiver:
                words.append(1)
                words.append(0)
            }
            words.append(ContractNarrowingOpcode(effect.argumentCondition).rawValue)
            words.append(effect.targetType == nil ? 0 : 1)
        }
        for (argument, parameter) in parameterMapping {
            words.append(UInt64(truncatingIfNeeded: argument))
            words.append(UInt64(truncatingIfNeeded: parameter))
        }
        guard let plan = runScan(ContractImplicationPlanInput(
            words: words,
            effectCount: UInt64(effects.count),
            argumentCount: UInt64(arguments.count),
            hasReceiverType: hasReceiverType,
            hasMemberReceiver: receiver != nil,
            result: contractReturnTag(result)
        )), plan.valid, plan.words.count.isMultiple(of: 3) else { return nil }

        var operations: [(argument: ExprID, narrowing: ContractNarrowing)] = []
        operations.reserveCapacity(plan.words.count / 3)
        for offset in stride(from: 0, to: plan.words.count, by: 3) {
            let slot = plan.words[offset + 1]
            let effectIndex = plan.words[offset + 2]
            guard let opcode = ContractNarrowingOpcode(rawValue: plan.words[offset]),
                  slot <= UInt64(arguments.count), effectIndex < UInt64(effects.count)
            else { return nil }
            guard let argument = slot == UInt64(arguments.count) ? receiver : arguments[Int(slot)].expr
            else { return nil }
            let narrowing: ContractNarrowing
            switch opcode {
            case .nonNull: narrowing = .nonNull
            case .booleanTrue: narrowing = .booleanTrue
            case .booleanFalse: narrowing = .booleanFalse
            case .isType:
                guard let targetType = effects[Int(effectIndex)].targetType else { return nil }
                narrowing = .isType(targetType)
            }
            operations.append((argument, narrowing))
        }
        return operations
    }
}
