final class SemaCacheContext {
    private struct ScopeLookupDependency {
        let scope: BaseScope
        let version: UInt64
    }

    private struct ScopeLookupEntry {
        let symbols: [SymbolID]
        // Retain the scopes themselves to prevent reuse of their identities.
        let dependencies: [ScopeLookupDependency]
    }

    private var scopeCache: [ObjectIdentifier: [InternedString: ScopeLookupEntry]] = [:]

    func lookupInScope(_ name: InternedString, scope: Scope) -> [SymbolID] {
        let scopeKey = ObjectIdentifier(scope)
        if let cached = scopeCache[scopeKey]?[name],
           cached.dependencies.allSatisfy({ $0.scope.localLookupVersion == $0.version })
        {
            scopeHits += 1
            return cached.symbols
        }
        scopeMisses += 1
        scopeCache[scopeKey]?[name] = nil
        let result = scope.lookup(name)

        // Cache only the local lookup prefix actually traversed. An empty
        // child is just as much a dependency as its winning ancestor: a
        // later insertion can shadow the cached answer. Dynamic scopes must
        // retain their deferred lookups' own dependency validation on every
        // query, including misses.
        var dependencies: [ScopeLookupDependency] = []
        var current: Scope? = scope
        while let candidate = current {
            guard let localScope = candidate as? BaseScope,
                  let candidates = localScope.cacheableLocalCandidates(for: name)
            else { return result }
            dependencies.append(ScopeLookupDependency(scope: localScope, version: localScope.localLookupVersion))
            if !candidates.isEmpty { break }
            current = localScope.parent
        }
        scopeCache[scopeKey, default: [:]][name] = ScopeLookupEntry(symbols: result, dependencies: dependencies)
        return result
    }

    /// Scope contents can grow while type checking local declarations.
    /// Explicit invalidation also releases retained scope objects.
    func invalidateScopeLookups() {
        scopeCache.removeAll(keepingCapacity: true)
    }

    // SymbolTable.symbol already indexes the authoritative table directly.
    // Retaining a copied record (or a missing ID) would hide later flag,
    // visibility, declaration-site and late-definition changes.
    func symbol(_ id: SymbolID, in table: SymbolTable) -> SemanticSymbol? {
        table.symbol(id)
    }

    /// Cache key for ``OverloadResolver.resolveCall``.
    ///
    /// Includes the current ``FunctionSignature`` of each candidate so that
    /// mutations to signatures during type checking (e.g. when a function's
    /// return type is inferred from its body) cause a cache miss rather than
    /// returning stale results.
    struct CallResolutionKey: Hashable, CustomStringConvertible {
        let candidates: [SymbolID]
        let candidateSignatures: [FunctionSignature?]
        let candidateDefaultOwners: [SymbolID?]
        let calleeName: InternedString
        let argTypes: [TypeID]
        let argLabels: [InternedString?]
        let argIsSpread: [Bool]
        let argIsTrailingLambda: [Bool?]
        let signedIntegerLiterals: [Int64?]
        let unsignedIntegerLiterals: [UInt64?]
        let explicitTypeArgs: [TypeID]
        let expectedType: TypeID?
        let elvisLhsExpectedTypeHint: Bool
        let elvisRhsCallResultTypeHint: TypeID?
        let implicitReceiverType: TypeID?
        let dispatchReceiverTypes: [TypeID]
        let boundObjectDispatchReceiverCandidates: Set<SymbolID>

        var description: String {
            return "\(calleeName):\(candidates.count)"
        }
    }

    private var callResolutionCache: [CallResolutionKey: ResolvedCall] = [:]

    func cachedCallResolution(for key: CallResolutionKey) -> ResolvedCall? {
        callResolutionCache[key]
    }

    /// Stores a resolution result in the cache.
    /// Results that contain a diagnostic are **not** cached because the diagnostic
    /// embeds source ranges from the specific call site.  Caching them would
    /// cause later call sites with the same key to receive diagnostics pointing
    /// at the wrong source location.
    func cacheCallResolution(_ result: ResolvedCall, for key: CallResolutionKey) {
        guard result.diagnostic == nil else { return }
        callResolutionCache[key] = result
    }

    static func makeCallResolutionKey(
        candidates: [SymbolID],
        call: CallExpr,
        expectedType: TypeID?,
        implicitReceiverType: TypeID?,
        symbols: SymbolTable,
        defaultArgumentOwners: [SymbolID: SymbolID] = [:]
    ) -> CallResolutionKey {
        let sorted = candidates.sorted(by: { $0.rawValue < $1.rawValue })
        return CallResolutionKey(
            candidates: sorted,
            candidateSignatures: sorted.map { symbols.functionSignature(for: $0) },
            candidateDefaultOwners: sorted.map { defaultArgumentOwners[$0] },
            calleeName: call.calleeName,
            argTypes: call.args.map(\.type),
            argLabels: call.args.map(\.label),
            argIsSpread: call.args.map(\.isSpread),
            argIsTrailingLambda: call.args.map(\.isTrailingLambda),
            signedIntegerLiterals: call.args.map(\.signedIntegerLiteral),
            unsignedIntegerLiterals: call.args.map(\.unsignedIntegerLiteral),
            explicitTypeArgs: call.explicitTypeArgs,
            expectedType: expectedType,
            elvisLhsExpectedTypeHint: call.elvisLhsExpectedTypeHint,
            elvisRhsCallResultTypeHint: call.elvisRhsCallResultTypeHint,
            implicitReceiverType: implicitReceiverType,
            dispatchReceiverTypes: call.dispatchReceiverTypes,
            boundObjectDispatchReceiverCandidates: call.boundObjectDispatchReceiverCandidates
        )
    }

    private(set) var scopeHits: Int = 0
    private(set) var scopeMisses: Int = 0
    private(set) var callResolutionHits: Int = 0
    private(set) var callResolutionMisses: Int = 0

    func recordCallResolutionHit() {
        callResolutionHits += 1
    }

    func recordCallResolutionMiss() {
        callResolutionMisses += 1
    }
}
