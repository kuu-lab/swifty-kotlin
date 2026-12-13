#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct ArrayMemberFallbackLeanParityTests {
    @Test
    func leanPolicyMatchesArrayMemberFallbackContract() throws {
        let cases: [(UInt8, Int, Bool, Bool, UInt8)] = [
            (1, 0, true, true, 7),
            (1, 1, false, true, 7),
            (2, 0, true, true, 8),
            (3, 0, true, true, 6),
            (3, 2, true, true, 6),
            (3, 3, false, true, 6),
            (4, 2, true, true, 6),
            (4, 1, false, true, 6),
            (5, 1, true, false, 0),
            (5, 4, true, false, 0),
            (5, 5, false, false, 0),
            (6, 1, true, false, 3),
            (7, 0, true, false, 1),
            (8, 1, true, false, 5),
            (9, 1, true, false, 2),
            (10, 0, true, false, 2),
            (11, 0, true, false, 4),
        ]

        for (memberTag, argumentCount, arityValid, returnsCollection, resultKind) in cases {
            let decision = try #require(LeanParser.arrayMemberFallbackDecision(
                memberTag: memberTag,
                argumentCount: argumentCount
            ))
            #expect(decision.isSupported)
            #expect(decision.hasValidArity == arityValid)
            #expect(decision.returnsCollection == returnsCollection)
            #expect(decision.resultKind == resultKind)
        }

        let unsupported = try #require(LeanParser.arrayMemberFallbackDecision(
            memberTag: 12,
            argumentCount: 0
        ))
        #expect(!unsupported.isSupported)
        #expect(!unsupported.hasValidArity)
        #expect(!unsupported.returnsCollection)
        #expect(unsupported.resultKind == 0)
    }
}
#endif
