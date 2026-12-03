import Foundation

extension LeanParser {
    private static let objectLiteralMemberRangesEntry = featureSymbol(
        "kswiftk_lean_parser_object_literal_member_ranges", as: ObjectLiteralMemberRangesPlan.self
    )

    private typealias ObjectLiteralMemberRangesPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs Lean object-literal member range merging.
    /// Input is `[tokenCount, rangeCount, start/end..., tokenWord...]`.
    static func objectLiteralMemberRanges(_ input: [UInt64], maximumRanges: Int) -> [(Int, Int)]? {
        guard let entry = objectLiteralMemberRangesEntry, input.count >= 2 else { return nil }
        var output = Array(repeating: UInt64.max, count: 1 + maximumRanges * 2)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        let writtenCount = Int(count)
        guard writtenCount >= 1, writtenCount <= output.count else { return nil }
        let rangeCount = Int(output[0])
        guard writtenCount == 1 + rangeCount * 2 else { return nil }
        var ranges: [(Int, Int)] = []
        ranges.reserveCapacity(rangeCount)
        for index in 0..<rangeCount {
            ranges.append((Int(output[1 + index * 2]), Int(output[2 + index * 2])))
        }
        return ranges
    }
}
