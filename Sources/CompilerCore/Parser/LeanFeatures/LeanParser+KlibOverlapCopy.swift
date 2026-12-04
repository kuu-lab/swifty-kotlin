import Foundation

extension LeanParser {
    enum KlibOverlapCopyResult: Equatable, Error {
        case success([UInt8])
        case distanceExceedsOutput
        case outputLimitExceeded
    }

    private static let klibOverlapCopyEntry = featureSymbol(
        "kswiftk_lean_parser_klib_overlap_copy", as: WordPlan.self
    )

    /// Plans one DEFLATE backward-reference copy through the bundled Lean implementation.
    static func klibOverlapCopy(
        length: Int,
        distance: Int,
        outputLimit: Int,
        output: [UInt8]
    ) -> KlibOverlapCopyResult {
        guard let plan = klibOverlapCopyEntry else {
            preconditionFailure("Lean Klib overlap copy planning is unavailable")
        }
        let input = [UInt64(length), UInt64(distance), UInt64(outputLimit), UInt64(output.count)]
            + output.map(UInt64.init)
        var outputWords = [UInt64](repeating: 0, count: length + 2)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            outputWords.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written <= UInt64(outputWords.count) else {
            preconditionFailure("Lean Klib overlap copy planning did not return a valid result")
        }
        let writtenCount = Int(written)
        switch outputWords[0] {
        case 0:
            guard writtenCount >= 2, Int(outputWords[1]) + 2 == writtenCount else {
                preconditionFailure("Lean Klib overlap copy planning returned a malformed success")
            }
            return .success((2 ..< writtenCount).map { UInt8(outputWords[$0]) })
        case 1 where writtenCount == 1:
            return .distanceExceedsOutput
        case 2 where writtenCount == 1:
            return .outputLimitExceeded
        default:
            preconditionFailure("Lean Klib overlap copy planning returned an invalid result")
        }
    }
}
