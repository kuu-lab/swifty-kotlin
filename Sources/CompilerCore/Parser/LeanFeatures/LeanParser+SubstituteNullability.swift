import Foundation

extension LeanParser {
    private typealias SubstituteNullabilityDecide = @convention(c) (UInt64) -> UInt64

    private static let substituteNullabilityDecideEntry = featureSymbol(
        "kswiftk_lean_parser_substitute_nullability_decide", as: SubstituteNullabilityDecide.self
    )

    static func substituteNullabilityDecision(flags: UInt64) -> UInt64? {
        guard let decide = substituteNullabilityDecideEntry else { return nil }
        let result = decide(flags)
        guard result != UInt64.max else { return nil }
        return result
    }
}
