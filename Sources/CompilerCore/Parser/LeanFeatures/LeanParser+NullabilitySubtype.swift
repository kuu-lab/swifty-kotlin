import Foundation

extension LeanParser {
    private typealias NullabilitySubtypeDecide = @convention(c) (UInt64) -> UInt64

    private static let nullabilitySubtypeDecideEntry = featureSymbol(
        "kswiftk_lean_parser_nullability_subtype_decide", as: NullabilitySubtypeDecide.self
    )

    static func nullabilitySubtypeDecision(flags: UInt64) -> UInt64? {
        guard let decide = nullabilitySubtypeDecideEntry else { return nil }
        let result = decide(flags)
        guard result != UInt64.max else { return nil }
        return result
    }
}
