import Foundation

struct LeanDelegatedMemberTraversalPlan {
    let pairs: [(declaringClass: SymbolID, interface: SymbolID)]
    let delegatedNominals: Set<SymbolID>
}

enum LeanAbstractMemberDelegationTraversal {
    private struct NodeRow {
        let id: UInt64
        let kind: UInt64
        let supertypes: [UInt64]
        let delegatedInterfaces: [UInt64]
    }

    static func plan(
        for classSymbol: SymbolID,
        directDelegatedInterfaces: [SymbolID],
        reachableNominals: Set<SymbolID>,
        symbols: SymbolTable
    ) -> LeanDelegatedMemberTraversalPlan? {
        let nominalIDs = reachableNominals.sorted { $0.rawValue < $1.rawValue }

        var rows: [NodeRow] = []
        rows.reserveCapacity(nominalIDs.count)
        for id in nominalIDs {
            guard let symbol = symbols.symbol(id),
                  let rawID = encode(id)
            else { continue }

            let kind: UInt64
            let delegatedInterfaces: [SymbolID]
            switch symbol.kind {
            case .class, .object, .enumClass, .annotationClass:
                kind = 1
                delegatedInterfaces = id == classSymbol
                    ? directDelegatedInterfaces : symbols.delegatedInterfaces(forClass: id)
            case .interface:
                kind = 2
                delegatedInterfaces = []
            default:
                continue
            }
            let supertypes = symbols.directSupertypes(for: id).map(encodeRaw)
            rows.append(NodeRow(
                id: rawID,
                kind: kind,
                supertypes: supertypes,
                delegatedInterfaces: delegatedInterfaces.map(encodeRaw)
            ))
        }

        var values: [UInt64] = [UInt64(rows.count)]
        for row in rows {
            values.append(row.id)
            values.append(row.kind)
            values.append(UInt64(row.supertypes.count))
            values.append(contentsOf: row.supertypes)
            values.append(UInt64(row.delegatedInterfaces.count))
            values.append(contentsOf: row.delegatedInterfaces)
        }
        guard let symbolCount = UInt64(exactly: symbols.count) else { return nil }
        return plan(
            rootClass: classSymbol,
            symbolCount: symbolCount,
            encodedNodes: values
        )
    }

    static func plan(
        rootClass: SymbolID,
        symbolCount: UInt64,
        encodedNodes: [UInt64]
    ) -> LeanDelegatedMemberTraversalPlan? {
        guard let root = encode(rootClass), encodedNodes.count <= Int.max / 2 else { return nil }
        let capacityBoost = encodedNodes.count * 2
        guard let result = LeanParser.runScan(
            AbstractMemberDelegationTraversalScanInput(
                values: encodedNodes,
                rootClass: root,
                symbolCount: symbolCount
            ),
            capacityBoost: capacityBoost
        ), result.valid != 0,
           let pairCount = Int(exactly: result.pairCount),
           pairCount <= result.values.count / 2
        else { return nil }

        let pairWordCount = pairCount * 2
        var pairs: [(declaringClass: SymbolID, interface: SymbolID)] = []
        pairs.reserveCapacity(pairCount)
        for index in 0 ..< pairCount {
            guard let declaringClass = decode(result.values[index * 2]),
                  let interface = decode(result.values[index * 2 + 1])
            else { return nil }
            pairs.append((declaringClass, interface))
        }
        var delegatedNominals: Set<SymbolID> = []
        for rawID in result.values.dropFirst(pairWordCount) {
            guard let id = decode(rawID) else { return nil }
            delegatedNominals.insert(id)
        }
        return LeanDelegatedMemberTraversalPlan(pairs: pairs, delegatedNominals: delegatedNominals)
    }

    private static func encode(_ id: SymbolID) -> UInt64? {
        guard id.rawValue >= 0 else { return nil }
        return UInt64(exactly: id.rawValue)
    }

    private static func encodeRaw(_ id: SymbolID) -> UInt64 {
        UInt64(bitPattern: Int64(id.rawValue))
    }

    private static func decode(_ rawID: UInt64) -> SymbolID? {
        let value = Int32(truncatingIfNeeded: rawID)
        guard UInt64(bitPattern: Int64(value)) == rawID else { return nil }
        return SymbolID(rawValue: value)
    }
}
