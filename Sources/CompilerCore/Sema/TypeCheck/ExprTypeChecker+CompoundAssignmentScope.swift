extension ExprTypeChecker {
    struct CompoundAssignmentScopeProperty {
        let symbol: SemanticSymbol
        let receiverType: TypeID?
        let isMutable: Bool
        let usesImplicitReceiver: Bool
    }

    struct CompoundAssignmentScopeResolution {
        var property: CompoundAssignmentScopeProperty?
        var singleton: SemanticSymbol?
        let diagnostic: LeanParser.CompoundScopeDiagnostic
    }

    func resolveCompoundAssignmentScope(
        named name: InternedString, range: SourceRange, ctx: TypeInferenceContext
    ) -> CompoundAssignmentScopeResolution {
        let (implicitProperty, dslHiddenSymbols) = compoundAssignmentImplicitProperty(named: name, range: range, ctx: ctx)
        let hasReceiver = ctx.implicitReceiverType != nil
        // Keep one classification for the usual first-hit case, not a
        // dictionary for every symbol visited while walking scope tiers.
        var firstAdmitted: (
            id: SymbolID, kind: SymbolKind, owner: SymbolKind?, role: LeanParser.CompoundScopeRole
        )?
        let scopeIDs = ctx.cachedScopeLookup(name, matching: { candidateID in
            guard let candidate = ctx.cachedSymbol(candidateID) else { return false }
            let owner = compoundAssignmentOwner(of: candidate, ctx: ctx)
            let classification = LeanParser.compoundScopeCandidate(
                kind: candidate.kind, owner: owner, hasReceiver: hasReceiver, explicitlyImported: false
            )
            guard classification.role != .excluded else { return false }
            if firstAdmitted == nil {
                firstAdmitted = (candidateID, candidate.kind, owner, classification.role)
            }
            return true
        })

        var dslBlocked = !dslHiddenSymbols.isEmpty
        let dslVisibleIDs = scopeIDs.filter { id in
            if dslHiddenSymbols.contains(id) || ctx.isCandidateBlockedByDslMarker(id) {
                dslBlocked = true
                return false
            }
            return true
        }
        let (visibleIDs, _) = ctx.filterByVisibility(dslVisibleIDs)
        let candidates = visibleIDs.compactMap { ctx.cachedSymbol($0) }
        let imports = explicitlyImportedCompoundAssignmentProperties(named: name, ctx: ctx)
        let lexicalProperty = candidates.first { candidate in
            let owner = compoundAssignmentOwner(of: candidate, ctx: ctx)
            let explicitlyImported = imports.contains(candidate.id)
            // Filtering can expose a different first candidate. Explicit
            // imports can also turn a shadowing object property into a target.
            // Reuse only when the complete classification input still matches.
            if !explicitlyImported,
               let firstAdmitted,
               firstAdmitted.id == candidate.id,
               firstAdmitted.kind == candidate.kind,
               firstAdmitted.owner == owner
            {
                return firstAdmitted.role == .property
            }
            return LeanParser.compoundScopeCandidate(
                kind: candidate.kind, owner: owner, hasReceiver: hasReceiver, explicitlyImported: explicitlyImported
            ).role == .property
        }
        let singleton = candidates.first { $0.kind == .object }
        let decision = LeanParser.compoundScopeTarget(
            hasImplicit: implicitProperty != nil, hasProperty: lexicalProperty != nil,
            hasSingleton: singleton != nil, dslBlocked: dslBlocked,
            backingField: name == KnownCompilerNames(interner: ctx.interner).field
        )
        var resolution = CompoundAssignmentScopeResolution(diagnostic: decision.diagnostic)
        switch decision.kind {
        case .none:
            break
        case .implicitProperty:
            resolution.property = implicitProperty
        case .lexicalProperty:
            if let lexicalProperty {
                resolution.property = CompoundAssignmentScopeProperty(
                    symbol: lexicalProperty,
                    receiverType: nil,
                    isMutable: lexicalProperty.flags.contains(.mutable),
                    usesImplicitReceiver: false
                )
            }
        case .singleton:
            resolution.singleton = singleton
        }
        return resolution
    }

    private func compoundAssignmentImplicitProperty(
        named name: InternedString, range: SourceRange, ctx: TypeInferenceContext
    ) -> (CompoundAssignmentScopeProperty?, Set<SymbolID>) {
        let sema = ctx.sema
        let hiddenReceivers = ctx.dslHiddenImplicitReceiverTypes()
        var hiddenSymbols: Set<SymbolID> = []
        var nullableProperty: CompoundAssignmentScopeProperty?
        for receiverType in ctx.implicitReceiverMemberLookupTypes() {
            guard let member = driver.helpers.lookupMemberPropertyForWrite(
                named: name, receiverType: sema.types.makeNonNullable(receiverType), sema: sema
            ), let symbol = ctx.cachedSymbol(member.writeSymbol ?? member.symbol) else {
                continue
            }
            let property = CompoundAssignmentScopeProperty(
                symbol: symbol, receiverType: member.type, isMutable: member.writeSymbol != nil, usesImplicitReceiver: true
            )
            switch LeanParser.compoundScopeReceiverAction(
                blocked: hiddenReceivers.contains(receiverType),
                nullable: sema.types.nullability(of: receiverType) == .nullable,
                alreadyRemembered: nullableProperty != nil
            ) {
            case .skip:
                continue
            case .blocked:
                hiddenSymbols.insert(member.symbol)
                hiddenSymbols.insert(symbol.id)
            case .rememberNullable:
                nullableProperty = property
            case .select:
                return (property, hiddenSymbols)
            }
        }
        if nullableProperty != nil {
            sema.diagnostics.error(
                "KSWIFTK-SEMA-0026",
                "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                range: range
            )
        }
        return (nullableProperty, hiddenSymbols)
    }

    private func compoundAssignmentOwner(of candidate: SemanticSymbol, ctx: TypeInferenceContext) -> SymbolKind? {
        guard candidate.kind == .property,
              let parentID = ctx.sema.symbols.parentSymbol(for: candidate.id)
        else { return nil }
        return ctx.cachedSymbol(parentID)?.kind
    }

    private func explicitlyImportedCompoundAssignmentProperties(
        named name: InternedString, ctx: TypeInferenceContext
    ) -> Set<SymbolID> {
        var result: Set<SymbolID> = []
        for declaration in ctx.currentASTFile?.imports ?? []
        where LeanParser.compoundScopeMatchesExplicitImport(declaration, name: name) {
            for candidateID in ctx.sema.symbols.lookupAll(fqName: declaration.path) {
                guard let candidate = ctx.sema.symbols.symbol(candidateID) else { continue }
                if LeanParser.compoundScopeCandidate(
                    kind: candidate.kind, owner: compoundAssignmentOwner(of: candidate, ctx: ctx),
                    hasReceiver: false, explicitlyImported: true
                ).isObjectProperty {
                    result.insert(candidateID)
                }
            }
        }
        return result
    }
}
