// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    /// The member's dispatch receiver is independent of an extension receiver.
    /// Use the actual lexical tower, not only the annotation on the declaring class.
    private func implicitNominalDispatchLevel(
        _ candidate: SymbolID, tower: ImplicitReceiverLookupTower, ctx: TypeInferenceContext
    ) -> Int? {
        let sema = ctx.sema
        guard let declaration = sema.symbols.symbol(candidate),
              declaration.kind == .function,
              sema.symbols.functionSignature(for: candidate)?.receiverType != nil,
              let owner = sema.symbols.memberExtensionOwnerSymbol(for: candidate)
                ?? sema.symbols.parentSymbol(for: candidate),
              let ownerDeclaration = sema.symbols.symbol(owner),
              [.class, .interface, .object, .enumClass].contains(ownerDeclaration.kind)
        else { return nil }
        return tower.entries.firstIndex { entry in
            driver.helpers.allNominalSymbols(
                of: entry.type, types: sema.types, symbols: sema.symbols, interner: ctx.interner
            ).contains { nominal in
                nominal == owner || (declaration.visibility != .private
                    && sema.types.isNominalSubtypeSymbol(nominal, of: owner))
            }
        }
    }

    func implicitNominalCallUsesHiddenDslReceiver(
        _ candidate: SymbolID, suppliedReceiver: TypeID?, ctx: TypeInferenceContext
    ) -> Bool {
        guard ctx.implicitReceiverType != nil || !ctx.implicitReceiverStack.isEmpty,
              ctx.sema.symbols.functionSignature(for: candidate)?.receiverType != nil
        else { return false }
        let tower = ctx.implicitReceiverLookupTower()
        guard !tower.hiddenReceiverTypes.isEmpty,
              let level = implicitNominalDispatchLevel(candidate, tower: tower, ctx: ctx)
        else { return false }
        if tower.hiddenReceiverTypes.contains(tower.entries[level].type) { return true }
        return ctx.sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil
            && suppliedReceiver.map(tower.hiddenReceiverTypes.contains) == true
    }

    /// A hidden, applicable nominal member still owns its receiver level in
    /// Kotlin. Do not let a farther or package callable win by filtering the
    /// hidden member before checking applicability. Probe only the closed
    /// input shape already supported by ordinary member applicability; leave
    /// deferred/contextual inputs to their existing resolution path.
    func applicableHiddenNominalPrecedesScopeCandidates(
        _ candidates: [SymbolID], named name: InternedString, args: [CallArgument],
        range: SourceRange, explicitTypeArgs: [TypeID], tower: ImplicitReceiverLookupTower,
        ctx: TypeInferenceContext, locals: LocalBindings
    ) -> Bool {
        guard !tower.hiddenReceiverTypes.isEmpty else { return false }
        let canonicalHidden = ctx.canonicalDslHiddenReceiverTypes(in: tower)
        guard !canonicalHidden.isEmpty else { return false }
        let sema = ctx.sema
        var earliestCandidateLevel = tower.entries.count
        for candidate in candidates {
            guard let declaration = sema.symbols.symbol(candidate), declaration.kind == .function,
                  !declaration.flags.contains(.localFunction),
                  let signature = sema.symbols.functionSignature(for: candidate)
            else { return false }
            if let level = implicitNominalDispatchLevel(candidate, tower: tower, ctx: ctx) {
                earliestCandidateLevel = min(earliestCandidateLevel, level)
            } else if signature.receiverType != nil {
                if let level = tower.entries.firstIndex(where: { entry in
                    callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: entry.type, ctx: ctx)
                }) {
                    earliestCandidateLevel = min(earliestCandidateLevel, level)
                } else if !isScopeExtensionCandidate(candidate, ctx: ctx) {
                    return false
                }
                // An unrelated lexical extension has no implicit receiver
                // tier and cannot outrank an applicable nominal member.
            }
        }
        for (level, entry) in tower.entries.enumerated()
        where level < earliestCandidateLevel && canonicalHidden.contains(entry.type) {
            let regular = driver.helpers.collectMemberFunctionCandidates(
                named: name, receiverType: sema.types.makeNonNullable(entry.type), sema: sema,
                interner: ctx.interner
            ).filter { candidate in
                sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
                    && implicitNominalDispatchLevel(candidate, tower: tower, ctx: ctx) == level
                    && !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
            }
            let visible = ctx.filterByVisibility(regular).visible
            guard !visible.isEmpty else { continue }
            if closedMemberInputApplicability(
                visible, args: args, range: range, explicitTypeArgs: explicitTypeArgs,
                receiverType: entry.type, name: name, ctx: ctx, locals: locals
            ) == .applicable { return true }
        }
        return false
    }

    /// A default-imported extension can be absent from the initial candidate
    /// group when a package function supplied the same unqualified name.
    /// Check the actual extension scope and closed applicability at each
    /// earlier receiver level before allowing that package/farther call.
    func applicableHiddenDefaultImportExtensionPrecedesScopeCandidates(
        _ candidates: [SymbolID], named name: InternedString, args: [CallArgument],
        range: SourceRange, explicitTypeArgs: [TypeID], tower: ImplicitReceiverLookupTower,
        ctx: TypeInferenceContext, locals: LocalBindings
    ) -> Bool {
        guard !tower.hiddenReceiverTypes.isEmpty, explicitTypeArgs.isEmpty,
              !candidates.isEmpty, let file = ctx.currentASTFile,
              !file.imports.contains(where: { !$0.isWildcard && ($0.alias ?? $0.path.last) == name })
        else { return false }
        let canonicalHidden = ctx.canonicalDslHiddenReceiverTypes(in: tower)
        guard !canonicalHidden.isEmpty else { return false }
        let sema = ctx.sema
        var scope: Scope? = ctx.scope
        while let current = scope as? BaseScope, !(current is DefaultImportScope) {
            scope = current.parent
        }
        guard let defaultScope = scope as? DefaultImportScope else { return false }
        let defaultExtensions = Set(defaultScope.candidates(for: name).filter { candidate in
            isScopeExtensionCandidate(candidate, ctx: ctx)
                && (sema.symbols.isSourceBackedSymbol(candidate)
                    || ctx.cachedSymbol(candidate)?.flags.contains(.synthetic) == false)
        })
        guard !defaultExtensions.isEmpty else { return false }
        let packageOnly = candidates.allSatisfy { candidate in
            guard let symbol = ctx.cachedSymbol(candidate), symbol.kind == .function,
                  !symbol.flags.contains(.localFunction),
                  Array(symbol.fqName.dropLast()) == file.packageFQName,
                  let signature = sema.symbols.functionSignature(for: candidate), signature.receiverType == nil
            else { return false }
            if let parent = sema.symbols.parentSymbol(for: candidate),
               sema.symbols.symbol(parent)?.kind != .package {
                return false
            }
            return true
        }
        var earlierLevels = tower.entries.count
        if !packageOnly {
            guard candidates.allSatisfy(defaultExtensions.contains) else { return false }
            // Only an actual farther default-import tier is in scope here.
            for candidate in candidates {
                guard let level = tower.entries.firstIndex(where: {
                    callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: $0.type, ctx: ctx)
                }) else { return false }
                earlierLevels = min(earlierLevels, level)
            }
        }
        for entry in tower.entries.prefix(earlierLevels) {
            let tier = ctx.valueScopeLookup(name, matching: { candidate in
                guard isScopeExtensionCandidate(candidate, ctx: ctx),
                      let symbol = ctx.cachedSymbol(candidate),
                      !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                      // This is a diagnostic probe of the actual hidden
                      // receiver; ordinary visibility must not erase it.
                      (canonicalHidden.contains(entry.type) || !ctx.isCandidateBlockedByDslMarker(candidate)),
                      ctx.visibilityChecker.isAccessible(
                          symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                      )
                else { return false }
                return callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: entry.type, ctx: ctx)
            }).matches
            guard !tier.isEmpty else { continue }
            // Do not bypass a nearer lexical/import tier whose policy and
            // applicability are outside this default-import diagnostic.
            guard tier.allSatisfy(defaultExtensions.contains) else { return false }
            switch closedMemberInputApplicability(
                tier, args: args, range: range, explicitTypeArgs: explicitTypeArgs,
                receiverType: entry.type, name: name, ctx: ctx, locals: locals
            ) {
            case .applicable:
                // The first applicable receiver wins even if multiple
                // candidates are viable; only a canonical hidden one is
                // diagnosed here. A visible nearer receiver stops the probe.
                return canonicalHidden.contains(entry.type)
            case .inapplicable:
                continue
            case .deferred:
                return false
            }
        }
        return false
    }

    func reportHiddenImplicitDslCall(
        _ id: ExprID, name: InternedString, range: SourceRange, ctx: TypeInferenceContext
    ) -> TypeID {
        ctx.sema.diagnostics.error(
            "KSWIFTK-SEMA-DSLMARKER",
            "'@DslMarker' implicit access to '\(ctx.interner.resolve(name))' from outer receiver is restricted. Use explicit receiver.",
            range: range
        )
        ctx.sema.bindings.bindExprType(id, type: ctx.sema.types.errorType)
        return ctx.sema.types.errorType
    }

    private func functionTypeInvokeThisRef(
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> ExprID? {
        let sema = ctx.sema
        if let receiverType = ctx.implicitReceiverType,
           case .functionType = sema.types.kind(of: sema.types.makeNonNullable(receiverType))
        {
            return ctx.ast.arena.appendExpr(.thisRef(label: nil, range))
        }
        for entry in ctx.outerReceiverTypes.reversed() {
            guard case .functionType = sema.types.kind(of: sema.types.makeNonNullable(entry.type)),
                  let resolved = ctx.resolveQualifiedThis(label: entry.label),
                  case .functionType = sema.types.kind(of: sema.types.makeNonNullable(resolved))
            else {
                continue
            }
            return ctx.ast.arena.appendExpr(.thisRef(label: entry.label, range))
        }
        return nil
    }

    func inferImplicitReceiverFunctionTypeInvokeCall(
        _ id: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID]
    ) -> TypeID? {
        let sema = ctx.sema
        let knownNames = KnownCompilerNames(interner: ctx.interner)
        guard calleeName == knownNames.invoke,
              let thisExpr = functionTypeInvokeThisRef(range: range, ctx: ctx)
        else {
            return nil
        }
        let returnType = inferMemberCallExpr(
            id, receiverID: thisExpr, calleeName: calleeName,
            args: args, range: range, ctx: ctx, locals: &locals,
            expectedType: expectedType, explicitTypeArgs: explicitTypeArgs
        )
        if let binding = sema.bindings.callableValueCallBinding(for: id) {
            sema.bindings.bindCallableValueCall(
                id,
                binding: CallableValueCallBinding(
                    target: binding.target,
                    functionType: binding.functionType,
                    parameterMapping: binding.parameterMapping,
                    extensionCallableExpr: binding.extensionCallableExpr,
                    implicitInvokeReceiverExpr: thisExpr,
                    contextArgumentCount: binding.contextArgumentCount,
                    receiverArgumentOffset: binding.receiverArgumentOffset,
                    contextReceiverSymbols: binding.contextReceiverSymbols
                )
            )
        }
        return returnType
    }

    /// KUU-4310: probe whether `this.invoke(args)` on a function-typed
    /// implicit receiver is applicable *before* ordinary scope candidates
    /// commit. Kotlin's call tower resolves implicit-receiver members ahead
    /// of package/import scope tiers, but function types expose no nominal
    /// `invoke` member for ordinary candidate collection to rank, so an
    /// applicable scope-level `invoke` would otherwise win silently.
    ///
    /// The expected type is deliberately not forwarded: kotlinc keeps the
    /// receiver-tier candidate and reports a return-type mismatch at the
    /// use site rather than falling through to a scope overload. On failure
    /// the probe's diagnostics and `id` bindings are rolled back so the
    /// ordinary candidate path continues unchanged — including the
    /// KUU-4271 post-failure fallback — and argument expressions are
    /// re-inferred by the normal argument preparation that follows.
    /// Returns the bound result type on success; `locals` then carries the
    /// probe's flow effects.
    func probeFunctionTypeReceiverInvoke(
        _ id: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        explicitTypeArgs: [TypeID]
    ) -> TypeID? {
        let sema = ctx.sema
        guard let receiverType = ctx.implicitReceiverType,
              case .functionType = sema.types.kind(of: sema.types.makeNonNullable(receiverType))
        else {
            return nil
        }
        let checkpoint = sema.diagnostics.checkpoint()
        let savedLocals = locals
        // `markSourceDeclaredExpectedType` runs on an initializer before its
        // inference, so the mark predates this probe and is not re-emitted
        // by the ordinary path — preserve it across the binding cleanup.
        let hadSourceDeclaredExpectedType = sema.bindings
            .sourceDeclaredExpectedTypeExprIDs.contains(id)
        guard let recovered = inferImplicitReceiverFunctionTypeInvokeCall(
            id,
            calleeName: calleeName,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            expectedType: nil,
            explicitTypeArgs: explicitTypeArgs
        ), recovered != sema.types.errorType,
           !sema.diagnostics.diagnostics.dropFirst(checkpoint).contains(where: {
               $0.severity == .error
           })
        else {
            sema.diagnostics.rollback(to: checkpoint)
            locals = savedLocals
            sema.bindings.removeExprBindings(id)
            if hadSourceDeclaredExpectedType {
                sema.bindings.markSourceDeclaredExpectedType(id)
            }
            return nil
        }
        return recovered
    }

    func inferImplicitReceiverFallbackCall(
        _ id: ExprID,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        calleeName: InternedString?,
        memberExtensionReceiverMarks: inout [SymbolID: SymbolID]
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        if let calleeName,
           let recovered = inferImplicitReceiverFunctionTypeInvokeCall(
               id,
               calleeName: calleeName,
               args: args,
               range: range,
               ctx: ctx,
               locals: &locals,
               expectedType: expectedType,
               explicitTypeArgs: explicitTypeArgs
           )
        {
            return recovered
        }

        // KUU-963: `emit` is also an ordinary member name (e.g. a user-defined
        // `Sink.emit`). The Flow builtin fallback must not shadow a real
        // member on an in-scope implicit receiver — when any receiver in the
        // implicit-receiver tower declares `emit`, defer to the member
        // resolution below so the call binds to the real declaration.
        let emitMemberExistsOnImplicitReceiver: Bool = {
            guard let calleeName,
                  calleeName == knownNames.emit
            else {
                return false
            }
            var receiverTypes: [TypeID] = []
            if let implicitReceiverType = ctx.implicitReceiverType {
                receiverTypes.append(implicitReceiverType)
            }
            for outerReceiver in ctx.outerReceiverTypes {
                receiverTypes.append(outerReceiver.type)
            }
            return receiverTypes.contains { receiverType in
                !driver.helpers.collectMemberFunctionCandidates(
                    named: calleeName,
                    receiverType: sema.types.makeNonNullable(receiverType),
                    sema: sema,
                    interner: interner
                ).isEmpty
            }
        }()
        if !emitMemberExistsOnImplicitReceiver,
           let builtinType = driver.helpers.kxMiniCoroutineBuiltinReturnType(
               calleeName: calleeName,
               argumentCount: args.count,
               hasImplicitReceiver: !ctx.implicitReceiverMemberLookupEntries().isEmpty,
               sema: sema,
               interner: interner
           )
        {
            sema.bindings.bindExprType(id, type: builtinType)
            return builtinType
        }
        if let calleeName, let receiverType = ctx.implicitReceiverType {
            func isVisibleMemberCandidate(_ candidate: SymbolID) -> Bool {
                guard let symbol = sema.symbols.symbol(candidate) else { return false }
                return ctx.visibilityChecker.isAccessible(
                    symbol,
                    fromFile: ctx.currentFileID,
                    enclosingClass: ctx.enclosingClassSymbol
                )
            }
            let nonNullReceiver = sema.types.makeNonNullable(receiverType)
            var memberCandidates = driver.helpers.collectMemberFunctionCandidates(
                named: calleeName,
                receiverType: nonNullReceiver,
                sema: sema,
                interner: interner
            )
            if calleeName == knownNames.toList {
                memberCandidates = preferCollectionToListCandidates(
                    memberCandidates,
                    receiverType: nonNullReceiver,
                    argumentCount: args.count,
                    sema: sema,
                    interner: interner
                )
            }
            memberCandidates = memberCandidates.filter(isVisibleMemberCandidate)
            if !memberCandidates.isEmpty {
                let groups = implicitMemberCandidateGroups(
                    memberCandidates, nominalReceiverType: receiverType, ctx: ctx
                )
                let regularMemberCandidates = groups.regular
                let orderedMemberGroups = groups.ordered
                var regularMemberGroupResolution: ResolvedCall?
                let memberArgTypes = args.enumerated().map { index, argument in
                    var literalExpectedType: TypeID?
                    if let argumentExpr = ctx.ast.arena.expr(argument.expr) {
                        let isSignedIntegerLike: Bool = {
                            switch argumentExpr {
                            case .intLiteral:
                                return true
                            case .unaryExpr(let op, let operandID, _):
                                guard op == .unaryPlus || op == .unaryMinus,
                                      case .intLiteral = ctx.ast.arena.expr(operandID)
                                else {
                                    return false
                                }
                                return true
                            default:
                                return false
                            }
                        }()
                        switch argumentExpr {
                        case _ where isSignedIntegerLike:
                            literalExpectedType = uniformNumericLiteralParameterType(
                                at: index, argumentLabel: argument.label, candidates: memberCandidates, sema: sema
                            )
                        case .uintLiteral:
                            literalExpectedType = uniformUnsignedLiteralParameterType(
                                at: index, argumentLabel: argument.label, candidates: memberCandidates, sema: sema
                            )
                        default:
                            break
                        }
                    }
                    let inferredType = driver.inferExpr(
                        argument.expr, ctx: ctx, locals: &locals, expectedType: literalExpectedType
                    )
                    return sourceLevelRangeArgumentType(
                        argument.expr, inferredType: inferredType, ctx: ctx
                    )
                }
                let resolvedArgs = zip(args, memberArgTypes).map { argument, type in
                    CallArg.source(argument, type: type, callRange: range, ast: ctx.ast)
                }
                for group in orderedMemberGroups {
                    let resolved = ctx.resolver.resolveCall(
                        candidates: group.symbols,
                        call: CallExpr(
                            range: range,
                            calleeName: calleeName,
                            args: resolvedArgs,
                            explicitTypeArgs: explicitTypeArgs,
                            dispatchReceiverTypes: importedObjectDispatchReceiverTypes(
                                named: calleeName,
                                candidates: group.symbols,
                                ctx: ctx
                            ) + ctx.implicitReceiverMemberLookupEntries().map(\.type),
                            boundObjectDispatchReceiverCandidates: importedObjectDispatchReceiverCandidates(
                                named: calleeName, candidates: group.symbols, ctx: ctx
                            )
                        ),
                        expectedType: overloadResolutionExpectedType(from: expectedType, sema: sema),
                        implicitReceiverType: group.receiverType,
                        ctx: ctx.sema
                    )
                    if group.symbols == regularMemberCandidates {
                        regularMemberGroupResolution = resolved
                    }
                    if let chosen = resolved.chosenCallee {
                        if implicitNominalCallUsesHiddenDslReceiver(chosen, suppliedReceiver: group.receiverType, ctx: ctx) {
                            return reportHiddenImplicitDslCall(id, name: calleeName, range: range, ctx: ctx)
                        }
                        let importedDispatchReceiver = importedObjectDispatchReceiverOwners(
                            named: calleeName,
                            candidates: [chosen],
                            ctx: ctx
                        )[chosen]
                        let resultType = bindCallAndResolveReturnType(
                            id,
                            chosen: chosen,
                            resolved: resolved,
                            sema: sema,
                            dispatchReceiverSymbol: importedDispatchReceiver
                        )
                        sema.bindings.markImplicitReceiverMember(id, name: calleeName)
                        if let extensionSymbol = group.extensionSymbol {
                            sema.bindings.markImplicitExtensionReceiver(id, symbol: extensionSymbol)
                        }
                        markCoroutineScopeImplicitReceiverCallIfNeeded(
                            id,
                            chosenCallee: chosen,
                            receiverType: receiverType,
                            ctx: ctx
                        )
                        sema.bindings.bindExprType(id, type: resultType)
                        return resultType
                    }
                }
                if regularMemberCandidates.count == 1,
                   let bestCandidate = regularMemberCandidates.first,
                   let sig = sema.symbols.functionSignature(for: bestCandidate),
                   !implicitNominalCallUsesHiddenDslReceiver(bestCandidate, suppliedReceiver: receiverType, ctx: ctx),
                   // The lenient bind installs an identity parameter mapping
                   // and cannot express a receiver mismatch, so it must not
                   // fire when the implicit receiver's nullability cannot
                   // supply the declared extension receiver — `String?` must
                   // not bind a `String` extension (KUU-4501).
                   !isUnsafeNullableImplicitReceiverCall(
                       bestCandidate, supplyingReceiverType: receiverType,
                       argCount: args.count, sema: sema, interner: interner
                   ),
                   !(sema.symbols.parentSymbol(for: bestCandidate).flatMap {
                       sema.symbols.symbol($0)?.kind
                   } == .object
                       && sig.receiverType.map { !sema.types.isSubtype(receiverType, $0) } == true)
                {
                    if sig.classTypeParameterCount > 0 {
                        if let result = bindClassOnlyImplicitReceiverMemberFallback(
                            id, chosen: bestCandidate, calleeName: calleeName,
                            args: args, argTypes: memberArgTypes, range: range,
                            receiverType: nonNullReceiver, explicitTypeArgs: explicitTypeArgs, ctx: ctx
                        ) {
                            return result
                        }
                    } else if !implicitReceiverFallbackResolutionIsInapplicable(regularMemberGroupResolution) {
                        let mapping = Dictionary(uniqueKeysWithValues: args.indices.map { ($0, $0) })
                        sema.bindings.bindCall(id, binding: CallBinding(
                            chosenCallee: bestCandidate, substitutedTypeArguments: [], parameterMapping: mapping
                        ))
                        sema.bindings.bindCallableTarget(id, target: .symbol(bestCandidate))
                        sema.bindings.markImplicitReceiverMember(id, name: calleeName)
                        sema.bindings.bindExprType(id, type: sig.returnType)
                        return sig.returnType
                    }
                }
            }
            for outerReceiver in ctx.outerReceiverTypes.reversed() {
                let outerNonNullReceiver = sema.types.makeNonNullable(outerReceiver.type)
                guard let outerReceiverSymbol = outerReceiver.symbol,
                      outerNonNullReceiver != nonNullReceiver
                else {
                    continue
                }
                var outerCandidates = driver.helpers.collectMemberFunctionCandidates(
                    named: calleeName,
                    receiverType: outerNonNullReceiver,
                    sema: sema,
                    interner: interner
                )
                outerCandidates = outerCandidates.filter(isVisibleMemberCandidate)
                guard !outerCandidates.isEmpty else {
                    continue
                }
                var outerMemberExtensionCandidates: [(symbol: SymbolID, receiverType: TypeID)] = []
                var outerRegularCandidates: [SymbolID] = []
                for candidate in outerCandidates {
                    guard sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil else {
                        outerRegularCandidates.append(candidate)
                        continue
                    }
                    guard let signature = sema.symbols.functionSignature(for: candidate),
                          let declaredReceiver = signature.receiverType,
                          let picked = ctx.implicitReceiverMemberLookupEntries().first(where: { entry in
                              implicitMemberExtensionReceiverMatches(entry.type, declared: declaredReceiver, sema: sema)
                          })
                    else { continue }
                    outerMemberExtensionCandidates.append((candidate, picked.type))
                    if let pickedSymbol = picked.symbol {
                        memberExtensionReceiverMarks[candidate] = pickedSymbol
                    }
                }
                let outerArgTypes = args.map { argument in
                    driver.inferExpr(argument.expr, ctx: ctx, locals: &locals)
                }
                let resolvedOuterArgs = zip(args, outerArgTypes).map { argument, type in
                    CallArg.source(argument, type: type, callRange: range, ast: ctx.ast)
                }
                let resolvedOuter = ctx.resolver.resolveCall(
                    candidates: outerRegularCandidates,
                    call: CallExpr(
                        range: range,
                        calleeName: calleeName,
                        args: resolvedOuterArgs,
                        explicitTypeArgs: explicitTypeArgs,
                        dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
                    ),
                    expectedType: overloadResolutionExpectedType(from: expectedType, sema: sema),
                    implicitReceiverType: outerReceiver.type,
                    ctx: ctx.sema
                )
                func bindResolvedOuterCall(
                    _ chosen: SymbolID,
                    resolved: ResolvedCall,
                    memberExtensionReceiverMarks: inout [SymbolID: SymbolID]
                ) -> TypeID {
                    let supplied = outerMemberExtensionCandidates.first { $0.symbol == chosen }?.receiverType
                        ?? outerReceiver.type
                    if implicitNominalCallUsesHiddenDslReceiver(chosen, suppliedReceiver: supplied, ctx: ctx) {
                        return reportHiddenImplicitDslCall(id, name: calleeName, range: range, ctx: ctx)
                    }
                    let resultType = bindCallAndResolveReturnType(
                        id,
                        chosen: chosen,
                        resolved: resolved,
                        sema: sema
                    )
                    sema.bindings.markImplicitReceiverMember(id, name: calleeName)
                    sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: outerReceiverSymbol)
                    if let extensionReceiverSymbol = memberExtensionReceiverMarks[chosen] {
                        sema.bindings.markImplicitExtensionReceiver(id, symbol: extensionReceiverSymbol)
                    }
                    markCoroutineScopeImplicitReceiverCallIfNeeded(
                        id,
                        chosenCallee: chosen,
                        receiverType: outerReceiver.type,
                        ctx: ctx
                    )
                    sema.bindings.bindExprType(id, type: resultType)
                    return resultType
                }
                if resolvedOuter.chosenCallee == nil {
                    for (receiverType, receiverCandidates) in Self.groupOuterExtensionCandidates(outerMemberExtensionCandidates) {
                        let resolvedExtension = ctx.resolver.resolveCall(
                            candidates: receiverCandidates,
                            call: CallExpr(
                                range: range,
                                calleeName: calleeName,
                                args: resolvedOuterArgs,
                                explicitTypeArgs: explicitTypeArgs,
                                dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
                            ),
                            expectedType: overloadResolutionExpectedType(from: expectedType, sema: sema),
                            implicitReceiverType: receiverType,
                            ctx: ctx.sema
                        )
                        if let chosen = resolvedExtension.chosenCallee {
                            return bindResolvedOuterCall(
                                chosen, resolved: resolvedExtension, memberExtensionReceiverMarks: &memberExtensionReceiverMarks
                            )
                        }
                    }
                }
                if let chosen = resolvedOuter.chosenCallee {
                    return bindResolvedOuterCall(
                        chosen, resolved: resolvedOuter, memberExtensionReceiverMarks: &memberExtensionReceiverMarks
                    )
                }
                if outerCandidates.count == 1,
                   let bestCandidate = outerCandidates.first,
                   let sig = sema.symbols.functionSignature(for: bestCandidate),
                   !implicitNominalCallUsesHiddenDslReceiver(
                       bestCandidate,
                       suppliedReceiver: outerMemberExtensionCandidates.first { $0.symbol == bestCandidate }?.receiverType
                           ?? outerReceiver.type,
                       ctx: ctx
                   ),
                   !(outerRegularCandidates.contains(bestCandidate)
                       && implicitReceiverFallbackResolutionIsInapplicable(resolvedOuter)),
                   !isUnsafeNullableImplicitReceiverCall(
                       bestCandidate,
                       supplyingReceiverType: outerMemberExtensionCandidates.first(where: {
                           $0.symbol == bestCandidate
                       })?.receiverType ?? outerReceiver.type,
                       argCount: args.count, sema: sema, interner: interner
                   )
                {
                    let mapping = Dictionary(uniqueKeysWithValues: args.indices.map { ($0, $0) })
                    sema.bindings.bindCall(
                        id,
                        binding: CallBinding(
                            chosenCallee: bestCandidate,
                            substitutedTypeArguments: [],
                            parameterMapping: mapping
                        )
                    )
                    sema.bindings.bindCallableTarget(id, target: .symbol(bestCandidate))
                    sema.bindings.markImplicitReceiverMember(id, name: calleeName)
                    sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: outerReceiverSymbol)
                    if let extensionReceiverSymbol = memberExtensionReceiverMarks[bestCandidate] {
                        sema.bindings.markImplicitExtensionReceiver(id, symbol: extensionReceiverSymbol)
                    }
                    let resultType = sig.returnType
                    sema.bindings.bindExprType(id, type: resultType)
                    return resultType
                }
            }
            if let fallbackType = tryBindImplicitReceiverSyntheticExtensionCall(
                id, calleeName: calleeName, receiverType: receiverType, args: args,
                range: range, ctx: ctx, locals: &locals, expectedType: expectedType,
                explicitTypeArgs: explicitTypeArgs
            ) { return fallbackType }
        }
        return nil
    }

    /// Group immutable candidate rows in first-receiver encounter order.
    /// Retain every symbol occurrence, including duplicates within a group.
    static func groupOuterExtensionCandidates(
        _ candidates: [(symbol: SymbolID, receiverType: TypeID)]
    ) -> [(receiverType: TypeID, symbols: [SymbolID])] {
        var indices: [TypeID: Int] = [:]
        var groups: [(receiverType: TypeID, symbols: [SymbolID])] = []
        for candidate in candidates {
            if let index = indices[candidate.receiverType] {
                groups[index].symbols.append(candidate.symbol)
            } else {
                indices[candidate.receiverType] = groups.count
                groups.append((candidate.receiverType, [candidate.symbol]))
            }
        }
        return groups
    }

    private func implicitReceiverFallbackResolutionIsInapplicable(
        _ resolved: ResolvedCall?
    ) -> Bool {
        switch resolved?.diagnostic?.code {
        case "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0480":
            return true
        default:
            return false
        }
    }
}
