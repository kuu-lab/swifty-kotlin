import Foundation

extension LeanParser {
    private typealias SafeMemberCallStrategy = @convention(c) (UInt64) -> UInt64

    private static let safeMemberCallStrategyEntry = featureSymbol(
        "kswiftk_lean_parser_safe_member_call_strategy", as: SafeMemberCallStrategy.self
    )

    static func safeMemberCallStrategy(flags: UInt64) -> UInt64? {
        guard let strategy = safeMemberCallStrategyEntry else { return nil }
        let result = strategy(flags)
        guard result != UInt64.max else { return nil }
        return result
    }
}
