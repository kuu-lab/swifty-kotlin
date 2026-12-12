extension LeanParser {
    static func rangeRuntimeLinkName(for key: MemberDispatchKey) -> String? {
        let receiver: UInt64 = switch key.receiverKind {
        case .intRange: 1
        case .longRange: 2
        case .charRange: 3
        case .uintRange: 4
        case .ulongRange: 5
        case .intProgression: 6
        case .longProgression: 7
        case .charProgression: 8
        case .uintProgression: 9
        case .ulongProgression: 10
        case .iterable, .list, .set, .collection, .map, .sequence, .string, .charSequence: 0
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
