extension LeanParser {
    static func delegateFactoryCandidateTiers(
        hasExplicitReceiver: Bool,
        local: [SymbolID],
        receiver: [SymbolID],
        implicitReceivers: [[SymbolID]],
        scope: [SymbolID],
        constructors: [SymbolID]
    ) -> [[SymbolID]]? {
        var words: [UInt64] = []
        for tier in [local, receiver, scope, constructors] + implicitReceivers {
            words.append(UInt64(tier.count))
            words.append(contentsOf: tier.map { UInt64(UInt32(bitPattern: $0.rawValue)) })
        }
        guard let result = runScan(DelegateFactoryCandidateTiersInput(
            words: words,
            hasExplicitReceiver: hasExplicitReceiver
        )), result.valid else {
            return nil
        }
        var tiers: [[SymbolID]] = []
        var offset = 0
        while offset < result.tiers.count {
            let remaining = result.tiers.count - offset - 1
            let count = result.tiers[offset]
            guard count > 0, count <= UInt64(remaining) else { return nil }
            let start = offset + 1
            let end = start + Int(count)
            var tier: [SymbolID] = []
            tier.reserveCapacity(Int(count))
            for word in result.tiers[start ..< end] {
                guard let bits = UInt32(exactly: word) else { return nil }
                tier.append(SymbolID(rawValue: Int32(bitPattern: bits)))
            }
            tiers.append(tier)
            offset = end
        }
        return tiers
    }
}
