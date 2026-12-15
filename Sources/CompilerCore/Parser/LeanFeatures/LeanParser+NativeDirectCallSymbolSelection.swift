import Foundation

extension LeanParser {
    private static let nativeDirectCallSymbolSelectionScalarBinding: NativeDirectCallSymbolSelectionScalar? = {
        NativeDirectCallSymbolSelectionScalar(resolve: resolveFeatureSymbol)
    }()

    static func nativeDirectCallSymbolSelection(
        _ input: NativeDirectCallSymbolSelectionInput
    ) -> NativeDirectCallSymbolSelectionResult? {
        nativeDirectCallSymbolSelectionScalarBinding?.call(input)
    }
}
