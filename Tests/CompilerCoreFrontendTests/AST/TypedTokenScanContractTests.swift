@testable import CompilerCore
import Testing

extension TrailingLambdaAcceptanceLeanTests {
    @Test
    func typedTrailingLambdaScanPreservesEmptyAndOrderedTokenWords() {
        func bit(_ index: UInt64) -> UInt64 { UInt64(1) << index }
        let identifier = bit(8)
        let open = bit(0)
        let close = bit(1)
        let cases: [([UInt64], Bool)] = [
            ([], false),
            ([identifier], false),
            ([open, identifier, close], false),
            ([identifier, open, close], true),
            ([identifier, open, identifier, open, close, close], true),
            ([identifier, bit(6), identifier, bit(7)], true),
            ([bit(6), identifier, bit(7)], false),
            ([bit(9), identifier], false),
            ([bit(9), identifier, 0, bit(11)], true),
            ([bit(9), identifier, 0, bit(11), 0, identifier, bit(4), bit(5)], false),
            ([identifier, 0, bit(15)], true),
        ]
        for (words, expected) in cases {
            #expect(LeanParser.trailingLambdaAcceptance(words: words) == expected)
        }
    }
}

#if canImport(Testing)
extension PropertyAccessorParsingTests {
    @Test
    func inlineAccessorScanReceivesTokenWordsAndSiblingFlagSeparately() {
        let cases: [([UInt64], Bool, Int)] = [
            ([], false, 0),
            ([], true, 0),
            ([1, 5, 6], false, 0),
            ([1, 5, 6], true, 1),
            ([0, 1, 5, 6, 8], false, 2),
            ([3, 1, 5, 6, 8], true, 0),
            ([18, 0, 7, 0, 2], false, 5),
            ([18, 0, 7, 0, 8, 2], false, 0),
            ([1, 5, 8], true, 0),
        ]
        for (tokens, sibling, expected) in cases {
            #expect(LeanParser.inlineAccessorScan(tokens: tokens, bodyIsSiblingBlock: sibling) == expected)
        }
    }
}

extension TypeRefParserTests {
    @Test
    func typedExplicitTypeArgumentScanRetainsPositionsCapacityAndFailureShape() throws {
        let successes: [([UInt64], Int, [Int])] = [
            ([1, 0, 0, 1, 2, 0], 3, [1]),
            ([1, 0, 0, 1, 3, 0, 0, 1, 2, 0], 5, [1, 3]),
            ([1, 0, 0, 1, 3, 0, 2, 0], 4, [1]),
            ([1, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0], 7, [1]),
        ]
        for (pairs, consumed, positions) in successes {
            let scan = try #require(LeanParser.explicitTypeArgsScan(pairs: pairs))
            let outcome = try #require(scan)
            #expect(outcome.consumed == consumed)
            #expect(outcome.typePositions == positions)
        }
        let failures: [[UInt64]] = [
            [], [1, 0, 2, 0], [1, 0], [1, 0, 0, 1], [1, 0, 0, 0, 2, 0],
        ]
        for pairs in failures {
            let scan = try #require(LeanParser.explicitTypeArgsScan(pairs: pairs))
            #expect(scan == nil)
        }
        #expect(LeanParser.explicitTypeArgsScan(pairs: [1]) == nil)
    }
}
#endif
