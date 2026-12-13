#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct PrimitiveFloorDivOverrideLeanMigrationTests {
    private func word(
        symbolFound: Bool = true,
        accessible: Bool = true,
        callShapeMatches: Bool = true,
        originKnown: Bool,
        originIsUser: Bool = false,
        fqNameFirstIsKotlin: Bool = false
    ) -> UInt64 {
        LeanParser.primitiveFloorDivOverrideCandidateWord(
            symbolFound: symbolFound,
            accessible: accessible,
            callShapeMatches: callShapeMatches,
            originKnown: originKnown,
            originIsUser: originIsUser,
            fqNameFirstIsKotlin: fqNameFirstIsKotlin
        )
    }

    @Test
    func candidateWordBitsReachTheLeanDecoder() {
        let user = word(originKnown: true, originIsUser: true, fqNameFirstIsKotlin: true)
        let stdlib = word(originKnown: true, originIsUser: false, fqNameFirstIsKotlin: true)
        let nonUserWithoutOrigin = word(originKnown: false, fqNameFirstIsKotlin: false)
        let kotlinWithoutOrigin = word(originKnown: false, fqNameFirstIsKotlin: true)

        #expect(LeanParser.primitiveFloorDivHasUserExtension(receiverIsPrimitive: true, candidateWords: [user]) == true)
        #expect(LeanParser.primitiveFloorDivHasUserExtension(receiverIsPrimitive: false, candidateWords: [user]) == false)
        #expect(LeanParser.primitiveFloorDivHasUserExtension(receiverIsPrimitive: true, candidateWords: [stdlib]) == false)
        #expect(LeanParser.primitiveFloorDivHasUserExtension(receiverIsPrimitive: true, candidateWords: [nonUserWithoutOrigin]) == true)
        #expect(LeanParser.primitiveFloorDivHasUserExtension(receiverIsPrimitive: true, candidateWords: [kotlinWithoutOrigin]) == false)
        #expect(LeanParser.primitiveFloorDivHasUserExtension(
            receiverIsPrimitive: true,
            candidateWords: [word(accessible: false, originKnown: true, originIsUser: true)]
        ) == false)
        #expect(LeanParser.primitiveFloorDivHasUserExtension(
            receiverIsPrimitive: true,
            candidateWords: [word(callShapeMatches: false, originKnown: true, originIsUser: true)]
        ) == false)
        #expect(LeanParser.primitiveFloorDivHasUserExtension(
            receiverIsPrimitive: true,
            candidateWords: [word(symbolFound: false, originKnown: true, originIsUser: true)]
        ) == false)
    }

    @Test
    func minimalSemaUserExtensionWinsAndPrimitiveFallbackRemains() throws {
        _ = try semaContext(from: """
        fun Long.floorDiv(value: Int): String = "user"

        fun probe() {
            val user: String = 7L.floorDiv(3)
            val fallback: Long = 7L.floorDiv(3L)
        }
        """, includeStdlib: false)
    }
}
#endif
