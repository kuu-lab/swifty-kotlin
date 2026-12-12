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

struct AssignmentPlugin: CompilerPlugin {
    let id = "org.jetbrains.kotlin.assignment"

    func applySemaTransform(_ context: CompilerPluginSemaContext) {
        let triggers = Set(context.pluginConfig.optionValues(for: id, key: "annotation"))
        guard !triggers.isEmpty else { return }

        let symbols = context.symbols
        for symbol in symbols.allSymbols() {
            guard !symbol.flags.contains(.synthetic),
                  !symbol.flags.contains(.precomputedStdlibSynthetic),
                  symbols.annotations(for: symbol.id).contains(where: { triggers.contains($0.annotationFQName) })
            else { continue }

            switch symbol.kind {
            case .class, .interface, .object, .enumClass:
                context.sema.assignmentOverloadTypes.insert(symbol.id)
            case .property, .field:
                context.sema.assignmentOverloadProperties.insert(symbol.id)
            default:
                break
            }
        }
    }
}

struct PowerAssertPlugin: CompilerPlugin {
    let id = "org.jetbrains.kotlin.powerassert"

    func applySemaTransform(_ context: CompilerPluginSemaContext) {
        let functions = context.pluginConfig.optionValues(for: id, key: "function")
        guard !functions.isEmpty else { return }
        context.sema.powerAssertFunctions.formUnion(functions)
    }
}

struct SamWithReceiverPlugin: CompilerPlugin {
    let id = "org.jetbrains.kotlin.samWithReceiver"

    func applySemaTransform(_ context: CompilerPluginSemaContext) {
        let triggers = Set(context.pluginConfig.optionValues(for: id, key: "annotation"))
        guard !triggers.isEmpty else { return }

        let symbols = context.symbols
        let interfaces = symbols.allSymbols().filter { $0.kind == .interface }
        guard !interfaces.isEmpty else { return }

        // Annotation lookup materializes imported metadata, so run the shape check first.
        let shapeIndexes = LeanParser.samWithReceiverSelection(
            triggers: nil,
            candidates: interfaces.map { ($0.kind, $0.flags, []) }
        )
        let eligible = shapeIndexes.map { $0.map { interfaces[$0] } } ?? interfaces.filter {
            $0.flags.contains(.funInterface) &&
                !$0.flags.contains(.synthetic) &&
                !$0.flags.contains(.precomputedStdlibSynthetic)
        }
        guard !eligible.isEmpty else { return }

        let annotations = eligible.map { symbols.annotations(for: $0.id).map(\.annotationFQName) }
        let selected = LeanParser.samWithReceiverSelection(
            triggers: triggers.sorted(),
            candidates: zip(eligible, annotations).map { ($0.kind, $0.flags, $1) }
        ) ?? annotations.indices.filter { annotations[$0].contains(where: triggers.contains) }

        context.sema.samWithReceiverInterfaces.formUnion(selected.map { eligible[$0].id })
    }
}
