
extension ExprTypeChecker {
    func inferNameRefExpr(
        _ id: ExprID,
        name: InternedString,
        nameRange: SourceRange?,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        isQualifier: Bool = false
    ) -> TypeID {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        if name == knownNames.thisName,
           let receiverType = ctx.implicitReceiverType
        {
            sema.bindings.bindExprType(id, type: receiverType)
            return receiverType
        }
        if let local = locals[name], !isQualifier,
           sema.symbols.symbol(local.symbol)?.kind == .function
        {
            return rejectBareFunctionValue(id, name: name, nameRange: nameRange, ctx: ctx)
        }
        if let local = locals[name],
           !isQualifier || sema.symbols.symbol(local.symbol)?.kind != .function
        {
            if !local.isInitialized,
               sema.symbols.symbol(local.symbol)?.flags.contains(.lateinitProperty) != true
            {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0031",
                    "Variable '\(interner.resolve(name))' must be initialized before use.",
                    range: nameRange
                )
            }
            sema.bindings.bindIdentifier(id, symbol: local.symbol)
            if sema.bindings.isCollectionSymbol(local.symbol) {
                sema.bindings.markCollectionExpr(id)
            }
            if sema.bindings.isRangeSymbol(local.symbol) {
                sema.bindings.markRangeExpr(id)
            }
            if sema.bindings.isCharRangeSymbol(local.symbol) {
                sema.bindings.markCharRangeExpr(id)
            }
            if sema.bindings.isUIntRangeSymbol(local.symbol) {
                sema.bindings.markUIntRangeExpr(id)
            }
            if sema.bindings.isULongRangeSymbol(local.symbol) {
                sema.bindings.markULongRangeExpr(id)
            }
            if sema.bindings.isFloatingPointRangeSymbol(local.symbol) {
                sema.bindings.markFloatingPointRangeExpr(id)
                if let elementType = sema.bindings.floatingPointRangeElementType(forSymbol: local.symbol) {
                    sema.bindings.bindFloatingPointRangeElementType(
                        elementType, forExpr: id,
                        endExclusive: sema.bindings.isOpenFloatingPointRangeSymbol(local.symbol)
                    )
                }
            }
            if sema.bindings.isFlowSymbol(local.symbol) {
                sema.bindings.markFlowExpr(id)
                if let flowElementType = sema.bindings.flowElementType(forSymbol: local.symbol) {
                    sema.bindings.bindFlowElementType(flowElementType, forExpr: id)
                }
            }
            sema.bindings.bindExprType(id, type: local.type)
            return local.type
        }
        // Bare value lookup must skip scopes that contain only callables or
        // classifiers without values. A nested interface, for example, must
        // not hide an outer object with the same name. Qualifiers still need
        // classifier lookup for qualified types and companion members.
        // Interface-inherited classifiers are rejected and collected so the
        // callable fallback below cannot bind them either.
        let classLiteralValueLookup = ctx.classLiteralValueRoot == id ? ctx.valueScopeLookup(name) { symbolID in
            guard let symbol = ctx.cachedSymbol(symbolID) else { return false }
            return QualifiedClassReferenceCandidate(symbol.kind) == .value
        } : nil
        let valueLookup = if let classLiteralValueLookup, !classLiteralValueLookup.matches.isEmpty {
            classLiteralValueLookup
        } else {
            ctx.valueScopeLookup(name) { symbolID in
                guard let symbol = ctx.cachedSymbol(symbolID) else { return false }
                if isQualifier {
                    return symbol.kind != .function && symbol.kind != .constructor
                }
                switch symbol.kind {
                case .function, .constructor, .package, .typeParameter, .label:
                    return false
                case .class, .interface, .enumClass, .annotationClass:
                    return sema.symbols.companionObjectSymbol(for: symbolID) != nil
                case .typeAlias:
                    return expandTypeAliasValueTarget(symbol, sema: sema) != nil
                case .object, .property, .field, .backingField, .valueParameter, .local:
                    return true
                }
            }
        }
        let valueCandidateIDs = valueLookup.matches
        let inheritedInterfaceClassifiers = valueLookup.inheritedInterfaces
        let allCandidateIDs: [SymbolID] = if !valueCandidateIDs.isEmpty || isQualifier {
            valueCandidateIDs
        } else {
            ctx.cachedScopeLookup(name).filter { !inheritedInterfaceClassifiers.contains($0) }
        }
        let dslBlockedIDs = allCandidateIDs.filter { ctx.isCandidateBlockedByDslMarker($0) }
        let dslFilteredIDs = allCandidateIDs.filter { !ctx.isCandidateBlockedByDslMarker($0) }
        let (visibleIDs, initialInvisibleSyms) = ctx.filterByVisibility(dslFilteredIDs)
        var invisibleSyms = initialInvisibleSyms
        var candidates = visibleIDs.compactMap { ctx.cachedSymbol($0) }
        if candidates.isEmpty {
            let nominalFallbackIDs = sema.symbols.lookupByShortName(name).filter { symbolID in
                guard let symbol = sema.symbols.symbol(symbolID) else {
                    return false
                }
                if inheritedInterfaceClassifiers.contains(symbolID) {
                    return false
                }
                // Bundled classifiers obey the file's imports. The global
                // short-name registry must not make java.util classes default imports.
                let file = sema.symbols.sourceFileID(for: symbolID) ?? symbol.declSite?.start.file
                let isBundled = sema.symbols.isImportedStdlibSymbol(symbolID)
                    || file.flatMap { ctx.visibilityChecker.sourceManager?.origin(of: $0)?.isBundledStdlib } == true
                if isBundled, !ctx.cachedScopeLookup(name).contains(symbolID) {
                    // kotlin.Function.FunctionN are compiler built-ins nested
                    // under the kotlin.Function classifier: no import path can
                    // reach them by simple name, yet `Function0::class` must
                    // resolve unconditionally (KUU-3031).
                    return sema.types.functionNInterfaceSymbols.values.contains(symbolID)
                }
                switch symbol.kind {
                case .object:
                    return false
                case .class, .interface, .enumClass, .annotationClass, .typeAlias:
                    // A nested classifier's simple name is only visible
                    // inside its declaring classifier's scope chain, so this
                    // global recovery path may only re-bind top-level
                    // (package-member) declarations. Without the limit a
                    // subtype's bare `Entry` silently names `Contract.Entry`
                    // through an interface supertype (KUU-3637, KUU-3636).
                    if let parent = sema.symbols.parentSymbol(for: symbolID),
                       sema.symbols.symbol(parent)?.kind != .package
                    {
                        return false
                    }
                    return true
                default:
                    return false
                }
            }
            let (visibleFallbackIDs, invisibleFallbackSyms) = ctx.filterByVisibility(nominalFallbackIDs)
            if !visibleFallbackIDs.isEmpty {
                candidates = visibleFallbackIDs.compactMap { ctx.cachedSymbol($0) }
            } else if invisibleSyms.isEmpty, !invisibleFallbackSyms.isEmpty {
                invisibleSyms = invisibleFallbackSyms
            }
        }

        let implicitReceiverTower = ctx.implicitReceiverLookupTower()
        var implicitReceiverLookupEntries = implicitReceiverTower.entries
        let canonicalHiddenReceivers = implicitReceiverTower.hiddenReceiverTypes.isEmpty
            ? [] : ctx.canonicalDslHiddenReceiverTypes(in: implicitReceiverTower)
        if let receiverType = ctx.implicitReceiverType,
           let declaration = ctx.currentDeclSymbol,
           let thisLocal = locals[knownNames.thisName],
           thisLocal.symbol == SyntheticSymbolScheme.receiverParameterSymbol(for: declaration),
           thisLocal.type != receiverType
        {
            let declarationReceiverType = sema.symbols.functionSignature(for: declaration)?.receiverType
                ?? sema.symbols.extensionPropertyReceiverType(for: declaration)
            let isDeclarationExtensionReceiver = declarationReceiverType == receiverType
            let isEnclosingClassDispatchReceiver: Bool = {
                guard declarationReceiverType == nil,
                      let enclosingClass = ctx.enclosingClassSymbol,
                      case let .classType(classType) = sema.types.kind(of: receiverType)
                else {
                    return false
                }
                return classType.classSymbol == enclosingClass
            }()
            if isDeclarationExtensionReceiver || isEnclosingClassDispatchReceiver {
                implicitReceiverLookupEntries.insert((thisLocal.type, nil), at: 0)
            }
        }
        typealias ExtensionPropertyMatch = (
            index: Int,
            type: TypeID,
            symbol: SymbolID?,
            receiverSubstitution: (typeVarBySymbol: [SymbolID: TypeVarID], substitution: [TypeVarID: TypeID])
        )
        var extensionPropertyMatchedEntries: [SymbolID: ExtensionPropertyMatch] = [:]
        func matchExtensionProperty(
            _ candidate: SymbolID, at index: Int
        ) -> ExtensionPropertyMatch? {
            let entry = implicitReceiverLookupEntries[index]
            guard let declaredReceiver = sema.symbols.extensionPropertyReceiverType(for: candidate),
                  driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                      callSiteReceiver: entry.type, declaredReceiver: declaredReceiver, sema: sema
                  ),
                  driver.callChecker.implicitReceiverEntryNullabilityCompatible(
                      callSiteReceiver: entry.type, declaredReceiver: declaredReceiver, sema: sema
                  ),
                  let receiverSubstitution = extensionPropertyReceiverTypeSubstitution(
                      for: candidate, declaredReceiver: declaredReceiver,
                      receiverType: entry.type, ctx: ctx, blameRange: nameRange
                  )
            else { return nil }
            return (index, entry.type, entry.symbol, receiverSubstitution)
        }
        var selectedNearerExtensionProperty = false
        if !implicitReceiverLookupEntries.isEmpty {
            var memberType: TypeID?
            var sawUnsafeReceiverMember = false
            for (index, receiver) in implicitReceiverLookupEntries.enumerated() {
                let receiverIsHiddenByDslMarker = canonicalHiddenReceivers.contains(receiver.type)
                var terminalOrdinaryGetterAmbiguity = false
                memberType = resolveImplicitReceiverMember(
                    id: id,
                    name: name,
                    receiverType: receiver.type,
                    ctx: ctx,
                    sema: sema,
                    interner: interner,
                    nameRange: nameRange,
                    receiverIsHiddenByDslMarker: receiverIsHiddenByDslMarker,
                    isOnlyImplicitReceiver: implicitReceiverLookupEntries.count == 1,
                    terminalOrdinaryGetterAmbiguity: &terminalOrdinaryGetterAmbiguity,
                    emitDiagnosticOnFailure: index == implicitReceiverLookupEntries.count - 1
                        && candidates.isEmpty && invisibleSyms.isEmpty && dslBlockedIDs.isEmpty,
                    sawUnsafeMember: &sawUnsafeReceiverMember
                )
                if memberType != nil {
                    if receiverIsHiddenByDslMarker || terminalOrdinaryGetterAmbiguity,
                       memberType == sema.types.errorType {
                        return sema.types.errorType
                    }
                    if memberType != sema.types.errorType, let receiverSymbol = receiver.symbol {
                        sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: receiverSymbol)
                    }
                    break
                }
                // Within one implicit receiver tier, its nominal member wins.
                // An applicable extension belongs to that same receiver tier,
                // before nominal members of farther implicit receivers.
                // The last receiver has no outer nominal member to preempt,
                // but competing declared getters still need ordinary ranking.
                guard index < implicitReceiverLookupEntries.count - 1
                        || (candidates.count > 1 && candidates.allSatisfy {
                            sema.symbols.extensionPropertyGetterAccessor(for: $0.id) != nil
                        })
                else { continue }
                guard let callRange = nameRange ?? ctx.ast.arena.exprRange(id) else { continue }
                let selection = selectImplicitExtensionProperty(
                    named: name, receiverType: receiver.type,
                    dispatchReceiverTypes: implicitReceiverLookupEntries.map(\.type),
                    range: callRange, blameRange: nameRange, ctx: ctx
                )
                if let diagnostic = selection.ambiguity {
                    sema.diagnostics.emit(diagnostic)
                    return driver.helpers.bindAndReturnErrorType(id, sema: sema)
                }
                guard let selected = selection.property,
                      let candidate = ctx.cachedSymbol(selected),
                      let receiverSubstitution = selection.receiverSubstitution
                else { continue }
                let match: ExtensionPropertyMatch = (index, receiver.type, receiver.symbol, receiverSubstitution)
                candidates = [candidate]
                extensionPropertyMatchedEntries = [selected: match]
                selectedNearerExtensionProperty = true
                break
            }
            if memberType == nil, sawUnsafeReceiverMember, !selectedNearerExtensionProperty {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0026",
                    "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                    range: nameRange ?? ctx.ast.arena.exprRange(id)
                )
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
            if let memberType, memberType != sema.types.errorType {
                if let reference = ctx.dataFlow.resolveStableReference(
                    id, locals: locals, ast: ctx.ast, sema: sema, interner: interner
                ), reference.isStable,
                   let narrowedType = ctx.dataFlow.resolvedTypeFromFlowState(
                       ctx.flowState.includingMembers(from: locals), reference: reference.symbol,
                       types: sema.types
                   )
                {
                    sema.bindings.bindExprType(id, type: narrowedType)
                    return narrowedType
                }
                return memberType
            }
            if candidates.isEmpty, memberType == sema.types.errorType {
                return sema.types.errorType
            }
        }
        if candidates.isEmpty, !dslBlockedIDs.isEmpty {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-DSLMARKER",
                "'@DslMarker' implicit access to '\(interner.resolve(name))' from outer receiver is restricted. Use explicit receiver.",
                range: nameRange
            )
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        if !selectedNearerExtensionProperty {
            for candidate in candidates {
                guard sema.symbols.extensionPropertyReceiverType(for: candidate.id) != nil else { continue }
                for index in implicitReceiverLookupEntries.indices {
                    if let match = matchExtensionProperty(candidate.id, at: index) {
                        extensionPropertyMatchedEntries[candidate.id] = match
                        break
                    }
                }
            }
        }
        let earliestExtensionMatchIndex = extensionPropertyMatchedEntries.values.map(\.index).min()
        var deferredPropertyReceiverConstraints: [SymbolID: [VariableConstraint]] = [:]
        candidates.removeAll { candidate in
            guard let declaredReceiver = sema.symbols.extensionPropertyReceiverType(for: candidate.id) else {
                return false
            }
            if case let .classType(receiverClass) = sema.types.kind(of: declaredReceiver),
               let receiver = sema.symbols.symbol(receiverClass.classSymbol),
               receiver.kind == .object,
               ctx.currentASTFile?.imports.contains(where: { importDecl in
                   !importDecl.isWildcard
                       && (importDecl.alias ?? importDecl.path.last) == name
                       && importDecl.path == receiver.fqName + [candidate.name]
               }) == true
            {
                return false
            }
            if let match = extensionPropertyMatchedEntries[candidate.id],
               match.index == earliestExtensionMatchIndex
            {
                return false
            }
            guard let originalReceiverType = ctx.implicitReceiverType else {
                return implicitReceiverLookupEntries.isEmpty
            }
            let receiverType = implicitReceiverLookupEntries.first?.type ?? originalReceiverType
            guard let constraints = driver.callChecker.deferredBuilderReceiverConstraints(
                callSiteReceiver: receiverType,
                declaredReceiver: declaredReceiver,
                ctx: ctx,
                blameRange: nameRange
            ) else {
                return true
            }
            deferredPropertyReceiverConstraints[candidate.id] = constraints
            return false
        }
        if candidates.count == 1,
           let candidate = candidates.first,
           let constraints = deferredPropertyReceiverConstraints[candidate.id]
        {
            ctx.builderInference?.constraints.append(contentsOf: constraints)
        }
        if candidates.isEmpty {
            for receiver in implicitReceiverLookupEntries {
                guard let result = driver.helpers.lookupMemberProperty(
                    named: name,
                    receiverType: sema.types.makeNonNullable(receiver.type),
                    sema: sema, lexicalContext: ctx
                ), let resultSymbol = sema.symbols.symbol(result.symbol),
                  ctx.visibilityChecker.isAccessible(
                      resultSymbol,
                      fromFile: ctx.currentFileID,
                      enclosingClass: ctx.enclosingClassSymbol
                  )
                else {
                    continue
                }
                if sema.types.nullability(of: receiver.type) == .nullable {
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0026",
                        "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                        range: nameRange
                    )
                    sema.bindings.bindExprType(id, type: sema.types.errorType)
                    return sema.types.errorType
                }
                if let receiverSymbol = receiver.symbol {
                    sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: receiverSymbol)
                }
                sema.bindings.markImplicitReceiverMember(
                    id, name: name, receiverType: receiver.type
                )
                sema.bindings.bindIdentifier(id, symbol: result.symbol)
                return finishImplicitPropertyBinding(
                    id, symbol: result.symbol, type: result.type, nameRange: nameRange, ctx: ctx
                )
            }
            if let staticMember = driver.helpers.lookupStaticPropertyInEnclosingClassScope(
                named: name, ctx: ctx
            ) {
                sema.bindings.bindIdentifier(id, symbol: staticMember.symbol)
                sema.bindings.markImplicitReceiverMember(id, name: name)
                return finishImplicitPropertyBinding(
                    id, symbol: staticMember.symbol, type: staticMember.type, nameRange: nameRange, ctx: ctx
                )
            } else if let firstInvisible = invisibleSyms.first {
                driver.helpers.emitVisibilityError(for: firstInvisible, name: interner.resolve(name), range: nameRange, diagnostics: ctx.sema.diagnostics)
            } else if name == knownNames.field {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-FIELD",
                    "'field' can only be used inside a property getter or setter body.",
                    range: nameRange
                )
            } else {
                reportUnresolvedReceiverName(
                    name, resolvedName: interner.resolve(name), nameRange: nameRange, ctx: ctx
                )
            }
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        let enumEntryCandidates = Set(candidates.compactMap { candidate -> SymbolID? in
            guard sema.symbols.enumOwnerSymbol(for: candidate) != nil else { return nil }
            return sema.symbols.actualSymbol(for: candidate.id) ?? candidate.id
        })
        if enumEntryCandidates.count > 1 {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0003",
                "Ambiguous reference '\(interner.resolve(name))'.",
                range: nameRange
            )
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        let preferredCandidate0 = candidates.first(where: { symbol in
            switch symbol.kind {
            case .property, .field, .backingField, .object, .class, .interface, .enumClass:
                true
            default:
                false
            }
        }) ?? candidates[0]
        let preferredCandidate = expandTypeAliasValueTarget(preferredCandidate0, sema: sema)
            ?? preferredCandidate0
        if !isQualifier, preferredCandidate.kind == .function {
            return rejectBareFunctionValue(id, name: name, nameRange: nameRange, ctx: ctx)
        }
        var implicitReceiverPropertySubstitution: (typeVarBySymbol: [SymbolID: TypeVarID], substitution: [TypeVarID: TypeID])?
        sema.bindings.bindIdentifier(id, symbol: preferredCandidate.id)
        if let declaredReceiver = sema.symbols.extensionPropertyReceiverType(for: preferredCandidate.id) {
            if !selectedNearerExtensionProperty,
               let receiverType = ctx.implicitReceiverType.map({
                driver.callChecker.resolvedBuilderInferenceType($0, ctx: ctx)
            }),
               driver.callChecker.implicitReceiverEntryNullabilityCompatible(
                   callSiteReceiver: receiverType,
                   declaredReceiver: declaredReceiver,
                   sema: sema
               ),
               sema.types.isSubtype(
                   sema.types.makeNonNullable(receiverType),
                   sema.types.makeNonNullable(declaredReceiver)
               )
            {
                sema.bindings.markImplicitReceiverMember(id, name: name, receiverType: receiverType)
                implicitReceiverPropertySubstitution = extensionPropertyReceiverTypeSubstitution(
                    for: preferredCandidate.id,
                    declaredReceiver: declaredReceiver,
                    receiverType: receiverType,
                    ctx: ctx,
                    blameRange: nameRange
                )
            } else if let match = extensionPropertyMatchedEntries[preferredCandidate.id],
                      match.index == earliestExtensionMatchIndex
            {
                sema.bindings.markImplicitReceiverMember(id, name: name, receiverType: match.type)
                if let receiverSymbol = match.symbol {
                    sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: receiverSymbol)
                }
                implicitReceiverPropertySubstitution = match.receiverSubstitution
            }
        }
        driver.helpers.checkDeprecation(
            for: preferredCandidate.id,
            sema: sema,
            interner: interner,
            range: nameRange,
            diagnostics: ctx.sema.diagnostics
        )
        // An object referenced purely as a member-call qualifier does
        // not need its own opt-in check: the resolved callee re-checks
        // the same markers through owner propagation (members) or the
        // receiver type in the callee's signature (extensions). Keeping
        // the qualifier check would double-report one marker, e.g.
        // `UnsafeBufferOperations.readFromHead` warns once for the call
        // instead of once for the object reference and once for the
        // extension (KUU-4299). Objects with nested classifiers keep the
        // check because a following classifier segment does not propagate
        // the owner's markers.
        let qualifierObjectSkipsOptIn = isQualifier
            && preferredCandidate.kind == .object
            && !sema.symbols.children(of: preferredCandidate.id).contains { child in
                switch sema.symbols.symbol(child)?.kind {
                case .class, .interface, .enumClass, .object, .annotationClass, .typeAlias:
                    return true
                default:
                    return false
                }
            }
        if !qualifierObjectSkipsOptIn {
            driver.helpers.checkOptIn(
                for: preferredCandidate.id,
                ctx: ctx,
                range: nameRange,
                diagnostics: ctx.sema.diagnostics
            )
        }
        if let initializingPropertySymbol = ctx.initializingPropertySymbol,
           preferredCandidate.id == initializingPropertySymbol
        {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0031",
                "Variable '\(interner.resolve(name))' must be initialized before use.",
                range: nameRange
            )
        }
        var declaredResolvedType = resolveTypeForCandidate(preferredCandidate, sema: sema) ?? sema.types.anyType
        // An extension property read through the implicit-receiver tower
        // keeps its declared type (`T`) unless the receiver-driven
        // instantiation is applied — `val <T> Atomic<T>.v` on an
        // `Atomic<V>` receiver must read as `V`, the same type the
        // explicit `this.v` getter call produces (KUU-4340).
        if let receiverSubstitution = implicitReceiverPropertySubstitution,
           !receiverSubstitution.substitution.isEmpty
        {
            declaredResolvedType = sema.types.substituteTypeParameters(
                in: declaredResolvedType,
                substitution: receiverSubstitution.substitution,
                typeVarBySymbol: receiverSubstitution.typeVarBySymbol
            )
        }
        sema.bindings.bindExprType(id, type: declaredResolvedType)
        let resolvedType: TypeID = if preferredCandidate.kind == .property,
           let narrowedType = ctx.dataFlow.resolvedTypeFromFlowState(
               ctx.flowState,
               reference: DataFlowReference(root: preferredCandidate.id),
               types: sema.types
           )
        {
            narrowedType
        } else {
            declaredResolvedType
        }
        if preferredCandidate.flags.contains(.constValue),
           let constKind = sema.symbols.constValueExprKind(for: preferredCandidate.id)
        {
            sema.bindings.bindConstExprValue(id, value: constKind)
        }
        sema.bindings.bindExprType(id, type: resolvedType)
        return resolvedType
    }

    private func rejectBareFunctionValue(
        _ id: ExprID,
        name: InternedString,
        nameRange: SourceRange?,
        ctx: TypeInferenceContext
    ) -> TypeID {
        let sema = ctx.sema
        sema.diagnostics.error(
            "KSWIFTK-SEMA-0309",
            "function invocation '\(ctx.interner.resolve(name))()' expected.",
            range: nameRange
        )
        sema.bindings.bindExprType(id, type: sema.types.errorType)
        return sema.types.errorType
    }

    private func reportUnresolvedReceiverName(
        _ name: InternedString,
        resolvedName: @autoclosure () -> String,
        nameRange: SourceRange?,
        ctx: TypeInferenceContext
    ) {
        if let hidden = driver.helpers.inaccessiblePrivateImplicitReceiverMember(named: name, ctx: ctx)
            ?? driver.helpers.inaccessiblePrivateNestedClassifier(named: name, ctx: ctx)
        {
            driver.helpers.emitVisibilityError(
                for: hidden, name: resolvedName(), range: nameRange, diagnostics: ctx.sema.diagnostics
            )
        } else {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0022",
                "Unresolved reference '\(resolvedName())'.",
                range: nameRange
            )
        }
    }

    private func finishImplicitPropertyBinding(
        _ id: ExprID,
        symbol: SymbolID,
        type: TypeID,
        nameRange: SourceRange?,
        ctx: TypeInferenceContext
    ) -> TypeID {
        let sema = ctx.sema
        driver.helpers.checkDeprecation(
            for: symbol, sema: sema, interner: ctx.interner,
            range: nameRange, diagnostics: ctx.sema.diagnostics
        )
        driver.helpers.checkOptIn(
            for: symbol,
            ctx: ctx,
            range: nameRange,
            diagnostics: ctx.sema.diagnostics
        )
        sema.bindings.bindExprType(id, type: type)
        return type
    }

    private func resolveImplicitReceiverMember(
        id: ExprID,
        name: InternedString,
        receiverType: TypeID,
        ctx: TypeInferenceContext,
        sema: SemaModule,
        interner: StringInterner,
        nameRange: SourceRange?,
        receiverIsHiddenByDslMarker: Bool,
        isOnlyImplicitReceiver: Bool,
        terminalOrdinaryGetterAmbiguity: inout Bool,
        emitDiagnosticOnFailure: Bool = true,
        sawUnsafeMember: inout Bool
    ) -> TypeID? {
        let resolvedName = interner.resolve(name)
        let receiverIsNullable = sema.types.nullability(of: receiverType) == .nullable
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        var implicitMemberType: TypeID?
        if sema.types.isSubtype(nonNullReceiver, sema.types.stringType), resolvedName == "length" {
            // A nullable receiver cannot use the non-null nominal length
            // member. For a single receiver, rank ordinary declared getters
            // before falling back to the existing unsafe-member diagnostic.
            // Multi-receiver towers need their own marker-aware selection.
            if receiverIsNullable, isOnlyImplicitReceiver, !receiverIsHiddenByDslMarker,
               let range = nameRange ?? ctx.ast.arena.exprRange(id)
            {
                let selection = selectImplicitExtensionProperty(
                    named: name, receiverType: receiverType, dispatchReceiverTypes: [receiverType],
                    range: range, blameRange: nameRange, ctx: ctx, requireOrdinaryDeclarations: true
                )
                if let ambiguity = selection.ambiguity {
                    sema.diagnostics.emit(ambiguity)
                    terminalOrdinaryGetterAmbiguity = true
                    return driver.helpers.bindAndReturnErrorType(id, sema: sema)
                }
                if let property = selection.property,
                   let type = driver.callChecker.resolveExtensionPropertyGetter(
                       id: id, calleeName: name, range: range, receiverType: receiverType,
                       expectedType: nil, ctx: ctx, requireInScope: true,
                       invocationCandidateFilter: { $0 == property }
                   )
                {
                    if type != sema.types.errorType {
                        sema.bindings.bindIdentifier(id, symbol: property)
                        sema.bindings.bindExprType(id, type: type)
                        sema.bindings.markImplicitReceiverMember(id, name: name, receiverType: receiverType)
                    }
                    return type
                }
            }
            implicitMemberType = sema.types.intType
        }
        if nonNullReceiver == sema.types.charType, resolvedName == "code" {
            // Native has a declarationless compatibility property here.
            // A visible ordinary extension property must own the read first.
            let ordinary = ctx.valueScopeLookup(name) { property in
                guard let declaration = ctx.cachedSymbol(property),
                      declaration.kind == .property,
                      sema.symbols.isSourceBackedSymbol(property),
                      !sema.symbols.isSyntheticStubSymbol(property),
                      !ctx.isCandidateBlockedByDslMarker(property),
                      !isHiddenByDeprecationOrVersionAnnotation(property, symbols: sema.symbols),
                      sema.symbols.memberExtensionOwnerSymbol(for: property) == nil,
                      sema.symbols.extensionPropertyGetterAccessor(for: property) != nil,
                      ctx.visibilityChecker.isAccessible(
                          declaration, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                      ),
                      let declaredReceiver = sema.symbols.extensionPropertyReceiverType(for: property)
                else { return false }
                return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: receiverType, declaredReceiver: declaredReceiver, sema: sema
                ) && driver.callChecker.implicitReceiverEntryNullabilityCompatible(
                    callSiteReceiver: receiverType, declaredReceiver: declaredReceiver, sema: sema
                )
            }.matches
            // Keep the existing unique and legacy cases unchanged. A single
            // visible receiver can use the ordinary ranked getter selector for
            // the same declarations when more than one survives lookup.
            var selectedOrdinary = ordinary.count == 1 ? ordinary.first : nil
            if ordinary.count > 1, isOnlyImplicitReceiver, !receiverIsHiddenByDslMarker,
               let range = nameRange ?? ctx.ast.arena.exprRange(id)
            {
                let selection = selectImplicitExtensionProperty(
                    named: name, receiverType: receiverType, dispatchReceiverTypes: [receiverType],
                    range: range, blameRange: nameRange, ctx: ctx, requireOrdinaryDeclarations: true,
                    candidateFilter: { ordinary.contains($0) }
                )
                if let ambiguity = selection.ambiguity {
                    sema.diagnostics.emit(ambiguity)
                    terminalOrdinaryGetterAmbiguity = true
                    return driver.helpers.bindAndReturnErrorType(id, sema: sema)
                }
                selectedOrdinary = selection.property
            }
            if let property = selectedOrdinary,
               let range = nameRange ?? ctx.ast.arena.exprRange(id),
               let type = driver.callChecker.resolveExtensionPropertyGetter(
                   id: id, calleeName: name, range: range, receiverType: receiverType,
                   expectedType: nil, ctx: ctx, requireInScope: true,
                   invocationCandidateFilter: { $0 == property }
               )
            {
                if type != sema.types.errorType {
                    sema.bindings.bindIdentifier(id, symbol: property)
                    sema.bindings.bindExprType(id, type: type)
                    sema.bindings.markImplicitReceiverMember(id, name: name, receiverType: receiverType)
                }
                return type
            }
            implicitMemberType = sema.types.intType
        }
        if implicitMemberType == nil,
           var result = driver.helpers.lookupMemberProperty(named: name, receiverType: nonNullReceiver, sema: sema, lexicalContext: ctx),
           sema.symbols.symbol(result.symbol).map({
               ctx.visibilityChecker.isAccessible(
                   $0, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
               )
           }) == true
        {
            if receiverIsNullable {
                sawUnsafeMember = true
                return nil
            }
            if receiverIsHiddenByDslMarker,
               !isHiddenByDeprecationOrVersionAnnotation(result.symbol, symbols: sema.symbols),
               let range = nameRange ?? ctx.ast.arena.exprRange(id)
            {
                return driver.callChecker.reportHiddenImplicitDslCall(id, name: name, range: range, ctx: ctx)
            }
            if driver.pendingPropertyTypes.contains(result.symbol) {
                driver.resolveInferredPropertyType(for: result.symbol)
                if !driver.pendingPropertyTypes.contains(result.symbol),
                   let refreshed = driver.helpers.lookupMemberProperty(
                       named: name, receiverType: nonNullReceiver, sema: sema, lexicalContext: ctx
                   )
                {
                    result = refreshed
                }
            }
            sema.bindings.markImplicitReceiverMember(id, name: name, receiverType: nonNullReceiver)
            sema.bindings.bindIdentifier(id, symbol: result.symbol)
            return finishImplicitPropertyBinding(
                id, symbol: result.symbol, type: result.type, nameRange: nameRange, ctx: ctx
            )
        }

        func resolveReceiverCall(
            _ candidates: [SymbolID]
        ) -> (resolved: ResolvedCall, chosen: SymbolID)? {
            guard !candidates.isEmpty,
                  let callRange = nameRange ?? ctx.ast.arena.exprRange(id)
            else {
                return nil
            }
            let resolved = ctx.resolver.resolveCall(
                candidates: candidates,
                call: CallExpr(
                    range: callRange,
                    calleeName: name,
                    args: [],
                    explicitTypeArgs: [],
                    dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
                ),
                expectedType: nil,
                implicitReceiverType: nonNullReceiver,
                ctx: ctx.sema
            )
            guard resolved.diagnostic == nil, let chosen = resolved.chosenCallee else {
                return nil
            }
            return (resolved, chosen)
        }

        func bindResolvedReceiverCall(
            _ call: (resolved: ResolvedCall, chosen: SymbolID),
            sawUnsafeMember: inout Bool
        ) -> TypeID? {
            if receiverIsNullable {
                sawUnsafeMember = true
                return nil
            }
            let memberType = driver.callChecker.bindCallAndResolveReturnType(
                id, chosen: call.chosen, resolved: call.resolved, sema: sema
            )
            sema.bindings.markImplicitReceiverMember(id, name: name, receiverType: nonNullReceiver)
            sema.bindings.bindExprType(id, type: memberType)
            return memberType
        }

        // KUU-1451: the bundled stdlib models generic extension *properties*
        // (`List.lastIndex`, `List.indices`, `Array.lastIndex`, ...) as
        // zero-argument extension functions — see the note in
        // Stdlib/kotlin/collections/Collections.kt. `lookupMemberProperty`
        // only walks `.property` symbols, so a bare read on an implicit
        // receiver (`l.run { lastIndex }`) otherwise binds the raw function
        // symbol and KIR emits a `symbolRef` of the callee instead of calling
        // it on `this`. Resolve the receiver-matching zero-argument extension
        // overload here and record it as a call so lowering materializes the
        // implicit receiver as the callee's first argument — the same shape
        // the explicit `this.lastIndex` member-call form produces.
        //
        // The property-style facade is a bundled-stdlib convention for the
        // upstream extension *properties* the bundled parser cannot declare
        // on generic receivers. The bundled source models exactly three
        // names this way today — `List/Array/Collection.lastIndex`,
        // `List/Array/Collection.indices` (Stdlib/kotlin/collections/) and
        // `Any.javaClass` (Stdlib/kotlin/JavaClass.kt) — so the candidate
        // set is confined to those names on bundled declarations (source or
        // imported stdlib artifact). Ordinary functions (`first`, `count`,
        // member `c.run { m }`, user extensions) keep Kotlin's invocation
        // syntax requirement and are excluded; the explicit `c.m`
        // acceptance is a separate pre-existing deviation (KUU-1453).
        if implicitMemberType == nil {
            let propertyFacadeNames: Set<InternedString> = [
                ctx.interner.intern("lastIndex"),
                ctx.interner.intern("indices"),
                ctx.interner.intern("javaClass"),
            ]
            var seenPropertyStyleCandidates: Set<SymbolID> = []
            let scopedIDs = ctx.cachedScopeLookup(name) + sema.symbols.lookupByShortName(name)
            let (visibleIDs, _) = ctx.filterByVisibility(scopedIDs)
            let propertyStyleFunctions = visibleIDs.filter { candidate in
                guard seenPropertyStyleCandidates.insert(candidate).inserted,
                      let symbol = ctx.cachedSymbol(candidate),
                      symbol.kind == .function,
                      propertyFacadeNames.contains(symbol.name),
                      sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
                      let signature = sema.symbols.functionSignature(for: candidate),
                      signature.parameterTypes.isEmpty,
                      !signature.isSuspend,
                      let declaredReceiver = signature.receiverType
                else {
                    return false
                }
                if let parentID = sema.symbols.parentSymbol(for: candidate),
                   let parent = sema.symbols.symbol(parentID)
                {
                    if parent.kind == .property {
                        return false
                    }
                    if parent.kind != .package,
                       symbol.fqName == parent.fqName + [symbol.name]
                    {
                        return false
                    }
                }
                guard let memberKey = BundledDeclarationIndex.memberKey(
                    for: symbol,
                    symbolID: candidate,
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: ctx.interner
                ) else {
                    return false
                }
                let declaredOwnerKey = BundledMemberKey(
                    ownerFQName: Array(symbol.fqName.dropLast()),
                    name: symbol.name,
                    arity: signature.parameterTypes.count
                )
                guard sema.bundledIndex.contains(memberKey)
                    || sema.bundledIndex.contains(declaredOwnerKey)
                else {
                    return false
                }
                return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: nonNullReceiver,
                    declaredReceiver: declaredReceiver,
                    sema: sema
                )
            }
            if let call = resolveReceiverCall(propertyStyleFunctions) {
                return bindResolvedReceiverCall(call, sawUnsafeMember: &sawUnsafeMember)
            }
        }
        // KUU-4047: bundled `java.*` shim classes declare Java `is`-getters
        // as ordinary Kotlin member functions, so a bare read on an
        // implicit receiver (`o.run { isPresent }`, `with(o) { isEmpty }`)
        // otherwise dies unresolved — on the JVM `it.isPresent` is the
        // synthetic property. Bind the matching member `isX()` as a call,
        // the same shape the explicit `it.isPresent` read produces.
        if implicitMemberType == nil, resolvedName.count > 2,
           resolvedName.hasPrefix("is"),
           resolvedName[resolvedName.index(resolvedName.startIndex, offsetBy: 2)].isUppercase,
           driver.callChecker.isBundledJavaNominal(receiverType: nonNullReceiver, ctx: ctx)
        {
            let javaIsGetters = driver.helpers.collectMemberFunctionCandidates(
                named: name,
                receiverType: nonNullReceiver,
                sema: sema,
                interner: interner
            ).filter { driver.callChecker.isBundledJavaIsGetterFunctionShape($0, ctx: ctx) }
            if let call = resolveReceiverCall(javaIsGetters) {
                return bindResolvedReceiverCall(call, sawUnsafeMember: &sawUnsafeMember)
            }
        }
        if let memberType = implicitMemberType {
            if receiverIsNullable {
                sawUnsafeMember = true
                return nil
            }
            sema.bindings.markImplicitReceiverMember(id, name: name, receiverType: nonNullReceiver)
            sema.bindings.bindExprType(id, type: memberType)
            return memberType
        }
        if let staticMember = driver.helpers.lookupStaticPropertyInClassScope(
            named: name, receiverType: nonNullReceiver, ctx: ctx
        ) {
            sema.bindings.markImplicitReceiverMember(id, name: name, receiverType: nonNullReceiver)
            sema.bindings.bindIdentifier(id, symbol: staticMember.symbol)
            return finishImplicitPropertyBinding(
                id, symbol: staticMember.symbol, type: staticMember.type, nameRange: nameRange, ctx: ctx
            )
        }
        if emitDiagnosticOnFailure, !sawUnsafeMember {
            reportUnresolvedReceiverName(
                name, resolvedName: resolvedName, nameRange: nameRange, ctx: ctx
            )
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        return nil
    }

    func expandTypeAliasValueTarget(_ symbol: SemanticSymbol, sema: SemaModule) -> SemanticSymbol? {
        guard symbol.kind == .typeAlias else { return nil }
        var current = symbol.id
        var visited: Set<SymbolID> = []
        while visited.insert(current).inserted,
              let underlying = sema.symbols.typeAliasUnderlyingType(for: current),
              case let .classType(classType) = sema.types.kind(of: underlying),
              classType.nullability == .nonNull,
              let target = sema.symbols.symbol(classType.classSymbol)
        {
            switch target.kind {
            case .typeAlias:
                current = target.id
            case .object:
                return target
            case .class, .interface, .enumClass:
                return sema.symbols.companionObjectSymbol(for: target.id) != nil ? target : nil
            default:
                return nil
            }
        }
        return nil
    }

    /// The ordinary extension-property tier is selected by the getter's
    /// receiver alone, before a write considers the setter or the RHS.
    func selectImplicitExtensionProperty(
        named name: InternedString,
        receiverType: TypeID,
        dispatchReceiverTypes: [TypeID],
        range: SourceRange,
        blameRange: SourceRange?,
        ctx: TypeInferenceContext,
        requireOrdinaryDeclarations: Bool = false,
        candidateFilter: (SymbolID) -> Bool = { _ in true }
    ) -> (
        property: SymbolID?,
        receiverSubstitution: (typeVarBySymbol: [SymbolID: TypeVarID], substitution: [TypeVarID: TypeID])?,
        ambiguity: Diagnostic?
    ) {
        let sema = ctx.sema
        var matched: [SymbolID: (typeVarBySymbol: [SymbolID: TypeVarID], substitution: [TypeVarID: TypeID])] = [:]
        let candidates = ctx.valueScopeLookup(name) { candidate in
            guard candidateFilter(candidate),
                  !ctx.isCandidateBlockedByDslMarker(candidate),
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                  sema.symbols.extensionPropertyGetterAccessor(for: candidate) != nil,
                  let symbol = ctx.cachedSymbol(candidate),
                  ctx.visibilityChecker.isAccessible(
                      symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                  ),
                  let declaredReceiver = sema.symbols.extensionPropertyReceiverType(for: candidate),
                  driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                      callSiteReceiver: receiverType, declaredReceiver: declaredReceiver, sema: sema
                  ),
                  driver.callChecker.implicitReceiverEntryNullabilityCompatible(
                      callSiteReceiver: receiverType, declaredReceiver: declaredReceiver, sema: sema
                  ),
                  let substitution = extensionPropertyReceiverTypeSubstitution(
                      for: candidate, declaredReceiver: declaredReceiver,
                      receiverType: receiverType, ctx: ctx, blameRange: blameRange
                  )
            else { return false }
            matched[candidate] = substitution
            return true
        }.matches
        guard !candidates.isEmpty,
              !requireOrdinaryDeclarations || candidates.allSatisfy({
                  sema.symbols.isSourceBackedSymbol($0) && !sema.symbols.isSyntheticStubSymbol($0)
              })
        else { return (nil, nil, nil) }
        let propertyForGetter = Dictionary(candidates.compactMap { property in
            sema.symbols.extensionPropertyGetterAccessor(for: property).map { ($0, property) }
        }, uniquingKeysWith: { first, _ in first })
        let getters = candidates.compactMap { sema.symbols.extensionPropertyGetterAccessor(for: $0) }
        let ranked = driver.callChecker.rankExtensionPropertyGetterCandidates(
            getters, propertyForGetter: propertyForGetter, receiverType: receiverType,
            calleeName: name, range: range, ctx: ctx
        )
        let resolved = ctx.resolver.resolveCall(
            candidates: ranked,
            call: CallExpr(
                range: range, calleeName: name, args: [],
                dispatchReceiverTypes: dispatchReceiverTypes
            ),
            expectedType: nil,
            implicitReceiverType: driver.callChecker.resolvedBuilderInferenceType(receiverType, ctx: ctx),
            ctx: sema
        )
        if let diagnostic = resolved.diagnostic, diagnostic.code == "KSWIFTK-SEMA-0003" {
            return (nil, nil, diagnostic)
        }
        guard resolved.diagnostic == nil,
              let chosen = resolved.chosenCallee,
              let selected = propertyForGetter[chosen],
              let substitution = matched[selected]
        else { return (nil, nil, nil) }
        return (selected, substitution, nil)
    }

    func extensionPropertyReceiverTypeSubstitution(
        for property: SymbolID,
        declaredReceiver: TypeID,
        receiverType: TypeID,
        ctx: TypeInferenceContext,
        blameRange: SourceRange?
    ) -> (typeVarBySymbol: [SymbolID: TypeVarID], substitution: [TypeVarID: TypeID])? {
        let sema = ctx.sema
        guard let getter = sema.symbols.extensionPropertyGetterAccessor(for: property),
              let signature = sema.symbols.functionSignature(for: getter)
        else {
            return ([:], [:])
        }
        let ownTypeParameterSymbols = Array(
            signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount)
        )
        guard !ownTypeParameterSymbols.isEmpty else {
            return ([:], [:])
        }
        let variables = sema.types.makeTypeVarBySymbol(ownTypeParameterSymbols)
        let constraints = ctx.resolver.decomposeSubtypeConstraint(
            subtype: sema.types.makeNonNullable(receiverType),
            supertype: sema.types.makeNonNullable(declaredReceiver),
            typeVarBySymbol: variables,
            typeSystem: sema.types,
            blameRange: blameRange
        )
        let solution = ConstraintSolver().solve(
            vars: ctx.resolver.usedTypeVariables(from: constraints),
            constraints: constraints,
            typeSystem: sema.types
        )
        guard solution.isSuccess else {
            return nil
        }
        for (index, symbol) in ownTypeParameterSymbols.enumerated() {
            let signatureIndex = signature.classTypeParameterCount + index
            guard signatureIndex < signature.typeParameterUpperBoundsList.count,
                  let variable = variables[symbol],
                  let solved = solution.substitution[variable]
            else {
                return nil
            }
            for bound in signature.typeParameterUpperBoundsList[signatureIndex] {
                let substitutedBound = sema.types.substituteTypeParameters(
                    in: bound,
                    substitution: solution.substitution,
                    typeVarBySymbol: variables
                )
                guard sema.types.isSubtype(solved, substitutedBound) else {
                    return nil
                }
            }
        }
        return (variables, solution.substitution)
    }

    func resolveTypeForCandidate(_ symbol: SemanticSymbol, sema: SemaModule) -> TypeID? {
        if symbol.kind == .object {
            if symbol.id == sema.types.unitClassSymbol {
                return sema.types.unitType
            }
            if let objectType = sema.symbols.propertyType(for: symbol.id) {
                return objectType
            }
            return sema.types.make(.classType(ClassType(classSymbol: symbol.id, args: [], nullability: .nonNull)))
        }
        if let signature = sema.symbols.functionSignature(for: symbol.id) {
            return signature.returnType
        }
        if symbol.kind == .property || symbol.kind == .field {
            driver.resolveInferredPropertyType(for: symbol.id)
            return driver.helpers.propertyReadType(
                for: symbol.id,
                declaredType: sema.symbols.propertyType(for: symbol.id),
                sema: sema
            )
        }
        if symbol.kind == .class || symbol.kind == .interface || symbol.kind == .enumClass,
           sema.symbols.companionObjectSymbol(for: symbol.id) != nil
        {
            return sema.types.make(.classType(ClassType(classSymbol: symbol.id, args: [], nullability: .nonNull)))
        }
        return nil
    }
}
