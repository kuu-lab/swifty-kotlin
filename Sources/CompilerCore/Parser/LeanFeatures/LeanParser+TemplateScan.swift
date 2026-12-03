import Foundation

struct TemplateScanOutcome {
    let terminal: Bool
    let depthAtStop: Int
    let events: [(type: Int, start: Int, end: Int)]
}

extension LeanParser {
    private static let templateScanEntry = featureSymbol("kswiftk_lean_parser_template_scan", as: TemplateScanPlan.self)

    private typealias TemplateScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean template-expression brace-depth scan.
    /// Input words: `[count, pos, depth, byte...]`.
    static func templateScan(_ input: [UInt64]) -> TemplateScanOutcome? {
        guard let templateScanCall = templateScanEntry, input.count >= 3 else { return nil }
        let byteCount = Int(input[0])
        let capacity = 3 + 3 * (byteCount + 2)
        var output = Array(repeating: UInt64.max, count: capacity)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                templateScanCall(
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
        return TemplateScanOutcome(terminal: output[0] == 1, depthAtStop: Int(output[1]), events: events)
    }
}
