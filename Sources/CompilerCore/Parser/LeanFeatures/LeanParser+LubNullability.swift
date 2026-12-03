import Foundation

extension LeanParser {
    private typealias LubNullabilityDecide = @convention(c) (UInt64) -> UInt64

    private static let lubNullabilityDecideEntry = featureSymbol(
        "kswiftk_lean_parser_lub_nullability_decide", as: LubNullabilityDecide.self
    )

    static func lubNullabilityDecision(flags: UInt64) -> UInt64? {
        guard let decide = lubNullabilityDecideEntry else { return nil }
        let result = decide(flags)
        guard result != UInt64.max else { return nil }
        return result
    }
}
