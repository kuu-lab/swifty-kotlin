import Foundation

extension LeanParser {
    /// Compares two ASCII `@IntroducedAt` version strings through Lean.
    /// Result encoding is 0 = less, 1 = equal, 2 = greater. Non-ASCII input
    /// returns nil so callers keep the Unicode-aware compatibility path.
    static func introducedAtVersionOrdering(_ left: String, _ right: String) -> Int? {
        guard left.allSatisfy(\.isASCII), right.allSatisfy(\.isASCII) else { return nil }
        let leftBytes = Array(left.utf8)
        let rightBytes = Array(right.utf8)
        guard let result = runScan(IntroducedAtVersionInput(
            bytes: leftBytes + rightBytes,
            leftLength: UInt64(leftBytes.count)
        )), result.words.count == 1 else { return nil }
        switch result.words[0] {
        case 0: return -1
        case 1: return 0
        case 2: return 1
        default: return nil
        }
    }
}
