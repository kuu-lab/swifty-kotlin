struct AllOpenPlugin: CompilerPlugin {
    let id = "org.jetbrains.kotlin.allopen"

    func applySemaTransform(_ context: CompilerPluginSemaContext) {
        let triggers = Set(context.pluginConfig.optionValues(for: id, key: "annotation"))
        guard !triggers.isEmpty else { return }
        let symbols = context.symbols
        if let selection = leanSelection(triggers: triggers, symbols: symbols) {
            for index in selection.selected where index >= 0 && index < selection.ids.count {
                symbols.insertFlags(.openType, for: selection.ids[index])
            }
            return
        }

        for symbol in symbols.allSymbols() {
            guard symbol.kind == .class,
                  !symbol.flags.contains(.importedLibrary),
                  !symbol.flags.contains(.synthetic),
                  !symbol.flags.contains(.precomputedStdlibSynthetic),
                  hasTriggerAnnotation(symbol.id, triggers: triggers, symbols: symbols)
            else { continue }
            applyAllOpen(to: symbol.id, symbols: symbols)
        }
    }


    private func leanSelection(triggers: Set<String>, symbols: SymbolTable) -> (ids: [SymbolID], selected: [Int])? {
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

        let entities: [(kind: UInt64, parentPlusOne: UInt64, isPrivate: Bool, flags: UInt64, annotations: [String])] = orderedIDs.compactMap { id in
            guard let symbol = symbols.symbol(id) else { return nil }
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
        guard entities.count == orderedIDs.count,
              let selected = LeanParser.allOpenSelection(triggers: Array(triggers).sorted(), entities: entities)
        else { return nil }
        return (orderedIDs, selected)
    }

    private func hasTriggerAnnotation(
        _ symbolID: SymbolID,
        triggers: Set<String>,
        symbols: SymbolTable
    ) -> Bool {
        symbols.annotations(for: symbolID).contains { triggers.contains($0.annotationFQName) }
    }

    private func applyAllOpen(to classID: SymbolID, symbols: SymbolTable) {
        symbols.insertFlags(.openType, for: classID)
        for memberID in symbols.declaredChildren(of: classID) {
            guard let member = symbols.symbol(memberID),
                  isOpenableMemberKind(member.kind),
                  member.visibility != .private,
                  !member.flags.contains(.finalMember),
                  !member.flags.contains(.synthetic),
                  !member.flags.contains(.importedLibrary)
            else { continue }
            symbols.insertFlags(.openType, for: memberID)
        }
    }

    private func isOpenableMemberKind(_ kind: SymbolKind) -> Bool {
        switch kind {
        case .function, .property, .class:
            return true
        default:
            return false
        }
    }
}
