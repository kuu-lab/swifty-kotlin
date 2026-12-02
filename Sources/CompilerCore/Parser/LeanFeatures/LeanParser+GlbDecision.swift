import Foundation

extension LeanParser {
    private typealias GlbSelect = @convention(c) (UInt64) -> UInt64

    private static let glbSelectEntry = featureSymbol(
        "kswiftk_lean_parser_glb_select", as: GlbSelect.self
    )

    static func glbSelection(flags: UInt64) -> UInt64? {
        guard let select = glbSelectEntry else { return nil }
        let result = select(flags)
        guard result != UInt64.max else { return nil }
        return result
    }
}
