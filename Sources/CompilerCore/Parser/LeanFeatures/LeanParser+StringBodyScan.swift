import Foundation

struct StringBodyScanOutcome {
    let terminated: Bool
    let consumed: Int
    let events: [(type: Int, start: Int, end: Int)]
}

extension LeanParser {
    static func stringBodyScan(_ input: [UInt64]) -> StringBodyScanOutcome? {
        guard !input.isEmpty else { return nil }
        let tokens = Array(input.dropFirst())
        guard let result = runScan(
            StringBodyScanInput(bytes: tokens),
            capacityBoost: 3 * (tokens.count + 2)
        ) else { return nil }
        let events = result.events
        guard events.count % 3 == 0 else { return nil }
        var decoded: [(type: Int, start: Int, end: Int)] = []
        decoded.reserveCapacity(events.count / 3)
        for index in 0 ..< events.count / 3 {
            decoded.append((Int(events[index * 3]), Int(events[index * 3 + 1]), Int(events[index * 3 + 2])))
        }
        return StringBodyScanOutcome(terminated: result.terminated, consumed: Int(result.consumed), events: decoded)
    }
}
