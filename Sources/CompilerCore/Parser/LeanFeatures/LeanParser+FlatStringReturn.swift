import Foundation

extension LeanParser {
    private typealias FlatStringReturnMode = @convention(c) (UInt64) -> UInt64

    private static let flatStringReturnModeEntry = featureSymbol(
        "kswiftk_lean_parser_flat_string_return_mode", as: FlatStringReturnMode.self
    )

    static func flatStringReturnMode(resultIsAggregate: Bool, bridgeable: Bool) -> UInt64? {
        guard let mode = flatStringReturnModeEntry else { return nil }
        let flags = (resultIsAggregate ? 1 : 0) + (bridgeable ? 2 : 0)
        let result = mode(UInt64(flags))
        guard result != UInt64.max else { return nil }
        return result
    }
}
