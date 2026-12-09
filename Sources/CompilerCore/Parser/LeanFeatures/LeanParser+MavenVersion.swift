import Foundation

extension LeanParser {
    static func encodeMavenVersion(_ version: String) -> [UInt64] {
        let bytes = [UInt8](version.utf8)
        guard let result = runScan(
            MavenVersionScanInput(bytes: bytes),
            capacityBoost: bytes.count * 2 + 64
        ) else {
            preconditionFailure("Lean Maven version encoding is unavailable")
        }
        return result.words
    }

    static func compareMavenVersions(_ left: [UInt64], _ right: [UInt64]) -> ComparisonResult {
        var input: [UInt64] = [UInt64(left.count)]
        input.append(contentsOf: left)
        input.append(UInt64(right.count))
        input.append(contentsOf: right)
        guard let scanResult = runScan(
            MavenVersionInput(words: input),
            capacityBoost: 8
        ), scanResult.valid != 0 else {
            preconditionFailure("Lean Maven version comparison is unavailable")
        }
        let result = scanResult.comparison
        switch result {
        case 0: return .orderedAscending
        case 1: return .orderedSame
        case 2: return .orderedDescending
        default: preconditionFailure("Lean returned an invalid Maven version comparison")
        }
    }
}
