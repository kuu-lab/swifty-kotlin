import Foundation

extension LeanParser {
    private static let objectAccessorScanEntry = featureSymbol("kswiftk_lean_parser_object_accessor_scan", as: ObjectAccessorScanPlan.self)

    private typealias ObjectAccessorScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean object-literal accessor scan.
    /// Input: `[count, startIdx, allowIncomplete, tokenWords...]`;
    /// returns the 1-based accessor index or 0.
    static func objectAccessorScan(_ input: [UInt64]) -> Int? {
        guard let call = objectAccessorScanEntry, input.count >= 3 else { return nil }
        var output = Array(repeating: UInt64.max, count: 1)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1 else { return nil }
        return Int(output[0])
    }
}
