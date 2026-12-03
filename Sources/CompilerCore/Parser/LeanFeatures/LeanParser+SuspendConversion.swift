import Foundation

extension LeanParser {
    private typealias SuspendConversionDecide = @convention(c) (UInt64) -> UInt64

    private static let suspendConversionDecideEntry = featureSymbol(
        "kswiftk_lean_parser_suspend_conversion_decide", as: SuspendConversionDecide.self
    )

    static func suspendConversionDecision(flags: UInt64) -> UInt64? {
        guard let decide = suspendConversionDecideEntry else { return nil }
        let result = decide(flags)
        guard result != UInt64.max else { return nil }
        return result
    }
}
