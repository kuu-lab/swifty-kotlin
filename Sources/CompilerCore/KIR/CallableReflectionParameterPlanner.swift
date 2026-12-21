import Foundation

enum CallableReflectionParameterNameSource: Equatable {
    case none
    case context
    case value
    case setter
}

struct CallableReflectionParameterPlan: Equatable {
    let nameSource: CallableReflectionParameterNameSource
    let nameIndex: Int?
    let valueParameterIndex: Int?
    let isOptional: Bool
    let isVararg: Bool
    let kind: Int
}

struct CallableReflectionArgumentLayout {
    struct Slot: Equatable {
        let abiIndex: Int
        let publicIndex: Int
        let valueParameterIndex: Int?
    }

    let publicOrder: [Slot]
    let abiOrder: [Slot]

    init(parameterCount: Int, receiverCount: Int, contextParameterCount: Int, unboundMemberFunction: Bool) {
        let firstValueIndex = receiverCount + contextParameterCount
        var abiIndices = Array(0 ..< parameterCount)
        // Kotlin reflection orders context parameters before the extension receiver.
        // Native member-extension calls take the extension receiver first.
        if unboundMemberFunction, receiverCount == 2, contextParameterCount > 0,
           firstValueIndex <= parameterCount
        {
            abiIndices.remove(at: 1)
            abiIndices.insert(1, at: firstValueIndex - 1)
        }
        let slots = abiIndices.enumerated().map { publicIndex, abiIndex in
            Slot(abiIndex: abiIndex, publicIndex: publicIndex,
                 valueParameterIndex: abiIndex >= firstValueIndex ? abiIndex - firstValueIndex : nil)
        }
        publicOrder = slots
        var abiSlots = slots
        for slot in slots { abiSlots[slot.abiIndex] = slot }
        abiOrder = abiSlots
    }
}

enum CallableReflectionParameterPlanner {
    static func plan(
        parameterCount: Int,
        receiverCount: Int,
        contextParameterCount: Int,
        contextParameterSymbolCount: Int,
        valueParameterSymbolCount: Int,
        optionalFlags: [Bool],
        varargFlags: [Bool],
        isSetter: Bool,
        hasReceiverTargetInfo: Bool,
        receiverMatchesContext: Bool,
        isExtensionPropertyReceiver: Bool,
        receiverOwnerIsClassLike: Bool
    ) -> [CallableReflectionParameterPlan]? {
        let counts = [parameterCount, receiverCount, contextParameterCount,
                      contextParameterSymbolCount, valueParameterSymbolCount,
                      optionalFlags.count, varargFlags.count]
        var encodedCounts: [UInt64] = []
        for count in counts {
            guard let encoded = UInt64(exactly: count) else { return nil }
            encodedCounts.append(encoded)
        }
        var input = [
            encodedCounts[0], encodedCounts[1], encodedCounts[2], encodedCounts[3], encodedCounts[4],
            isSetter ? 1 : 0,
            hasReceiverTargetInfo ? 1 : 0,
            receiverMatchesContext ? 1 : 0,
            isExtensionPropertyReceiver ? 1 : 0,
            receiverOwnerIsClassLike ? 1 : 0,
            encodedCounts[5],
        ]
        input.append(contentsOf: optionalFlags.map { $0 ? 1 : 0 })
        input.append(encodedCounts[6])
        input.append(contentsOf: varargFlags.map { $0 ? 1 : 0 })
        guard let output = LeanParser.callableReflectionParameterPlan(input, parameterCount: parameterCount) else {
            return nil
        }
        var plans: [CallableReflectionParameterPlan] = []
        plans.reserveCapacity(parameterCount)
        for index in 0 ..< parameterCount {
            let base = index * 6
            guard let sourceCode = Int(exactly: output[base]),
                  let nameIndexCode = Int(exactly: output[base + 1]),
                  let valueIndexCode = Int(exactly: output[base + 2]),
                  let optionalCode = Int(exactly: output[base + 3]),
                  let varargCode = Int(exactly: output[base + 4]),
                  let kind = Int(exactly: output[base + 5]),
                  optionalCode <= 1, varargCode <= 1, (0 ... 3).contains(kind)
            else { return nil }
            let source: CallableReflectionParameterNameSource
            switch sourceCode {
            case 0: source = .none
            case 1: source = .context
            case 2: source = .value
            case 3: source = .setter
            default: return nil
            }
            let nameIndex: Int?
            if source == .context || source == .value {
                guard nameIndexCode > 0 else { return nil }
                nameIndex = nameIndexCode - 1
            } else {
                guard nameIndexCode == 0 else { return nil }
                nameIndex = nil
            }
            let valueParameterIndex: Int?
            if valueIndexCode == 0 {
                valueParameterIndex = nil
            } else {
                valueParameterIndex = valueIndexCode - 1
            }
            plans.append(CallableReflectionParameterPlan(
                nameSource: source,
                nameIndex: nameIndex,
                valueParameterIndex: valueParameterIndex,
                isOptional: optionalCode == 1,
                isVararg: varargCode == 1,
                kind: kind
            ))
        }
        return plans
    }
}
