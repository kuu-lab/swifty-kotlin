import Foundation

struct NamedTypeScanOutcome {
    let success: Bool
    let consumed: Int
    let nullable: Bool
    let segments: Int
}

extension LeanParser {
    private static let namedTypeScanEntry = featureSymbol("kswiftk_lean_parser_named_type_scan", as: NamedTypeScanPlan.self)

    private typealias NamedTypeScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean named type boundary scan.
    /// Input words: `[count, class(0), width(0), class(1), width(1), ...]`.
    static func namedTypeScan(_ input: [UInt64]) -> NamedTypeScanOutcome? {
        guard let call = namedTypeScanEntry, input.count >= 1 else { return nil }
        var output = Array(repeating: UInt64.max, count: 4)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 4 else { return nil }
        return NamedTypeScanOutcome(
            success: output[0] == 1,
            consumed: Int(output[1]),
            nullable: output[2] == 1,
            segments: Int(output[3])
        )
    }
}
