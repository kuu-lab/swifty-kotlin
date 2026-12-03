import Foundation

extension LeanParser {
    private static let doWhileScanEntry = featureSymbol("kswiftk_lean_parser_do_while_scan", as: DoWhileScanPlan.self)

    private typealias DoWhileScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean do-while condition keyword scan.
    /// Input words: `[count, startIndex, cls...]`; returns the scan result
    /// word — `0` for not-found, or `index + 1` for the matched `while`.
    static func doWhileScan(_ input: [UInt64]) -> UInt64? {
        guard let doWhileScanCall = doWhileScanEntry, input.count >= 2 else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                doWhileScanCall(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count == 1 else { return nil }
        return output[0]
    }
}
