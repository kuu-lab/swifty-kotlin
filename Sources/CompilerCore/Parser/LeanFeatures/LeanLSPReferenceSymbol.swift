package enum LeanLSPReferenceSymbol {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8) -> UInt8

    private static let entry = LeanParser.featureSymbol(
        "kswiftk_lean_lsp_reference_symbol", as: Entry.self
    )

    package static func select(
        identifier: SymbolID?,
        call: SymbolID?,
        callableTarget: SymbolID?,
        callableValue: SymbolID?
    ) -> SymbolID? {
        guard let entry else { preconditionFailure("Lean LSP reference selection is unavailable") }

        switch entry(
            identifier == nil ? 0 : 1,
            call == nil ? 0 : 1,
            callableTarget == nil ? 0 : 1,
            callableValue == nil ? 0 : 1
        ) {
        case 0: return nil
        case 1: return identifier
        case 2: return call
        case 3: return callableTarget
        case 4: return callableValue
        default: preconditionFailure("Lean LSP reference selection returned an invalid result")
        }
    }
}
