extension LeanParser {
    static func rangeMemberEligibility(
        receiver: MemberDispatchReceiverKind?,
        member: String,
        arity: Int
    ) -> RangeMemberFallbackResult? {
        let mappedReceiver: LeanBindings.RangeMemberFallback.Receiver = switch receiver {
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
        default: .other
        }
        return runScan(RangeMemberFallbackInput(
            member: Array(member.utf8),
            receiver: mappedReceiver,
            arity: UInt64(arity)
        ))
    }
}
