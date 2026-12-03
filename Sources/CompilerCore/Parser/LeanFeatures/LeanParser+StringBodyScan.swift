import Foundation

struct StringBodyScanOutcome {
    let terminated: Bool
    let consumed: Int
    let events: [(type: Int, start: Int, end: Int)]
}

extension LeanParser {
    private static let stringBodyScanEntry = featureSymbol("kswiftk_lean_parser_string_body_scan", as: StringBodyScanPlan.self)

    private typealias StringBodyScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean regular-string body scan.
    /// Input words: `[count, byteWord...]`.
    static func stringBodyScan(_ input: [UInt64]) -> StringBodyScanOutcome? {
        guard let stringBodyScanCall = stringBodyScanEntry, !input.isEmpty else { return nil }
        let capacity = 3 + 3 * (input.count + 2)
        var output = Array(repeating: UInt64.max, count: capacity)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                stringBodyScanCall(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count >= 3, count <= UInt64(capacity), (count - 3) % 3 == 0 else { return nil }
        let eventCount = Int(output[2])
        guard 3 + 3 * eventCount == Int(count) else { return nil }
        var events: [(type: Int, start: Int, end: Int)] = []
        events.reserveCapacity(eventCount)
        for index in 0 ..< eventCount {
            events.append((Int(output[3 + index * 3]), Int(output[4 + index * 3]), Int(output[5 + index * 3])))
        }
        return StringBodyScanOutcome(terminated: output[0] == 1, consumed: Int(output[1]), events: events)
    }
}
