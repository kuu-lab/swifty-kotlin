enum LeanKIRLabelRelocation {
    private static func encodeRow(of instruction: KIRInstruction) -> (kind: UInt64, target: Int32)? {
        switch instruction {
        case let .label(id): return (0, id)
        case let .jump(target): return (1, target)
        case let .jumpIfEqual(_, _, target): return (2, target)
        case let .jumpIfNotNull(_, target): return (2, target)
        case let .beginNonLocalReturnScope(_, target, _): return (2, target)
        default: return nil
        }
    }

    private static func replacingTarget(
        of instruction: KIRInstruction, with newTarget: Int32
    ) -> KIRInstruction {
        switch instruction {
        case .label: return .label(newTarget)
        case .jump: return .jump(newTarget)
        case let .jumpIfEqual(lhs, rhs, _):
            return .jumpIfEqual(lhs: lhs, rhs: rhs, target: newTarget)
        case let .jumpIfNotNull(value, _):
            return .jumpIfNotNull(value: value, target: newTarget)
        case let .beginNonLocalReturnScope(value, _, function):
            return .beginNonLocalReturnScope(value: value, target: newTarget, function: function)
        default: return instruction
        }
    }

    static func relocatingLabels(
        of instructions: [KIRInstruction],
        existingMaxLabelID: Int32?
    ) -> [KIRInstruction]? {
        var rows: [UInt64] = []
        var rowIndices: [Int] = []
        rows.reserveCapacity(instructions.count)
        for (index, instruction) in instructions.enumerated() {
            guard let (kind, target) = encodeRow(of: instruction) else { continue }
            rowIndices.append(index)
            rows.append(kind)
            rows.append(UInt64(UInt32(bitPattern: target)))
        }
        guard let targets = LeanParser.kirRelocatedLabelTargets(
            rows: rows,
            hasExistingMax: existingMaxLabelID != nil,
            existingMaxBits: UInt64(UInt32(bitPattern: existingMaxLabelID ?? 0)),
            rowCount: rowIndices.count
        ) else { return nil }
        var output = instructions
        for (position, instructionIndex) in rowIndices.enumerated() {
            let newTarget = Int32(bitPattern: UInt32(truncatingIfNeeded: targets[position]))
            output[instructionIndex] = replacingTarget(of: output[instructionIndex], with: newTarget)
        }
        return output
    }
}
