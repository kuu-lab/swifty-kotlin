extension LeanParser {
    static func rangeRuntimeLinkName(for key: MemberDispatchKey) -> String? {
        let receiver: LeanBindings.RangeRuntimeDispatch.Receiver = switch key.receiverKind {
        case .intRange: .intRange
        case .longRange: .longRange
        case .charRange: .charRange
        case .uintRange: .uintRange
        case .ulongRange: .ulongRange
        case .intProgression: .intProgression
        case .longProgression: .longProgression
        case .charProgression: .charProgression
        case .uintProgression: .uintProgression
        case .ulongProgression: .ulongProgression
        case .iterable, .list, .set, .collection, .map, .sequence, .string, .charSequence: .other
        }
        let result = requireLeanResult(runScan(RangeRuntimeDispatchInput(
            member: Array(key.memberName.utf8),
            receiver: receiver,
            arityBits: UInt64(bitPattern: Int64(key.arity))
        )))
        guard !result.bytes.isEmpty else { return nil }
        return String(decoding: result.bytes.map(UInt8.init), as: UTF8.self)
    }
}
