extension CallTypeChecker {
    /// Natural sorting, eager selector sorting, and Sequence comparator/selector sorting have library declarations. Keep the
    /// old inference path only where the declarations are unavailable, not
    /// when an argument is invalid or a nearer extension has a different
    /// signature.
    func prefersDeclaredSort(
        named calleeName: InternedString,
        receiverID: ExprID,
        receiverType: TypeID,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> Bool {
        let sema = ctx.sema
        let knownNames = KnownCompilerNames(interner: ctx.interner)
        if calleeName == knownNames.sortBy || calleeName == knownNames.sortByDescending {
            if case .superRef = ctx.ast.arena.expr(receiverID) { return false }
            guard isNominalMutableListForSelectorSort(
                receiverType, sema: sema, interner: ctx.interner, knownNames: knownNames
            ) else { return false }
            let candidates = collectExtensionCallCandidates(
                named: calleeName, memberLookupType: receiverType, isSuperCall: false,
                supertypeSymbols: [], ctx: ctx, locals: locals,
                sema: sema, interner: ctx.interner
            )
            return ctx.filterByVisibility(candidates).visible.contains {
                sema.symbols.isSourceBackedSymbol($0)
                    && !sema.symbols.isSyntheticStubSymbol($0)
                    && !isHiddenByDeprecationOrVersionAnnotation($0, symbols: sema.symbols)
            }
        }
        let isComparatorSort = calleeName == knownNames.sortedWith
        let isSelectorSort = calleeName == knownNames.sortedBy || calleeName == knownNames.sortedByDescending
        guard isComparatorSort || isSelectorSort || calleeName == knownNames.sorted || calleeName == knownNames.sortedDescending else {
            return false
        }
        if case .superRef = ctx.ast.arena.expr(receiverID) { return false }
        let classification = ReceiverClassifier(sema: sema, interner: ctx.interner).classify(
            receiverID: receiverID, receiverType: receiverType, ast: ctx.ast
        )
        guard !classification.isArrayReceiver else { return false }
        let isEagerSelectorSort = calleeName == knownNames.sortedBy && !classification.isSequenceReceiver
        if isComparatorSort || (isSelectorSort && classification.isSequenceReceiver) {
            guard classification.isSequenceReceiver else { return false }
        } else if isEagerSelectorSort {
            guard classification.isIterableReceiver || classification.isCollectionReceiver else { return false }
        } else if isSelectorSort {
            // Eager sortedByDescending has not migrated through this admission.
            return false
        } else {
            guard classification.isSequenceReceiver || classification.isIterableReceiver || classification.isCollectionReceiver else { return false }
        }
        let candidates = collectExtensionCallCandidates(
            named: calleeName, memberLookupType: receiverType, isSuperCall: false,
            supertypeSymbols: [], ctx: ctx, locals: locals,
            sema: sema, interner: ctx.interner
        )
        return ctx.filterByVisibility(candidates).visible.contains {
            sema.symbols.isSourceBackedSymbol($0)
                && (!isEagerSelectorSort || !sema.symbols.isSyntheticStubSymbol($0))
                && !isHiddenByDeprecationOrVersionAnnotation($0, symbols: sema.symbols)
        }
    }

    /// The caller supplies its already-visible candidate tier. Do not turn
    /// "there is a source declaration somewhere" into permission to bypass
    /// either scope lookup or legacy recovery for incomplete overloads.
    func collectionDeclarationPrecedesFallback(
        candidates: [SymbolID],
        request: MemberCallInferenceRequest,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        includesNominalListMembers: Bool = false
    ) -> Bool {
        // Imported stdlib metadata can report even serialized synthetic
        // records as source-backed. Preserve the current classification at
        // both entry points until their provenance can be distinguished.
        guard candidates.contains(where: { request.sema.symbols.isSourceBackedSymbol($0) }) else {
            return false
        }
        if (request.calleeName == request.knownNames.sortBy
            || request.calleeName == request.knownNames.sortByDescending),
           isNominalMutableListForSelectorSort(
               lookupReceiverType, sema: request.sema,
               interner: request.interner, knownNames: request.knownNames
           ),
           candidates.contains(where: {
               request.sema.symbols.isSourceBackedSymbol($0)
                   && !request.sema.symbols.isSyntheticStubSymbol($0)
           })
        {
            return true
        }
        let hasTrailingLambdaArg = request.args.last.map {
            request.ast.arena.expr($0.expr)?.isLambdaOrCallableRef ?? false
        } ?? false
        let memberNameText = request.interner.resolve(request.calleeName)
        let isMutableMapIteratorSource = memberNameText == "iterator"
            && ReceiverClassifier(sema: request.sema, interner: request.interner).isMutableMapType(memberLookupType)
        let isUniqueIteratorSource = memberNameText == "iterator" && candidates.count == 1
        let isListSourceBackedMember: Bool = {
            guard includesNominalListMembers, ["get", "indexOf", "lastIndexOf"].contains(memberNameText),
                  let listOwner = request.sema.symbols.lookupNominal(fqName: request.knownNames.kotlinCollectionsListFQName)
            else { return false }
            return driver.helpers.allNominalSymbols(of: memberLookupType, types: request.sema.types, symbols: request.sema.symbols).contains {
                request.sema.types.isNominalSubtypeSymbol($0, of: listOwner)
            }
        }()
        let isArrayReceiver = isArrayLikeReceiver(
            receiverID: request.receiverID, sema: request.sema, interner: request.interner
        )
        let isArraySourceBackedMember = isArrayReceiver && !collectArraySourceBackedCandidates(
            named: request.calleeName, receiverType: memberLookupType, ctx: request.ctx,
            sema: request.sema, interner: request.interner
        ).isEmpty
        if isArraySourceBackedMember { return true }

        // A selector-taking sort must use candidate applicability, including
        // argument labels and user extension scope, rather than the HOF's
        // positional binding to the first bundled declaration.
        if request.calleeName == request.knownNames.sortedBy,
           candidates.contains(where: {
               request.sema.symbols.isSourceBackedSymbol($0)
                   && !request.sema.symbols.isSyntheticStubSymbol($0)
           }) {
            let classification = ReceiverClassifier(sema: request.sema, interner: request.interner).classify(
                receiverID: request.receiverID, receiverType: lookupReceiverType, ast: request.ast
            )
            if !classification.isSequenceReceiver, !classification.isArrayReceiver,
               classification.isIterableReceiver || classification.isCollectionReceiver {
                return true
            }
        }

        let isCollectionMigrationName = request.knownNames.sourceBackedCollectionMemberNames.contains(request.calleeName)
        // Transform overloads still need the legacy HOF path until the normal
        // solver can retain the callback's result element type.
        if isCollectionMigrationName && hasTrailingLambdaArg { return false }

        let isArrayJoinToString = isArrayReceiver && memberNameText == "joinToString"
        return isCollectionMigrationName
            || (request.calleeName == request.knownNames.zip
                && isSequenceLikeType(lookupReceiverType, sema: request.sema, interner: request.interner))
            || (request.knownNames.sourceBackedTrailingLambdaMemberNames.contains(request.calleeName)
                && !isArrayJoinToString)
            || isMutableMapIteratorSource
            || isUniqueIteratorSource
            || isListSourceBackedMember
    }

    private func isNominalMutableListForSelectorSort(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        knownNames: KnownCompilerNames
    ) -> Bool {
        guard let owner = sema.symbols.lookupNominal(fqName: knownNames.kotlinCollectionsMutableListFQName) else {
            return false
        }
        return driver.helpers.allNominalSymbols(
            of: receiverType, types: sema.types, symbols: sema.symbols, interner: interner
        ).contains { sema.types.isNominalSubtypeSymbol($0, of: owner) }
    }
}
