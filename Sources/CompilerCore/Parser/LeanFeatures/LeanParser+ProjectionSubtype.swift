import Foundation

extension LeanParser {
    private typealias ProjectionSubtypeDecide = @convention(c) (UInt64) -> UInt64

    private static let projectionSubtypeDecideEntry = featureSymbol(
        "kswiftk_lean_parser_projection_subtype_decide", as: ProjectionSubtypeDecide.self
    )

    static func projectionSubtypeDecision(flags: UInt64) -> UInt64? {
        guard let decide = projectionSubtypeDecideEntry else { return nil }
        let result = decide(flags)
        guard result != UInt64.max else { return nil }
        return result
    }
}
