
private struct PropertyDelegateFunctionResolution {
    let symbol: SymbolID?
    let substitutedTypeArguments: [TypeVarID: TypeID]
    let diagnostic: Diagnostic?
}

private struct ResolvedPropertyDelegateSignature {
    let returnType: TypeID
}

extension DeclTypeChecker {
    private func bindPropertyContextParameters(
        _ property: PropertyDecl,
        accessorSymbol: SymbolID,
        sema: SemaModule,
        locals: inout LocalBindings
    ) -> [TypeID] {
        guard let signature = sema.symbols.functionSignature(for: accessorSymbol) else {
            return []
        }
        let declarations = property.contextReceivers.filter(\.isContextParameter)
        for index in declarations.indices {
            guard signature.contextParameterSymbols.indices.contains(index),
                  signature.contextParameterTypes.indices.contains(index),
                  let name = declarations[index].name
            else {
                continue
            }
            locals[name] = (
                signature.contextParameterTypes[index],
                signature.contextParameterSymbols[index],
                false,
                true
            )
        }
        return signature.contextReceiverTypes
    }

    func typeCheckGetter(
        _ getter: PropertyAccessorDecl,
        property: PropertyDecl,
        symbol: SymbolID,
        inferredPropertyType: TypeID?,
        accessorCtx: TypeInferenceContext,
        solver: ConstraintSolver,
        diagnostics: DiagnosticEngine,
        baseLocals: LocalBindings = [:]
    ) -> TypeID? {
        if property.type != nil,
           let getterReturnTypeRef = getter.returnType,
           let declaredType = inferredPropertyType,
           declaredType != accessorCtx.sema.types.errorType
        {
            let getterReturnType = driver.helpers.resolveTypeRef(
                getterReturnTypeRef,
                ast: accessorCtx.ast,
                sema: accessorCtx.sema,
                interner: accessorCtx.interner,
                scope: accessorCtx.scope,
                diagnostics: diagnostics,
                inferenceContext: accessorCtx,
                usageRange: getter.range
            )
            if getterReturnType != accessorCtx.sema.types.errorType,
               getterReturnType != declaredType
            {
                diagnostics.error(
                    "KSWIFTK-SEMA-0469",
                    "Getter return type must match the property type.",
                    range: getter.range
                )
            }
        }
        guard getter.body != .unit else { return inferredPropertyType }
        let accessorCtx = driver.helpers.accessorOptInContext(annotations: getter.annotations, ctx: accessorCtx)
        let sema = accessorCtx.sema
        let interner = accessorCtx.interner
        var getterLocals: LocalBindings = baseLocals
        if let receiverType = sema.symbols.extensionPropertyReceiverType(for: symbol) {
            getterLocals[interner.intern("this")] = (
                receiverType, SyntheticSymbolScheme.receiverParameterSymbol(for: symbol), false, true
            )
        }
        let accessorSymbol = sema.symbols.extensionPropertyGetterAccessor(for: symbol)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: symbol)
        let contextTypes = bindPropertyContextParameters(
            property,
            accessorSymbol: accessorSymbol,
            sema: sema,
            locals: &getterLocals
        )
        let getterContext = accessorCtx.with(
            contextReceiverTypes: accessorCtx.contextReceiverTypes + contextTypes
        )
        if let fieldType = inferredPropertyType {
            let fieldSymbol = sema.symbols.backingFieldSymbol(for: symbol) ?? symbol
            getterLocals[interner.intern("field")] = (fieldType, fieldSymbol, property.isVar, true)
        }
        let getterType = inferFunctionBodyType(
            getter.body, ctx: getterContext.copying(
                lambdaLabelStack: [],
                lambdaReturnScopes: [],
                lambdaDepth: 0,
                enclosingFunctionReturnType: inferredPropertyType,
                enclosingFunctionSymbol: accessorSymbol,
                enclosingFunctionProhibitsExpressionBodyReturn: getter.body.isExpressionBody
                    && property.type == nil,
                returnTargetIsInitBlock: false,
                enclosingLambdaExprIDs: []
            ), locals: &getterLocals,
            expectedType: inferredPropertyType
        )
        if let declaredType = inferredPropertyType {
            let bodyIsRangeExpr = {
                guard case let .expr(bodyExprID, _) = getter.body else { return false }
                return driver.helpers.rangeExprMatchesDeclaredElementType(
                    bodyExprID: bodyExprID,
                    bodyType: getterType,
                    declaredType: declaredType,
                    sema: sema,
                    interner: interner
                )
            }()
            if !bodyIsRangeExpr {
                driver.emitSubtypeConstraint(
                    left: getterType, right: declaredType,
                    range: getter.range, solver: solver,
                    sema: sema, diagnostics: diagnostics,
                    diagnosticCode: "KSWIFTK-SEMA-0469",
                    failureMessage: "Return type mismatch."
                )
            }
            return inferredPropertyType
        }
        return getterType
    }

    func typeCheckDelegate(
        _ delegateExpr: ExprID,
        isVar: Bool,
        fallbackRange: SourceRange,
        symbol: SymbolID,
        inferredPropertyType: TypeID?,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        diagnostics: DiagnosticEngine,
        delegateBody: FunctionBody? = nil,
        delegateBodyParams: [InternedString] = []
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        var result = inferredPropertyType
        let thisName = interner.intern("this")
        if locals[thisName] == nil, let receiverType = ctx.implicitReceiverType {
            locals[thisName] = (
                receiverType,
                SyntheticSymbolScheme.receiverParameterSymbol(for: symbol),
                false,
                true
            )
        }
        let stdlibDelegateKind = StdlibDelegateKind.detect(
            delegateExpr: delegateExpr, ast: ctx.ast, interner: interner
        )
        let expectedDelegateType = inferredPropertyType.flatMap { valueType -> TypeID? in
            if let stdlibType = stdlibDelegateInterfaceType(
                of: valueType, kind: stdlibDelegateKind, sema: sema, interner: interner
            ) {
                return stdlibType
            }
            guard stdlibDelegateKind == .custom,
                  customDelegateFactoryReturnsReadWriteProperty(delegateExpr, ctx: ctx)
            else {
                return nil
            }
            return readWritePropertyDelegateInterfaceType(
                of: valueType, sema: sema, interner: interner
            )
        }
        let contextualDelegateType = expectedDelegateType == nil
            ? inferredPropertyType.flatMap {
                inferDelegateFactoryTypeFromConventionContext(
                    delegateExpr,
                    propertySymbol: symbol,
                    valueType: $0,
                    isMutable: isVar,
                    ctx: ctx,
                    locals: locals
                )
            }
            : nil
        let samConstructorDelegateType = (expectedDelegateType == nil && contextualDelegateType == nil)
            ? samConstructorExpectedDelegateType(
                for: delegateExpr,
                propertySymbol: symbol,
                ctx: ctx
            )
            : nil
        let delegateType = driver.inferExpr(
            delegateExpr, ctx: ctx, locals: &locals,
            expectedType: expectedDelegateType ?? contextualDelegateType ?? samConstructorDelegateType
        )

        sema.symbols.setPropertyType(
            delegateType,
            for: SymbolID(rawValue: -(symbol.rawValue + 50000))
        )

        if delegateType == sema.types.errorType {
            return result ?? sema.types.nullableAnyType
        }

        let getValueName = interner.intern("getValue")
        let delegateCallRange = ctx.ast.arena.exprRange(delegateExpr) ?? fallbackRange
        let delegateAccessorArgs = propertyDelegateAccessorArgumentTypes(
            for: symbol,
            valueType: result,
            ctx: ctx
        )
        let getValueExpectedType = result
            ?? mapDelegateValueType(delegateType, sema: sema, interner: interner)
        let getValueResolution = resolvePropertyDelegateFunction(
            named: getValueName,
            receiverType: delegateType,
            argumentTypes: Array(delegateAccessorArgs.prefix(2)),
            expectedType: getValueExpectedType,
            range: delegateCallRange,
            ctx: ctx,
            locals: locals,
            fallbackReceiverType: expectedDelegateType
        )
        // Tracks whether getValue/setValue were actually resolved for the *effective*
        // delegate type (see below: provideDelegate, when present, fully supersedes
        // this direct check). Deliberately not read back from
        // sema.symbols.delegateGetValueSymbol(for:) for the diagnostic below — that
        // symbol table entry is only ever set on success and never cleared, so if a
        // provideDelegate re-resolution later fails, a stale symbol from this direct
        // check would otherwise mask the failure.
        var getValueResolved = false
        var setValueResolved = false
        var getValueDiagnosticReported = getValueResolution?.diagnostic != nil
        var setValueDiagnosticReported = false

        if let getValueResolution,
           let getValueSymbol = getValueResolution.symbol,
           let getValueSig = resolvedDelegateCallSignature(
               for: getValueResolution,
               sema: sema
           )
        {
            sema.symbols.setDelegateGetValueSymbol(getValueSymbol, for: symbol)
            if result == nil {
                result = mapDelegateValueType(delegateType, sema: sema, interner: interner)
                    ?? getValueSig.returnType
            }
            getValueResolved = true
        }

        if isVar, let valueType = result {
            let setValueName = interner.intern("setValue")
            let setValueResolution = resolvePropertyDelegateFunction(
                named: setValueName,
                receiverType: delegateType,
                argumentTypes: propertyDelegateAccessorArgumentTypes(
                    for: symbol,
                    valueType: valueType,
                    ctx: ctx
                ),
                expectedType: nil,
                range: delegateCallRange,
                ctx: ctx,
                locals: locals,
                fallbackReceiverType: expectedDelegateType
            )
            setValueDiagnosticReported = setValueResolution?.diagnostic != nil
            if let setValueResolution,
               let setValueSymbol = setValueResolution.symbol,
               let setValueSig = resolvedDelegateCallSignature(
                   for: setValueResolution,
                   sema: sema
               ),
               sema.types.isSubtype(setValueSig.returnType, sema.types.unitType)
            {
                sema.symbols.setDelegateSetValueSymbol(setValueSymbol, for: symbol)
                setValueResolved = true
            }
        }

        let provideDelegateName = interner.intern("provideDelegate")
        let expectedProvidedType = isVar ? result.flatMap {
            inferProvidedMutableDelegateType(
                delegateType, propertySymbol: symbol, valueType: $0, ctx: ctx, locals: locals
            )
        } : nil
        let provideDelegateResolution = resolvePropertyDelegateFunction(
            named: provideDelegateName,
            receiverType: delegateType,
            argumentTypes: Array(propertyDelegateProvideDelegateArgumentTypes(
                for: symbol,
                ctx: ctx
            ).prefix(2)),
            expectedType: expectedProvidedType,
            range: delegateCallRange,
            ctx: ctx,
            locals: locals
        )
        if let provideDelegateResolution,
           let provideDelegateSymbol = provideDelegateResolution.symbol
        {
            sema.symbols.setHasProvideDelegate(for: symbol)
            sema.symbols.setDelegateProvideDelegateSymbol(provideDelegateSymbol, for: symbol)

            if let sig = resolvedDelegateCallSignature(
                for: provideDelegateResolution,
                sema: sema
            ) {
                let actualDelegateType = sig.returnType
                let actualAccessorArgs = propertyDelegateAccessorArgumentTypes(
                    for: symbol,
                    valueType: result,
                    ctx: ctx
                )
                let actualGetValueResolution = resolvePropertyDelegateFunction(
                    named: getValueName,
                    receiverType: actualDelegateType,
                    argumentTypes: Array(actualAccessorArgs.prefix(2)),
                    expectedType: result,
                    range: delegateCallRange,
                    ctx: ctx,
                    locals: locals,
                    allowNonOperatorMemberOverride: true
                )
                getValueResolved = actualGetValueResolution?.symbol != nil
                getValueDiagnosticReported = actualGetValueResolution?.diagnostic != nil
                if let actualGetValueResolution,
                   let actualGetValueSymbol = actualGetValueResolution.symbol
                {
                    sema.symbols.setDelegateGetValueSymbol(actualGetValueSymbol, for: symbol)
                    if result == nil,
                       let actualGetValueSig = resolvedDelegateCallSignature(
                           for: actualGetValueResolution,
                           sema: sema
                       ) {
                        result = actualGetValueSig.returnType
                    }
                }

                if isVar, let valueType = result {
                    let setValueName = interner.intern("setValue")
                    let actualSetValueResolution = resolvePropertyDelegateFunction(
                        named: setValueName,
                        receiverType: actualDelegateType,
                        argumentTypes: propertyDelegateAccessorArgumentTypes(
                            for: symbol,
                            valueType: valueType,
                            ctx: ctx
                        ),
                        expectedType: nil,
                        range: delegateCallRange,
                        ctx: ctx,
                        locals: locals,
                        allowNonOperatorMemberOverride: true
                    )
                    setValueResolved = false
                    setValueDiagnosticReported = actualSetValueResolution?.diagnostic != nil
                    if let actualSetValueResolution,
                       let actualSetValueSymbol = actualSetValueResolution.symbol,
                       let actualSetValueSig = resolvedDelegateCallSignature(
                           for: actualSetValueResolution,
                           sema: sema
                       ),
                       sema.types.isSubtype(actualSetValueSig.returnType, sema.types.unitType)
                    {
                        sema.symbols.setDelegateSetValueSymbol(actualSetValueSymbol, for: symbol)
                        setValueResolved = true
                    }
                }
            }
        }

        // Delegate trailing lambdas are now ordinary call arguments and have
        // already been type-checked by `inferExpr`. Keep the fallback body
        // check only for legacy ASTs whose body is not present in the call;
        // checking an included lambda again would duplicate diagnostics.
        let delegateBodyIsCallArgument = delegateBody != nil
            && delegateExpressionContainsLambdaArgument(delegateExpr, ast: ctx.ast)
        if !delegateBodyIsCallArgument, let delegateBody {
            var bodyLocals = locals
            for (index, name) in delegateBodyParams.enumerated() {
                let paramSymbol = SyntheticSymbolScheme.delegateLambdaParameterSymbol(
                    for: symbol, at: index
                )
                let paramType = index == 0 ? sema.types.anyType : (result ?? sema.types.anyType)
                bodyLocals[name] = (paramType, paramSymbol, false, true)
            }
            let expectedBodyType: TypeID? = switch stdlibDelegateKind {
            case .observable: sema.types.unitType
            case .vetoable: sema.types.booleanType
            default: result
            }
            _ = inferFunctionBodyType(
                delegateBody, ctx: ctx, locals: &bodyLocals, expectedType: expectedBodyType
            )
        }

        if !getValueResolved, !getValueDiagnosticReported {
            diagnostics.error(
                "KSWIFTK-SEMA-0103",
                "Property delegate must have a 'getValue' operator function.",
                range: ctx.ast.arena.exprRange(delegateExpr) ?? fallbackRange
            )
        }
        if isVar, !setValueResolved, !setValueDiagnosticReported {
            diagnostics.error(
                "KSWIFTK-SEMA-0104",
                "Mutable property delegate must have a 'setValue' operator function.",
                range: ctx.ast.arena.exprRange(delegateExpr) ?? fallbackRange
            )
        }

        if let inferredPropertyType {
            return inferredPropertyType
        }
        return result ?? sema.types.nullableAnyType
    }

    private func delegateExpressionContainsLambdaArgument(
        _ delegateExpr: ExprID,
        ast: ASTModule
    ) -> Bool {
        let args: [CallArgument]
        switch ast.arena.expr(delegateExpr) {
        case let .call(_, _, callArgs, _):
            args = callArgs
        case let .memberCall(_, _, _, memberArgs, _):
            args = memberArgs
        default:
            return false
        }
        guard let lastArgument = args.last else { return false }
        guard let expression = ast.arena.expr(lastArgument.expr) else {
            return false
        }
        if case .lambdaLiteral = expression {
            return true
        }
        return false
    }

    private func resolvePropertyDelegateFunction(
        named name: InternedString,
        receiverType: TypeID,
        argumentTypes: [TypeID],
        expectedType: TypeID?,
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: LocalBindings,
        allowNonOperatorMemberOverride: Bool = false,
        fallbackReceiverType: TypeID? = nil
    ) -> PropertyDelegateFunctionResolution? {
        let sema = ctx.sema
        let interner = ctx.interner
        let isMemberConventionCandidate: (SymbolID) -> Bool = { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function
            else {
                return false
            }
            if symbol.flags.contains(.operatorFunction) {
                return true
            }
            return allowNonOperatorMemberOverride
                && symbol.flags.contains(.overrideMember)
                && !symbol.flags.contains(.synthetic)
        }
        let memberCandidates = driver.helpers
            .collectMemberFunctionCandidates(
                named: name,
                receiverType: receiverType,
                sema: sema,
                interner: interner
            )
            .filter(isMemberConventionCandidate)

        func resolve(
            _ candidates: [SymbolID],
            dispatchReceiverTypes: [TypeID] = [],
            callReceiverType: TypeID? = nil
        ) -> PropertyDelegateFunctionResolution? {
            guard !candidates.isEmpty else { return nil }
            let callReceiverType = callReceiverType ?? receiverType
            let call = CallExpr(
                range: range,
                calleeName: name,
                args: argumentTypes.map { CallArg(type: $0) },
                dispatchReceiverTypes: dispatchReceiverTypes
            )
            let inputProbe = ctx.resolver.probeCall(
                candidates: candidates,
                call: call,
                expectedType: nil,
                implicitReceiverType: callReceiverType,
                ctx: ctx.sema
            )
            driver.inferFunctionReturnTypesIfNeeded(for: inputProbe.viableCandidates.map(\.symbol))
            let probe = ctx.resolver.probeCall(
                candidates: candidates,
                call: call,
                expectedType: expectedType,
                implicitReceiverType: callReceiverType,
                ctx: ctx.sema
            )
            guard !probe.viableCandidates.isEmpty else {
                return nil
            }
            let resolved = ctx.resolver.resolveCall(
                candidates: candidates,
                call: call,
                expectedType: expectedType,
                implicitReceiverType: callReceiverType,
                ctx: ctx.sema
            )
            let resolution = PropertyDelegateFunctionResolution(
                symbol: resolved.chosenCallee,
                substitutedTypeArguments: resolved.substitutedTypeArguments,
                diagnostic: resolved.diagnostic
            )
            // `expectedType` doubles as the delegate-convention signature
            // check: overload resolution treats it as a soft inference hint,
            // so re-validate the chosen return type explicitly to keep
            // rejecting getValue/setValue/provideDelegate candidates whose
            // signature does not satisfy the property type.
            if resolution.diagnostic == nil,
               let expectedType,
               let signature = self.resolvedDelegateCallSignature(for: resolution, sema: sema),
               !sema.types.isSubtype(signature.returnType, expectedType)
            {
                return nil
            }
            return resolution
        }

        if let memberResolution = resolve(memberCandidates) {
            if let diagnostic = memberResolution.diagnostic {
                ctx.sema.diagnostics.emit(diagnostic)
            }
            return memberResolution
        }

        if let fallbackReceiverType,
           fallbackReceiverType != receiverType,
           let fallbackMemberResolution = resolve(
               driver.helpers.collectMemberFunctionCandidates(
                   named: name,
                   receiverType: fallbackReceiverType,
                   sema: sema,
                   interner: interner
               ).filter(isMemberConventionCandidate),
               callReceiverType: fallbackReceiverType
           )
        {
            if let diagnostic = fallbackMemberResolution.diagnostic {
                sema.diagnostics.emit(diagnostic)
            }
            return fallbackMemberResolution
        }

        if let local = locals[name],
           let symbol = ctx.cachedSymbol(local.symbol),
           symbol.kind == .function,
           symbol.flags.contains(.operatorFunction),
           let declaredReceiver = sema.symbols.functionSignature(for: local.symbol)?.receiverType,
           driver.callChecker.extensionSyntheticFallbackReceiverMatches(
               callSiteReceiver: receiverType,
               declaredReceiver: declaredReceiver,
               sema: sema
           ),
           let localResolution = resolve([local.symbol])
        {
            if let diagnostic = localResolution.diagnostic {
                ctx.sema.diagnostics.emit(diagnostic)
            }
            return localResolution
        }

        let dispatchReceiverEntries = ctx.implicitReceiverMemberLookupEntries()
        let dispatchReceiverTypes = dispatchReceiverEntries.map(\.type)
        var seenMemberExtensionCandidates: Set<SymbolID> = []
        for dispatchReceiver in dispatchReceiverEntries {
            let memberExtensionCandidates = driver.helpers
                .collectMemberFunctionCandidates(
                    named: name,
                    receiverType: dispatchReceiver.type,
                    sema: sema,
                    interner: interner
                )
                .filter { candidate in
                    guard let symbol = sema.symbols.symbol(candidate) else {
                        return false
                    }
                    return symbol.kind == .function
                        && symbol.flags.contains(.operatorFunction)
                        && sema.symbols.memberExtensionOwnerSymbol(for: candidate) != nil
                }
            let visibleCandidates = ctx.filterByVisibility(memberExtensionCandidates).visible
                .filter { seenMemberExtensionCandidates.insert($0).inserted }
            if let memberExtensionResolution = resolve(
                visibleCandidates,
                dispatchReceiverTypes: dispatchReceiverTypes
            ) {
                if let diagnostic = memberExtensionResolution.diagnostic {
                    ctx.sema.diagnostics.emit(diagnostic)
                }
                return memberExtensionResolution
            }
        }

        let scopeCandidates = ctx.scope.lookup(name, matching: { candidate in
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  symbol.flags.contains(.operatorFunction),
                  !(symbol.flags.contains(.expectDeclaration)
                    && sema.symbols.actualSymbol(for: candidate) != nil),
                  sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
                  !ctx.filterByVisibility([candidate]).visible.isEmpty,
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType
            else {
                return false
            }
            guard driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: receiverType,
                declaredReceiver: declaredReceiver,
                sema: sema
            ) else { return false }
            // An expression-bodied extension's return stays the `Any`
            // placeholder until its body is checked; the expected-type probe
            // below would wrongly reject it when the property type is declared
            // (KUU-3206). Resolve the inferred return type first so the probe
            // sees the real signature, mirroring `resolve` above.
            driver.inferFunctionReturnTypesIfNeeded(for: [candidate])
            let call = CallExpr(
                range: range,
                calleeName: name,
                args: argumentTypes.map { CallArg(type: $0) }
            )
            return !ctx.resolver.probeCall(
                candidates: [candidate],
                call: call,
                expectedType: expectedType,
                implicitReceiverType: receiverType,
                ctx: sema
            ).viableCandidates.isEmpty
        })

        func resolveExtensions(_ extensionCandidates: [SymbolID]) -> PropertyDelegateFunctionResolution? {
            // A MutableMap delegate has both the Map and MutableMap getValue
            // extensions in an imported stdlib artifact. Prefer the more specific
            // MutableMap receiver before overload resolution, otherwise the two
            // projected signatures are reported as ambiguous.
            var preferredExtensionCandidates = extensionCandidates
            if name == interner.intern("getValue"),
               argumentTypes.count == 2,
               isMutableMapDelegateType(receiverType, sema: sema, interner: interner)
            {
                let mutableMapFQName = [
                    interner.intern("kotlin"),
                    interner.intern("collections"),
                    interner.intern("MutableMap"),
                ]
                let mutableMapCandidates = extensionCandidates.filter { candidate in
                    guard let signature = sema.symbols.functionSignature(for: candidate),
                          let declaredReceiver = signature.receiverType,
                          let receiverSymbol = driver.helpers.nominalSymbol(of: declaredReceiver, types: sema.types),
                          let receiverInfo = sema.symbols.symbol(receiverSymbol)
                    else {
                        return false
                    }
                    return receiverInfo.fqName == mutableMapFQName
                }
                if !mutableMapCandidates.isEmpty {
                    preferredExtensionCandidates = mutableMapCandidates
                }
            }
            if let extensionResolution = resolve(preferredExtensionCandidates) {
                if let diagnostic = extensionResolution.diagnostic {
                    ctx.sema.diagnostics.emit(diagnostic)
                }
                return extensionResolution
            }

            return nil
        }

        if let scopeResolution = resolveExtensions(ctx.filterByVisibility(scopeCandidates).visible) {
            return scopeResolution
        }

        let bundledCandidates = driver.callChecker.collectBundledStdlibExtensionCandidates(
            named: name,
            receiverType: receiverType,
            requireOperator: true,
            sourceFile: ctx.currentASTFile,
            sema: sema,
            interner: interner
        )
        let mapCandidates = bundledMapDelegateCandidates(
            named: name,
            sema: sema,
            interner: interner
        )
        var seen: Set<SymbolID> = []
        let fallbackCandidates = (bundledCandidates + mapCandidates).filter { seen.insert($0).inserted }
        return resolveExtensions(fallbackCandidates)
    }

    func isMutableMapDelegateType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(type)),
              let symbol = sema.symbols.symbol(classType.classSymbol)
        else {
            return false
        }
        return symbol.fqName == [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("MutableMap"),
        ]
    }

    private func mapDelegateValueType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(type)),
              classType.args.count == 2,
              let symbol = sema.symbols.symbol(classType.classSymbol),
              symbol.fqName == [interner.intern("kotlin"), interner.intern("collections"), interner.intern("Map")]
                || symbol.fqName == [interner.intern("kotlin"), interner.intern("collections"), interner.intern("MutableMap")]
        else {
            return nil
        }
        return switch classType.args[1] {
        case let .invariant(value), let .out(value), let .in(value): value
        case .star: nil
        }
    }

    func bundledMapDelegateCandidates(
        named: InternedString,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        sema.symbols.lookupByShortName(named).filter { candidateID in
            guard let symbol = sema.symbols.symbol(candidateID),
                  symbol.kind == .function,
                  symbol.flags.contains(.operatorFunction),
                  Array(symbol.fqName.dropLast()) == [interner.intern("kotlin"), interner.intern("collections")],
                  sema.symbols.isSourceBackedSymbol(candidateID),
                  let signature = sema.symbols.functionSignature(for: candidateID),
                  let receiverType = signature.receiverType,
                  case let .classType(receiverClass) = sema.types.kind(of:
                      sema.types.makeNonNullable(receiverType)
                  ),
                  let receiverSymbol = sema.symbols.symbol(receiverClass.classSymbol)
            else {
                return false
            }
            return receiverSymbol.fqName == [interner.intern("kotlin"), interner.intern("collections"), interner.intern("Map")]
                || receiverSymbol.fqName == [interner.intern("kotlin"), interner.intern("collections"), interner.intern("MutableMap")]
        }
    }

    private func propertyDelegateOwnerInfo(
        for propertySymbol: SymbolID,
        sema: SemaModule
    ) -> (owner: SymbolID?, kind: LeanPropertyDelegateOwnerKind) {
        guard let owner = sema.symbols.parentSymbol(for: propertySymbol),
              let ownerSymbol = sema.symbols.symbol(owner)
        else {
            return (nil, .none)
        }
        let kind: LeanPropertyDelegateOwnerKind = switch ownerSymbol.kind {
        case .class: .classOwner
        case .interface: .interface
        case .object: .object
        case .enumClass: .enumClass
        default: .other
        }
        return (owner, kind)
    }

    private func materializePropertyDelegateThisRef(
        plan: LeanPropertyDelegateThisRefPlan,
        owner: SymbolID?,
        extensionReceiverType: TypeID?,
        implicitReceiverType: TypeID?,
        ownerTypeArguments: [TypeArg]? = nil,
        dispatchReceiverTypes: [TypeID],
        sema: SemaModule
    ) -> TypeID {
        switch plan.route {
        case .nullableAny:
            return sema.types.nullableAnyType
        case .extensionReceiver:
            guard let extensionReceiverType else {
                preconditionFailure("The Lean delegate receiver plan requires an extension receiver")
            }
            return extensionReceiverType
        case .implicitReceiver:
            guard let implicitReceiverType else {
                preconditionFailure("The Lean delegate receiver plan requires an implicit receiver")
            }
            return implicitReceiverType
        case .ownerTypeEmptyArgs:
            guard let owner else {
                preconditionFailure("The Lean delegate receiver plan requires a dispatch owner")
            }
            return sema.types.make(.classType(ClassType(
                classSymbol: owner,
                args: [],
                nullability: .nonNull
            )))
        case .ownerTypeTypeParameterArgs:
            guard let owner else {
                preconditionFailure("The Lean delegate receiver plan requires a dispatch owner")
            }
            let ownerTypeArgs = ownerTypeArguments ?? sema.types.nominalTypeParameterSymbols(for: owner).map {
                TypeArg.invariant(sema.types.make(.typeParam(TypeParamType(symbol: $0))))
            }
            return sema.types.make(.classType(ClassType(
                classSymbol: owner,
                args: ownerTypeArgs,
                nullability: .nonNull
            )))
        case .dispatchReceiver:
            guard let receiverIndex = plan.receiverIndex,
                  dispatchReceiverTypes.indices.contains(receiverIndex)
            else {
                preconditionFailure("The Lean delegate receiver plan requires a valid dispatch receiver index")
            }
            return dispatchReceiverTypes[receiverIndex]
        }
    }

    func propertyDelegateAccessorArgumentTypes(
        for propertySymbol: SymbolID,
        valueType: TypeID?,
        ctx: TypeInferenceContext
    ) -> [TypeID] {
        let sema = ctx.sema
        let thisRefType = propertyDelegateThisRefType(
            for: propertySymbol,
            ctx: ctx
        )
        let kPropertyType: TypeID = if let kPropertySymbol = sema.symbols.lookup(fqName: [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("reflect"),
            ctx.interner.intern("KProperty"),
        ]) {
            sema.types.make(.classType(ClassType(
                classSymbol: kPropertySymbol,
                args: [.star],
                nullability: .nonNull
            )))
        } else {
            sema.types.anyType
        }
        var result = [thisRefType, kPropertyType]
        if let valueType {
            result.append(valueType)
        }
        return result
    }

    func propertyDelegateProvideDelegateArgumentTypes(
        for propertySymbol: SymbolID,
        ctx: TypeInferenceContext
    ) -> [TypeID] {
        let sema = ctx.sema
        let ownerInfo = propertyDelegateOwnerInfo(for: propertySymbol, sema: sema)
        let propertyIsLocal = sema.symbols.symbol(propertySymbol)?.kind == .local
        let useDispatchOwner = !propertyIsLocal && ownerInfo.kind.isDispatchOwner
        let implicitReceiverEntries = useDispatchOwner
            ? ctx.implicitReceiverMemberLookupEntries()
            : []
        let receiverSubtypes: [Bool]
        let ownerTypeArguments: [TypeArg]?
        if useDispatchOwner, let owner = ownerInfo.owner {
            receiverSubtypes = implicitReceiverEntries.map { entry in
                guard case let .classType(receiverClass) = sema.types.kind(
                    of: sema.types.makeNonNullable(entry.type)
                ) else {
                    return false
                }
                return sema.types.isNominalSubtypeSymbol(receiverClass.classSymbol, of: owner)
            }
            // Preserve the pre-migration interning order: these argument types
            // were constructed even when an ordered dispatch receiver won.
            ownerTypeArguments = sema.types.nominalTypeParameterSymbols(for: owner).map {
                TypeArg.invariant(sema.types.make(.typeParam(TypeParamType(symbol: $0))))
            }
        } else {
            receiverSubtypes = []
            ownerTypeArguments = nil
        }
        let extensionReceiverType = sema.symbols.extensionPropertyReceiverType(for: propertySymbol)
        let plan = requireLeanResult(LeanParser.propertyDelegateThisRefPlan(
            operation: .provideDelegate,
            propertyIsLocal: propertyIsLocal,
            hasExtensionReceiver: extensionReceiverType != nil,
            ownerKind: ownerInfo.kind,
            hasImplicitReceiver: ctx.implicitReceiverType != nil,
            receiverSubtypes: receiverSubtypes
        ))
        let thisRefType = materializePropertyDelegateThisRef(
            plan: plan,
            owner: ownerInfo.owner,
            extensionReceiverType: extensionReceiverType,
            implicitReceiverType: ctx.implicitReceiverType,
            ownerTypeArguments: ownerTypeArguments,
            dispatchReceiverTypes: implicitReceiverEntries.map(\.type),
            sema: sema
        )
        let kPropertyType: TypeID = if let kPropertySymbol = sema.symbols.lookup(fqName: [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("reflect"),
            ctx.interner.intern("KProperty"),
        ]) {
            sema.types.make(.classType(ClassType(
                classSymbol: kPropertySymbol,
                args: [.star],
                nullability: .nonNull
            )))
        } else {
            sema.types.anyType
        }
        return [thisRefType, kPropertyType]
    }

    private func samConstructorExpectedDelegateType(
        for delegateExpr: ExprID,
        propertySymbol: SymbolID,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard let interfaceSymbol = driver.callChecker.inferableSamConstructorSymbol(
            delegateExpr, ctx: ctx
        ),
            let samMethod = driver.helpers.effectiveSamAbstractMethod(
                for: interfaceSymbol, symbols: sema.symbols, types: sema.types
            ),
            let methodSymbol = sema.symbols.symbol(samMethod),
            methodSymbol.name == interner.intern("getValue"),
            methodSymbol.flags.contains(.operatorFunction),
            let signature = sema.symbols.functionSignature(for: samMethod),
            let declaredThisRef = signature.parameterTypes.first,
            case let .typeParam(thisRefParam) = sema.types.kind(of: declaredThisRef)
        else {
            return nil
        }
        let typeParameters = sema.types.nominalTypeParameterSymbols(for: interfaceSymbol)
        guard !typeParameters.isEmpty,
              typeParameters.contains(thisRefParam.symbol)
        else {
            return nil
        }
        let thisRefType = propertyDelegateThisRefType(for: propertySymbol, ctx: ctx)
        let args: [TypeArg] = typeParameters.map { parameter in
            parameter == thisRefParam.symbol ? .invariant(thisRefType) : .star
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: interfaceSymbol,
            args: args,
            nullability: .nonNull
        )))
    }

    private func propertyDelegateThisRefType(
        for propertySymbol: SymbolID,
        ctx: TypeInferenceContext
    ) -> TypeID {
        let sema = ctx.sema
        let ownerInfo = propertyDelegateOwnerInfo(for: propertySymbol, sema: sema)
        let extensionReceiverType = sema.symbols.extensionPropertyReceiverType(for: propertySymbol)
        let plan = requireLeanResult(LeanParser.propertyDelegateThisRefPlan(
            operation: .accessor,
            propertyIsLocal: sema.symbols.symbol(propertySymbol)?.kind == .local,
            hasExtensionReceiver: extensionReceiverType != nil,
            ownerKind: ownerInfo.kind,
            hasImplicitReceiver: ctx.implicitReceiverType != nil,
            receiverSubtypes: []
        ))
        return materializePropertyDelegateThisRef(
            plan: plan,
            owner: ownerInfo.owner,
            extensionReceiverType: extensionReceiverType,
            implicitReceiverType: ctx.implicitReceiverType,
            dispatchReceiverTypes: [],
            sema: sema
        )
    }

    private func resolvedDelegateCallSignature(
        for resolution: PropertyDelegateFunctionResolution,
        sema: SemaModule
    ) -> ResolvedPropertyDelegateSignature? {
        guard let symbol = resolution.symbol,
              let signature = sema.symbols.functionSignature(for: symbol)
        else {
            return nil
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        let substitute = { (type: TypeID) in
            sema.types.substituteTypeParameters(
                in: type,
                substitution: resolution.substitutedTypeArguments,
                typeVarBySymbol: typeVarBySymbol
            )
        }
        return ResolvedPropertyDelegateSignature(
            returnType: substitute(signature.returnType)
        )
    }

    private func stdlibDelegateInterfaceType(
        of valueType: TypeID,
        kind: StdlibDelegateKind,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard kind != .custom else {
            return nil
        }
        if kind != .lazy {
            return readWritePropertyDelegateInterfaceType(
                of: valueType, sema: sema, interner: interner
            )
        }
        guard let ownerSymbol = sema.symbols.lookup(
            fqName: stdlibDelegateInterfaceFQName(for: kind).map { interner.intern($0) }
        ) else {
            return nil
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: ownerSymbol, args: [.out(valueType)], nullability: .nonNull
        )))
    }

    private func customDelegateFactoryReturnsReadWriteProperty(
        _ delegateExpr: ExprID?,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        guard let delegateExpr,
              case let .call(callee, _, arguments, _) = ctx.ast.arena.expr(delegateExpr),
              arguments.isEmpty,
              case let .nameRef(name, _) = ctx.ast.arena.expr(callee),
              let readWriteProperty = sema.symbols.lookup(
                  fqName: ["kotlin", "properties", "ReadWriteProperty"].map(ctx.interner.intern)
              )
        else {
            return false
        }
        let candidates = ctx.cachedScopeLookup(name).filter { candidate in
            ctx.cachedSymbol(candidate)?.kind == .function
        }
        let zeroArgumentCandidates = ctx.filterByVisibility(candidates).visible.filter { candidate in
            sema.symbols.functionSignature(for: candidate)?.parameterTypes.isEmpty == true
        }
        if zeroArgumentCandidates.count == 1 {
            driver.inferFunctionReturnTypesIfNeeded(for: zeroArgumentCandidates)
        }
        return zeroArgumentCandidates.contains { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
            let nominalReturns = driver.helpers.allNominalSymbols(
                of: signature.returnType,
                types: sema.types,
                symbols: sema.symbols,
                interner: ctx.interner
            )
            return nominalReturns.contains {
                sema.types.isNominalSubtypeSymbol($0, of: readWriteProperty)
            }
        }
    }

    private func readWritePropertyDelegateInterfaceType(
        of valueType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard let ownerSymbol = sema.symbols.lookup(
            fqName: ["kotlin", "properties", "ReadWriteProperty"].map(interner.intern)
        ) else {
            return nil
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: ownerSymbol,
            args: [.in(sema.types.makeNullable(sema.types.anyType)), .invariant(valueType)],
            nullability: .nonNull
        )))
    }

    private func stdlibDelegateInterfaceFQName(for kind: StdlibDelegateKind) -> [String] {
        kind == .lazy ? ["kotlin", "Lazy"] : ["kotlin", "properties", "ReadWriteProperty"]
    }

    func typeCheckSetter(
        _ setter: PropertyAccessorDecl,
        property: PropertyDecl,
        symbol: SymbolID,
        finalPropertyType: TypeID,
        accessorCtx: TypeInferenceContext,
        solver: ConstraintSolver,
        diagnostics: DiagnosticEngine,
        baseLocals: LocalBindings = [:]
    ) {
        let accessorCtx = driver.helpers.accessorOptInContext(annotations: setter.annotations, ctx: accessorCtx)
        let sema = accessorCtx.sema
        let interner = accessorCtx.interner
        if !property.isVar {
            diagnostics.error(
                "KSWIFTK-SEMA-0005",
                "a 'val' property cannot have a setter.",
                range: setter.range
            )
        }
        var setterLocals: LocalBindings = baseLocals
        if let receiverType = sema.symbols.extensionPropertyReceiverType(for: symbol) {
            setterLocals[interner.intern("this")] = (
                receiverType, SyntheticSymbolScheme.receiverParameterSymbol(for: symbol), false, true
            )
        }
        let accessorSymbol = sema.symbols.extensionPropertySetterAccessor(for: symbol)
            ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: symbol)
        let contextTypes = bindPropertyContextParameters(
            property,
            accessorSymbol: accessorSymbol,
            sema: sema,
            locals: &setterLocals
        )
        let setterContext = accessorCtx.with(
            contextReceiverTypes: accessorCtx.contextReceiverTypes + contextTypes
        )
        let fieldSymbol = sema.symbols.backingFieldSymbol(for: symbol)
            ?? symbol
        setterLocals[interner.intern("field")] = (
            finalPropertyType, fieldSymbol, true, true
        )
        let parameterName = setter.parameterName
            ?? interner.intern("value")
        let setterValueSymbol = SyntheticSymbolScheme
            .semaSetterValueSymbol(for: symbol)
        setterLocals[parameterName] = (
            finalPropertyType, setterValueSymbol, true, true
        )
        let setterType = inferFunctionBodyType(
            setter.body, ctx: setterContext.copying(
                lambdaLabelStack: [],
                lambdaReturnScopes: [],
                lambdaDepth: 0,
                enclosingFunctionReturnType: sema.types.unitType,
                enclosingFunctionSymbol: accessorSymbol,
                enclosingFunctionProhibitsExpressionBodyReturn: setter.body.isExpressionBody,
                returnTargetIsInitBlock: false,
                enclosingLambdaExprIDs: []
            ), locals: &setterLocals,
            expectedType: sema.types.unitType
        )
        driver.emitSubtypeConstraint(
            left: setterType, right: sema.types.unitType,
            range: setter.range, solver: solver,
            sema: sema, diagnostics: diagnostics,
            diagnosticCode: "KSWIFTK-SEMA-0469",
            failureMessage: "Return type mismatch."
        )
    }
}
