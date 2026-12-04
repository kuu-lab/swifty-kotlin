import Foundation

struct TryHandlerOutcome {
    let isHandlerKeyword: Bool
    let accepts: Bool
}

extension LeanParser {
    static func tryHandlerDecide(current: UInt64, next: UInt64) -> TryHandlerOutcome? {
        guard let result = runWordBatch([TryHandlerDecisionInput(current: current, next: next)])?.first else { return nil }
        return TryHandlerOutcome(isHandlerKeyword: result.isHandlerKeyword == 1, accepts: result.accepts == 1)
    }
}
