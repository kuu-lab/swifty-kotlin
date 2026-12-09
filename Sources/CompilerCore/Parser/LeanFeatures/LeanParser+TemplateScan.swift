import Foundation

struct TemplateScanOutcome {
    let terminal: Bool
    let depthAtStop: Int
    let events: [(type: Int, start: Int, end: Int)]
}

extension LeanParser {
    static func templateScan(_ input: [UInt64]) -> TemplateScanOutcome? {
        guard input.count >= 3 else { return nil }
        let byteCount = Int(input[0])
        guard input.count == 3 + byteCount else { return nil }
        let bytes = input.dropFirst(3).map { UInt8(truncatingIfNeeded: $0) }
        guard let result = runScan(
            TemplateScanInput(bytes: bytes, pos: input[1], depth: input[2]),
            capacityBoost: 3 * (byteCount + 2)
        ) else { return nil }
        guard result.depthAtStop <= UInt64(Int.max) else { return nil }
        let rawEvents = result.events
        guard rawEvents.count % 3 == 0 else { return nil }
        var events: [(type: Int, start: Int, end: Int)] = []
        events.reserveCapacity(rawEvents.count / 3)
        for index in 0 ..< rawEvents.count / 3 {
            guard rawEvents[index * 3] <= UInt64(Int.max),
                  rawEvents[index * 3 + 1] <= UInt64(Int.max),
                  rawEvents[index * 3 + 2] <= UInt64(Int.max)
            else { return nil }
            events.append((Int(rawEvents[index * 3]), Int(rawEvents[index * 3 + 1]), Int(rawEvents[index * 3 + 2])))
        }
        return TemplateScanOutcome(terminal: result.stopReason == 1, depthAtStop: Int(result.depthAtStop), events: events)
    }
}
