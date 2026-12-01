extension DataFlowSemaPhase {
    func inheritDefaultArgumentValuesForOverrides(
        symbols: SymbolTable,
        types: TypeSystem
    ) {
        let functionSymbols = symbols.allSymbols().filter { $0.kind == .function }

        // Snapshot each function's *own* declared default-value flags before
        // any mutation below. Without this, resolution order over
        // `symbols.allSymbols()` (which is not guaranteed to visit a base
        // before its override) could read a signature this same pass already
        // rewrote, silently turning "does this override have its own
        // default?" into "did *anything* upstream have one?" -- collapsing a
        // 3-level chain's distinctions and making diamond resolution
        // order-dependent.
        var defaultArgFunctionNames: Set<InternedString> = []
        var ownDefaultsSnapshot: [SymbolID: [Bool]] = [:]
        ownDefaultsSnapshot.reserveCapacity(functionSymbols.count)
        for sym in functionSymbols {
            if let signature = symbols.functionSignatureIfKnown(for: sym.id) {
                if signature.valueParameterHasDefaultValues.contains(true) {
                    ownDefaultsSnapshot[sym.id] = signature.valueParameterHasDefaultValues
                    defaultArgFunctionNames.insert(sym.name)
                }
            } else if let shape = symbols.importedMemberIndexShape(for: sym.id) {
                if shape.hasDefaultArguments {
                    defaultArgFunctionNames.insert(sym.name)
                }
            } else if sym.flags.contains(.importedLibrary) {
                defaultArgFunctionNames.insert(sym.name)
            }
        }

        func hasOwnDefault(_ id: SymbolID) -> Bool {
            if let existing = ownDefaultsSnapshot[id] {
                return existing.contains(true)
            }
            if let shape = symbols.importedMemberIndexShape(for: id), !shape.hasDefaultArguments {
                return false
            }
            if let sym = symbols.symbol(id), !defaultArgFunctionNames.contains(sym.name) {
                return false
            }
            let defaults = symbols.functionSignature(for: id)?.valueParameterHasDefaultValues ?? []
            ownDefaultsSnapshot[id] = defaults
            return defaults.contains(true)
        }

        var resolvedBase: [SymbolID: SymbolID] = [:]

        func matchingOverrideCandidates(of id: SymbolID) -> [SymbolID] {
            nearestOverriddenFunctionCandidates(of: id, symbols: symbols, types: types)
        }

        var roots: [SymbolID] = []
        for sym in functionSymbols where sym.flags.contains(.overrideMember) && !sym.flags.contains(.importedLibrary) {
            guard defaultArgFunctionNames.contains(sym.name) else { continue }
            if symbols.importedMemberIndexShape(for: sym.id)?.arity == 0 { continue }
            guard !hasOwnDefault(sym.id) else { continue }
            roots.append(sym.id)
        }

        var indexOf: [SymbolID: Int] = [:]
        var nodeList: [SymbolID] = []
        var candidateIndices: [[Int]] = []
        var nodeHasDefault: [Bool] = []
        var nodeIsOverride: [Bool] = []

        func intern(_ id: SymbolID) -> Int {
            if let existing = indexOf[id] { return existing }
            let index = nodeList.count
            indexOf[id] = index
            nodeList.append(id)
            candidateIndices.append([])
            nodeHasDefault.append(false)
            nodeIsOverride.append(false)
            return index
        }

        var queue = roots
        var enqueued: Set<SymbolID> = Set(roots)
        var computed: Set<SymbolID> = []
        var cursor = 0
        while cursor < queue.count {
            let id = queue[cursor]
            cursor += 1
            guard computed.insert(id).inserted else { continue }
            let index = intern(id)
            nodeHasDefault[index] = hasOwnDefault(id)
            nodeIsOverride[index] = symbols.symbol(id)?.flags.contains(.overrideMember) ?? false
            let candidates = matchingOverrideCandidates(of: id)
            var indices: [Int] = []
            for candidate in candidates {
                indices.append(intern(candidate))
                if enqueued.insert(candidate).inserted {
                    queue.append(candidate)
                }
            }
            candidateIndices[index] = indices
        }

        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: nodeHasDefault,
            isOverride: nodeIsOverride,
            candidates: candidateIndices
        )
        let rootIndices = queue.isEmpty ? [] : roots.map { intern($0) }
        let resolution = LeanOverrideDefaultProviderPlanner.authoritativeResolve(
            graph: graph, roots: rootIndices
        )
        for (position, root) in roots.enumerated() {
            guard position < resolution.count, let hit = resolution[position] else { continue }
            resolvedBase[root] = nodeList[hit]
        }

        for (overrideID, baseID) in resolvedBase {
            guard let signature = symbols.functionSignature(for: overrideID) else { continue }
            let paramCount = signature.parameterTypes.count
            let baseDefaults = ownDefaultsSnapshot[baseID] ?? []
            let normalizedBaseDefaults: [Bool] = if baseDefaults.count == paramCount {
                baseDefaults
            } else if baseDefaults.count > paramCount {
                Array(baseDefaults.prefix(paramCount))
            } else {
                baseDefaults + Array(repeating: false, count: paramCount - baseDefaults.count)
            }
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: signature.receiverType,
                    parameterTypes: signature.parameterTypes,
                    returnType: signature.returnType,
                    isSuspend: signature.isSuspend,
                    canThrow: signature.canThrow,
                    valueParameterSymbols: signature.valueParameterSymbols,
                    valueParameterHasDefaultValues: normalizedBaseDefaults,
                    valueParameterIsVararg: signature.valueParameterIsVararg,
                    valueParameterAllowsNonLocalReturn: signature.valueParameterAllowsNonLocalReturn,
                    hasStableParameterNames: signature.hasStableParameterNames,
                    typeParameterSymbols: signature.typeParameterSymbols,
                    reifiedTypeParameterIndices: signature.reifiedTypeParameterIndices,
                    typeParameterUpperBoundsList: signature.typeParameterUpperBoundsList,
                    classTypeParameterCount: signature.classTypeParameterCount
                ),
                for: overrideID
            )
            symbols.setOverrideDefaultsBaseSymbol(baseID, for: overrideID)
        }
    }

    /// Kotlin's overridden-descriptor order: each supertype in declaration
    /// order contributes its branch's *nearest* declaration of the member —
    /// `class C : A2, B` where `A2 : A` and both `A` and `B` declare `f`
    /// yields `[A.f, B.f]`, so the first supertype's inherited declaration
    /// supplies default values (matching the JVM; KUU-2950). A match prunes
    /// only that branch's deeper ancestors, which are earlier overrides of
    /// the same logical member, not independent candidates.
    func nearestOverriddenFunctionCandidates(
        of id: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem
    ) -> [SymbolID] {
        guard let sym = symbols.symbol(id),
              sym.flags.contains(.overrideMember),
              let ownerID = symbols.parentSymbol(for: id),
              let signature = symbols.functionSignature(for: id)
        else { return [] }

        let paramCount = signature.parameterTypes.count
        var visited: Set<SymbolID> = [ownerID]
        var candidates: [SymbolID] = []
        var stack = Array(symbols.directSupertypes(for: ownerID).reversed())
        while let currentOwner = stack.popLast() {
            guard visited.insert(currentOwner).inserted else { continue }
            guard symbols.symbol(currentOwner) != nil else { continue }

            var matched = false
            for candidateID in symbols.declaredChildren(of: currentOwner) {
                guard let candidate = symbols.symbol(candidateID),
                      candidate.kind == .function,
                      candidate.name == sym.name,
                      let candidateSig = symbols.functionSignature(for: candidateID),
                      candidateSig.parameterTypes.count == paramCount,
                      candidateSig.isSuspend == signature.isSuspend,
                      methodUpperBoundsMatch(
                          source: candidateSig,
                          target: signature,
                          sourceOwner: symbols.parentSymbol(for: candidateID),
                          targetOwner: ownerID,
                          types: types
                      ),
                      methodIdentityParameterTypesMatch(
                          candidateParameterTypes: signature.parameterTypes,
                          interfaceParameterTypes: alignedMethodParameterTypes(
                              source: candidateSig,
                              target: signature,
                              sourceOwner: symbols.parentSymbol(for: candidateID),
                              instanceOwner: ownerID,
                              types: types
                          ),
                          types: types
                      )
                else { continue }
                candidates.append(candidateID)
                matched = true
            }
            if !matched {
                stack.append(contentsOf: symbols.directSupertypes(for: currentOwner).reversed())
            }
        }
        return candidates
    }
}
