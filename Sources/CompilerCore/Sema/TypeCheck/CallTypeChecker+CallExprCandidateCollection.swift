// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    private func isOrdinaryImplicitMember(_ candidate: SymbolID, ctx: TypeInferenceContext) -> Bool {
        let sema = ctx.sema
        guard let symbol = sema.symbols.symbol(candidate) else { return false }
        // Package extensions can be included in the primitive member probe,
        // especially after metadata restores a semantic parent. They remain
        // scope-tier extensions rather than members that shadow the scope.
        if symbol.flags.contains(.compilerDefinedMember) { return true }
        guard !isScopeExtensionCandidate(candidate, ctx: ctx) else { return false }
        return !symbol.flags.contains(.synthetic) || sema.symbols.isSourceBackedSymbol(candidate)
    }
    func collectCallExprCandidates(
        _ id: ExprID,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: LocalBindings,
        explicitTypeArgs: [TypeID],
        calleeName: InternedString?,
        calleePath: [InternedString]?,
        candidates: inout [SymbolID],
        constructorTypeAlias: inout SymbolID?,
        typeAliasConstructor: inout TypeAliasConstructorContext?,
        implicitReceiverScopeCandidates: inout [SymbolID],
        callImplicitReceiverType: inout TypeID?,
        memberExtensionReceiverMarks: inout [SymbolID: SymbolID],
        mergedImplicitReceiverMembers: inout [SymbolID],
        callInvisible: inout [SemanticSymbol],
        knownApplicableImplicitMembers: inout Set<SymbolID>,
        typeNameCompanionInvokeCandidates: inout Set<SymbolID>,
        typeNameCompanionInvokeReceiverType: inout TypeID?,
        preferredInheritedNestedConstructors: inout Set<SymbolID>,
        outerNestedConstructorFallbacks: inout Set<SymbolID>
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        if let target = ctx.annotationConstructionTarget,
           target.call == id,
           let annotationClass = sema.symbols.symbol(target.annotationClass),
           annotationClass.kind == .annotationClass {
            let constructorName = interner.intern("<init>")
            let constructors = sema.symbols.lookupAll(fqName: annotationClass.fqName + [constructorName]).filter {
                sema.symbols.parentSymbol(for: $0) == target.annotationClass
            }
            let (visible, invisible) = ctx.filterByVisibility(constructors)
            candidates.append(contentsOf: visible)
            callInvisible.append(contentsOf: invisible)
            return nil
        }

        if let calleeName {
            let scopeSelection = scopeCallCandidatesAfterInapplicableMembers(
                named: calleeName, args: args, range: range,
                explicitTypeArgs: explicitTypeArgs, ctx: ctx, locals: locals
            )
            knownApplicableImplicitMembers = scopeSelection.knownApplicableMembers
            let allCallCandidates = scopeSelection.candidates.filter { candidate in
                guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                return symbol.kind == .function || symbol.kind == .constructor
            }
            // A nearer implicit receiver carrying a DslMarker annotation hides
            // farther receivers marked with the same annotation. Scope
            // candidates must not bind to those hidden receivers.
            let tower = ctx.implicitReceiverLookupTower()
            let matchingReceiverEntries = tower.entries.filter { entry in
                !tower.hiddenReceiverTypes.contains(entry.type)
                    && allCallCandidates.contains { candidate in
                        callCandidateDeclaredReceiver(
                            candidate, matchesTowerEntryType: entry.type, ctx: ctx
                        )
                    }
            }
            // A nullable nearer entry can supply the call only when it does
            // not make the call unsafe; otherwise the declared receiver must
            // come from a farther compatible tower entry, so a nullable
            // `with` receiver cannot shadow a valid outer receiver
            // (KUU-4501). Keep the lenient first match when nothing is
            // compatible so resolution still points at the unsafe receiver
            // for diagnostics.
            let matchingReceiverEntry = matchingReceiverEntries.first { entry in
                allCallCandidates.contains { candidate in
                    !isUnsafeNullableImplicitReceiverCall(
                        candidate,
                        supplyingReceiverType: entry.type,
                        argCount: args.count,
                        sema: sema,
                        interner: interner
                    )
                }
            } ?? matchingReceiverEntries.first
            if let matchingReceiverEntry {
                callImplicitReceiverType = matchingReceiverEntry.type
            } else if let companion = allCallCandidates.compactMap({
                ctx.inheritedCompanionReceiver(for: $0)
            }).first {
                callImplicitReceiverType = sema.types.make(.classType(ClassType(
                    classSymbol: companion,
                    args: [],
                    nullability: .nonNull
                )))
            }
            func isScopeCandidateDslBlocked(_ candidate: SymbolID) -> Bool {
                ctx.isCandidateBlockedByDslMarker(candidate)
                    || isCallCandidateBlockedByDslHiddenReceivers(
                        candidate,
                        tower: tower,
                        ctx: ctx
                    )
            }
            let dslBlockedCandidates = allCallCandidates.filter(isScopeCandidateDslBlocked)
            let dslFiltered = allCallCandidates.filter { !isScopeCandidateDslBlocked($0) }
            let (vis, invis) = ctx.filterByVisibility(
                dslFiltered,
                protectedAccessReceiverType: callImplicitReceiverType,
                usageRange: range
            )
            candidates = vis
            implicitReceiverScopeCandidates = vis
            callInvisible = invis
            if candidates.isEmpty, !invis.isEmpty {
                // A scope tier that only offers inaccessible declarations must
                // not stop the call tower — keep looking in outer tiers so a
                // bundled-internal `maxOf` cannot hide `kotlin.math.maxOf`.
                // Receiver-bearing package extensions join the retry only
                // when an implicit receiver can supply the declared receiver,
                // mirroring the matching the innermost tier applies above:
                // kotlinx-coroutines' `FlowCollector<R>.combineInternal` in
                // `flow.internal` must not stay hidden behind the bundled
                // stdlib's internal `flow.combineInternal` (KUU-4262).
                let blocked = Set(allCallCandidates).union(invis.map(\.id))
                let outerTierCandidates = ctx.scope.lookup(calleeName, matching: { candidate in
                    guard !blocked.contains(candidate),
                          let symbol = ctx.cachedSymbol(candidate),
                          symbol.kind == .function || symbol.kind == .constructor
                    else { return false }
                    if sema.symbols.functionSignature(for: candidate)?.receiverType == nil {
                        return true
                    }
                    guard isScopeExtensionCandidate(candidate, ctx: ctx) else { return false }
                    return tower.entries.contains { entry in
                        callCandidateDeclaredReceiver(
                            candidate, matchesTowerEntryType: entry.type, ctx: ctx
                        )
                    }
                }).filter {
                    !ctx.isCandidateBlockedByDslMarker($0)
                        && !isCallCandidateBlockedByDslHiddenReceivers(
                            $0,
                            tower: tower,
                            ctx: ctx
                        )
                }
                let outerVisible = ctx.filterByVisibility(outerTierCandidates).visible
                if !outerVisible.isEmpty {
                    candidates = outerVisible
                    implicitReceiverScopeCandidates = outerVisible
                    callInvisible = []
                }
            }
            func ordinaryMembers(of receiverType: TypeID) -> [SymbolID] {
                var members = driver.helpers.collectMemberFunctionCandidates(
                    named: calleeName, receiverType: receiverType, sema: sema, interner: interner
                )
                if members.isEmpty {
                    members = collectWorkerMemberCandidates(
                        named: calleeName, receiverType: receiverType, sema: sema, interner: interner
                    )
                }
                return members.filter {
                    !scopeSelection.excludedMembers.contains($0)
                        && isOrdinaryImplicitMember($0, ctx: ctx)
                }
            }

            if locals[calleeName] == nil,
               let receiverType = ctx.implicitReceiverType
            {
                let sourceMembers = ordinaryMembers(of: receiverType)
                let visibleMembers = ctx.filterByVisibility(sourceMembers).visible
                if !visibleMembers.isEmpty {
                    let scopeProvidedNoCandidates = candidates.isEmpty
                    var regularMembers: [SymbolID] = []
                    var memberExtensionCandidates: [(symbol: SymbolID, receiverType: TypeID)] = []
                    for candidate in visibleMembers {
                        guard let signature = sema.symbols.functionSignature(for: candidate),
                              sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil,
                              signature.receiverType != nil,
                              let picked = ctx.implicitReceiverMemberLookupEntries().first(where: { entry in
                                  callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: entry.type, ctx: ctx)
                              })
                        else {
                            regularMembers.append(candidate)
                            continue
                        }
                        memberExtensionCandidates.append((candidate, picked.type))
                        if let pickedSymbol = picked.symbol {
                            memberExtensionReceiverMarks[candidate] = pickedSymbol
                        }
                    }
                    if !regularMembers.isEmpty {
                        candidates = regularMembers
                        // The scope-derived receiver pick belongs to whichever
                        // tower entry supplied the scope candidates; once the
                        // innermost receiver's own members win, the dispatch
                        // receiver is that receiver — not an outer entry whose
                        // same-named extension merely survived scope lookup
                        // (KUU-4093).
                        callImplicitReceiverType = receiverType
                        if scopeProvidedNoCandidates {
                            mergedImplicitReceiverMembers = regularMembers
                        }
                    } else if let extensionReceiverType = memberExtensionCandidates.first?.receiverType {
                        candidates = memberExtensionCandidates
                            .filter { $0.receiverType == extensionReceiverType }
                            .map(\.symbol)
                        callImplicitReceiverType = extensionReceiverType
                    }
                }
            }
            // Kotlin's implicit receiver tower resolves member scopes
            // innermost-first: a nearer receiver's member shadows the
            // same-named members the scope chain surfaced from a farther
            // receiver — the enclosing class's member scope is itself a
            // tower level, not a lexical tier ahead of it. When the scope
            // result only offers members of farther tower entries, probe
            // the nearer entries and let the closest level supplying an
            // applicable `calleeName` win.
            if locals[calleeName] == nil,
               ctx.implicitReceiverType != nil,
               !candidates.isEmpty,
               candidates == implicitReceiverScopeCandidates
            {
                let towerEntries = ctx.implicitReceiverMemberLookupEntries()
                func towerLevelIndex(of candidate: SymbolID) -> Int? {
                    guard let owner = sema.symbols.memberExtensionOwnerSymbol(for: candidate)
                        ?? sema.symbols.parentSymbol(for: candidate)
                    else { return nil }
                    return towerEntries.firstIndex { entry in
                        driver.helpers.allNominalSymbols(
                            of: entry.type,
                            types: sema.types,
                            symbols: sema.symbols,
                            interner: interner
                        ).contains { nominal in
                            nominal == owner
                                || sema.types.isNominalSubtypeSymbol(nominal, of: owner)
                        }
                    }
                }
                let scopeOwnerLevels = candidates.compactMap(towerLevelIndex)
                if scopeOwnerLevels.count == candidates.count,
                   let nearestScopeLevel = scopeOwnerLevels.min()
                {
                    var membersAtLevel: [[SymbolID]] = []
                    for entry in towerEntries {
                        membersAtLevel.append(ordinaryMembers(of: entry.type))
                    }
                    for levelIndex in 0..<nearestScopeLevel {
                        var levelCandidates: [SymbolID] = membersAtLevel[levelIndex]
                            .filter { sema.symbols.memberExtensionOwnerSymbol(for: $0) == nil }
                        var levelReceiverMarks: [SymbolID: SymbolID] = [:]
                        for ownerMembers in membersAtLevel {
                            for candidate in ownerMembers {
                                guard sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil,
                                      sema.symbols.functionSignature(for: candidate)?.receiverType != nil,
                                      let pickedIndex = towerEntries.firstIndex(where: { entry in
                                          callCandidateDeclaredReceiver(
                                              candidate, matchesTowerEntryType: entry.type, ctx: ctx
                                          )
                                      }),
                                      pickedIndex == levelIndex
                                else { continue }
                                levelCandidates.append(candidate)
                                if let pickedSymbol = towerEntries[pickedIndex].symbol {
                                    levelReceiverMarks[candidate] = pickedSymbol
                                }
                            }
                        }
                        let visibleLevel = ctx.filterByVisibility(levelCandidates).visible
                        let applicableLevel = contextApplicableCallCandidates(
                            visibleLevel, ctx: ctx
                        )
                        guard !applicableLevel.isEmpty else { continue }
                        candidates = applicableLevel
                        callImplicitReceiverType = towerEntries[levelIndex].type
                        for (candidate, symbol) in levelReceiverMarks {
                            memberExtensionReceiverMarks[candidate] = symbol
                        }
                        break
                    }
                }
            }
            let candidatesAreSourceCompanionMembers = !candidates.isEmpty && candidates.allSatisfy { candidate in
                guard let companion = sema.symbols.parentSymbol(for: candidate),
                      let owner = sema.symbols.parentSymbol(for: companion)
                else {
                    return false
                }
                return sema.symbols.companionObjectSymbol(for: owner) == companion
            }
            if (candidates.isEmpty || candidatesAreSourceCompanionMembers), locals[calleeName] == nil {
                for receiver in ctx.implicitReceiverMemberLookupEntries() {
                    guard let receiverSymbol = receiver.symbol,
                          let owner = sema.symbols.parentSymbol(for: receiverSymbol),
                          sema.symbols.companionBlockObjectSymbol(
                            for: owner,
                            interner: interner
                          ) == receiverSymbol
                    else {
                        continue
                    }
                    let blockMembers = driver.helpers.collectMemberFunctionCandidates(
                        named: calleeName,
                        receiverType: receiver.type,
                        sema: sema,
                        interner: interner
                    ).filter { !scopeSelection.excludedMembers.contains($0) }
                    let visibleBlockMembers = ctx.filterByVisibility(blockMembers).visible
                    guard !visibleBlockMembers.isEmpty else { continue }
                    candidates = visibleBlockMembers
                    callImplicitReceiverType = receiver.type
                    mergedImplicitReceiverMembers = visibleBlockMembers
                    break
                }
            }
            // The scope lookup keeps extensions with incompatible receivers
            // for diagnostics. They are not a viable tower level and must not
            // prevent an ordinary lexical outer member from being considered.
            let scopeHasOnlyIncompatibleExtensionReceivers =
                !candidates.isEmpty && candidates == implicitReceiverScopeCandidates
                && candidates.allSatisfy { candidate in
                    isScopeExtensionCandidate(candidate, ctx: ctx)
                        && !tower.entries.contains { entry in
                            callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: entry.type, ctx: ctx)
                        }
                }
            if (candidates.isEmpty || scopeHasOnlyIncompatibleExtensionReceivers),
               locals[calleeName] == nil,
               let activeReceiverType = ctx.implicitReceiverType,
               driver.helpers.collectMemberFunctionCandidates(
                   named: calleeName,
                   receiverType: sema.types.makeNonNullable(activeReceiverType),
                   sema: sema,
                   interner: interner
               ).isEmpty
            {
                // The scope chain can contain an enclosing class's private
                // method, but an anonymous object's symbol is not itself a
                // member of that class for visibility checks. Resolve the
                // method against the lexical receiver that owns it.
                for lexicalReceiverType in ctx.outerReceiverTypes.reversed().map(\.type) {
                    if scopeHasOnlyIncompatibleExtensionReceivers,
                       tower.hiddenReceiverTypes.contains(lexicalReceiverType)
                    {
                        continue
                    }
                    let outerType = sema.types.makeNonNullable(lexicalReceiverType)
                    let outerClassSymbol: SymbolID? = if let nominal = driver.helpers.nominalSymbol(
                        of: outerType,
                        types: sema.types
                    ) {
                        nominal
                    } else if case .primitive = sema.types.kind(of: outerType) {
                        // Primitive TypeIDs carry ordinary members on their
                        // nominal compiler class anchors, not classType IDs.
                        driver.helpers.allNominalSymbols(
                            of: outerType, types: sema.types, symbols: sema.symbols, interner: interner
                        ).first
                    } else {
                        nil
                    }
                    guard let outerClassSymbol else { continue }
                    let outerCandidates = driver.helpers.collectMemberFunctionCandidates(
                        named: calleeName,
                        receiverType: outerType,
                        sema: sema,
                        interner: interner
                    )
                    let outerContext = ctx.copying(enclosingClassSymbol: outerClassSymbol)
                    let visibleOuterCandidates = outerContext.filterByVisibility(
                        outerCandidates.filter { !scopeSelection.excludedMembers.contains($0) }
                    ).visible
                    guard !visibleOuterCandidates.isEmpty else {
                        continue
                    }
                    if scopeHasOnlyIncompatibleExtensionReceivers {
                        let regular = visibleOuterCandidates.filter { candidate in
                            sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
                                && isOrdinaryImplicitMember(candidate, ctx: ctx)
                                && !ctx.isCandidateBlockedByDslMarker(candidate)
                                && !isUnsafeNullableImplicitReceiverCall(
                                    candidate, supplyingReceiverType: lexicalReceiverType,
                                    argCount: args.count, sema: sema, interner: interner
                                )
                        }
                        guard !regular.isEmpty,
                              closedMemberInputApplicability(
                                  regular, args: args, range: range, explicitTypeArgs: explicitTypeArgs,
                                  receiverType: lexicalReceiverType, name: calleeName, ctx: ctx, locals: locals
                              ) != .inapplicable
                        else { continue }
                        candidates = regular
                        callImplicitReceiverType = lexicalReceiverType
                        callInvisible = []
                        break
                    }
                    var memberExtensionCandidates: [(symbol: SymbolID, receiverType: TypeID)] = []
                    var regularCandidates: [SymbolID] = []
                    for candidate in visibleOuterCandidates {
                        guard sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil else {
                            regularCandidates.append(candidate)
                            continue
                        }
                        guard let signature = sema.symbols.functionSignature(for: candidate),
                              signature.receiverType != nil,
                              let picked = ctx.implicitReceiverMemberLookupEntries().first(where: { entry in
                                  callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: entry.type, ctx: ctx)
                              })
                        else { continue }
                        memberExtensionCandidates.append((candidate, picked.type))
                        if let pickedSymbol = picked.symbol {
                            memberExtensionReceiverMarks[candidate] = pickedSymbol
                        }
                    }
                    if !regularCandidates.isEmpty {
                        candidates = regularCandidates
                        callImplicitReceiverType = outerType
                    } else if let extensionReceiverType = memberExtensionCandidates.first?.receiverType {
                        candidates = memberExtensionCandidates
                            .filter { $0.receiverType == extensionReceiverType }
                            .map(\.symbol)
                        callImplicitReceiverType = extensionReceiverType
                    }
                    guard !candidates.isEmpty else {
                        continue
                    }
                    callInvisible = []
                    break
                }
            }
            if calleeName == knownNames.toList,
               let implicitReceiverType = ctx.implicitReceiverType
            {
                candidates = preferCollectionToListCandidates(
                    candidates,
                    receiverType: implicitReceiverType,
                    sema: sema,
                    interner: interner
                )
            }
            if candidates.isEmpty, !dslBlockedCandidates.isEmpty {
                return reportHiddenImplicitDslCall(id, name: calleeName, range: range, ctx: ctx)
            }
            var resolvedFromLocalShadow = false
            var localFunctionCandidates = ctx.scope.lookup(calleeName, matching: { candidate in
                guard ctx.cachedSymbol(candidate)?.flags.contains(.localFunction) == true else {
                    return false
                }
                guard sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
                      let receiver = sema.symbols.functionSignature(for: candidate)?.receiverType
                else {
                    return true
                }
                return ctx.implicitReceiverMemberLookupEntries().contains { entry in
                    extensionSyntheticFallbackReceiverMatches(
                        callSiteReceiver: entry.type,
                        declaredReceiver: receiver,
                        sema: sema
                    )
                }
            })
            // A parameter declared by the local function itself shadows the
            // function's own name for every reference inside the body —
            // `fun f(f: () -> R) = f()` invokes the parameter, not the
            // function (KUU-3210). Same-block `val`/`fun` pairs keep the
            // KUU-2193 call/value namespace split, so only the owning
            // function's candidate is dropped.
            if let shadowingParameter = locals[calleeName]?.symbol {
                localFunctionCandidates.removeAll { candidate in
                    guard let signature = sema.symbols.functionSignature(for: candidate) else {
                        return false
                    }
                    return signature.valueParameterSymbols.contains(shadowingParameter)
                        || signature.contextParameterSymbols.contains(shadowingParameter)
                }
            }
            if !localFunctionCandidates.isEmpty {
                let localReceiverFunctionValueIsApplicable: Bool = {
                    guard explicitTypeArgs.isEmpty,
                          args.isEmpty,
                          localFunctionCandidates.allSatisfy({
                              sema.symbols.functionSignature(for: $0)?.receiverType != nil
                          }),
                          let local = locals[calleeName],
                          ctx.cachedSymbol(local.symbol)?.kind != .function,
                          ctx.cachedSymbol(local.symbol)?.kind != .class,
                          case let .functionType(function) = sema.types.kind(of: local.type),
                          function.nullability == .nonNull,
                          function.params.isEmpty,
                          let declaredReceiver = function.receiver
                    else {
                        return false
                    }
                    return ctx.implicitReceiverMemberLookupEntries().contains { entry in
                        implicitMemberExtensionReceiverMatches(
                            entry.type,
                            declared: declaredReceiver,
                            sema: sema
                        )
                    }
                }()
                if localReceiverFunctionValueIsApplicable {
                    candidates = []
                } else {
                    candidates = localFunctionCandidates
                }
                resolvedFromLocalShadow = true
            }
            // Lambda parameters carry synthetic (negative) symbol IDs with no
            // symbol-table entry, so a missing symbol must not skip the shadow
            // check: such a local is still a value that hides same-named functions.
            if localFunctionCandidates.isEmpty, let local = locals[calleeName] {
                let localSymbolKind = ctx.cachedSymbol(local.symbol)?.kind
                let localIsCallableValue: Bool = {
                    if case .functionType = sema.types.kind(of: local.type) {
                        return true
                    }
                    if sema.types.uniqueStructuralFunctionType(for: local.type) != nil {
                        return true
                    }
                    let invokeName = interner.intern("invoke")
                    if driver.helpers.collectMemberFunctionCandidates(
                        named: invokeName,
                        receiverType: local.type,
                        sema: sema,
                        interner: interner
                    ).contains(where: { candidateID in
                        sema.symbols.symbol(candidateID)?.flags.contains(.operatorFunction) == true
                    }) {
                        return true
                    }
                    return collectDispatchReceiverMemberExtensionCandidates(
                        named: invokeName,
                        extensionReceiverType: sema.types.makeNonNullable(local.type),
                        ctx: ctx
                    ).contains { candidateID in
                        sema.symbols.symbol(candidateID)?.flags.contains(.operatorFunction) == true
                    }
                }()
                let localCallableCannotAcceptFunctionalArgument: Bool = {
                    guard !candidates.isEmpty,
                          localSymbolKind != .function,
                          case let .functionType(functionType) = sema.types.kind(
                              of: sema.types.makeNonNullable(local.type)
                          ),
                          functionType.receiver == nil,
                          functionType.contextReceivers.isEmpty,
                          args.count == functionType.params.count,
                          !args.contains(where: { $0.label != nil || $0.isSpread })
                    else { return false }

                    for (index, argument) in args.enumerated()
                        where isLambdaOrCallableRefArg(argument.expr, ast: ctx.ast)
                    {
                        let parameterType = functionType.params[index]
                        if case .functionType = sema.types.kind(of: sema.types.makeNonNullable(parameterType)) {
                            continue
                        }
                        if driver.helpers.samFunctionType(for: parameterType, sema: sema) != nil {
                            continue
                        }
                        return true
                    }
                    return false
                }()
                if localSymbolKind == .function
                    || (localSymbolKind != .class && localIsCallableValue)
                    || local.type == sema.types.errorType
                {
                    // Callable local declarations shadow imported and top-level
                    // callables of the same name. Non-callable values do not:
                    // `val emptyList = emptyList<Int>()` must not hide a later
                    // `emptyList<String>()` call. A `.class`-kind local
                    // (KUU-555 named local class) is likewise not a callable
                    // value — `Local(...)` must reach its constructor through
                    // the KSP-CAP-006 merge below.
                    if !localCallableCannotAcceptFunctionalArgument {
                        candidates = localSymbolKind == .function ? [local.symbol] : []
                        resolvedFromLocalShadow = true
                    }
                }
            }
            if !resolvedFromLocalShadow, locals[calleeName] == nil,
               (applicableHiddenNominalPrecedesScopeCandidates(
                   candidates, named: calleeName, args: args, range: range,
                   explicitTypeArgs: explicitTypeArgs, tower: tower, ctx: ctx, locals: locals
               ) || applicableHiddenDefaultImportExtensionPrecedesScopeCandidates(
                   candidates, named: calleeName, args: args, range: range,
                   explicitTypeArgs: explicitTypeArgs, tower: tower, ctx: ctx, locals: locals
               ))
            {
                return reportHiddenImplicitDslCall(id, name: calleeName, range: range, ctx: ctx)
            }
            // KSP-CAP-006: a class/enum/annotation-class/object may coexist
            // with a top-level function of the same name (e.g. `class Random`
            // + top-level `fun Random(seed: Long): Random`, the real
            // kotlin-stdlib factory-function idiom). Merge that type's
            // constructors into the candidate set instead of only using them
            // as an empty-candidates fallback, so overload resolution can
            // choose between the function(s) and the constructor(s) by
            // argument type -- the same way it already does between two
            // overloaded functions of the same name. Skipped when a local
            // variable already shadows the name (resolvedFromLocalShadow).
            if !resolvedFromLocalShadow {
                // Ordinary scope lookup stops at the first scope containing
                // any binding of this name. A companion function can therefore
                // hide its enclosing class's nested classifier even though
                // Kotlin keeps callable and classifier lookup in separate
                // namespaces. Prefer lexical classifiers (including local
                // declarations), then inherited nested classifiers, before
                // file-level imports and package declarations. Constructors
                // still go through normal visibility and hidden-deprecation
                // handling below.
                func isScopedClassifierKind(_ kind: SymbolKind, includeInterfaces: Bool) -> Bool {
                    kind == .class || (includeInterfaces && kind == .interface) || kind == .enumClass
                        || kind == .annotationClass || kind == .object
                }
                func scopedClassifiers(includeInterfaces: Bool) -> [SymbolID] {
                    ctx.scope.lookupClassifier(calleeName, matching: { candidate in
                        guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                        return isScopedClassifierKind(symbol.kind, includeInterfaces: includeInterfaces)
                    }).filter { candidate in
                        guard let symbol = ctx.cachedSymbol(candidate),
                              symbol.flags.contains(.expectDeclaration)
                        else { return true }
                        return sema.symbols.actualSymbol(for: candidate) == nil
                    }
                }
                let scopedClassSymbols = scopedClassifiers(includeInterfaces: true)
                let inheritedClassSymbols = inheritedNestedClassifiers(named: calleeName, in: ctx)
                let localClassSymbol = locals[calleeName].flatMap { local -> SymbolID? in
                    guard let symbol = ctx.cachedSymbol(local.symbol),
                          isScopedClassifierKind(symbol.kind, includeInterfaces: true)
                    else { return nil }
                    return local.symbol
                }
                let receiverInnerClassifier = implicitReceiverInnerClassifier(
                    named: calleeName, in: ctx
                )
                var classSym = localClassSymbol
                    ?? scopedClassSymbols.first(where: { isLexicallyDeclaredClassifier($0, in: ctx) })
                    ?? inheritedClassSymbols.first
                    ?? receiverInnerClassifier?.classSymbol
                    ?? scopedClassSymbols.first
                if let receiverInnerClassifier,
                   classSym == receiverInnerClassifier.classSymbol
                {
                    callImplicitReceiverType = receiverInnerClassifier.receiverType
                }
                if let selected = classSym,
                   isInheritedNestedInterface(selected, in: ctx)
                {
                    // An inherited interface has no constructor in this call
                    // tier; do not let it hide a visible outer classifier's
                    // constructor. Keep lexical interfaces and inherited
                    // concrete classes on their existing resolution paths.
                    let outerClassSymbols = scopedClassifiers(includeInterfaces: false)
                    if let outerClassSymbol = outerClassSymbols.first {
                        classSym = outerClassSymbol
                    }
                }
                let outerClassifierFallbacks: [SymbolID] = if let classSym,
                    isInheritedNestedClassifier(classSym, in: ctx)
                {
                    outerScopeClassifiers(named: calleeName, in: ctx).filter { $0 != classSym }
                } else {
                    []
                }
                if let classSym, let classSymbol = ctx.cachedSymbol(classSym) {
                    let companionInvokeReceiverSymbols = [
                        sema.symbols.companionBlockObjectSymbol(for: classSym, interner: interner),
                        sema.symbols.companionObjectSymbol(for: classSym),
                    ].compactMap { $0 }
                    var foundCompanionInvoke = false
                    for companionSymbol in companionInvokeReceiverSymbols {
                        let companionType = sema.symbols.propertyType(for: companionSymbol)
                            ?? sema.types.make(.classType(ClassType(
                                classSymbol: companionSymbol,
                                args: [],
                                nullability: .nonNull
                            )))
                        let invokeCandidates = driver.helpers.collectMemberFunctionCandidates(
                            named: interner.intern("invoke"),
                            receiverType: companionType,
                            sema: sema,
                            interner: interner
                        ).filter { candidate in
                            sema.symbols.symbol(candidate)?.flags.contains(.operatorFunction) == true
                        }
                        guard !invokeCandidates.isEmpty else { continue }
                        let (visibleInvokes, invisibleInvokes) = ctx.filterByVisibility(invokeCandidates)
                        candidates.append(contentsOf: visibleInvokes)
                        callInvisible.append(contentsOf: invisibleInvokes)
                        typeNameCompanionInvokeCandidates.formUnion(visibleInvokes)
                        if !visibleInvokes.isEmpty {
                            typeNameCompanionInvokeReceiverType = companionType
                        }
                        foundCompanionInvoke = true
                        break
                    }
                    if !foundCompanionInvoke, callInvisible.isEmpty {
                        let ownerType = sema.types.make(.classType(ClassType(
                            classSymbol: classSym,
                            args: [],
                            nullability: .nonNull
                        )))
                        let extensionInvokes = companionExtensionFunctionCandidates(
                            named: interner.intern("invoke"),
                            ownerReceiverType: ownerType,
                            ctx: ctx
                        ).filter { candidate in
                            sema.symbols.symbol(candidate)?.flags.contains(.operatorFunction) == true
                        }
                        let (visibleInvokes, invisibleInvokes) = ctx.filterByVisibility(extensionInvokes)
                        candidates.append(contentsOf: visibleInvokes)
                        callInvisible.append(contentsOf: invisibleInvokes)
                        typeNameCompanionInvokeCandidates.formUnion(visibleInvokes)
                        if !visibleInvokes.isEmpty {
                            callImplicitReceiverType = ownerType
                            typeNameCompanionInvokeReceiverType = ownerType
                        }
                    }

                    for fallbackClassID in outerClassifierFallbacks {
                        guard let fallbackClass = ctx.cachedSymbol(fallbackClassID),
                              fallbackClass.kind != .interface,
                              !fallbackClass.flags.contains(.abstractType)
                        else {
                            continue
                        }
                        let appended = appendClassConstructorCandidates(
                            for: fallbackClassID,
                            to: &candidates,
                            typeNameCompanionInvokeCandidates: typeNameCompanionInvokeCandidates,
                            usageRange: range,
                            ctx: ctx
                        )
                        outerNestedConstructorFallbacks.formUnion(appended.visible)
                        callInvisible.append(contentsOf: appended.invisible)
                    }

                    if classSymbol.kind == .interface {
                    } else if classSymbol.flags.contains(.abstractType) {
                        if candidates.isEmpty, callInvisible.isEmpty {
                            let className = classSymbol.fqName.map { interner.resolve($0) }.joined(separator: ".")
                            ctx.sema.diagnostics.error(
                                "KSWIFTK-SEMA-ABSTRACT",
                                "Cannot create an instance of abstract class '\(className)'.",
                                range: range
                            )
                            sema.bindings.bindExprType(id, type: sema.types.errorType)
                            return sema.types.errorType
                        }
                    } else {
                        let appended = appendClassConstructorCandidates(
                            for: classSym,
                            to: &candidates,
                            typeNameCompanionInvokeCandidates: typeNameCompanionInvokeCandidates,
                            usageRange: range,
                            ctx: ctx
                        )
                        if isInheritedNestedClassifier(classSym, in: ctx) {
                            preferredInheritedNestedConstructors.formUnion(appended.visible)
                        }
                        callInvisible.append(contentsOf: appended.invisible)
                    }
                }
            }
            if candidates.isEmpty,
               calleeName == knownNames.suspendCoroutine,
               let suspendCoroutineSymbol = sema.symbols.lookup(fqName: knownNames.kotlinSuspendCoroutineFQName) {
                candidates = [suspendCoroutineSymbol]
            }
            if candidates.isEmpty,
               calleeName == knownNames.runBlocking,
               let runBlockingSymbol = sema.symbols.lookup(fqName: knownNames.kotlinxCoroutinesRunBlockingFQName) {
                candidates = [runBlockingSymbol]
            }
            // An actual typealias paired with an expect class must replace that
            // expect class's constructor candidate, which otherwise wins scope
            // lookup but has no platform implementation.
            var aliasSymbols = ctx.cachedScopeLookup(calleeName).filter { candidate in
                guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                return symbol.kind == .typeAlias
            }
            for candidate in ctx.scope.lookupClassifier(calleeName, matching: { aliasID in
                guard let symbol = ctx.cachedSymbol(aliasID) else { return false }
                return symbol.kind == .typeAlias
            }) where !aliasSymbols.contains(candidate) {
                aliasSymbols.append(candidate)
            }
            let calleeClassifierID: SymbolID? = if case let .call(calleeExpr, _, _, _) = ctx.ast.arena.expr(id) {
                sema.bindings.identifierSymbol(for: calleeExpr)
            } else {
                nil
            }
            let aliasLinkedFromCallee = calleeClassifierID.flatMap { candidate -> SymbolID? in
                guard ctx.cachedSymbol(candidate)?.kind == .typeAlias,
                      ctx.cachedSymbol(candidate)?.flags.contains(.actualDeclaration) == true
                else {
                    return nil
                }
                return candidate
            }
            var expectClassCandidates = calleeClassifierID.map { [$0] } ?? []
            expectClassCandidates.append(contentsOf: ctx.scope.lookupClassifier(calleeName, matching: { candidate in
                guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                return symbol.kind == .class && symbol.flags.contains(.expectDeclaration)
            }))
            let aliasLinkedFromExpect = expectClassCandidates.first { expectID in
                guard let actualID = sema.symbols.actualSymbol(for: expectID) else { return false }
                return ctx.cachedSymbol(expectID)?.kind == .class
                    && ctx.cachedSymbol(expectID)?.flags.contains(.expectDeclaration) == true
                    && ctx.cachedSymbol(actualID)?.kind == .typeAlias
            }.flatMap { sema.symbols.actualSymbol(for: $0) }
            let pairedAliasID = aliasLinkedFromCallee ?? aliasLinkedFromExpect
            let pairedExpectClass: SymbolID? = pairedAliasID.flatMap { aliasID -> SymbolID? in
                guard let alias = ctx.cachedSymbol(aliasID) else { return nil }
                return sema.symbols.lookupAll(fqName: alias.fqName).first { expectID in
                    ctx.cachedSymbol(expectID)?.kind == .class
                        && ctx.cachedSymbol(expectID)?.flags.contains(.expectDeclaration) == true
                        && sema.symbols.actualSymbol(for: expectID) == aliasID
                }
            }
            let aliasToExpand = pairedAliasID ?? (candidates.isEmpty ? aliasSymbols.first : nil)
            if let aliasSym = aliasToExpand {
                let aliasTypeParameters = sema.symbols.typeAliasTypeParameters(for: aliasSym)
                if !explicitTypeArgs.isEmpty, explicitTypeArgs.count != aliasTypeParameters.count {
                    sema.diagnostics.error(
                        "KSWIFTK-SEMA-0062",
                        "Type argument count mismatch: expected \(aliasTypeParameters.count) but got \(explicitTypeArgs.count).",
                        range: range
                    )
                    sema.bindings.bindExprType(id, type: sema.types.errorType)
                    return sema.types.errorType
                }
                let aliasTypeArgs: [TypeArg] = if explicitTypeArgs.isEmpty {
                    aliasTypeParameters.map {
                        .invariant(sema.types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))))
                    }
                } else {
                    explicitTypeArgs.enumerated().map { index, type in
                        let resolved = type == TypeID.invalid
                            ? sema.types.make(.typeParam(TypeParamType(symbol: aliasTypeParameters[index], nullability: .nonNull)))
                            : type
                        return .invariant(resolved)
                    }
                }
                let expandedClassType: ClassType?
                if let expanded = driver.helpers.expandTypeAlias(
                    aliasSym,
                    typeArgs: aliasTypeArgs,
                    sema: sema,
                    visited: [],
                    depth: 0,
                    diagnostics: ctx.sema.diagnostics
                ) {
                    switch sema.types.kind(of: expanded) {
                    case let .classType(classType):
                        expandedClassType = classType
                    case .any:
                        expandedClassType = sema.types.anyClassSymbol.map { ClassType(classSymbol: $0) }
                    default:
                        expandedClassType = nil
                    }
                } else {
                    expandedClassType = nil
                }
                if let classType = expandedClassType {
                    let constructorOwner = sema.symbols.actualSymbol(for: classType.classSymbol)
                        ?? classType.classSymbol
                    if let underlyingSymbol = ctx.cachedSymbol(constructorOwner) {
                        let initName = interner.intern("<init>")
                        let ctorFQName = underlyingSymbol.fqName + [initName]
                        let ctorSymbols = sema.symbols.lookupAll(fqName: ctorFQName).filter {
                            sema.symbols.parentSymbol(for: $0) == constructorOwner
                        }
                        if !ctorSymbols.isEmpty {
                            let (vis, invis) = ctx.filterByVisibility(ctorSymbols)
                            var existingCandidates = candidates
                            if let pairedExpectClass {
                                existingCandidates.removeAll { candidate in
                                    sema.symbols.symbol(candidate)?.kind == .constructor
                                        && sema.symbols.parentSymbol(for: candidate) == pairedExpectClass
                                }
                            }
                            let constructorParameterTypes = vis.compactMap {
                                sema.symbols.functionSignature(for: $0)?.parameterTypes
                            }
                            existingCandidates.removeAll { existingID in
                                guard isHiddenByDeprecationOrVersionAnnotation(existingID, symbols: sema.symbols),
                                      let signature = sema.symbols.functionSignature(for: existingID)
                                else {
                                    return false
                                }
                                return constructorParameterTypes.contains(signature.parameterTypes)
                            }
                            let newCtorVis = vis.filter { ctorID in
                                guard let ctorSignature = sema.symbols.functionSignature(for: ctorID) else {
                                    return true
                                }
                                return !existingCandidates.contains { existingID in
                                    if isLowPriorityInOverloadResolution(existingID, symbols: sema.symbols) {
                                        return false
                                    }
                                    return sema.symbols.functionSignature(for: existingID)?.parameterTypes == ctorSignature.parameterTypes
                                }
                            }
                            candidates = existingCandidates + newCtorVis
                            constructorTypeAlias = aliasSym
                            let aliasResultType = pairedExpectClass.map { expectID in
                                sema.types.make(.classType(ClassType(
                                    classSymbol: expectID,
                                    args: aliasTypeArgs,
                                    nullability: .nonNull
                                )))
                            }
                            let expandedConstructorType = sema.types.make(.classType(ClassType(
                                classSymbol: constructorOwner,
                                args: classType.args,
                                enclosingTypeArgs: classType.enclosingTypeArgs,
                                nullability: .nonNull
                            )))
                            let innerOuterReceiverType = ctx.implicitReceiverMemberLookupEntries().lazy
                                .compactMap { receiver in
                                    self.driver.helpers.innerClassOuterReceiverType(
                                        for: expandedConstructorType,
                                        receiverType: receiver.type,
                                        sema: sema
                                    )
                                }
                                .first
                            let outerTypeParameterSymbols = sema.symbols.symbol(constructorOwner)?.flags
                                .contains(.innerClass) == true
                                ? driver.helpers.innerTypeAliasOuterTypeParameters(of: aliasSym, sema: sema)
                                : []
                            typeAliasConstructor = TypeAliasConstructorContext(
                                typeParameterSymbols: aliasTypeParameters,
                                expandedType: expandedConstructorType,
                                resultType: aliasResultType,
                                typeAliasSymbol: aliasSym,
                                innerOuterReceiverType: innerOuterReceiverType,
                                outerTypeParameterSymbols: outerTypeParameterSymbols
                            )
                            callInvisible.append(contentsOf: invis)
                        }
                    }
                }
            }
        } else if let calleePath, calleePath.count > 1 {
            let fqnCandidates = sema.symbols.lookupAll(fqName: calleePath).filter { candidate in
                guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                return symbol.kind == .function || symbol.kind == .constructor
            }
            let (vis, invis) = ctx.filterByVisibility(fqnCandidates, usageRange: range)
            candidates = vis
            callInvisible.append(contentsOf: invis)
        } else {
            candidates = []
        }
        candidates = preferKotlinStringConstructorFactories(
            candidates,
            calleeName: calleeName,
            calleePath: calleePath,
            ctx: ctx
        )
        return nil
    }

    private func preferKotlinStringConstructorFactories(
        _ candidates: [SymbolID],
        calleeName: InternedString?,
        calleePath: [InternedString]?,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let interner = ctx.interner
        guard calleePath.map({ $0.count <= 1 }) ?? true,
              calleeName == interner.intern("String")
        else {
            return candidates
        }

        let kotlinStringFQName = [interner.intern("kotlin"), interner.intern("String")]
        let kotlinTextStringFQName = [
            interner.intern("kotlin"), interner.intern("text"), interner.intern("String"),
        ]
        let preferredParameterTypes = Set(candidates.compactMap { candidate -> [TypeID]? in
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  symbol.fqName == kotlinStringFQName
            else {
                return nil
            }
            return ctx.sema.symbols.functionSignature(for: candidate)?.parameterTypes
        })
        guard !preferredParameterTypes.isEmpty else {
            return candidates
        }

        return candidates.filter { candidate in
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  symbol.fqName == kotlinTextStringFQName,
                  let signature = ctx.sema.symbols.functionSignature(for: candidate)
            else {
                return true
            }
            return !preferredParameterTypes.contains(signature.parameterTypes)
        }
    }

    func aliasConstructorArgumentContextTypes(
        _ alias: TypeAliasConstructorContext,
        explicitTypeArgs: [TypeID],
        sema: SemaModule
    ) -> [TypeID] {
        guard !explicitTypeArgs.isEmpty || alias.typeParameterSymbols.isEmpty,
              case let .classType(owner) = sema.types.kind(of: alias.expandedType)
        else { return [] }
        let variables = sema.types.makeTypeVarBySymbol(alias.typeParameterSymbols)
        let substitution = Dictionary(uniqueKeysWithValues: zip(alias.typeParameterSymbols, explicitTypeArgs).compactMap {
            symbol, type -> (TypeVarID, TypeID)? in
            guard type != TypeID.invalid else { return nil }
            return variables[symbol].map { ($0, type) }
        })
        return owner.args.compactMap { argument in
            switch argument {
            case let .invariant(type), let .out(type), let .in(type):
                sema.types.substituteTypeParameters(in: type, substitution: substitution, typeVarBySymbol: variables)
            case .star: nil
            }
        }
    }

    func applyImplicitReceiverPredicateCandidatePreference(
        args: [CallArgument],
        ctx: TypeInferenceContext,
        calleeName: InternedString?,
        candidates: inout [SymbolID],
        implicitReceiverScopeCandidates: [SymbolID]
    ) {
        let ast = ctx.ast
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        if let calleeName,
           let implicitReceiverType = ctx.implicitReceiverType,
           calleeName == knownNames.removeAll || calleeName == knownNames.retainAll,
           args.contains(where: { ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true })
        {
            let preferredCandidates = preferImplicitReceiverPredicateCandidates(
                candidates,
                fallbackCandidates: implicitReceiverScopeCandidates,
                args: args,
                receiverType: implicitReceiverType,
                ctx: ctx
            )
            if !preferredCandidates.isEmpty {
                candidates = preferredCandidates
            }
        }
    }

    func applyIndexOfReceiverPreference(
        ctx: TypeInferenceContext,
        calleeName: InternedString?,
        candidates: inout [SymbolID]
    ) {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)


        // KSP-979: an implicit receiver call must keep the most-specific
        // source-backed owner for the Iterable index family. Existing bundled
        // List bodies use an unqualified indexOf call in contains(); once the
        // generic Iterable overload is added, resolve this owner before the
        // ordinary top-level overload resolver reports an ambiguity.
        if let calleeName,
           let implicitReceiverType = ctx.implicitReceiverType,
           calleeName == knownNames.indexOf || calleeName == knownNames.indexOfFirst || calleeName == knownNames.indexOfLast
        {
            let receiverClassifier = ReceiverClassifier(sema: sema, interner: interner)
            let nonNullReceiver = sema.types.makeNonNullable(implicitReceiverType)
            let preferListReceiver: Bool? = if receiverClassifier.isConcreteListLikeType(nonNullReceiver) {
                true
            } else if !receiverClassifier.isCollectionLikeType(nonNullReceiver),
                      receiverClassifier.isNominalIterableType(nonNullReceiver)
            {
                false
            } else {
                nil
            }
            if let preferListReceiver {
                let preferredCandidates = candidates.filter { candidate in
                    guard sema.symbols.isSourceBackedSymbol(candidate),
                          let signature = sema.symbols.functionSignature(for: candidate),
                          let declaredReceiver = signature.receiverType
                    else {
                        return false
                    }
                    if preferListReceiver {
                        return receiverClassifier.isConcreteListLikeType(declaredReceiver)
                    }
                    return !receiverClassifier.isCollectionLikeType(declaredReceiver)
                        && receiverClassifier.isNominalIterableType(declaredReceiver)
                }
                if !preferredCandidates.isEmpty {
                    candidates = preferredCandidates
                }
            }
        }
    }
}
