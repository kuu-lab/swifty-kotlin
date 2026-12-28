#if canImport(Testing)
@testable import CompilerCore
import Testing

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
#endif
