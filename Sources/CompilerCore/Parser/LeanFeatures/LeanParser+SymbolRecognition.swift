import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let symbolRecognitionScalarBinding: SymbolRecognitionScalar? = {
        SymbolRecognitionScalar(resolve: resolveFeatureSymbol)
    }()

    /// Keeps the legacy call shape used by the lexer: the packed result is
    /// `consumed * 256 + symbolCode + 1`, zero when nothing matches.
    static func recognizeSymbol(
        _ first: UInt8, _ second: UInt8, _ third: UInt8, _ fourth: UInt8, _ fifth: UInt8,
        count: UInt8
    ) -> UInt64? {
        guard let result = symbolRecognitionScalarBinding?.call(
            SymbolRecognitionInput(first: first, second: second, third: third, fourth: fourth, fifth: fifth, count: count)
        ) else { return nil }
        guard result.matched != 0 else { return 0 }
        return UInt64(result.consumed) * 256 + UInt64(result.symbolCode) + 1
    }
}
