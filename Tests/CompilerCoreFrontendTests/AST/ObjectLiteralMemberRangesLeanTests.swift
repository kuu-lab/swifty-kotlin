@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ObjectLiteralMemberRangesLeanTests {
    private func scan(tokens: [UInt64], ranges: [(Int, Int)]) -> [(Int, Int)]? {
        var input = [UInt64(tokens.count), UInt64(ranges.count)]
        for (start, end) in ranges {
            input.append(UInt64(start))
            input.append(UInt64(end))
        }
        input.append(contentsOf: tokens)
        return LeanParser.objectLiteralMemberRanges(input, maximumRanges: ranges.count)
    }

    @Test
    func bridgeMergesAccessorBlockContinuation() throws {
        // `name get()` followed by a separate `{...}` statement range.
        let ranges = try #require(scan(tokens: [20, 1, 5, 6, 8], ranges: [(0, 4), (4, 5)]))
        #expect(ranges.count == 1)
        #expect(ranges[0].0 == 0)
        #expect(ranges[0].1 == 5)
    }

    @Test
    func bridgeGluesMultilineContextClauseToMember() throws {
        // `context(name)` then `override member`; 512 is the declaration-modifier bit.
        let ranges = try #require(scan(tokens: [17, 5, 20, 6, 20 + 512, 20], ranges: [(0, 4), (4, 6)]))
        #expect(ranges.count == 1)
        #expect(ranges[0].0 == 0)
        #expect(ranges[0].1 == 6)
    }

    @Test
    func bridgeKeepsIndependentMembersSeparate() throws {
        let ranges = try #require(scan(tokens: [20, 20], ranges: [(0, 1), (1, 2)]))
        #expect(ranges.count == 2)
        #expect(ranges[0].0 == 0)
        #expect(ranges[0].1 == 1)
        #expect(ranges[1].0 == 1)
        #expect(ranges[1].1 == 2)
    }

    @Test
    func bridgeMergesAccessorRangeItself() throws {
        let ranges = try #require(scan(tokens: [20, 1, 5, 6], ranges: [(0, 1), (1, 4)]))
        #expect(ranges.count == 1)
        #expect(ranges[0].0 == 0)
        #expect(ranges[0].1 == 4)
    }
}
