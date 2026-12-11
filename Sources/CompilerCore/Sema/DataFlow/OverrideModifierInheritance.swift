extension DataFlowSemaPhase {
    func inheritInfixModifierForOverrides(symbols: SymbolTable, types: TypeSystem) {
        inheritOverrideModifier(.infixFunction, symbols: symbols, types: types) { _ in true }
    }

    func inheritOperatorModifierForOverrides(
        symbols: SymbolTable,
        types: TypeSystem,
        sourceManager: SourceManager
    ) {
        inheritOverrideModifier(.operatorFunction, symbols: symbols, types: types) { symbol in
            guard let file = symbol.declSite?.start.file else { return false }
            // Marking bundled range overrides as operators can reroute runtime bridges to vtable calls.
            return sourceManager.origin(of: file)?.isBundledStdlib != true
        }
    }

    private func inheritOverrideModifier(
        _ modifier: SymbolFlags,
        symbols: SymbolTable,
        types: TypeSystem,
        canInherit: (SemanticSymbol) -> Bool
    ) {
        let pending = symbols.allSymbols().filter {
            $0.kind == .function && $0.flags.contains(.overrideMember)
                && !$0.flags.contains(modifier) && !$0.flags.contains(.importedLibrary)
                && canInherit($0)
        }
        guard !pending.isEmpty else { return }

        let root = 0
        var successors = [[Int]](repeating: [], count: pending.count + 1)
        var nodesBySymbol = Dictionary(uniqueKeysWithValues: pending.enumerated().map {
            ($0.element.id, $0.offset + 1)
        })
        for (offset, symbol) in pending.enumerated() {
            let target = offset + 1
            for base in nearestOverriddenFunctionCandidates(of: symbol.id, symbols: symbols, types: types) {
                let source: Int
                if let existingNode = nodesBySymbol[base] {
                    source = existingNode
                } else {
                    guard symbols.symbol(base)?.flags.contains(modifier) == true else { continue }
                    source = successors.count
                    nodesBySymbol[base] = source
                    successors.append([])
                    successors[root].append(source)
                }
                successors[source].append(target)
            }
        }

        let reachable = requireLeanResult(LeanParser.reachableGraphNodeOrder(successors))
        for node in reachable.dropFirst() where node <= pending.count {
            symbols.insertFlags(modifier, for: pending[node - 1].id)
        }
    }
}
