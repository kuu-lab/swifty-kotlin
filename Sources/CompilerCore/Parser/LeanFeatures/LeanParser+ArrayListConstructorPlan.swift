import Foundation

extension LeanParser {
    private static let arrayListConstructorPlanScalarBinding: ArrayListConstructorPlanScalar? = {
        ArrayListConstructorPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func arrayListConstructorPlanDecision(
        argumentCount: UInt64,
        signatureParameterCount: UInt64,
        hasResolvedConstructor: UInt8,
        signatureParameterIsCollection: UInt8,
        firstArgumentIsCollection: UInt8,
        secondArgumentIsCollection: UInt8
    ) -> ArrayListConstructorPlanResult? {
        arrayListConstructorPlanScalarBinding?.call(
            ArrayListConstructorPlanInput(
                argumentCount: argumentCount,
                signatureParameterCount: signatureParameterCount,
                hasResolvedConstructor: hasResolvedConstructor,
                signatureParameterIsCollection: signatureParameterIsCollection,
                firstArgumentIsCollection: firstArgumentIsCollection,
                secondArgumentIsCollection: secondArgumentIsCollection
            )
        )
    }
}
