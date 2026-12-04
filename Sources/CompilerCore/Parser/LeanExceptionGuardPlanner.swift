import Foundation

public enum LeanExceptionGuardPlanner {
    public struct Entry: Equatable {
        public let start: Int
        public let end: Int
        public let handler: Int
        public let sourceIndex: Int
    }

    public enum Plan {
        case entries([Entry])
        case unresolvable
    }

    public static func planTable(_ handlers: [(start: Int?, end: Int?, handler: Int?)]) -> Plan {
        guard let planned = authoritativePlan(handlers) else {
            preconditionFailure("LeanExceptionGuardPlanner did not return a valid result")
        }
        return planned
    }

    private static func authoritativePlan(_ handlers: [(start: Int?, end: Int?, handler: Int?)]) -> Plan? {
        var input: [UInt64] = [UInt64(handlers.count)]
        for (index, h) in handlers.enumerated() {
            input.append(h.start != nil ? 1 : 0)
            input.append(UInt64(h.start ?? 0))
            input.append(h.end != nil ? 1 : 0)
            input.append(UInt64(h.end ?? 0))
            input.append(h.handler != nil ? 1 : 0)
            input.append(UInt64(h.handler ?? 0))
            input.append(UInt64(index))
        }
        guard let scanResult = LeanParser.runScan(ExceptionGuardInput(words: input)),
              scanResult.valid != 0, !scanResult.output.isEmpty else { return nil }
        let output = scanResult.output
        if output[0] == 1 { return .unresolvable }
        guard output[0] == 0, output.count >= 2 else { return nil }
        let count = Int(output[1])
        guard output.count == 2 + count * 4 else { return nil }
        var entries: [Entry] = []
        for i in 0 ..< count {
            let base = 2 + i * 4
            entries.append(Entry(start: Int(output[base]), end: Int(output[base + 1]), handler: Int(output[base + 2]), sourceIndex: Int(output[base + 3])))
        }
        return .entries(entries)
    }
}
