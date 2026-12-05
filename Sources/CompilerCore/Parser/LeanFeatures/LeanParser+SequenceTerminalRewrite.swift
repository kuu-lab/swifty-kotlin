extension LeanParser {
    private static let sequenceTerminalRewriteScalarBinding: SequenceTerminalRewriteScalar? = {
        SequenceTerminalRewriteScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequenceTerminalRewrite(
        operation: UInt8,
        sequenceReceiver: Bool,
        arrayReceiver: Bool,
        rangeReceiver: Bool,
        ulongRangeReceiver: Bool,
        charRangeReceiver: Bool
    ) -> SequenceTerminalRewritePlan? {
        let request = SequenceTerminalRewriteInput(
            operation: operation,
            sequenceReceiver: sequenceReceiver ? 1 : 0,
            arrayReceiver: arrayReceiver ? 1 : 0,
            rangeReceiver: rangeReceiver ? 1 : 0,
            ulongRangeReceiver: ulongRangeReceiver ? 1 : 0,
            charRangeReceiver: charRangeReceiver ? 1 : 0
        )
        guard let result = sequenceTerminalRewriteScalarBinding?.call(request), result.plan & 0xc0 == 0,
              let action = SequenceTerminalRewriteAction(rawValue: result.plan & 0x07)
        else {
            return nil
        }
        return SequenceTerminalRewritePlan(
            action: action,
            tracksList: result.plan & 0x08 != 0,
            tracksRange: result.plan & 0x10 != 0,
            tracksCharRange: result.plan & 0x20 != 0
        )
    }
}

enum SequenceTerminalRewriteAction: UInt8, Equatable {
    case none
    case sequenceToList
    case arrayToList
    case rangeToList
    case charRangeToList
    case rangeReversed
}

struct SequenceTerminalRewritePlan: Equatable {
    let action: SequenceTerminalRewriteAction
    let tracksList: Bool
    let tracksRange: Bool
    let tracksCharRange: Bool
}
