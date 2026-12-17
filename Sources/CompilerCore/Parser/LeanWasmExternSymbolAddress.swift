package enum LeanWasmExternSymbolAddress {
    package enum Resolution: Equatable {
        case externalSymbol(Int)
        case declaration(Int)
        case helper
        case unresolved
    }

    package static func resolve(
        externalIndex: Int?, declarationIndices: [Int], hasHelper: Bool
    ) -> Resolution {
        guard let result = LeanParser.runScan(
            WasmExternSymbolAddressInput(
                declarationIndices: declarationIndices.map { UInt64($0) },
                hasExternal: externalIndex != nil,
                externalIndex: UInt64(externalIndex ?? 0),
                hasHelper: hasHelper
            )
        ) else { preconditionFailure("Missing Lean Wasm extern symbol address binding") }
        switch result.route {
        case 0: return .externalSymbol(Int(result.index))
        case 1: return .declaration(Int(result.index))
        case 2: return .helper
        case 3: return .unresolved
        default: preconditionFailure("Invalid Lean Wasm extern symbol address route: \(result.route)")
        }
    }
}
