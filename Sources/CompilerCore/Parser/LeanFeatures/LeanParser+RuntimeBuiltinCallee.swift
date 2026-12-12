import Foundation

extension LeanParser {
    private static let runtimeBuiltinCalleeScalarBinding: RuntimeBuiltinCalleeScalar? = {
        RuntimeBuiltinCalleeScalar(resolve: resolveFeatureSymbol)
    }()

    static func runtimeBuiltinCalleeDecision(
        calleeKind: UInt8,
        argumentCount: UInt8,
        firstArgumentKind: UInt8,
        secondArgumentKind: UInt8
    ) -> UInt8? {
        runtimeBuiltinCalleeScalarBinding?.call(
            RuntimeBuiltinCalleeInput(
                calleeKind: calleeKind,
                argumentCount: argumentCount,
                firstArgumentKind: firstArgumentKind,
                secondArgumentKind: secondArgumentKind
            )
        )?.tag
    }
}
