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
            sequenceReceiver: sequenceReceiver,
            arrayReceiver: arrayReceiver,
            rangeReceiver: rangeReceiver,
            ulongRangeReceiver: ulongRangeReceiver,
            charRangeReceiver: charRangeReceiver
        )
        guard let result = sequenceTerminalRewriteScalarBinding?.call(request) else {
            return nil
        }
        return SequenceTerminalRewritePlan(
            action: result.action,
            tracksList: result.trackList,
            tracksRange: result.trackRange,
            tracksCharRange: result.trackCharRange
        )
    }
}

typealias SequenceTerminalRewriteAction = LeanBindings.SequenceTerminalRewrite.Action

struct SequenceTerminalRewritePlan: Equatable {
    let action: SequenceTerminalRewriteAction
    let tracksList: Bool
    let tracksRange: Bool
    let tracksCharRange: Bool
}
