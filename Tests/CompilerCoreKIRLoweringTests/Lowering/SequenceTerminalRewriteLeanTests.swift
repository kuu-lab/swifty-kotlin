#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct SequenceTerminalRewriteLeanTests {
    @Test
    func leanPlanMatchesTerminalRulesForAllReceiverFacts() throws {
        for operation in UInt8(1) ... 3 {
            for facts in 0 ..< 32 {
                let sequenceReceiver = facts & 1 != 0
                let arrayReceiver = facts & 2 != 0
                let rangeReceiver = facts & 4 != 0
                let ulongRangeReceiver = facts & 8 != 0
                let charRangeReceiver = facts & 16 != 0
                let actual = try plan(
                    operation: operation,
                    sequenceReceiver: sequenceReceiver,
                    arrayReceiver: arrayReceiver,
                    rangeReceiver: rangeReceiver,
                    ulongRangeReceiver: ulongRangeReceiver,
                    charRangeReceiver: charRangeReceiver
                )
                #expect(actual == expected(
                    operation: operation,
                    sequenceReceiver: sequenceReceiver,
                    arrayReceiver: arrayReceiver,
                    rangeReceiver: rangeReceiver,
                    ulongRangeReceiver: ulongRangeReceiver,
                    charRangeReceiver: charRangeReceiver
                ))
            }
        }
    }

    private func plan(
        operation: UInt8,
        sequenceReceiver: Bool = false,
        arrayReceiver: Bool = false,
        rangeReceiver: Bool = false,
        ulongRangeReceiver: Bool = false,
        charRangeReceiver: Bool = false
    ) throws -> SequenceTerminalRewritePlan {
        try #require(LeanParser.sequenceTerminalRewrite(
            operation: operation,
            sequenceReceiver: sequenceReceiver,
            arrayReceiver: arrayReceiver,
            rangeReceiver: rangeReceiver,
            ulongRangeReceiver: ulongRangeReceiver,
            charRangeReceiver: charRangeReceiver
        ))
    }

    private func expected(
        operation: UInt8,
        sequenceReceiver: Bool,
        arrayReceiver: Bool,
        rangeReceiver: Bool,
        ulongRangeReceiver: Bool,
        charRangeReceiver: Bool
    ) -> SequenceTerminalRewritePlan {
        if operation == 1 {
            if arrayReceiver {
                return SequenceTerminalRewritePlan(action: .arrayToList, tracksList: true, tracksRange: false, tracksCharRange: false)
            }
            if sequenceReceiver {
                return SequenceTerminalRewritePlan(action: .sequenceToList, tracksList: true, tracksRange: false, tracksCharRange: false)
            }
            if rangeReceiver, !ulongRangeReceiver {
                return SequenceTerminalRewritePlan(
                    action: charRangeReceiver ? .charRangeToList : .rangeToList,
                    tracksList: true,
                    tracksRange: false,
                    tracksCharRange: false
                )
            }
        } else if operation == 2, rangeReceiver, !ulongRangeReceiver {
            return SequenceTerminalRewritePlan(
                action: .rangeReversed,
                tracksList: false,
                tracksRange: true,
                tracksCharRange: charRangeReceiver
            )
        }
        return SequenceTerminalRewritePlan(action: .none, tracksList: false, tracksRange: false, tracksCharRange: false)
    }
}
#endif
