import Foundation

extension LeanParser {
    enum KlibOverlapCopyResult: Equatable, Error {
        case success([UInt8])
        case distanceExceedsOutput
        case outputLimitExceeded
    }

    /// Plans one DEFLATE backward-reference copy through the bundled Lean implementation.
    static func klibOverlapCopy(
        length: Int,
        distance: Int,
        outputLimit: Int,
        output: [UInt8]
    ) -> KlibOverlapCopyResult {
        guard let result = runScan(
            KlibOverlapCopyInput(
                words: output.map(UInt64.init),
                length: UInt64(length),
                distance: UInt64(distance),
                outputLimit: UInt64(outputLimit)
            ),
            capacityBoost: length + 4
        ) else {
            preconditionFailure("Lean Klib overlap copy planning is unavailable")
        }
        let outputWords = result.output
        guard !outputWords.isEmpty else {
            preconditionFailure("Lean Klib overlap copy planning did not return a valid result")
        }
        switch outputWords[0] {
        case 0:
            guard outputWords.count >= 2, Int(outputWords[1]) + 2 == outputWords.count else {
                preconditionFailure("Lean Klib overlap copy planning returned a malformed success")
            }
            return .success((2 ..< outputWords.count).map { UInt8(outputWords[$0]) })
        case 1 where outputWords.count == 1:
            return .distanceExceedsOutput
        case 2 where outputWords.count == 1:
            return .outputLimitExceeded
        default:
            preconditionFailure("Lean Klib overlap copy planning returned an invalid result")
        }
    }
}
