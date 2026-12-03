import Foundation

extension LeanParser {
    private typealias NominalAlignmentDecide = @convention(c) (UInt64) -> UInt64

    private static let nominalAlignmentDecideEntry = featureSymbol(
        "kswiftk_lean_parser_nominal_alignment_decide", as: NominalAlignmentDecide.self
    )

    static func nominalAlignmentDecision(flags: UInt64) -> UInt64? {
        guard let decide = nominalAlignmentDecideEntry else { return nil }
        let result = decide(flags)
        guard result != UInt64.max else { return nil }
        return result
    }
}
