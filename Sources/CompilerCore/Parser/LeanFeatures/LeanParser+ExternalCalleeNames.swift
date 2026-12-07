import Foundation

extension LeanParser {
    private static let externalCalleeMaxArgumentCountsEntry = featureSymbol(
        "kswiftk_lean_parser_callee_max_argument_counts", as: WordPlan.self
    )

    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let externalCalleeNamesScalarBinding: ExternalCalleeNamesScalar? = {
        ExternalCalleeNamesScalar(resolve: resolveFeatureSymbol)
    }()

    static func externalCalleePrimitiveAlias(kind: UInt8, hasValidResolvedSymbol: UInt8) -> UInt8? {
        externalCalleeNamesScalarBinding?.call(
            ExternalCalleeNamesInput(kind: kind, hasValidResolvedSymbol: hasValidResolvedSymbol)
        )?.alias
    }

    static func externalCalleeMaxArgumentCounts(_ input: [UInt64], outputCapacity: Int) -> ArraySlice<UInt64>? {
        guard let entry = externalCalleeMaxArgumentCountsEntry else { return nil }
        var output = Array(repeating: UInt64(0), count: outputCapacity)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written <= UInt64(outputCapacity), written.isMultiple(of: 2) else { return nil }
        return output.prefix(Int(written))
    }
}
