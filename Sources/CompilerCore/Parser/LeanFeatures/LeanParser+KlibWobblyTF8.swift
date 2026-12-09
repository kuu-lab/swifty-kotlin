import Foundation

extension LeanParser {
    enum KlibWobblyTF8DecodeResult {
        case success([UInt16])
        case invalidLeadingByte
        case truncated
        case invalidContinuationByte
        case invalidCodePoint
    }

    private static let klibWobblyTF8Entry = featureSymbol(
        "kswiftk_lean_parser_klib_wobblytf8", as: WordPlan.self
    )

    /// Decodes one WobblyTF8 byte sequence through the bundled Lean implementation.
    static func klibWobblyTF8Decode(_ bytes: ArraySlice<UInt8>) -> KlibWobblyTF8DecodeResult {
        guard let plan = klibWobblyTF8Entry else {
            preconditionFailure("Lean Klib WobblyTF8 decoding is unavailable")
        }
        let input = bytes.map(UInt64.init)
        let inputStorage = input.isEmpty ? [0] : input
        var output = [UInt64](repeating: 0, count: input.count + 2)
        let written = inputStorage.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written <= UInt64(output.count) else {
            preconditionFailure("Lean Klib WobblyTF8 decoding did not return a valid result")
        }
        let writtenCount = Int(written)
        switch output[0] {
        case 0:
            guard writtenCount >= 2, Int(output[1]) + 2 == writtenCount else {
                preconditionFailure("Lean Klib WobblyTF8 decoding returned a malformed success")
            }
            return .success((2 ..< writtenCount).map { UInt16(output[$0]) })
        case 1 where writtenCount == 1:
            return .invalidLeadingByte
        case 2 where writtenCount == 1:
            return .truncated
        case 3 where writtenCount == 1:
            return .invalidContinuationByte
        case 4 where writtenCount == 1:
            return .invalidCodePoint
        default:
            preconditionFailure("Lean Klib WobblyTF8 decoding returned an invalid result")
        }
    }
}
