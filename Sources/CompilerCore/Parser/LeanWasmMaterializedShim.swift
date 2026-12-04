package enum LeanWasmMaterializedShim {
    package enum Probe: UInt16 {
        case existingHelper = 1
        case stdlibIntrinsic = 2
        case linkNameShim = 3
        case innerNameShim = 4
        case memberThunk = 5
    }

    private static let binding = WasmMaterializedShimScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func probes(
        hasLinkPrefix: Bool,
        isImportedLibrary: Bool,
        innerName: String?
    ) -> [Probe] {
        let input = WasmMaterializedShimInput(
            hasLinkPrefix: hasLinkPrefix ? 1 : 0,
            isImportedLibrary: isImportedLibrary ? 1 : 0,
            hasInnerName: innerName != nil ? 1 : 0,
            isSyntheticInnerName: innerName?.hasPrefix("__") == true ? 1 : 0
        )
        guard var order = binding?.call(input)?.probeOrder else {
            preconditionFailure("Lean Wasm materialized-body shim planner is unavailable")
        }
        // Lean packs three bits per probe, with the first probe in the low bits.
        var probes: [Probe] = []
        while order != 0 {
            guard let probe = Probe(rawValue: order & 7) else {
                preconditionFailure("Invalid Lean Wasm materialized-body shim probe")
            }
            probes.append(probe)
            order >>= 3
        }
        return probes
    }
}
