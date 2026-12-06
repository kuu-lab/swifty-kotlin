import Foundation

extension LeanParser {
    /// Encodes one enclosing lambda for `ComposableContext.lean`. The bit
    /// layout must match `disallowedBit`, `composableBit`, `inlineLambdaBit`,
    /// and `inlineAnonymousFunctionBit` in the Lean proof module.
    static func composableLambdaFacts(
        isDisallowed: Bool,
        isComposable: Bool,
        isInlineLambda: Bool,
        isInlineAnonymousFunction: Bool
    ) -> UInt64 {
        var facts: UInt64 = 0
        if isDisallowed { facts |= 1 }
        if isComposable { facts |= 2 }
        if isInlineLambda { facts |= 4 }
        if isInlineAnonymousFunction { facts |= 8 }
        return facts
    }

    /// Runs the Lean composable-context state machine for one call context.
    static func composableContextStatus(
        lambdaFacts: [UInt64],
        hasFunction: Bool,
        isComposable: Bool,
        isReadOnly: Bool,
        isSuppressed: Bool
    ) -> ComposableContextResult? {
        runScan(ComposableContextInput(
            lambdaFacts: lambdaFacts,
            hasFunction: hasFunction,
            isComposable: isComposable,
            isReadOnly: isReadOnly,
            isSuppressed: isSuppressed
        ))
    }
}
