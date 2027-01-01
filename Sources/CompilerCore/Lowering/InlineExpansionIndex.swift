final class InlineExpansionIndex {
    enum Origin: Sendable {
        case module
        case imported
    }

    private(set) var inlineFunctionsBySymbol: [SymbolID: KIRFunction]

    private(set) var allFunctionsBySymbol: [SymbolID: KIRFunction]

    private(set) var bodylessInlineSymbols: Set<SymbolID>

    private(set) var originalBodies: [SymbolID: KIRFunction]

    private(set) var origins: [SymbolID: Origin]

    private let importedStore: ImportedInlineFunctionStore

    private let arena: KIRArena

    private var cachedInlineFunctionsByName: [InternedString: [SymbolID]]?

    // The Lean scalar selects a binding route from facts only, never a symbol
    // or a function body. Cache the exact input/decision within this index;
    // every lookup still reads current bodies and materializes descriptors.
    private struct TargetDecisionKey: Hashable {
        let input: InlineExpansionTargetInput

        func hash(into hasher: inout Hasher) {
            hasher.combine(input.hasExplicitSymbol)
            hasher.combine(input.hasExplicitBody)
            hasher.combine(input.hasExplicitDescriptor)
            hasher.combine(input.nameCandidateCount)
            hasher.combine(input.hasNamedBody)
            hasher.combine(input.hasNamedDescriptor)
        }
    }

    private var targetDecisions: [TargetDecisionKey: LeanParser.InlineExpansionTarget] = [:]

    private func inlineTargetDecision(_ input: InlineExpansionTargetInput) -> LeanParser.InlineExpansionTarget {
        let key = TargetDecisionKey(input: input)
        if let decision = targetDecisions[key] { return decision }
        let decision = LeanParser.inlineExpansionTarget(input)
        targetDecisions[key] = decision
        return decision
    }

    init(module: KIRModule, importedInlineFunctions: ImportedInlineFunctionStore, reifiedEnumValuesCallee: InternedString? = nil) {
        var inlineFunctionsBySymbol: [SymbolID: KIRFunction] = [:]
        var allFunctionsBySymbol: [SymbolID: KIRFunction] = [:]
        var origins: [SymbolID: Origin] = [:]
        for decl in module.arena.declarations {
            guard case let .function(function) = decl else { continue }
            allFunctionsBySymbol[function.symbol] = function
            if function.isInline {
                inlineFunctionsBySymbol[function.symbol] = function
                origins[function.symbol] = .module
            }
        }
        for symbol in importedInlineFunctions.functions.keys.sorted(by: { $0.rawValue < $1.rawValue })
            where inlineFunctionsBySymbol[symbol] == nil
        {
            inlineFunctionsBySymbol[symbol] = importedInlineFunctions.functions[symbol]
            origins[symbol] = .imported
        }
        for symbol in importedInlineFunctions.descriptors.keys
            where inlineFunctionsBySymbol[symbol] == nil
        {
            origins[symbol] = .imported
        }
        var bodyless = Set(inlineFunctionsBySymbol.filter { $0.value.isInlineOnly }.keys)
        if let reifiedEnumValuesCallee {
            var templates = Set(inlineFunctionsBySymbol.values.filter { function in
                function.body.contains {
                    if case let .call(_, callee, _, _, _, _, _, _) = $0 { return callee == reifiedEnumValuesCallee }
                    return false
                }
            }.map(\.symbol))
            // Keep the original short-circuit scan for shallow graphs, where
            // building every reverse edge could cost more than convergence.
            func propagateOneScan() -> Bool {
                var changed = false
                for function in inlineFunctionsBySymbol.values where !templates.contains(function.symbol) {
                    if function.body.contains(where: {
                        if case let .call(symbol?, _, _, _, _, _, _, _) = $0 { return templates.contains(symbol) }
                        return false
                    }) {
                        templates.insert(function.symbol)
                        changed = true
                    }
                }
                return changed
            }
            if !templates.isEmpty, propagateOneScan(), propagateOneScan() {
                // Deeper graphs need only one reverse-edge scan. The final
                // marker-reachable set has no traversal order dependency.
                let inlineSymbols = Set(inlineFunctionsBySymbol.values.map(\.symbol))
                var callersByCallee: [SymbolID: Set<SymbolID>] = [:]
                for function in inlineFunctionsBySymbol.values where !templates.contains(function.symbol) {
                    for instruction in function.body {
                        guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction,
                              inlineSymbols.contains(symbol)
                        else { continue }
                        callersByCallee[symbol, default: []].insert(function.symbol)
                    }
                }
                var pending = Array(templates)
                while let callee = pending.popLast() {
                    for caller in callersByCallee.removeValue(forKey: callee) ?? []
                        where templates.insert(caller).inserted
                    {
                        pending.append(caller)
                    }
                }
            }
            bodyless.formUnion(templates)
        }
        bodyless.formUnion(importedInlineFunctions.functions.keys)
        bodyless.formUnion(importedInlineFunctions.descriptors.keys)
        var originalBodies = allFunctionsBySymbol
        for (symbol, function) in inlineFunctionsBySymbol.sorted(by: { $0.key.rawValue < $1.key.rawValue })
            where originalBodies[symbol] == nil
        {
            originalBodies[symbol] = function
        }
        self.inlineFunctionsBySymbol = inlineFunctionsBySymbol
        self.allFunctionsBySymbol = allFunctionsBySymbol
        self.bodylessInlineSymbols = bodyless
        self.originalBodies = originalBodies
        self.origins = origins
        self.importedStore = importedInlineFunctions
        self.arena = module.arena
    }

    func isBodyless(_ symbol: SymbolID) -> Bool {
        bodylessInlineSymbols.contains(symbol)
    }

    func isExpansionTarget(_ symbol: SymbolID) -> Bool {
        inlineFunctionsBySymbol[symbol] != nil || importedStore.descriptors[symbol] != nil
    }

    func retainRecursiveAutoInlineBodies(module: KIRModule, sema: SemaModule?) {
        guard let sema else { return }
        // A retained body must be a module-owned inline-only declaration.
        // Skip the wide graph when no such function can exist; preserve
        // explicit symbol-read recording on the original route.
        if !sema.symbols.isRecordingOverloadReads,
           !inlineFunctionsBySymbol.keys.contains(where: {
               origins[$0] == .module && allFunctionsBySymbol[$0]?.isInlineOnly == true
           }) {
            return
        }
        let recursive = recursiveBodylessCallees(includingEmittedInlineFunctions: true)
        guard !recursive.isEmpty else { return }
        let declaredSymbols = Set(sema.bindings.declSymbols.values)
        let retained = recursive.filter { symbol in
            guard origins[symbol] == .module,
                  declaredSymbols.contains(symbol),
                  let declaration = sema.symbols.symbol(symbol),
                  declaration.kind == .function,
                  !declaration.flags.contains(.inlineFunction)
            else { return false }
            return allFunctionsBySymbol[symbol]?.isInlineOnly == true
        }
        guard !retained.isEmpty else { return }
        module.arena.transformFunctions { function in
            guard retained.contains(function.symbol) else { return function }
            let emitted = KIRFunction(
                symbol: function.symbol, name: function.name, params: function.params,
                returnType: function.returnType, body: function.body,
                isSuspend: function.isSuspend, isInline: false, isInlineOnly: false,
                isTailrec: function.isTailrec, sourceRange: function.sourceRange,
                instructionLocations: function.instructionLocations
            )
            allFunctionsBySymbol[function.symbol] = emitted
            originalBodies[function.symbol] = emitted
            inlineFunctionsBySymbol[function.symbol] = nil
            bodylessInlineSymbols.remove(function.symbol)
            origins[function.symbol] = nil
            return emitted
        }
        cachedInlineFunctionsByName = nil
    }

    /// The name fallback only applies to calls whose callee symbol is
    /// unknown here. A call with a *known* callee symbol that isn't an
    /// expansion target in this module must not be redirected to a
    /// same-named inline overload from an unrelated receiver type (e.g.
    /// `Mutex.withLock` vs `Lock.withLock`, or a synthetic/runtime-dispatched
    /// member such as the generic `Iterable<T>.iterator()` used inside
    /// `reduce` vs an unrelated bundled `Map<K, V>.iterator()` -- see
    /// KSP-1011). A known symbol that resolves to no target is exactly as
    /// "not ours to rename" as one resolving to a known non-inline function:
    /// its own resolution (external link / virtual dispatch) still applies
    /// once this pass is done with it.
    func inlineTarget(
        callSymbol: SymbolID?,
        callee: InternedString,
        inlineFunctionsByName: [InternedString: [SymbolID]]
    ) -> KIRFunction? {
        let candidates = callSymbol == nil ? inlineFunctionsByName[callee] ?? [] : []
        let namedSymbol = candidates.first
        let explicitBody = callSymbol.flatMap { inlineFunctionsBySymbol[$0] }
        let namedBody = namedSymbol.flatMap { inlineFunctionsBySymbol[$0] }
        let decision = inlineTargetDecision(.init(
            hasExplicitSymbol: callSymbol != nil ? 1 : 0,
            hasExplicitBody: explicitBody != nil ? 1 : 0,
            hasExplicitDescriptor: callSymbol.flatMap { importedStore.descriptors[$0] } != nil ? 1 : 0,
            nameCandidateCount: UInt64(candidates.count),
            hasNamedBody: namedBody != nil ? 1 : 0,
            hasNamedDescriptor: namedSymbol.flatMap { importedStore.descriptors[$0] } != nil ? 1 : 0
        ))
        switch decision {
        case .missing:
            return nil
        case .explicitBody:
            return explicitBody
        case .explicitDescriptor:
            return materializeImportedBody(for: requireLeanResult(callSymbol))
        case .namedBody:
            return namedBody
        case .namedDescriptor:
            return materializeImportedBody(for: requireLeanResult(namedSymbol))
        }
    }

    private func materializeImportedBody(for symbol: SymbolID) -> KIRFunction? {
        cachedInlineFunctionsByName = nil
        guard let function = importedStore.function(for: symbol, arena: arena) else {
            origins[symbol] = nil
            bodylessInlineSymbols.remove(symbol)
            return nil
        }
        inlineFunctionsBySymbol[symbol] = function
        if originalBodies[symbol] == nil {
            originalBodies[symbol] = function
        }
        calleeFactsCache[symbol] = nil
        return function
    }

    var inlineFunctionsByName: [InternedString: [SymbolID]] {
        if let cachedInlineFunctionsByName { return cachedInlineFunctionsByName }
        var groups: [InternedString: [SymbolID]] = [:]
        for (symbol, function) in inlineFunctionsBySymbol {
            groups[function.name, default: []].append(symbol)
        }
        func ordered(_ symbols: [SymbolID]) -> [SymbolID] {
            symbols.count > 1 ? symbols.sorted { $0.rawValue < $1.rawValue } : symbols
        }
        groups = groups.mapValues(ordered)

        // Preserve the existing precedence: available bodies precede
        // descriptor-only candidates, with ascending IDs within each cohort.
        var deferredGroups: [InternedString: [SymbolID]] = [:]
        for (symbol, descriptor) in importedStore.descriptors
            where inlineFunctionsBySymbol[symbol] == nil
        {
            deferredGroups[descriptor.name, default: []].append(symbol)
        }
        for (name, symbols) in deferredGroups {
            groups[name, default: []].append(contentsOf: ordered(symbols))
        }
        cachedInlineFunctionsByName = groups
        return groups
    }

    func bodylessCallees(of symbol: SymbolID) -> Set<SymbolID> {
        guard let body = (allFunctionsBySymbol[symbol] ?? inlineFunctionsBySymbol[symbol])?.body else {
            return []
        }
        var callees: Set<SymbolID> = []
        for instruction in body {
            guard case let .call(callee, _, _, _, _, _, _, _) = instruction,
                  let callee, callee != symbol,
                  bodylessInlineSymbols.contains(callee)
            else {
                continue
            }
            callees.insert(callee)
        }
        return callees
    }

    /// Ordering compares the frozen original bodies via
    /// `snapshotExpansionOrder`, so it never depends on dictionary
    /// enumeration order -- expansion appends expressions to the module
    /// arena, and enumeration order must not choose expression IDs.
    func pendingBodylessCallers(interner: StringInterner) -> [SymbolID] {
        originalBodies
            .filter { !bodylessCallees(of: $0.key).isEmpty }
            .sorted { Self.snapshotExpansionOrder($0.value, $1.value, interner: interner) }
            .map(\.key)
    }

    /// The frozen original bodies already reference interned names. A
    /// single value snapshot avoids locking the interner in every comparison.
    func snapshotOrderedBodies(interner: StringInterner) -> [KIRFunction] {
        let bodies = originalBodies.values
        guard bodies.count > 1 else { return Array(bodies) }
        let names = interner.snapshotValues()
        guard bodies.allSatisfy({ names.indices.contains(Int($0.name.rawValue)) }) else {
            // Keep the live interner's existing recovery semantics for a
            // malformed or not-yet-interned name ID.
            return bodies.sorted { Self.snapshotExpansionOrder($0, $1, interner: interner) }
        }
        return bodies.sorted {
            Self.snapshotExpansionOrder(
                $0, $1, lhsName: names[Int($0.name.rawValue)], rhsName: names[Int($1.name.rawValue)]
            )
        }
    }

    static func snapshotExpansionOrder(
        _ lhs: KIRFunction,
        _ rhs: KIRFunction,
        interner: StringInterner
    ) -> Bool {
        let lhsName = interner.resolve(lhs.name)
        let rhsName = interner.resolve(rhs.name)
        return snapshotExpansionOrder(lhs, rhs, lhsName: lhsName, rhsName: rhsName)
    }

    private static func snapshotExpansionOrder(
        _ lhs: KIRFunction, _ rhs: KIRFunction, lhsName: String, rhsName: String
    ) -> Bool {
        if lhsName != rhsName { return lhsName < rhsName }
        if lhs.params.count != rhs.params.count { return lhs.params.count < rhs.params.count }
        if let lhsRange = lhs.sourceRange, let rhsRange = rhs.sourceRange {
            if lhsRange.start.file.rawValue != rhsRange.start.file.rawValue {
                return lhsRange.start.file.rawValue < rhsRange.start.file.rawValue
            }
            if lhsRange.start.offset != rhsRange.start.offset {
                return lhsRange.start.offset < rhsRange.start.offset
            }
            if lhsRange.end.offset != rhsRange.end.offset {
                return lhsRange.end.offset < rhsRange.end.offset
            }
        } else if lhs.sourceRange != nil {
            return false
        } else if rhs.sourceRange != nil {
            return true
        }
        return lhs.symbol.rawValue < rhs.symbol.rawValue
    }

    /// Applies the same binding rule as `inlineTarget` (a known symbol binds
    /// to its own snapshot only; a symbol-unknown call takes the unique
    /// by-name candidate) without materializing a deferred body.
    ///
    /// A known symbol is only mandatory while the callee text still names
    /// that symbol's emitted identity -- the declared name or its external
    /// link name. Codegen binds `.call` by callee text, so a call whose
    /// callee was rewritten to a different name (e.g. a CallLowerer bridge
    /// rewrite that keeps the original symbol) no longer binds to the
    /// bodyless symbol: leaving it is correct, and only the name-based rule
    /// below can still mark it.
    func isMandatoryExpansionCall(
        callSymbol: SymbolID?,
        callee: InternedString,
        inlineFunctionsByName: [InternedString: [SymbolID]],
        interner: StringInterner,
        externalLinkName: (SymbolID) -> String?
    ) -> Bool {
        let hasKnownSymbol = callSymbol != nil
        let knownSymbolIsBodyless = callSymbol.map { bodylessInlineSymbols.contains($0) } ?? false
        let declaredName: InternedString? = if let callSymbol, knownSymbolIsBodyless {
            allFunctionsBySymbol[callSymbol]?.name
                ?? inlineFunctionsBySymbol[callSymbol]?.name
                ?? importedStore.descriptors[callSymbol]?.name
        } else {
            nil
        }
        let declaredNameExists = declaredName != nil
        let declaredNameMatches = callee == declaredName
        let externalNameMatches: Bool = if let callSymbol, declaredNameExists, !declaredNameMatches,
                                           let linkName = externalLinkName(callSymbol) {
            interner.intern(linkName) == callee
        } else {
            false
        }
        let candidates = inlineFunctionsByName[callee] ?? []
        return requireLeanResult(LeanParser.inlineMandatoryExpansion(
            hasKnownSymbol: hasKnownSymbol,
            knownSymbolIsBodyless: knownSymbolIsBodyless,
            declaredNameExists: declaredNameExists,
            declaredNameMatches: declaredNameMatches,
            externalNameMatches: externalNameMatches,
            candidateCount: candidates.count,
            uniqueCandidateIsBodyless: candidates.count == 1
                && bodylessInlineSymbols.contains(candidates[0])
        ))
    }

    func recursiveBodylessCallees(includingEmittedInlineFunctions: Bool = false) -> Set<SymbolID> {
        let graphSymbols = includingEmittedInlineFunctions
            ? bodylessInlineSymbols.union(inlineFunctionsBySymbol.keys)
            : bodylessInlineSymbols
        let symbols = graphSymbols.sorted { $0.rawValue < $1.rawValue }
        var positionsBySymbol: [SymbolID: Int] = [:]
        positionsBySymbol.reserveCapacity(symbols.count)
        for (position, symbol) in symbols.enumerated() {
            positionsBySymbol[symbol] = position
        }

        var adjacency: [[Int]] = []
        adjacency.reserveCapacity(symbols.count)
        for symbol in symbols {
            guard let body = (allFunctionsBySymbol[symbol] ?? inlineFunctionsBySymbol[symbol])?.body else {
                adjacency.append([])
                continue
            }
            var targets: Set<Int> = []
            for instruction in body {
                guard case let .call(callee, _, _, _, _, _, _, _) = instruction,
                      let callee, let position = positionsBySymbol[callee]
                else {
                    continue
                }
                targets.insert(position)
            }
            adjacency.append(targets.sorted())
        }

        let positions = requireLeanResult(LeanParser.inlineRecursiveCallees(in: adjacency))
        precondition(positions.count == Set(positions).count, "Lean inline recursion plan returned duplicate positions")
        return Set(positions.map { symbols[$0] })
    }

    func recordExpansion(of symbol: SymbolID, to function: KIRFunction) {
        if inlineFunctionsBySymbol[symbol] != nil {
            inlineFunctionsBySymbol[symbol] = function
        }
        if allFunctionsBySymbol[symbol] != nil {
            allFunctionsBySymbol[symbol] = function
        }
        calleeFactsCache[symbol] = nil
    }

    private var calleeFactsCache: [SymbolID: InlineCalleeFacts] = [:]

    func facts(for function: KIRFunction, sema: SemaModule?) -> InlineCalleeFacts {
        if let cached = calleeFactsCache[function.symbol] {
            return cached
        }
        let facts = InlineCalleeFacts(function: function, sema: sema)
        calleeFactsCache[function.symbol] = facts
        return facts
    }
}

struct InlineCalleeFacts {
    let reboundParamSymbols: Set<SymbolID>
    let bodyOwnsNonLocalReturn: Bool
    let inlineReturnCount: Int
    let hasReturnIfEqual: Bool
    let hasValueReturn: Bool
    let mergeSlotExprs: Set<KIRExprID>
    var lambdaParamSymbols: Set<SymbolID> = []
    var lambdaParamByCalleeName: [InternedString: SymbolID] = [:]
    var usesErasedLambdaABI = false
    let bodyLabelIDs: [Int32]

    init(function: KIRFunction, sema: SemaModule?) {
        let instructionFacts = requireLeanResult(LeanParser.inlineCalleeInstructionFacts(in: function))
        reboundParamSymbols = requireLeanResult(LeanParser.inlineReboundSymbols(in: function.body))
        bodyOwnsNonLocalReturn = instructionFacts.bodyOwnsNonLocalReturn
        inlineReturnCount = instructionFacts.inlineReturnCount
        hasReturnIfEqual = instructionFacts.hasReturnIfEqual
        hasValueReturn = instructionFacts.hasValueReturn
        mergeSlotExprs = instructionFacts.mergeSlotExprs
        bodyLabelIDs = function.body.compactMap { instruction in
            guard case let .label(id) = instruction else { return nil }
            return id
        }

        guard let sema else { return }
        for param in function.params {
            if case .functionType = sema.types.kind(of: param.type) {
                lambdaParamSymbols.insert(param.symbol)
                if let symbolInfo = sema.symbols.symbol(param.symbol) {
                    lambdaParamByCalleeName[symbolInfo.name] = param.symbol
                }
            }
        }
        usesErasedLambdaABI = !lambdaParamSymbols.isEmpty
            && sema.symbols.symbol(function.symbol)?.flags.contains(.importedLibrary) == true
    }
}
