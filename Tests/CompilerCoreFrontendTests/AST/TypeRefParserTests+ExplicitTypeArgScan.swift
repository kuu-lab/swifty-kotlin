#if canImport(Testing)
@testable import CompilerCore
import Testing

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
