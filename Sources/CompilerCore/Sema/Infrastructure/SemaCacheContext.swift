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
        let candidateDefaultOwnerSignatures: [FunctionSignature?]
        let candidateLowPriority: [Bool]
        let bindingDependencySymbols: [SymbolID]
        let bindingDependencyVersions: [Int?]
        let nominalDirectSupertypesVersion: UInt64
        let nominalLinkVersion: UInt64
        let nominalGenericMetadataVersion: UInt64
        let symbolGenericMetadataVersion: UInt64
        let typeSystemHasSymbolTable: Bool
        let calleeName: InternedString
        let argTypes: [TypeID]
        let argLabels: [InternedString?]
        let argIsSpread: [Bool]
        let argIsTrailingLambda: [Bool?]
        let argIsLambdaLiteral: [Bool]
        let argIsCallableReference: [Bool]
        let argBindsToLastParameter: [Bool]
        let isOperatorCall: Bool
        let primitiveDispatchReceiverAnchor: SymbolID?
        let isJvmClasspathStub: Bool
        let suppressesTypeParameterBounds: Bool
        let implicitSignedToUnsignedIntegerConversionEnabled: Bool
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

    private struct CallResolutionEntry {
        let result: ResolvedCall
        let reads: SymbolTable.OverloadReadDependencies
    }

    private var callResolutionCache: [CallResolutionKey: CallResolutionEntry] = [:]
    private weak var callResolutionModule: SemaModule?

    /// Raw symbol/type identifiers are local to a compilation (or its worker).
    /// Do not reuse entries after changing the originating module.
    func prepareCallResolution(in module: SemaModule) {
        guard callResolutionModule !== module else { return }
        callResolutionCache.removeAll(keepingCapacity: true)
        callResolutionModule = module
    }

    private func readsMatch(_ reads: SymbolTable.OverloadReadDependencies, in ctx: SemaModule) -> Bool {
        ctx.symbols.overloadReadsMatch(reads)
            && reads.bundledMemberFacts.allSatisfy { ctx.bundledIndex.contains($0.key) == $0.value }
    }

    func cachedCallResolution(for key: CallResolutionKey, ctx: SemaModule) -> ResolvedCall? {
        guard let entry = callResolutionCache[key] else { return nil }
        guard readsMatch(entry.reads, in: ctx) else {
            callResolutionCache[key] = nil
            return nil
        }
        return entry.result
    }

    /// Stores a resolution result in the cache.
    /// Results that contain a diagnostic are **not** cached because the diagnostic
    /// embeds source ranges from the specific call site.  Caching them would
    /// cause later call sites with the same key to receive diagnostics pointing
    /// at the wrong source location.
    func cacheCallResolution(
        _ result: ResolvedCall, for key: CallResolutionKey,
        reads: SymbolTable.OverloadReadDependencies, ctx: SemaModule
    ) {
        guard result.diagnostic == nil, readsMatch(reads, in: ctx) else { return }
        callResolutionCache[key] = CallResolutionEntry(result: result, reads: reads)
    }

    static func makeCallResolutionKey(
        candidates: [SymbolID],
        call: CallExpr,
        expectedType: TypeID?,
        implicitReceiverType: TypeID?,
        ctx: SemaModule,
        defaultArgumentOwners: [SymbolID: SymbolID] = [:]
    ) -> CallResolutionKey {
        // Resolution consumes the candidates in order. Do not collapse
        // differently ordered overload sets into one cache entry.
        let symbols = ctx.symbols, types = ctx.types
        let signatures = candidates.map { symbols.functionSignature(for: $0) }
        let ownerSignatures = candidates.map {
            defaultArgumentOwners[$0].flatMap { symbols.functionSignature(for: $0) }
        }
        let priority = candidates.map { candidate in
            symbols.annotations(for: candidate).contains {
                $0.annotationFQName == KnownCompilerAnnotation.lowPriorityInOverloadResolution.qualifiedName
            }
        }
        // Binding versions are already propagated down owner chains by
        // SymbolTable. Include signature parameter IDs even if not parented
        // to their declaration (e.g. header/imported or synthesized symbols),
        // because inference can read their annotations independently.
        let bindingDependencySymbols = candidates + candidates.compactMap { defaultArgumentOwners[$0] }
            + [call.primitiveDispatchReceiverAnchor].compactMap { $0 }
            + (signatures + ownerSignatures).compactMap { $0 }.flatMap {
                $0.typeParameterSymbols + $0.valueParameterSymbols + $0.contextParameterSymbols
            }
        let hasTypeParameters = signatures.contains { $0?.typeParameterSymbols.isEmpty == false }
        let isJvmClasspathStub = hasTypeParameters && ctx.jvmClasspathStubFiles.contains(call.range.start.file)
        let suppressesTypeParameterBounds = hasTypeParameters && !isJvmClasspathStub
            && ctx.diagnostics.isSuppressed(code: "KSWIFTK-SEMA-BOUND", range: call.range)
        return CallResolutionKey(
            candidates: candidates,
            candidateSignatures: signatures,
            candidateDefaultOwners: candidates.map { defaultArgumentOwners[$0] },
            candidateDefaultOwnerSignatures: ownerSignatures,
            candidateLowPriority: priority,
            bindingDependencySymbols: bindingDependencySymbols,
            bindingDependencyVersions: symbols.overloadBindingVersions(for: bindingDependencySymbols),
            nominalDirectSupertypesVersion: types.nominalDirectSupertypesVersion,
            nominalLinkVersion: symbols.nominalLinkMutationVersion,
            nominalGenericMetadataVersion: types.nominalGenericMetadataVersion,
            symbolGenericMetadataVersion: symbols.genericMetadataMutationVersion,
            typeSystemHasSymbolTable: types.symbolTable != nil,
            calleeName: call.calleeName,
            argTypes: call.args.map(\.type),
            argLabels: call.args.map(\.label),
            argIsSpread: call.args.map(\.isSpread),
            argIsTrailingLambda: call.args.map(\.isTrailingLambda),
            argIsLambdaLiteral: call.args.map(\.isLambdaLiteral),
            argIsCallableReference: call.args.map(\.isCallableReference),
            argBindsToLastParameter: call.args.map(\.bindsToLastParameter),
            isOperatorCall: call.isOperatorCall,
            primitiveDispatchReceiverAnchor: call.primitiveDispatchReceiverAnchor,
            isJvmClasspathStub: isJvmClasspathStub,
            suppressesTypeParameterBounds: suppressesTypeParameterBounds,
            implicitSignedToUnsignedIntegerConversionEnabled: ctx.implicitSignedToUnsignedIntegerConversionEnabled,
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
