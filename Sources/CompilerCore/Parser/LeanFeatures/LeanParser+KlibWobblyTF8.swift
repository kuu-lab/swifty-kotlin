import Foundation

extension LeanParser {
    enum KlibWobblyTF8DecodeResult {
        case success([UInt16])
        case invalidLeadingByte
        case truncated
        case invalidContinuationByte
        case invalidCodePoint
    }

    static func klibWobblyTF8Decode(_ bytes: ArraySlice<UInt8>) -> KlibWobblyTF8DecodeResult {
        let input = bytes.map(UInt64.init)
        guard let result = runScan(
            KlibWobblyTF8Input(bytes: input),
            capacityBoost: input.count + 2
        ) else {
            preconditionFailure("Lean Klib WobblyTF8 decoding is unavailable")
        }
        switch result.status {
        case 0:
            return .success(result.units.map { UInt16($0) })
        case 1:
            return .invalidLeadingByte
        case 2:
            return .truncated
        case 3:
            return .invalidContinuationByte
        case 4:
            return .invalidCodePoint
        default:
            preconditionFailure("Lean Klib WobblyTF8 decoding returned an invalid result")
        }
    }
}
