import Foundation

extension LeanParser {
    /// Cached resolution of the generated scalar binding used by the authoritative KIR planner.
    private static let comparableCharCompareToScalarBinding: ComparableCharCompareToScalar? = {
        ComparableCharCompareToScalar(resolve: resolveFeatureSymbol)
    }()

    static func comparableCharCompareToDecision(
        singleArgument: UInt8,
        compareToName: UInt8,
        knownComparableCallee: UInt8,
        receiverShape: UInt8,
        receiverNonEscaping: UInt8,
        safeCall: UInt8,
        receiverNullable: UInt8
    ) -> ComparableCharCompareToResult? {
        comparableCharCompareToScalarBinding?.call(
            ComparableCharCompareToInput(
                singleArgument: singleArgument,
                compareToName: compareToName,
                knownComparableCallee: knownComparableCallee,
                receiverShape: receiverShape,
                receiverNonEscaping: receiverNonEscaping,
                safeCall: safeCall,
                receiverNullable: receiverNullable
            )
        )
    }
}
