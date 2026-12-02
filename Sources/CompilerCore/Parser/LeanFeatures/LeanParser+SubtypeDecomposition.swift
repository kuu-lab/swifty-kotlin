import Foundation

extension LeanParser {
    private typealias SubtypeDecompositionDecide = @convention(c) (UInt64) -> UInt64

    private static let subtypeDecompositionDecideEntry = featureSymbol(
        "kswiftk_lean_parser_subtype_decomposition_decide", as: SubtypeDecompositionDecide.self
    )

    static func subtypeDecompositionDecision(flags: UInt64) -> UInt64? {
        guard let decide = subtypeDecompositionDecideEntry else { return nil }
        let result = decide(flags)
        guard result != UInt64.max else { return nil }
        return result
    }
}
