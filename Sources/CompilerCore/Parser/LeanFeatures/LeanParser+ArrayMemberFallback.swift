import Foundation

struct ArrayMemberFallbackDecision: Equatable {
    let isSupported: Bool
    let hasValidArity: Bool
    let returnsCollection: Bool
    let resultKind: UInt8
}

extension LeanParser {
    private static let arrayMemberFallbackScalarBinding: ArrayMemberFallbackScalar? = {
        ArrayMemberFallbackScalar(resolve: resolveFeatureSymbol)
    }()

    static func arrayMemberFallbackDecision(
        memberTag: UInt8,
        argumentCount: Int
    ) -> ArrayMemberFallbackDecision? {
        guard let argumentCount = UInt8(exactly: argumentCount),
              let result = arrayMemberFallbackScalarBinding?.call(ArrayMemberFallbackInput(
                  memberTag: memberTag,
                  argumentCount: argumentCount
              )),
              result.supported <= 1,
              result.arityValid <= 1,
              result.returnsCollection <= 1,
              result.resultKind <= 8
        else {
            return nil
        }
        return ArrayMemberFallbackDecision(
            isSupported: result.supported == 1,
            hasValidArity: result.arityValid == 1,
            returnsCollection: result.returnsCollection == 1,
            resultKind: result.resultKind
        )
    }
}
