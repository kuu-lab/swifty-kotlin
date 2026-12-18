extension LeanParser {
    struct InterfaceDefaultCandidate {
        let origin: SymbolID
        let declaration: SymbolID?
        let isSource: Bool
        let isAbstract: Bool
        let isShadowed: Bool
        let hasLegacyDefault: Bool
    }

    struct InterfaceDefaultGroup {
        let hasInheritedClassMethod: Bool
        let existingPrivate: [Bool]
        let candidates: [InterfaceDefaultCandidate]
    }

    enum InterfaceDefaultDispatch: UInt64 {
        case source = 1
        case foreignSpecial
        case foreignLegacy
    }

    static func mostSpecificInterfaceDefaults(
        _ interfaces: [SymbolID],
        isSubtype: (SymbolID, SymbolID) -> Bool
    ) -> [SymbolID]? {
        let strictSubtypes: [UInt64] = interfaces.flatMap { other in
            interfaces.map { candidate in other != candidate && isSubtype(other, candidate) ? 1 : 0 }
        }
        guard let result = runScan(JVMInterfaceDefaultRootsInput(strictSubtypes: strictSubtypes, count: UInt64(interfaces.count))),
              result.indices.allSatisfy({ $0 < UInt64(interfaces.count) })
        else { return nil }
        return result.indices.map { interfaces[Int($0)] }
    }

    static func interfaceDefaultForwarderSelections(
        _ groups: [InterfaceDefaultGroup],
        strictAncestors: (SymbolID) -> Set<SymbolID>
    ) -> [(index: Int, dispatch: InterfaceDefaultDispatch)?]? {
        func declarationID(_ symbol: SymbolID) -> UInt64 {
            UInt64(UInt32(bitPattern: symbol.rawValue)) + 1
        }
        let declarations = Set(groups.lazy.filter { $0.candidates.count > 1 }
            .flatMap(\.candidates).compactMap(\.declaration))
        var rows: [UInt64] = []
        for child in declarations {
            for parent in strictAncestors(child).intersection(declarations) {
                rows.append(declarationID(child))
                rows.append(declarationID(parent))
            }
        }
        let declarationEdgeCount = UInt64(rows.count / 2)
        for group in groups {
            rows.append(group.hasInheritedClassMethod ? 1 : 0)
            rows.append(UInt64(group.existingPrivate.count))
            rows.append(UInt64(group.candidates.count))
            rows.append(contentsOf: group.existingPrivate.map { $0 ? 1 : 0 })
            for candidate in group.candidates {
                rows.append(UInt64(UInt32(bitPattern: candidate.origin.rawValue)))
                rows.append(candidate.declaration.map(declarationID) ?? 0)
                rows.append(candidate.isSource ? 1 : 0)
                rows.append(candidate.isAbstract ? 1 : 0)
                rows.append(candidate.isShadowed ? 1 : 0)
                rows.append(candidate.hasLegacyDefault ? 1 : 0)
            }
        }
        let input = JVMInterfaceDefaultForwardersInput(
            rows: rows, groupCount: UInt64(groups.count), declarationEdgeCount: declarationEdgeCount
        )
        guard let result = runScan(input),
              result.valid, result.selections.count == groups.count * 2
        else { return nil }
        var selections: [(index: Int, dispatch: InterfaceDefaultDispatch)?] = []
        for (groupIndex, group) in groups.enumerated() {
            let candidateIndex = result.selections[groupIndex * 2]
            let dispatchCode = result.selections[groupIndex * 2 + 1]
            if dispatchCode == 0 {
                selections.append(nil)
            } else {
                guard candidateIndex < UInt64(group.candidates.count),
                      let dispatch = InterfaceDefaultDispatch(rawValue: dispatchCode)
                else { return nil }
                selections.append((Int(candidateIndex), dispatch))
            }
        }
        return selections
    }
}
