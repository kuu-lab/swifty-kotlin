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
