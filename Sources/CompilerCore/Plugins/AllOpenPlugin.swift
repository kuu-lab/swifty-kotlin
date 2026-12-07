struct AllOpenPlugin: CompilerPlugin {
    let id = "org.jetbrains.kotlin.allopen"

    func applySemaTransform(_ context: CompilerPluginSemaContext) {
        let triggers = Set(context.pluginConfig.optionValues(for: id, key: "annotation"))
        guard !triggers.isEmpty else { return }
        let symbols = context.symbols
        let selection = leanSelection(triggers: triggers, symbols: symbols)
        for index in selection.selected where index >= 0 && index < selection.ids.count {
            symbols.insertFlags(.openType, for: selection.ids[index])
        }
    }


    private func leanSelection(triggers: Set<String>, symbols: SymbolTable) -> (ids: [SymbolID], selected: [Int]) {
        let allSymbols = symbols.allSymbols()
        let classIDs = allSymbols.filter { $0.kind == .class }.map(\.id)
        var orderedIDs = classIDs
        var included = Set(classIDs)
        var parents: [SymbolID: SymbolID] = [:]
        for classID in classIDs {
            for childID in symbols.declaredChildren(of: classID) {
                parents[childID] = classID
                if !included.contains(childID) {
                    included.insert(childID)
                    orderedIDs.append(childID)
                }
            }
        }
        var indexes: [SymbolID: Int] = [:]
        for (index, id) in orderedIDs.enumerated() { indexes[id] = index }

        let entities: [(kind: UInt64, parentPlusOne: UInt64, isPrivate: Bool, flags: UInt64, annotations: [String])] = orderedIDs.map { id in
            guard let symbol = symbols.symbol(id) else {
                preconditionFailure("All-open selection referenced a missing symbol")
            }
            let kind: UInt64
            switch symbol.kind {
            case .class: kind = 0
            case .function: kind = 1
            case .property: kind = 2
            default: kind = 3
            }
            var flagBits: UInt64 = 0
            if symbol.flags.contains(.finalMember) { flagBits |= 1 }
            if symbol.flags.contains(.synthetic) { flagBits |= 2 }
            if symbol.flags.contains(.importedLibrary) { flagBits |= 4 }
            if symbol.flags.contains(.precomputedStdlibSynthetic) { flagBits |= 8 }
            let parentPlusOne = parents[id].flatMap { indexes[$0] }.map { UInt64($0 + 1) } ?? 0
            return (
                kind: kind,
                parentPlusOne: parentPlusOne,
                isPrivate: symbol.visibility == .private,
                flags: flagBits,
                annotations: symbol.kind == .class ? symbols.annotations(for: id).map(\.annotationFQName) : []
            )
        }
        let selected = requireLeanResult(LeanParser.allOpenSelection(triggers: Array(triggers).sorted(), entities: entities))
        return (orderedIDs, selected)
    }

}
