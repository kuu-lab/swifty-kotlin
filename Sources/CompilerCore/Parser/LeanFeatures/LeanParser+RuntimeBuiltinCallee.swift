import Foundation

extension LeanParser {
    private static let runtimeBuiltinCalleeScalarBinding: RuntimeBuiltinCalleeScalar? = {
        RuntimeBuiltinCalleeScalar(resolve: resolveFeatureSymbol)
    }()

    static func runtimeBuiltinCalleeDecision(
        calleeKind: LeanBindings.RuntimeBuiltinKind,
        argumentCount: UInt8,
        firstArgumentKind: LeanBindings.RuntimeBuiltinArgumentKind,
        secondArgumentKind: LeanBindings.RuntimeBuiltinArgumentKind
    ) -> LeanBindings.RuntimeBuiltinCalleeDecision? {
        runtimeBuiltinCalleeScalarBinding?.call(
            RuntimeBuiltinCalleeInput(
                calleeKind: calleeKind,
                argumentCount: argumentCount,
                firstArgumentKind: firstArgumentKind,
                secondArgumentKind: secondArgumentKind
            )
        )?.decision
    }
}
