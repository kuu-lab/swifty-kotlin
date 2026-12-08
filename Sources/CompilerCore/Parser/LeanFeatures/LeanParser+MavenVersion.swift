import Foundation

extension LeanParser {
    private typealias CompareMavenVersions = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafePointer<UInt64>?, Int
    ) -> UInt64

    private static let compareMavenVersionsEntry = featureSymbol(
        "kswiftk_lean_parser_compare_maven_versions", as: CompareMavenVersions.self
    )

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
        guard let compare = compareMavenVersionsEntry else {
            preconditionFailure("Lean Maven version comparison is unavailable")
        }
        let result = left.withUnsafeBufferPointer { leftBuffer in
            right.withUnsafeBufferPointer { rightBuffer in
                compare(leftBuffer.baseAddress, leftBuffer.count, rightBuffer.baseAddress, rightBuffer.count)
            }
        }
        switch result {
        case 0: return .orderedAscending
        case 1: return .orderedSame
        case 2: return .orderedDescending
        default: preconditionFailure("Lean returned an invalid Maven version comparison")
        }
    }
}
