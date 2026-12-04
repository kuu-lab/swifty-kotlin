extension LeanParser {
    static func rangeMemberEligibility(
        receiver: MemberDispatchReceiverKind?,
        member: String,
        arity: Int
    ) -> RangeMemberFallbackResult? {
        let receiverTag: UInt8 = switch receiver {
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
        default: 0
        }
        return runScan(RangeMemberFallbackInput(
            member: Array(member.utf8),
            receiver: receiverTag,
            arity: UInt64(arity)
        ))
    }
}
