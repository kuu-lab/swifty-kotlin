extension LocalDeclTypeChecker {
    func stableLocalFunctionFlowFacts(
        from state: DataFlowState,
        locals: LocalBindings,
        ctx: TypeInferenceContext
    ) -> DataFlowState {
        guard !state.variables.isEmpty || !state.members.isEmpty else { return state }

        let bindings = Dictionary(locals.values.map { ($0.symbol, $0) }, uniquingKeysWith: { first, _ in first })
        var roots: [SymbolID: LeanLocalFunctionFlowFacts.Root] = [:]
        func rootKind(_ symbol: SymbolID) -> LeanLocalFunctionFlowFacts.Root {
            if let cached = roots[symbol] { return cached }
            let root: LeanLocalFunctionFlowFacts.Root
            if let local = bindings[symbol] {
                root = local.isMutable
                    ? .mutableLocal(stableReceiver: ctx.dataFlow.stableMutableReceivers.contains(symbol))
                    : .immutableLocal(delegated: locals.delegatedLocalSymbols.contains(symbol))
            } else if symbol.rawValue < 0 {
                root = .receiver
            } else {
                root = switch ctx.sema.symbols.symbol(symbol)?.kind {
                case .property:
                    .property(stableTopLevel: ctx.dataFlow.isStableTopLevelProperty(symbol, ast: ctx.ast, sema: ctx.sema))
                case .object, .local, .valueParameter:
                    .receiver
                default:
                    .unsupported
                }
            }
            roots[symbol] = root
            return root
        }

        let variables = Array(state.variables)
        let members = Array(state.members)
        let candidates = variables.map { symbol, fact in
            LeanLocalFunctionFlowFacts.Candidate(isStable: fact.isStable, root: rootKind(symbol), stableProperties: [])
        } + members.map { reference, fact in
            LeanLocalFunctionFlowFacts.Candidate(
                isStable: fact.isStable,
                root: rootKind(reference.root),
                stableProperties: reference.properties.map {
                    ctx.dataFlow.isStableMemberProperty($0, ast: ctx.ast, sema: ctx.sema)
                }
            )
        }
        let inherited = LeanLocalFunctionFlowFacts.select(candidates)
        var result = DataFlowState()
        for ((symbol, fact), keep) in zip(variables, inherited) where keep {
            result.variables[symbol] = fact
        }
        for ((reference, fact), keep) in zip(members, inherited.dropFirst(variables.count)) where keep {
            result.members[reference] = fact
        }
        return result
    }
}
