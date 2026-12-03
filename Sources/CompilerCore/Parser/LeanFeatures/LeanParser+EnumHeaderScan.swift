import Foundation

struct EnumHeaderScanOutcome {
    let bodyFound: Bool
    let index: Int
}

extension LeanParser {
    private static let enumHeaderScanEntry = featureSymbol("kswiftk_lean_parser_enum_header_scan", as: EnumHeaderScanPlan.self)

    private typealias EnumHeaderScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean enum header scan over encoded token words.
    static func enumHeaderScan(_ input: [UInt64]) -> EnumHeaderScanOutcome? {
        guard let call = enumHeaderScanEntry, !input.isEmpty else { return nil }
        var output = Array(repeating: UInt64.max, count: 2)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 2 else { return nil }
        return EnumHeaderScanOutcome(bodyFound: output[0] == 1, index: Int(output[1]))
    }
}
