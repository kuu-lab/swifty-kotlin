import Foundation

extension LeanParser {
    private static let doBodyScanEntry = featureSymbol("kswiftk_lean_parser_do_body_scan", as: DoBodyScanPlan.self)

    private typealias DoBodyScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean brace-less do-body scan.
    /// Input words: `[count, word...]`; returns the number of tokens the
    /// body consumes before stopping.
    static func doBodyScan(_ input: [UInt64]) -> UInt64? {
        guard let doBodyScanCall = doBodyScanEntry, !input.isEmpty else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                doBodyScanCall(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count == 1, output[0] != UInt64.max else { return nil }
        return output[0]
    }
}
