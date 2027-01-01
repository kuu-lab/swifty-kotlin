
extension CallTypeChecker {
    private func implicitExtensionPropertyDispatchEntry(
        for owner: SymbolID,
        ctx: TypeInferenceContext
    ) -> (type: TypeID, symbol: SymbolID?)? {
        let sema = ctx.sema
        return ctx.implicitReceiverMemberLookupEntries().first { entry in
            driver.helpers.allNominalSymbols(
                of: entry.type, types: sema.types, symbols: sema.symbols, interner: ctx.interner
            ).contains { root in
                root == owner || sema.types.isNominalSubtypeSymbol(root, of: owner)
            }
        }
    }

    func receiverQualifierIsTypeAlias(
        receiverID: ExprID,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        if case let .nameRef(name, _) = ctx.ast.arena.expr(receiverID) {
            if let bound = sema.bindings.identifierSymbol(for: receiverID),
               let symbol = sema.symbols.symbol(bound) {
                switch symbol.kind {
                case .class, .interface, .object, .enumClass, .annotationClass, .typeAlias:
                    break
                default:
                    return false
                }
            }
            return ctx.valueScopeLookup(name).matches.contains {
                sema.symbols.symbol($0)?.kind == .typeAlias
            }
        }
        return sema.bindings.identifierSymbol(for: receiverID)
            .flatMap { sema.symbols.symbol($0) }?.kind == .typeAlias
    }

    func resolveClassNameMemberValue(
        ownerNominalSymbol: SymbolID,
        memberName: InternedString,
        sema: SemaModule,
        isExplicitCall: Bool
    ) -> (symbol: SymbolID, type: TypeID)? {
        guard let owner = sema.symbols.symbol(ownerNominalSymbol) else {
            return nil
        }
        let memberFQName = owner.fqName + [memberName]
        var candidates = sema.symbols.lookupAll(fqName: memberFQName).sorted(by: { $0.rawValue < $1.rawValue })
        // An imported-library twin of the owner classifier shares every member
        // FQName, so `lookupAll` returns both declarations' entries and the
        // lower symbol ID — usually the imported copy — would win below even
        // though the qualifier resolved to the source classifier (KUU-4274).
        // Prefer members parented to the resolved owner; fall back to the
        // full list when it declares no direct member of this name.
        let ownerChildren = candidates.filter {
            sema.symbols.parentSymbol(for: $0) == ownerNominalSymbol
        }
        if !ownerChildren.isEmpty {
            candidates = ownerChildren
        }
        if candidates.isEmpty {
            candidates = sema.symbols.lookupByShortName(memberName)
                .filter { candidate in
                    sema.symbols.parentSymbol(for: candidate) == ownerNominalSymbol
                }
                .sorted(by: { $0.rawValue < $1.rawValue })
        }
        for candidate in candidates {
            guard let candidateSymbol = sema.symbols.symbol(candidate) else {
                continue
            }
            switch candidateSymbol.kind {
            case .field:
                // Explicit enum-entry calls require a real operator invoke;
                // a field read must not stand in for that invocation.
                if isExplicitCall, sema.symbols.enumOwnerSymbol(for: candidateSymbol) != nil {
                    continue
                }
                if let fieldType = sema.symbols.propertyType(for: candidate) {
                    return (candidate, fieldType)
                }
            case .property where candidateSymbol.flags.contains(.static):
                if let propertyType = sema.symbols.propertyType(for: candidate) {
                    return (candidate, propertyType)
                }
            case .object:
                let objectType = sema.types.make(.classType(ClassType(
                    classSymbol: candidate,
                    args: [],
                    nullability: .nonNull
                )))
                return (candidate, objectType)
            default:
                continue
            }
        }
        return nil
    }

    private func isUserSourceExtensionPropertyDeclaration(_ candidate: SymbolID, sema: SemaModule) -> Bool {
        guard let sourceFileID = sema.symbols.sourceFileID(for: candidate)
                ?? sema.symbols.symbol(candidate)?.declSite?.start.file
        else {
            return false
        }
        return driver.sourceManager?.origin(of: sourceFileID) == .user
    }

    private func isExtensionPropertyPackageReachable(
        _ candidate: SymbolID, named calleeName: InternedString, ctx: TypeInferenceContext
    ) -> Bool {
        guard let symbol = ctx.sema.symbols.symbol(candidate),
              let file = ctx.currentASTFile
        else { return false }
        let package = Array(symbol.fqName.dropLast())
        if file.packageFQName == package { return true }
        return file.imports.contains { item in
            if item.isWildcard { return item.path == package }
            return item.path == symbol.fqName && (item.alias == nil || item.alias == calleeName)
        }
    }

    // A short-name recovery must not import a top-level user or project
    // property. Source-free and bundled member compatibility remain separate.
    private func requiresUserExtensionPropertyScope(_ candidate: SymbolID, sema: SemaModule) -> Bool {
        (isUserSourceExtensionPropertyDeclaration(candidate, sema: sema)
            || sema.symbols.importedProjectProvider(for: candidate) != nil)
            && sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
    }

    /// A competing ordinary top-level project getter cannot be rescued by
    /// another return expectation or the compatibility package preference.
    /// Only terminal ambiguity is returned; other outcomes use the existing
    /// property resolution and binding path.
    func ordinaryTopLevelExtensionPropertyAmbiguity(
        named name: InternedString, receiverType: TypeID,
        range: SourceRange, ctx: TypeInferenceContext
    ) -> Diagnostic? {
        let sema = ctx.sema
        let scopedProperties = ctx.cachedScopeLookupMergingChain(name).filter {
            sema.symbols.extensionPropertyGetterAccessor(for: $0) != nil
        }
        guard scopedProperties.count > 1, scopedProperties.allSatisfy({ property in
            sema.symbols.isSourceBackedSymbol(property)
                && !sema.symbols.isSyntheticStubSymbol(property)
                && requiresUserExtensionPropertyScope(property, sema: sema)
                && (sema.symbols.parentSymbol(for: property).map {
                    sema.symbols.symbol($0)?.kind == .package
                } ?? true)
        }) else { return nil }
        return driver.exprChecker.selectImplicitExtensionProperty(
            named: name, receiverType: receiverType, dispatchReceiverTypes: [],
            range: range, blameRange: range, ctx: ctx, requireOrdinaryDeclarations: true,
            candidateFilter: { scopedProperties.contains($0) }
        ).ambiguity
    }

    /// Use the ordinary applicable value scope before the legacy package
    /// preference when one explicitly imported project property competes
    /// with an ordinary property from the current package.
    private func preferredExplicitOrdinaryExtensionProperty(
        over candidates: [SymbolID], named name: InternedString,
        receiverType: TypeID, range: SourceRange, ctx: TypeInferenceContext
    ) -> SymbolID? {
        let sema = ctx.sema
        // A same-package function with this name cannot participate in a
        // property read; the ordinary getter collector also excludes it.
        let propertyScopeCandidates = candidates.filter { sema.symbols.symbol($0)?.kind != .function }
        guard let file = ctx.currentASTFile, ctx.builderInference == nil,
              !propertyScopeCandidates.isEmpty,
              propertyScopeCandidates.allSatisfy({ candidate in
                  guard let declaration = sema.symbols.symbol(candidate), declaration.kind == .property,
                        requiresUserExtensionPropertyScope(candidate, sema: sema)
                  else { return false }
                  return declaration.fqName.dropLast().elementsEqual(file.packageFQName)
              })
        else { return nil }
        let imports = file.imports.filter { !$0.isWildcard && ($0.alias ?? $0.path.last) == name }
        guard !imports.isEmpty else { return nil }
        let call = CallExpr(range: range, calleeName: name, args: [],
                            dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type))
        let applicable = ctx.valueScopeLookup(name, matching: { candidate in
            guard let declaration = sema.symbols.symbol(candidate), declaration.kind == .property,
                  requiresUserExtensionPropertyScope(candidate, sema: sema),
                  !sema.symbols.isSyntheticStubSymbol(candidate),
                  !ctx.isCandidateBlockedByDslMarker(candidate),
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                  ctx.visibilityChecker.isAccessible(declaration, fromFile: ctx.currentFileID,
                                                     enclosingClass: ctx.enclosingClassSymbol),
                  let getter = sema.symbols.extensionPropertyGetterAccessor(for: candidate)
            else { return false }
            return !ctx.resolver.probeCall(candidates: [getter], call: call, expectedType: nil,
                                           implicitReceiverType: receiverType, ctx: sema).viableCandidates.isEmpty
        }).matches
        guard applicable.count == 1, let property = applicable.first,
              let declaration = sema.symbols.symbol(property),
              imports.contains(where: { $0.path == declaration.fqName })
        else { return nil }
        return property
    }

    func resolveExtensionPropertyGetter(
        id: ExprID,
        calleeName: InternedString,
        range: SourceRange,
        receiverType: TypeID,
        expectedType: TypeID?,
        ctx: TypeInferenceContext,
        preferredSourcePackage: [InternedString]? = nil,
        bindCall: Bool = true,
        bindExpression: Bool = true,
        requireInScope: Bool = false,
        invocationCandidateFilter: ((SymbolID) -> Bool)? = nil,
        onResolved: ((SymbolID, CallBinding) -> Void)? = nil
    ) -> TypeID? {
        let sema = ctx.sema
        let initialScopeCandidates = if invocationCandidateFilter == nil {
            ctx.cachedScopeLookup(calleeName, hasAdditionalDispatchReceiver: { property in
                guard let getter = sema.symbols.extensionPropertyGetterAccessor(for: property) else {
                    return false
                }
                return importedObjectDispatchReceiverOwners(named: calleeName, candidates: [getter], ctx: ctx)[getter] != nil
            })
        } else {
            ctx.scope.lookupMergingChain(calleeName)
        }
        let preferredOrdinaryProperty: SymbolID? = if invocationCandidateFilter == nil, bindExpression, bindCall {
            preferredExplicitOrdinaryExtensionProperty(
                over: initialScopeCandidates, named: calleeName, receiverType: receiverType,
                range: range, ctx: ctx
            )
        } else { nil }
        let scopedCandidates = preferredOrdinaryProperty.map { [$0] } ?? initialScopeCandidates
        let preferredSourcePackage = preferredOrdinaryProperty == nil ? preferredSourcePackage : nil
        let visible = ctx.filterByVisibility(scopedCandidates).visible
        // `visible` keeps only the innermost scope tier, so a nearer
        // non-extension binding (an unrelated class member or local `val`
        // of the same name) hides an imported member extension from it even
        // though explicit-receiver `recv.name` access still sees the
        // extension (KUU-3776). The merged chain retains those shadowed
        // scope bindings for the dispatch-receiver/import reachability
        // check below.
        let reachableScopeCandidates = Set(ctx.scope.lookupMergingChain(calleeName))
        var getterCandidates: [SymbolID] = []
        var propertyForGetter: [SymbolID: SymbolID] = [:]
        var deferredReceiverConstraints: [SymbolID: [VariableConstraint]] = [:]
        var invisibleProperties: [SymbolID] = []
        func hasDispatchReceiverOrImport(for candidate: SymbolID) -> Bool {
            guard let owner = sema.symbols.parentSymbol(for: candidate),
                  let ownerSymbol = sema.symbols.symbol(owner),
                  ownerSymbol.kind == .class || ownerSymbol.kind == .interface
                      || ownerSymbol.kind == .object
            else {
                return true
            }
            if visible.contains(candidate) || reachableScopeCandidates.contains(candidate) {
                return true
            }
            return implicitPropertyOwnerReceiver(for: owner, ctx: ctx) != nil
        }
        func isInInvocationScope(_ candidate: SymbolID) -> Bool {
            guard requireInScope || requiresUserExtensionPropertyScope(candidate, sema: sema) else { return true }
            if visible.contains(candidate) { return true }
            if !requireInScope, reachableScopeCandidates.contains(candidate) { return true }
            guard sema.symbols.symbol(candidate) != nil else { return false }
            if let owner = sema.symbols.parentSymbol(for: candidate),
               let ownerInfo = sema.symbols.symbol(owner),
               ownerInfo.kind == .class || ownerInfo.kind == .interface || ownerInfo.kind == .object {
                return hasDispatchReceiverOrImport(for: candidate)
            }
            return isExtensionPropertyPackageReachable(candidate, named: calleeName, ctx: ctx)
        }
        func collectGetterCandidate(from candidate: SymbolID, requireSynthetic: Bool) {
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .property,
                  !ctx.isCandidateBlockedByDslMarker(candidate),
                  !requireSynthetic || symbol.flags.contains(.synthetic),
                  hasDispatchReceiverOrImport(for: candidate),
                  isInInvocationScope(candidate),
                  invocationCandidateFilter?(candidate) ?? true,
                  preferredSourcePackage == nil || isUserSourceExtensionPropertyDeclaration(candidate, sema: sema)
                      || Array(symbol.fqName.dropLast()) == preferredSourcePackage,
                  let receiver = sema.symbols.extensionPropertyReceiverType(for: candidate)
            else {
                return
            }
            let receiverConstraints: [VariableConstraint]?
            if extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: receiverType,
                declaredReceiver: receiver,
                sema: sema
            ) {
                receiverConstraints = nil
            } else if let deferred = deferredBuilderReceiverConstraints(
                callSiteReceiver: receiverType,
                declaredReceiver: receiver,
                ctx: ctx,
                blameRange: range
            ) {
                receiverConstraints = deferred
            } else {
                return
            }
            guard let getterAccessor = sema.symbols.extensionPropertyGetterAccessor(for: candidate) else {
                return
            }
            guard ctx.visibilityChecker.isAccessible(
                symbol,
                fromFile: ctx.currentFileID,
                enclosingClass: ctx.enclosingClassSymbol
            ) else {
                if !invisibleProperties.contains(candidate) {
                    invisibleProperties.append(candidate)
                }
                return
            }
            if !getterCandidates.contains(getterAccessor) {
                getterCandidates.append(getterAccessor)
                propertyForGetter[getterAccessor] = candidate
            }
            if let receiverConstraints {
                deferredReceiverConstraints[candidate] = receiverConstraints
            }
        }
        var implicitMemberExtensionProperties: Set<SymbolID> = []
        for dispatchReceiver in ctx.implicitReceiverMemberLookupEntries() {
            let receiverRoots = driver.helpers.allNominalSymbols(
                of: dispatchReceiver.type,
                types: sema.types,
                symbols: sema.symbols,
                interner: ctx.interner
            )
            for candidate in sema.symbols.lookupByShortName(calleeName) {
                guard !ctx.isCandidateBlockedByDslMarker(candidate),
                      let owner = sema.symbols.memberExtensionOwnerSymbol(for: candidate),
                      receiverRoots.contains(where: { root in
                          root == owner || sema.types.isNominalSubtypeSymbol(root, of: owner)
                      }),
                      let receiver = sema.symbols.extensionPropertyReceiverType(for: candidate),
                      extensionSyntheticFallbackReceiverMatches(
                          callSiteReceiver: receiverType,
                          declaredReceiver: receiver,
                          sema: sema
                      )
                else {
                    continue
                }
                implicitMemberExtensionProperties.insert(candidate)
                collectGetterCandidate(from: candidate, requireSynthetic: false)
            }
        }
        let overridingMemberExtensionProperties = implicitMemberExtensionProperties.filter { property in
            sema.symbols.symbol(property)?.flags.contains(.overrideMember) == true
        }
        if !overridingMemberExtensionProperties.isEmpty {
            getterCandidates.removeAll { getter in
                guard let property = propertyForGetter[getter],
                      let propertyOwner = sema.symbols.memberExtensionOwnerSymbol(for: property),
                      let propertyReceiver = sema.symbols.extensionPropertyReceiverType(for: property)
                else {
                    return false
                }
                return overridingMemberExtensionProperties.contains { overridingProperty in
                    guard overridingProperty != property,
                          let overridingOwner = sema.symbols.memberExtensionOwnerSymbol(for: overridingProperty),
                          overridingOwner != propertyOwner,
                          sema.types.isNominalSubtypeSymbol(overridingOwner, of: propertyOwner),
                          let overridingReceiver = sema.symbols.extensionPropertyReceiverType(for: overridingProperty)
                    else {
                        return false
                    }
                    return sema.types.isSubtype(overridingReceiver, propertyReceiver)
                        && sema.types.isSubtype(propertyReceiver, overridingReceiver)
                }
            }
            propertyForGetter = propertyForGetter.filter { getter, _ in getterCandidates.contains(getter) }
        }
        func isUnavailableKotlinMathProperty(_ candidate: SymbolID) -> Bool {
            guard let symbol = sema.symbols.symbol(candidate) else {
                return false
            }
            let kotlinMathPackage = [
                ctx.interner.intern("kotlin"),
                ctx.interner.intern("math"),
            ]
            guard Array(symbol.fqName.dropLast()) == kotlinMathPackage else {
                return false
            }
            guard let sourceFile = ctx.currentASTFile else {
                return true
            }
            if sourceFile.packageFQName == kotlinMathPackage {
                return false
            }
            return !sourceFile.imports.contains { importDecl in
                importDecl.path == kotlinMathPackage
                    || importDecl.path == symbol.fqName
            }
        }
        // kotlin.reflect.full is not a Kotlin default import: its extension
        // properties are visible only through an explicit import or from the
        // same package (KUU-4070). The short-name recoveries below must not
        // surface them unqualified.
        let reflectFullPackage = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("reflect"),
            ctx.interner.intern("full"),
        ]
        func isUnavailableReflectFullProperty(_ candidate: SymbolID) -> Bool {
            guard let symbol = sema.symbols.symbol(candidate),
                  Array(symbol.fqName.dropLast()) == reflectFullPackage,
                  !reachableScopeCandidates.contains(candidate)
            else {
                return false
            }
            guard let sourceFile = ctx.currentASTFile else {
                return true
            }
            if sourceFile.packageFQName == reflectFullPackage {
                return false
            }
            return !sourceFile.imports.contains { importDecl in
                if importDecl.isWildcard { return importDecl.path == reflectFullPackage }
                return importDecl.path == symbol.fqName
                    && (importDecl.alias ?? symbol.name) == calleeName
            }
        }
        if let preferredSourcePackage {
            let sourceCandidates = sema.symbols.lookupByShortName(calleeName).filter { candidate in
                guard let symbol = sema.symbols.symbol(candidate),
                      symbol.kind == .property,
                      Array(symbol.fqName.dropLast()) == preferredSourcePackage
                          || isUserSourceExtensionPropertyDeclaration(candidate, sema: sema)
                else {
                    return false
                }
                return true
            }
            for candidate in sourceCandidates {
                collectGetterCandidate(from: candidate, requireSynthetic: false)
            }
        }
        for candidate in visible {
            collectGetterCandidate(from: candidate, requireSynthetic: false)
        }
        let implicitMemberExtensionGetters = Set(getterCandidates.filter { getter in
            guard let property = propertyForGetter[getter] else { return false }
            return implicitMemberExtensionProperties.contains(property)
        })
        if !implicitMemberExtensionGetters.isEmpty {
            getterCandidates = getterCandidates.filter(implicitMemberExtensionGetters.contains)
            propertyForGetter = propertyForGetter.filter { implicitMemberExtensionGetters.contains($0.key) }
        }
        if getterCandidates.isEmpty,
           KnownCompilerNames(interner: ctx.interner).knownJvmPropertyNames.contains(calleeName)
        {
            for candidate in sema.symbols.lookupByShortName(calleeName) {
                collectGetterCandidate(from: candidate, requireSynthetic: true)
            }
        }
        if getterCandidates.isEmpty {
            for candidate in sema.symbols.lookupByShortName(calleeName)
                where !isUnavailableKotlinMathProperty(candidate)
                    && !isUnavailableReflectFullProperty(candidate)
            {
                collectGetterCandidate(from: candidate, requireSynthetic: true)
            }
        }
        if getterCandidates.isEmpty {
            for candidate in sema.symbols.lookupByShortName(calleeName)
                where sema.symbols.isSourceBackedSymbol(candidate)
                    && !isUnavailableKotlinMathProperty(candidate)
                    && !isUnavailableReflectFullProperty(candidate)
            {
                collectGetterCandidate(from: candidate, requireSynthetic: false)
            }
        }
        guard !getterCandidates.isEmpty else {
            if let firstInvisible = invisibleProperties.first,
               let invisibleSymbol = sema.symbols.symbol(firstInvisible)
            {
                // Compound-assignment reads bind the property identifier rather
                // than a call; the caller re-checks accessibility on that bound
                // symbol, so surface the invisible declaration instead of
                // emitting a duplicate diagnostic here.
                if !bindCall, bindExpression {
                    sema.bindings.bindIdentifier(id, symbol: firstInvisible)
                    return sema.symbols.propertyType(for: firstInvisible)
                        ?? sema.types.errorType
                }
                driver.helpers.emitVisibilityError(
                    for: invisibleSymbol,
                    name: ctx.interner.resolve(calleeName),
                    range: range,
                    diagnostics: ctx.sema.diagnostics
                )
                return bindExpression ? driver.helpers.bindAndReturnErrorType(id, sema: sema) : sema.types.errorType
            }
            return nil
        }

        if invocationCandidateFilter != nil,
           let priority = getterCandidates.compactMap({ propertyForGetter[$0] }).map({
               callableInvocationScopePriority($0, named: calleeName, ctx: ctx)
           }).min() {
            getterCandidates.removeAll { getter in
                guard let property = propertyForGetter[getter] else { return true }
                return callableInvocationScopePriority(property, named: calleeName, ctx: ctx) != priority
            }
        }
        getterCandidates = rankExtensionPropertyGetterCandidates(
            getterCandidates, propertyForGetter: propertyForGetter, receiverType: receiverType,
            calleeName: calleeName, range: range, ctx: ctx
        )
        propertyForGetter = propertyForGetter.filter { getter, _ in getterCandidates.contains(getter) }
        if getterCandidates.count == 1,
           let getter = getterCandidates.first,
           let property = propertyForGetter[getter],
           let constraints = deferredReceiverConstraints[property]
        {
            ctx.builderInference?.constraints.append(contentsOf: constraints)
        }
        let resolvedReceiverType = resolvedBuilderInferenceType(receiverType, ctx: ctx)
        func resolveGetter(expecting expected: TypeID?) -> ResolvedCall {
            ctx.resolver.resolveCall(
                candidates: getterCandidates,
                call: CallExpr(
                    range: range,
                    calleeName: calleeName,
                    args: [],
                    dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
                ),
                expectedType: expected,
                implicitReceiverType: resolvedReceiverType,
                ctx: ctx.sema
            )
        }
        var resolved = resolveGetter(expecting: expectedType)
        // A property can be used where a contravariant generic type is
        // expected (for example Comparator<String> passed to sortedWith's
        // Comparator<in String> parameter).  The callable resolver's
        // expected-return-type check is stricter than Kotlin's variance rule;
        // retry without that contextual constraint after receiver filtering so
        // the unique source-backed getter still resolves.
        if resolved.chosenCallee == nil, expectedType != nil {
            resolved = resolveGetter(expecting: nil)
        }
        guard resolved.diagnostic == nil, let chosen = resolved.chosenCallee else {
            return nil
        }

        validateReifiedPropertyArguments(chosen, arguments: resolved.substitutedTypeArguments, range: range, ctx: ctx)

        let importedDispatchReceiver = importedObjectDispatchReceiverOwners(
            named: calleeName,
            candidates: [chosen],
            ctx: ctx
        )[chosen]
        let memberExtensionDispatchReceiver = sema.symbols.memberExtensionOwnerSymbol(for: chosen).flatMap { owner in
            implicitExtensionPropertyDispatchEntry(for: owner, ctx: ctx)?.symbol
        }
        let dispatchReceiver = importedDispatchReceiver ?? memberExtensionDispatchReceiver

        let getterBinding = CallBinding(
            chosenCallee: chosen,
            substitutedTypeArguments: resolved.substitutedTypeArguments.sorted { $0.key.rawValue < $1.key.rawValue }.map(\.value),
            parameterMapping: resolved.parameterMapping,
            dispatchReceiverSymbol: dispatchReceiver,
            contextParameterReceiverSymbols: contextParameterReceiverSymbols(
                for: chosen,
                substitution: resolved.substitutedTypeArguments,
                ctx: ctx
            )
        )
        if bindExpression {
            sema.bindings.bindExtensionPropertyGetterCall(id, binding: getterBinding)
        } else if let property = propertyForGetter[chosen] ?? sema.symbols.accessorOwnerProperty(for: chosen) {
            onResolved?(property, getterBinding)
        }
        if bindExpression && bindCall {
            sema.bindings.bindCall(
                id,
                binding: getterBinding
            )
            sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
        }
        let deprecationCheckTarget: SymbolID
        let ownerProperty = sema.symbols.accessorOwnerProperty(for: chosen)
            ?? (bindCall ? nil : propertyForGetter[chosen] ?? sema.symbols.parentSymbol(for: chosen))
        if bindExpression, let ownerProperty, sema.symbols.symbol(ownerProperty)?.kind == .property {
            sema.bindings.bindIdentifier(id, symbol: ownerProperty)
            deprecationCheckTarget = ownerProperty
        } else {
            deprecationCheckTarget = chosen
        }
        driver.helpers.checkDeprecation(
            for: deprecationCheckTarget,
            sema: sema,
            interner: ctx.interner,
            range: range,
            diagnostics: ctx.sema.diagnostics
        )
        driver.helpers.checkOptIn(
            for: deprecationCheckTarget,
            ctx: ctx,
            range: range,
            diagnostics: ctx.sema.diagnostics
        )
        if let property = propertyForGetter[chosen], property != deprecationCheckTarget {
            driver.helpers.checkOptIn(
                for: property,
                ctx: ctx,
                range: range,
                diagnostics: ctx.sema.diagnostics
            )
        }
        guard let signature = sema.symbols.functionSignature(for: chosen) else {
            return sema.types.anyType
        }
        var returnType = propertyForGetter[chosen].flatMap { sema.symbols.propertyType(for: $0) } ?? signature.returnType
        if let property = propertyForGetter[chosen],
           let owner = sema.symbols.parentSymbol(for: property),
           let info = sema.symbols.symbol(owner),
           info.kind == .class || info.kind == .interface || info.kind == .object {
            if let dispatchType = implicitPropertyOwnerReceiver(for: owner, ctx: ctx) {
                returnType = driver.helpers.resolveMemberPropertyType(
                    returnType, receiverType: dispatchType, ownerSymbol: owner, sema: sema
                )
            }
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        return sema.types.substituteTypeParameters(
            in: returnType,
            substitution: resolved.substitutedTypeArguments,
            typeVarBySymbol: typeVarBySymbol
        )
    }

    private func implicitPropertyOwnerReceiver(
        for owner: SymbolID,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let ownerType = sema.types.make(.classType(ClassType(
            classSymbol: owner, args: [], nullability: .nonNull
        )))
        let receiverTypes = ctx.implicitReceiverMemberLookupEntries().map(\.type)
        return receiverTypes.first { receiver in
            if sema.types.isSubtype(receiver, ownerType) { return true }
            guard case let .classType(type) = sema.types.kind(of: sema.types.makeNonNullable(receiver)) else { return false }
            return sema.types.isNominalSubtypeSymbol(type.classSymbol, of: owner)
        }
    }

    func rankExtensionPropertyGetterCandidates(
        _ getters: [SymbolID],
        propertyForGetter: [SymbolID: SymbolID],
        receiverType: TypeID,
        calleeName: InternedString,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let ranked = preferMostSpecificMemberReceiverCandidates(
            getters, receiverType: resolvedBuilderInferenceType(receiverType, ctx: ctx),
            sema: ctx.sema, interner: ctx.interner
        )
        return preferNominalPropertyReceiverOverBareTypeParameter(
            ranked, propertyForGetter: propertyForGetter, receiverType: receiverType,
            calleeName: calleeName, range: range, ctx: ctx
        )
    }

    /// A viable Foo<T> getter is narrower than a getter on an unconstrained
    /// declaration parameter even when both instantiate to the same receiver.
    /// Keep this comparison within one declaration/visibility tier.
    private func preferNominalPropertyReceiverOverBareTypeParameter(
        _ getters: [SymbolID],
        propertyForGetter: [SymbolID: SymbolID],
        receiverType: TypeID,
        calleeName: InternedString,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        guard getters.count > 1 else { return getters }
        let sema = ctx.sema
        let types = sema.types
        let symbols = sema.symbols
        func nominalReceiver(_ getter: SymbolID) -> TypeID? {
            guard let receiver = symbols.functionSignature(for: getter)?.receiverType else { return nil }
            switch types.kind(of: types.makeNonNullable(receiver)) {
            case .classType, .kClassType: return receiver
            default: return nil
            }
        }
        let nominalGetters = getters.filter { nominalReceiver($0) != nil }
        guard !nominalGetters.isEmpty else { return getters }
        let fallback = getters.filter { getter in
            guard let signature = symbols.functionSignature(for: getter),
                  let receiver = signature.receiverType,
                  case let .typeParam(parameter) = types.kind(of: types.makeNonNullable(receiver)),
                  let index = signature.typeParameterSymbols.firstIndex(of: parameter.symbol)
            else { return false }
            let declared = signature.typeParameterUpperBoundsList.indices.contains(index)
                ? signature.typeParameterUpperBoundsList[index] : []
            let stored = symbols.typeParameterUpperBounds(for: parameter.symbol)
            return (declared + stored).allSatisfy { $0 == types.anyType || $0 == types.nullableAnyType }
        }
        guard !fallback.isEmpty else { return getters }
        let call = CallExpr(
            range: range, calleeName: calleeName, args: [],
            dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
        )
        let actual = resolvedBuilderInferenceType(receiverType, ctx: ctx)
        let viable = Set(ctx.resolver.probeCall(
            candidates: getters, call: call, expectedType: nil,
            implicitReceiverType: actual, ctx: sema
        ).viableCandidates.map(\.symbol))
        let dominated = Set(fallback.filter { generic in
            guard viable.contains(generic), let property = propertyForGetter[generic],
                  let symbol = symbols.symbol(property)
            else { return false }
            let receiver = symbols.functionSignature(for: generic)?.receiverType
            return nominalGetters.contains { nominal in
                guard viable.contains(nominal), let other = propertyForGetter[nominal],
                      symbols.symbol(other)?.fqName == symbol.fqName,
                      symbols.parentSymbol(for: other) == symbols.parentSymbol(for: property),
                      let receiver, let otherReceiver = nominalReceiver(nominal)
                else { return false }
                return types.canHoldNull(receiver) || !types.canHoldNull(otherReceiver)
            }
        })
        return getters.filter { !dominated.contains($0) }
    }

    func resolveExtensionPropertySetter(
        id: ExprID,
        calleeName: InternedString,
        range: SourceRange,
        receiverType: TypeID,
        value: ExprID,
        locals: inout LocalBindings,
        ctx: TypeInferenceContext,
        requireCompanionExtension: Bool = false,
        emitUnresolvedDiagnostics: Bool = true,
        requireInScope: Bool = false,
        selectedProperty: SymbolID? = nil
    ) -> SymbolID? {
        let sema = ctx.sema
        let scopedCandidates = ctx.cachedScopeLookup(calleeName)
        let reachableScopeCandidates = Set(ctx.scope.lookupMergingChain(calleeName)).union(scopedCandidates)
        var setterCandidates: [SymbolID] = []
        var propertyForSetter: [SymbolID: SymbolID] = [:]
        var declaredGetters: [SymbolID] = []
        var propertyForGetter: [SymbolID: SymbolID] = [:]
        var invisibleProperties: [SemanticSymbol] = []
        var lexicalClassOwners: [SymbolID] = []
        var lexicalScope: Scope? = ctx.scope
        while let scope = lexicalScope as? BaseScope {
            if let memberScope = scope as? ClassMemberScope {
                lexicalClassOwners.append(memberScope.owner)
            }
            lexicalScope = scope.parent
        }
        func isAccessibleFromLexicalScope(_ symbol: SemanticSymbol) -> Bool {
            ctx.visibilityChecker.isAccessible(
                symbol,
                fromFile: ctx.currentFileID,
                enclosingClass: ctx.enclosingClassSymbol
            ) || lexicalClassOwners.contains {
                ctx.visibilityChecker.isAccessible(
                    symbol,
                    fromFile: ctx.currentFileID,
                    enclosingClass: $0
                )
            }
        }
        func collectSetterCandidate(from candidate: SymbolID, requireSynthetic: Bool) {
            guard selectedProperty == nil || candidate == selectedProperty,
                  let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .property,
                  !requireSynthetic || symbol.flags.contains(.synthetic),
                  !requireCompanionExtension || isCompanionExtension(candidate, ctx: ctx),
                  (!requiresUserExtensionPropertyScope(candidate, sema: sema) && !requireInScope)
                      || reachableScopeCandidates.contains(candidate)
                      || isExtensionPropertyPackageReachable(candidate, named: calleeName, ctx: ctx)
                      || sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil,
                  let receiver = sema.symbols.extensionPropertyReceiverType(for: candidate),
                  extensionSyntheticFallbackReceiverMatches(
                      callSiteReceiver: receiverType,
                      declaredReceiver: receiver,
                      sema: sema
                  )
            else {
                return
            }
            let getterAccessor = sema.symbols.extensionPropertyGetterAccessor(for: candidate)
            let setterAccessor = sema.symbols.extensionPropertySetterAccessor(for: candidate)
            guard let accessor = setterAccessor ?? getterAccessor else { return }
            if let owner = sema.symbols.memberExtensionOwnerSymbol(for: candidate) {
                let hasReceiver = implicitExtensionPropertyDispatchEntry(for: owner, ctx: ctx) != nil
                let hasImportedReceiver = importedObjectDispatchReceiverOwners(
                    named: calleeName, candidates: [accessor], ctx: ctx
                )[accessor] != nil
                guard hasReceiver || hasImportedReceiver else { return }
            }
            guard isAccessibleFromLexicalScope(symbol) else {
                if setterAccessor != nil, !invisibleProperties.contains(where: { $0.id == symbol.id }) {
                    invisibleProperties.append(symbol)
                }
                return
            }
            // Resolve a competing ordinary property by receiver before
            // considering whether it has a writable accessor or fits the RHS.
            if let getterAccessor,
               scopedCandidates.contains(candidate),
               sema.symbols.isSourceBackedSymbol(candidate),
               !sema.symbols.isSyntheticStubSymbol(candidate),
               !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
               propertyForGetter[getterAccessor] == nil
            {
                declaredGetters.append(getterAccessor)
                propertyForGetter[getterAccessor] = candidate
            }
            guard let setterAccessor else { return }
            if let setterVisibility = sema.symbols.propertySetterVisibility(for: candidate) {
                let setter = SemanticSymbol(
                    id: symbol.id,
                    kind: symbol.kind,
                    name: symbol.name,
                    fqName: symbol.fqName,
                    declSite: symbol.declSite,
                    visibility: setterVisibility,
                    flags: symbol.flags
                )
                guard isAccessibleFromLexicalScope(setter) else {
                    if !invisibleProperties.contains(where: { $0.id == setter.id }) {
                        invisibleProperties.append(setter)
                    }
                    return
                }
            }
            if !setterCandidates.contains(setterAccessor) {
                setterCandidates.append(setterAccessor)
                propertyForSetter[setterAccessor] = candidate
            }
        }
        for candidate in selectedProperty.map({ [$0] }) ?? scopedCandidates {
            collectSetterCandidate(from: candidate, requireSynthetic: false)
        }
        if setterCandidates.isEmpty, selectedProperty == nil {
            for candidate in sema.symbols.lookupByShortName(calleeName)
                where sema.symbols.isSourceBackedSymbol(candidate)
            {
                collectSetterCandidate(from: candidate, requireSynthetic: false)
            }
        }
        if setterCandidates.isEmpty, selectedProperty == nil {
            for candidate in sema.symbols.lookupByShortName(calleeName) {
                collectSetterCandidate(from: candidate, requireSynthetic: true)
            }
        }
        // An applicable read-only ordinary property from the winning scope
        // cannot disappear just because it has no setter. In particular, a
        // wildcard extension must not replace an explicitly imported val.
        if selectedProperty == nil,
           !setterCandidates.isEmpty,
           !requireCompanionExtension,
           scopedCandidates.count == 1,
           let property = scopedCandidates.first,
           let declaration = sema.symbols.symbol(property),
           declaration.kind == .property,
           !declaration.flags.contains(.mutable),
           sema.symbols.isSourceBackedSymbol(property),
           !sema.symbols.isSyntheticStubSymbol(property),
           !ctx.isCandidateBlockedByDslMarker(property),
           !isHiddenByDeprecationOrVersionAnnotation(property, symbols: sema.symbols),
           isAccessibleFromLexicalScope(declaration),
           sema.symbols.memberExtensionOwnerSymbol(for: property) == nil,
           isExtensionPropertyPackageReachable(property, named: calleeName, ctx: ctx),
           let getter = sema.symbols.extensionPropertyGetterAccessor(for: property),
           sema.symbols.extensionPropertyReceiverType(for: property) != nil,
           setterCandidates.allSatisfy({ setter in
               guard let lower = propertyForSetter[setter],
                     reachableScopeCandidates.contains(lower),
                     sema.symbols.isSourceBackedSymbol(lower),
                     !sema.symbols.isSyntheticStubSymbol(lower),
                     sema.symbols.memberExtensionOwnerSymbol(for: lower) == nil
               else { return false }
               return isExtensionPropertyPackageReachable(lower, named: calleeName, ctx: ctx)
           }),
           ctx.valueScopeLookup(calleeName, matching: {
               $0 == property || propertyForSetter.values.contains($0)
           }).matches == [property]
        {
            let selected = ctx.resolver.resolveCall(
                candidates: [getter],
                call: CallExpr(
                    range: range, calleeName: calleeName, args: [],
                    dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
                ),
                expectedType: nil,
                implicitReceiverType: receiverType,
                ctx: sema
            )
            if selected.diagnostic == nil, selected.chosenCallee == getter {
                _ = driver.inferExpr(value, ctx: ctx, locals: &locals, expectedType: nil)
                sema.diagnostics.error("KSWIFTK-SEMA-0014", "Val cannot be reassigned.", range: range)
                return nil
            }
        }
        if declaredGetters.count > 1,
           setterCandidates.allSatisfy({ setter in
               propertyForSetter[setter].map(propertyForGetter.values.contains) == true
           })
        {
            let ranked = rankExtensionPropertyGetterCandidates(
                declaredGetters, propertyForGetter: propertyForGetter, receiverType: receiverType,
                calleeName: calleeName, range: range, ctx: ctx
            )
            let propertyResolution = ctx.resolver.resolveCall(
                candidates: ranked,
                call: CallExpr(
                    range: range, calleeName: calleeName, args: [],
                    dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
                ),
                expectedType: nil,
                implicitReceiverType: resolvedBuilderInferenceType(receiverType, ctx: ctx),
                ctx: sema
            )
            if let diagnostic = propertyResolution.diagnostic, diagnostic.code == "KSWIFTK-SEMA-0003" {
                _ = driver.inferExpr(value, ctx: ctx, locals: &locals, expectedType: nil)
                sema.diagnostics.emit(diagnostic)
                return nil
            }
            if propertyResolution.diagnostic == nil,
               let getter = propertyResolution.chosenCallee,
               let property = propertyForGetter[getter],
               let declaration = ctx.cachedSymbol(property)
            {
                if let setter = sema.symbols.extensionPropertySetterAccessor(for: property),
                   setterCandidates.contains(setter)
                {
                    setterCandidates = [setter]
                } else {
                    _ = driver.inferExpr(value, ctx: ctx, locals: &locals, expectedType: nil)
                    if let inaccessible = invisibleProperties.first(where: { $0.id == property }) {
                        driver.helpers.emitVisibilityError(
                            for: inaccessible, name: ctx.interner.resolve(calleeName),
                            range: range, diagnostics: sema.diagnostics
                        )
                    } else if !declaration.flags.contains(.mutable) {
                        sema.diagnostics.error(
                            "KSWIFTK-SEMA-0014", "Val cannot be reassigned.", range: range
                        )
                    } else {
                        sema.diagnostics.error(
                            "KSWIFTK-SEMA-0022", "Unresolved reference '\(ctx.interner.resolve(calleeName))'.", range: range
                        )
                    }
                    return nil
                }
            }
        }
        func hasMoreSpecificReceiver(_ lhs: SymbolID, than rhs: SymbolID) -> Bool {
            guard let lhsReceiver = sema.symbols.extensionPropertyReceiverType(for: lhs),
                  let rhsReceiver = sema.symbols.extensionPropertyReceiverType(for: rhs),
                  !typeMentionsTypeParameter(lhsReceiver, sema: sema),
                  !typeMentionsTypeParameter(rhsReceiver, sema: sema)
            else { return false }
            return sema.types.isSubtype(lhsReceiver, rhsReceiver)
                && !sema.types.isSubtype(rhsReceiver, lhsReceiver)
        }
        if !setterCandidates.isEmpty,
           let inaccessible = invisibleProperties.first(where: { hidden in
               setterCandidates.allSatisfy { candidate in
                   guard let property = propertyForSetter[candidate] else { return false }
                   return hasMoreSpecificReceiver(hidden.id, than: property)
               }
           })
        {
            _ = driver.inferExpr(value, ctx: ctx, locals: &locals, expectedType: nil)
            driver.helpers.emitVisibilityError(
                for: inaccessible, name: ctx.interner.resolve(calleeName),
                range: range, diagnostics: sema.diagnostics
            )
            return nil
        }
        guard !setterCandidates.isEmpty else {
            guard emitUnresolvedDiagnostics else {
                return nil
            }
            let errorsBeforeValue = sema.diagnostics.errorCount
            _ = driver.inferExpr(value, ctx: ctx, locals: &locals, expectedType: nil)
            if let invisibleSymbol = invisibleProperties.first ?? driver.helpers.inaccessiblePrivateQualifiedMember(
                named: calleeName,
                probeReceiverTypes: [sema.types.makeNonNullable(receiverType)],
                ctx: ctx
            ) {
                driver.helpers.emitVisibilityError(
                    for: invisibleSymbol,
                    name: ctx.interner.resolve(calleeName),
                    range: range,
                    diagnostics: ctx.sema.diagnostics
                )
            } else if sema.diagnostics.errorCount == errorsBeforeValue {
                sema.diagnostics.error(
                    "KSWIFTK-SEMA-0022", "Unresolved reference '\(ctx.interner.resolve(calleeName))'.", range: range
                )
            }
            return nil
        }

        let expectedValueType: TypeID?
        if case .lambdaLiteral = ctx.ast.arena.expr(value) {
            expectedValueType = lambdaLiteralExpectedType(
                at: 0,
                args: [CallArgument(expr: value)],
                callRange: range,
                candidates: setterCandidates,
                receiverType: receiverType,
                resolver: ctx.resolver,
                sema: sema,
                ctx: ctx
            ).type
        } else if isInferableNestedCallExpr(value, ast: ctx.ast) {
            let contextualCandidates = setterCandidates.filter { candidate in
                guard let property = propertyForSetter[candidate] else { return true }
                return !setterCandidates.contains { other in
                    guard other != candidate,
                          let otherProperty = propertyForSetter[other]
                    else { return false }
                    return hasMoreSpecificReceiver(otherProperty, than: property)
                }
            }
            let inaccessibleMayCompete = invisibleProperties.contains { hidden in
                !contextualCandidates.contains { candidate in
                    guard let property = propertyForSetter[candidate] else { return false }
                    return hasMoreSpecificReceiver(property, than: hidden.id)
                }
            }
            expectedValueType = inaccessibleMayCompete ? nil : contextualExtensionSetterValueType(
                candidates: contextualCandidates, receiverType: receiverType, ctx: ctx
            )
        } else {
            expectedValueType = nil
        }
        let valueType = driver.inferExpr(value, ctx: ctx, locals: &locals, expectedType: expectedValueType)

        let resolved = ctx.resolver.resolveCall(
            candidates: setterCandidates,
            call: CallExpr(
                range: range,
                calleeName: calleeName,
                args: [CallArg(type: valueType)],
                dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
            ),
            expectedType: nil,
            implicitReceiverType: receiverType,
            ctx: ctx.sema
        )
        if let diagnostic = resolved.diagnostic {
            ctx.sema.diagnostics.emit(diagnostic)
            return nil
        }
        guard let chosen = resolved.chosenCallee,
              let propertySymbol = propertyForSetter[chosen]
                  ?? sema.symbols.accessorOwnerProperty(for: chosen)
        else {
            return nil
        }

        let importedDispatchReceiver = importedObjectDispatchReceiverOwners(
            named: calleeName, candidates: [chosen], ctx: ctx
        )[chosen]
        let dispatchReceiverSymbol = importedDispatchReceiver ?? sema.symbols.memberExtensionOwnerSymbol(for: chosen).flatMap { owner in
            ctx.implicitReceiverMemberLookupEntries().first { entry in
                guard case let .classType(receiverClass) = sema.types.kind(
                    of: sema.types.makeNonNullable(entry.type)
                ) else {
                    return false
                }
                return sema.types.isNominalSubtypeSymbol(receiverClass.classSymbol, of: owner)
            }?.symbol
        }

        sema.bindings.bindCall(
            id,
            binding: CallBinding(
                chosenCallee: chosen,
                substitutedTypeArguments: resolved.substitutedTypeArguments
                    .sorted(by: { $0.key.rawValue < $1.key.rawValue })
                    .map(\.value),
                parameterMapping: resolved.parameterMapping,
                dispatchReceiverSymbol: dispatchReceiverSymbol,
                contextParameterReceiverSymbols: contextParameterReceiverSymbols(
                    for: chosen,
                    substitution: resolved.substitutedTypeArguments,
                    ctx: ctx
                )
            )
        )
        validateReifiedPropertyArguments(chosen, arguments: resolved.substitutedTypeArguments, range: range, ctx: ctx)
        sema.bindings.bindIdentifier(id, symbol: propertySymbol)
        sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
        driver.helpers.checkDeprecation(
            for: propertySymbol,
            sema: sema,
            interner: ctx.interner,
            range: range,
            diagnostics: ctx.sema.diagnostics
        )
        driver.helpers.checkOptIn(
            for: propertySymbol,
            ctx: ctx,
            range: range,
            diagnostics: ctx.sema.diagnostics
        )
        return propertySymbol
    }

    private func contextualExtensionSetterValueType(
        candidates: [SymbolID], receiverType: TypeID, ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        var commonType: TypeID?
        for candidate in candidates {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == 1
            else { return nil }
            let owner = sema.symbols.memberExtensionOwnerSymbol(for: candidate)
            let property = sema.symbols.accessorOwnerProperty(for: candidate)
                ?? sema.symbols.parentSymbol(for: candidate)
            let dispatchReceiver = owner.flatMap { owner in
                implicitExtensionPropertyDispatchEntry(for: owner, ctx: ctx)?.type
            }
            let dispatchSubstituted: TypeID
            if owner != nil, let property {
                dispatchSubstituted = applyDispatchReceiverClassTypeArgs(
                    to: signature.parameterTypes[0], signature: signature, candidate: property, ctx: ctx
                )
            } else {
                dispatchSubstituted = signature.parameterTypes[0]
            }
            let classSubstituted = applyReceiverClassTypeArgs(
                to: dispatchSubstituted, signature: signature,
                candidate: candidate, receiverType: receiverType, sema: sema
            )
            let parameterType = applyFunctionReceiverTypeArgs(
                to: classSubstituted, signature: signature, receiverType: receiverType, sema: sema
            )
            let unresolvedSymbols: [SymbolID] = signature.typeParameterSymbols.enumerated().compactMap { index, symbol in
                if index < signature.classTypeParameterCount, let dispatchReceiver,
                   sema.types.typeContainsTypeParam(dispatchReceiver, symbol: symbol) {
                    return nil
                }
                return symbol
            }
            let typeVars = sema.types.makeTypeVarBySymbol(unresolvedSymbols)
            guard !ctx.resolver.containsTypeVariable(
                parameterType, typeVarBySymbol: typeVars, typeSystem: sema.types
            ) else { return nil }
            if let commonType, commonType != parameterType { return nil }
            commonType = parameterType
        }
        return commonType
    }

    private func validateReifiedPropertyArguments(
        _ accessor: SymbolID, arguments: [TypeVarID: TypeID], range: SourceRange, ctx: TypeInferenceContext
    ) {
        guard let signature = ctx.sema.symbols.functionSignature(for: accessor) else { return }
        let typeVariables = ctx.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        for index in signature.reifiedTypeParameterIndices where index < signature.typeParameterSymbols.count {
            guard let variable = typeVariables[signature.typeParameterSymbols[index]],
                  let argument = arguments[variable],
                  case let .typeParam(parameter) = ctx.sema.types.kind(of: argument),
                  ctx.sema.symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) != true
            else { continue }
            ctx.sema.diagnostics.error("KSWIFTK-SEMA-0020", "This type cannot be used as a reified property type argument.", range: range)
        }
    }
}
