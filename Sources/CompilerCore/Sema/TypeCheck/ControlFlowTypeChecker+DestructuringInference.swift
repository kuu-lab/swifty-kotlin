import Foundation

extension ControlFlowTypeChecker {
    func inferDestructuringDeclExpr(
        _ id: ExprID,
        names: [InternedString?],
        isMutable: Bool,
        initializer: ExprID,
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID {
        let sema = ctx.sema
        let interner = ctx.interner

        let declAnnotationRecords = driver.helpers.localDeclarationAnnotationRecords(for: id, ctx: ctx)
        let declOptInMarkers = driver.helpers.optInMarkers(
            from: declAnnotationRecords,
            file: ctx.currentASTFile,
            ctx: ctx
        )
        var declCtx = ctx
        declCtx.inheritedOptInMarkers.formUnion(declOptInMarkers)

        let rhsType = driver.inferExpr(initializer, ctx: declCtx, locals: &locals)
        let layout = ctx.ast.arena.destructuringDeclLayout(for: id)
        let usesNameBasedDestructuring = layout.map { layout in
            layout.syntax == .parentheses
                && (sema.nameBasedDestructuringMode == .complete
                    || layout.properties.contains { $0 != nil }
                    || !layout.mutableFlags.isEmpty)
        } ?? false

        if !usesNameBasedDestructuring {
            diagnoseDuplicateDestructuringBindings(names, range: range, ctx: declCtx)
        }

        for (index, name) in names.enumerated() {
            let entryMutable = layout.flatMap { layout in
                layout.mutableFlags.indices.contains(index) ? layout.mutableFlags[index] : nil
            } ?? isMutable
            if usesNameBasedDestructuring {
                let propertyName = layout.flatMap { layout in
                    layout.properties.indices.contains(index) ? layout.properties[index] : nil
                } ?? name
                guard let propertyName else { continue }
                let property: (type: TypeID, binding: DestructuringPropertyBinding?)
                if rhsType == sema.types.errorType {
                    property = (sema.types.errorType, nil)
                } else {
                    property = inferNameBasedForDestructuringProperty(
                        propertyName,
                        loopExpr: id,
                        receiverType: rhsType,
                        range: range,
                        ctx: declCtx
                    )
                }
                if let name {
                    let symbol = sema.symbols.define(
                        kind: .local,
                        name: name,
                        fqName: [interner.intern("__destructuring_\(id.rawValue)"), name],
                        declSite: range,
                        visibility: .private,
                        flags: entryMutable ? [.mutable] : []
                    )
                    sema.symbols.setPropertyType(property.type, for: symbol)
                    locals[name] = (property.type, symbol, entryMutable, true)
                }
                if let binding = property.binding {
                    sema.bindings.bindDestructuringProperty(id, index: index, binding: binding)
                }
                continue
            }
            let componentIndex = index + 1
            let componentName = interner.intern("component\(componentIndex)")

            let allComponentMembers = driver.helpers.collectMemberFunctionCandidates(
                named: componentName,
                receiverType: rhsType,
                sema: sema,
                interner: interner
            )
            let memberVisibility = componentMemberVisibility(
                allComponentMembers, receiverType: rhsType, range: range, ctx: declCtx
            )
            let candidates = memberVisibility.visible.filter {
                ctx.cachedSymbol($0)?.flags.contains(.operatorFunction) == true
            }

            let componentType: TypeID
            if let candidate = candidates.first,
               let signature = sema.symbols.functionSignature(for: candidate)
            {
                componentType = specializeComponentReturnType(
                    signature.returnType,
                    receiverType: rhsType,
                    signature: signature,
                    sema: sema
                )
                sema.bindings.bindDestructuringComponentCallee(id, index: index, symbol: candidate)
            } else {
                let extensionCandidate = selectComponentOperatorExtension(
                    named: componentName,
                    receiverType: rhsType,
                    ctx: ctx,
                    allowUnscopedFallback: memberVisibility.invisible.isEmpty
                )
                if let candidate = extensionCandidate,
                   let signature = sema.symbols.functionSignature(for: candidate)
                {
                    componentType = specializeComponentReturnType(
                        signature.returnType,
                        receiverType: rhsType,
                        signature: signature,
                        sema: sema
                    )
                    sema.bindings.bindDestructuringComponentCallee(id, index: index, symbol: candidate)
                } else if memberVisibility.visible.contains(where: { driver.helpers.isNonOperatorConventionFunction($0, sema: sema) }) {
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0432",
                        "'operator' modifier is required on 'component\(componentIndex)' in '\(driver.helpers.conventionReceiverDisplayName(rhsType, sema: sema, interner: interner))'.",
                        range: range
                    )
                    componentType = sema.types.errorType
                } else if let invisible = memberVisibility.invisible.first {
                    driver.helpers.emitVisibilityError(
                        for: invisible, name: interner.resolve(componentName), range: range,
                        diagnostics: sema.diagnostics
                    )
                    componentType = sema.types.errorType
                } else {
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0086",
                        "Type does not have a 'component\(componentIndex)()' operator for destructuring.",
                        range: range
                    )
                    componentType = sema.types.errorType
                }
            }

            guard let name else {
                continue
            }

            let flags: SymbolFlags = entryMutable ? [.mutable] : []
            let symbol = sema.symbols.define(
                kind: .local,
                name: name,
                fqName: [
                    interner.intern("__destructuring_\(id.rawValue)"),
                    name,
                ],
                declSite: range,
                visibility: .private,
                flags: flags
            )
            sema.symbols.setPropertyType(componentType, for: symbol)
            locals[name] = (componentType, symbol, entryMutable, true)
        }

        sema.bindings.bindExprType(id, type: sema.types.unitType)
        return sema.types.unitType
    }

    func inferForDestructuringExpr(
        _ id: ExprID,
        names: [InternedString?],
        iterableExpr: ExprID,
        bodyExpr: ExprID,
        syntax: ForDestructuringSyntax,
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID {
        let sema = ctx.sema
        let interner = ctx.interner

        let iterableType = driver.inferExpr(iterableExpr, ctx: ctx, locals: &locals, expectedType: nil)
        invalidateNullableControlFlowAssignments(id, ctx: ctx, locals: &locals)
        let elementType = inferLoopElementType(
            exprID: id,
            iterableExpr: iterableExpr,
            iterableType: iterableType,
            range: range,
            locals: locals,
            ctx: ctx
        )
        let layout = ctx.ast.arena.destructuringDeclLayout(for: id)
        let usesNameBasedDestructuring = syntax == .parentheses
            && (sema.nameBasedDestructuringMode == .complete
                || layout?.properties.contains { $0 != nil } == true
                || layout?.mutableFlags.isEmpty == false)

        if !usesNameBasedDestructuring {
            diagnoseDuplicateDestructuringBindings(names, range: range, ctx: ctx)
        }

        var bodyLocals = locals

        func bindEntry(_ name: InternedString?, index: Int, componentType: TypeID, sourceName: String) {
            let declaredType = layout.flatMap { $0.entryTypeRefs[index] }.map {
                driver.helpers.resolveTypeRef(
                    $0, ast: ctx.ast, sema: sema, interner: interner,
                    scope: ctx.scope, diagnostics: sema.diagnostics, inferenceContext: ctx, usageRange: range
                )
            }
            if let declaredType, componentType != sema.types.errorType, declaredType != sema.types.errorType {
                let actual = sema.types.displayName(of: componentType, symbols: sema.symbols, interner: interner)
                let expected = sema.types.displayName(of: declaredType, symbols: sema.symbols, interner: interner)
                driver.emitSubtypeConstraint(
                    left: componentType, right: declaredType,
                    range: ctx.ast.arena.exprRange(iterableExpr) ?? range, solver: ConstraintSolver(),
                    sema: sema, diagnostics: sema.diagnostics,
                    diagnosticCode: "KSWIFTK-SEMA-0468",
                    failureMessage: "Initializer type mismatch: '\(sourceName)' returns '\(actual)', but '\(expected)' is expected."
                )
            }
            guard let name else { return }
            if let declaredType {
                sema.bindings.bindTypedForDestructuringEntry(id, index: index, component: componentType, declared: declaredType)
            }
            let symbol = sema.symbols.define(
                kind: .local,
                name: name,
                fqName: [interner.intern("__for_destructuring_\(id.rawValue)"), name],
                declSite: range,
                visibility: .private,
                flags: []
            )
            let localType = declaredType ?? componentType
            sema.symbols.setPropertyType(localType, for: symbol)
            bodyLocals[name] = (localType, symbol, false, true)
        }

        for (index, name) in names.enumerated() {
            if usesNameBasedDestructuring {
                guard let name else { continue }
                let propertyName = layout.flatMap {
                    $0.properties.indices.contains(index) ? $0.properties[index] : nil
                } ?? name
                let property: (type: TypeID, binding: DestructuringPropertyBinding?)
                if elementType == sema.types.errorType {
                    property = (sema.types.errorType, nil)
                } else {
                    property = inferNameBasedForDestructuringProperty(
                        propertyName,
                        loopExpr: id,
                        receiverType: elementType,
                        range: range,
                        ctx: ctx
                    )
                }
                bindEntry(name, index: index, componentType: property.type, sourceName: interner.resolve(propertyName))
                if let binding = property.binding {
                    sema.bindings.bindDestructuringProperty(id, index: index, binding: binding)
                }
                continue
            }

            let componentIndex = index + 1
            let componentName = interner.intern("component\(componentIndex)")

            let allComponentMembers = driver.helpers.collectMemberFunctionCandidates(
                named: componentName,
                receiverType: elementType,
                sema: sema,
                interner: interner
            )
            let memberVisibility = componentMemberVisibility(
                allComponentMembers, receiverType: elementType, range: range, ctx: ctx
            )
            let candidates = memberVisibility.visible.filter {
                ctx.cachedSymbol($0)?.flags.contains(.operatorFunction) == true
            }
            let extensionCandidate = selectComponentOperatorExtension(
                named: componentName,
                receiverType: elementType,
                ctx: ctx,
                allowUnscopedFallback: memberVisibility.invisible.isEmpty
            )

            let componentType: TypeID
            if elementType == sema.types.errorType {
                componentType = sema.types.errorType
            } else if let candidate = candidates.first ?? extensionCandidate,
               let signature = sema.symbols.functionSignature(for: candidate)
            {
                componentType = specializeComponentReturnType(
                    signature.returnType,
                    receiverType: elementType,
                    signature: signature,
                    sema: sema
                )
                sema.bindings.bindDestructuringComponentCallee(id, index: index, symbol: candidate)
            } else if memberVisibility.visible.contains(where: { driver.helpers.isNonOperatorConventionFunction($0, sema: sema) }) {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0432",
                    "'operator' modifier is required on 'component\(componentIndex)' in '\(driver.helpers.conventionReceiverDisplayName(elementType, sema: sema, interner: interner))'.",
                    range: range
                )
                componentType = sema.types.errorType
            } else if let invisible = memberVisibility.invisible.first {
                driver.helpers.emitVisibilityError(
                    for: invisible, name: interner.resolve(componentName), range: range,
                    diagnostics: sema.diagnostics
                )
                componentType = sema.types.errorType
            } else {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0087",
                    "Iterable element type does not have a 'component\(componentIndex)()' operator for destructuring.",
                    range: range
                )
                componentType = sema.types.errorType
            }

            bindEntry(name, index: index, componentType: componentType, sourceName: "component\(componentIndex)()")
        }

        var newLabelStack = ctx.loopLabelStack
        if let label = ctx.ast.arena.loopLabel(for: id) {
            newLabelStack.append(label)
        }
        let loopFlowScope = LoopControlFlowInferenceScope(label: ctx.ast.arena.loopLabel(for: id))
        var loopFlowScopes = ctx.loopFlowScopes
        loopFlowScopes.append(loopFlowScope)
        _ = driver.inferExpr(
            bodyExpr,
            ctx: ctx.copying(
                loopDepth: ctx.loopDepth + 1,
                loopLabelStack: newLabelStack,
                loopFlowScopes: loopFlowScopes
            ),
            locals: &bodyLocals,
            expectedType: nil,
            isStatementContext: true
        )
        sema.bindings.bindExprType(id, type: sema.types.unitType)
        return sema.types.unitType
    }

    /// A missing name is an ignored positional entry, not a binding. An
    /// escaped underscore is an ordinary interned name and can conflict.
    private func diagnoseDuplicateDestructuringBindings(
        _ names: [InternedString?],
        range: SourceRange,
        ctx: TypeInferenceContext
    ) {
        var seen: Set<InternedString> = []
        var reported: Set<InternedString> = []
        for name in names.compactMap({ $0 }) {
            if !seen.insert(name).inserted, reported.insert(name).inserted {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-DESTRUCTURING-REDECLARATION",
                    "Conflicting destructuring declarations: '\(ctx.interner.resolve(name))'.",
                    range: range
                )
            }
        }
    }

    private func inferNameBasedForDestructuringProperty(
        _ name: InternedString,
        loopExpr: ExprID,
        receiverType: TypeID,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> (type: TypeID, binding: DestructuringPropertyBinding?) {
        let sema = ctx.sema
        guard sema.types.nullability(of: receiverType) != .nullable else {
            sema.diagnostics.error(
                "KSWIFTK-SEMA-0026",
                "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                range: range
            )
            return (sema.types.errorType, nil)
        }
        if let member = driver.helpers.lookupMemberProperty(
            named: name,
            receiverType: receiverType,
            sema: sema
        ) {
            guard let symbol = sema.symbols.symbol(member.symbol),
                  ctx.visibilityChecker.isAccessible(
                      symbol,
                      fromFile: ctx.currentFileID,
                      enclosingClass: ctx.enclosingClassSymbol
                  )
            else {
                if let symbol = sema.symbols.symbol(member.symbol) {
                    driver.helpers.emitVisibilityError(
                        for: symbol,
                        name: ctx.interner.resolve(name),
                        range: range,
                        diagnostics: sema.diagnostics
                    )
                }
                return (sema.types.errorType, nil)
            }
            driver.helpers.checkDeprecation(
                for: member.symbol,
                sema: sema,
                interner: ctx.interner,
                range: range,
                diagnostics: sema.diagnostics
            )
            driver.helpers.checkOptIn(
                for: member.symbol,
                ctx: ctx,
                range: range,
                diagnostics: sema.diagnostics
            )
            return (
                member.type,
                DestructuringPropertyBinding(propertySymbol: member.symbol, type: member.type, getterCall: nil)
            )
        }

        var extensionBinding: (property: SymbolID, getterCall: CallBinding)?
        let errorsBeforeResolution = sema.diagnostics.errorCount
        let extensionType = driver.callChecker.resolveExtensionPropertyGetter(
            id: loopExpr,
            calleeName: name,
            range: range,
            receiverType: receiverType,
            expectedType: nil,
            ctx: ctx,
            bindCall: false,
            bindExpression: false,
            onResolved: { propertySymbol, getterCall in
                extensionBinding = (propertySymbol, getterCall)
            }
        )
        if let extensionType, let resolved = extensionBinding {
            return (
                extensionType,
                DestructuringPropertyBinding(
                    propertySymbol: resolved.property,
                    type: extensionType,
                    getterCall: resolved.getterCall
                )
            )
        }

        if sema.diagnostics.errorCount == errorsBeforeResolution {
            sema.diagnostics.error(
                "KSWIFTK-SEMA-0022",
                "Unresolved reference '\(ctx.interner.resolve(name))'.",
                range: range
            )
        }
        return (sema.types.errorType, nil)
    }

    static func isRangeExpression(_ exprID: ExprID, ast: ASTModule) -> Bool {
        guard let expr = ast.arena.expr(exprID) else { return false }
        switch expr {
        case let .binary(op, _, _, _):
            switch op {
            case .rangeTo, .rangeUntil, .downTo, .step:
                return true
            default:
                return false
            }
        default:
            return false
        }
    }

    /// Positional components are ordinary member calls on the destructured
    /// value (or loop element), including protected explicit-receiver rules.
    private func componentMemberVisibility(
        _ candidates: [SymbolID],
        receiverType: TypeID,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> (visible: [SymbolID], invisible: [SemanticSymbol]) {
        let sema = ctx.sema
        let receiverClass = driver.helpers.jvmProtectedReceiverClass(
            of: receiverType, types: sema.types, symbols: sema.symbols
        )
        var visible: [SymbolID] = []
        var invisible: [SemanticSymbol] = []
        for candidate in candidates {
            guard let symbol = ctx.cachedSymbol(candidate) else { continue }
            if ctx.visibilityChecker.isAccessible(
                symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol,
                usageRange: range, receiverClass: receiverClass, receiverIsExplicit: true
            ) {
                visible.append(candidate)
            } else {
                invisible.append(symbol)
            }
        }
        return (visible, invisible)
    }

    private func selectComponentOperatorExtension(
        named componentName: InternedString,
        receiverType: TypeID,
        ctx: TypeInferenceContext,
        allowUnscopedFallback: Bool
    ) -> SymbolID? {
        let sema = ctx.sema
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)

        let facts: (SymbolID) -> LeanParser.ComponentExtensionFacts = { candidate in
            let symbol = ctx.cachedSymbol(candidate)
            let isFunction = symbol?.kind == .function
            let isOperator = symbol?.flags.contains(.operatorFunction) == true
            let receiverMatches: Bool
            if isFunction, isOperator,
               let declaredReceiver = sema.symbols.functionSignature(for: candidate)?.receiverType
            {
                receiverMatches = self.driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: nonNullReceiver,
                    declaredReceiver: declaredReceiver,
                    sema: sema
                )
            } else {
                receiverMatches = false
            }
            return (isFunction, isOperator, receiverMatches)
        }
        // Use the ordinary applicable-value scope tower. It promotes
        // explicit imports over same-package declarations and walks outward
        // only when the nearer tier has no applicable visible candidate.
        // A physical scope-chain merge would lose that import ordering.
        let scoped = ctx.valueScopeLookup(componentName, matching: { candidate in
            let candidateFacts = facts(candidate)
            guard candidateFacts.isFunction, candidateFacts.isOperator, candidateFacts.receiverMatches,
                  let symbol = ctx.cachedSymbol(candidate),
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
            else { return false }
            return ctx.visibilityChecker.isAccessible(
                symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
            )
        }).matches
        if let lexical = LeanParser.selectComponentOperatorExtension(
            scoped: scoped, fallback: { [] }, facts: facts
        ) {
            return lexical
        }
        guard allowUnscopedFallback else { return nil }
        return LeanParser.selectComponentOperatorExtension(
            scoped: [],
            fallback: { self.componentOperatorBootstrapCandidates(named: componentName, ctx: ctx) },
            facts: facts
        )
    }

    /// Package/default-import scopes intentionally omit runtime-only
    /// synthetic operator extensions. Preserve their legacy bootstrap
    /// recovery, including runtime stubs imported from a stdlib artifact,
    /// but never bypass lexical imports for a real declaration.
    private func componentOperatorBootstrapCandidates(
        named componentName: InternedString,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let symbols = ctx.sema.symbols
        let stubs = symbols.lookupByShortName(componentName).filter { candidate in
            symbols.isSyntheticStubSymbol(candidate)
                && (!symbols.isSourceBackedSymbol(candidate) || symbols.isImportedStdlibSymbol(candidate))
        }
        return ctx.filterByVisibility(stubs).visible
    }

    private func effectiveUpperBound(for symbol: SymbolID, sema: SemaModule) -> TypeID {
        let bounds = sema.symbols.typeParameterUpperBounds(for: symbol)
        if bounds.isEmpty { return sema.types.nullableAnyType }
        if bounds.count == 1 { return bounds[0] }
        return sema.types.make(.intersection(bounds))
    }

    private func specializeComponentReturnType(
        _ rawReturn: TypeID,
        receiverType: TypeID,
        signature: FunctionSignature,
        sema: SemaModule
    ) -> TypeID {
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        guard case let .classType(classType) = sema.types.kind(of: nonNullReceiver),
              !classType.args.isEmpty,
              !signature.typeParameterSymbols.isEmpty
        else {
            return rawReturn
        }

        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)

        // A bare type-parameter type argument (e.g. the `K` in `Map.Entry<K, V>`)
        // names the symbol the return type is actually parameterized over. This is
        // the receiver class's own nominal K/V when componentN is declared as a
        // genuine member reusing those symbols (the historical synthetic Map.Entry
        // stubs), but is a distinct, freshly-declared K/V when componentN is a
        // standalone generic extension such as the bundled
        // `operator fun <K, V> Map.Entry<K, V>.component1(): K`. Reading the symbol
        // straight out of the declared receiver's own type argument — rather than
        // assuming it matches the receiver class's nominal parameters — keeps both
        // shapes working.
        func typeParamSymbol(in arg: TypeArg) -> SymbolID? {
            let typeID: TypeID
            switch arg {
            case let .invariant(t): typeID = t
            case let .out(t): typeID = t
            case let .in(t): typeID = t
            case .star: return nil
            }
            guard case let .typeParam(typeParam) = sema.types.kind(of: typeID) else { return nil }
            return typeParam.symbol
        }

        let declaredReceiver: (args: [TypeArg], paramSymbols: [SymbolID?])? = {
            guard let receiverType = signature.receiverType,
                  case let .classType(receiverClassType) = sema.types.kind(of: sema.types.makeNonNullable(receiverType))
            else {
                return nil
            }
            let liftedArgs = sema.types.liftedNominalSupertypeArgs(
                from: classType.classSymbol,
                childArgs: classType.args,
                to: receiverClassType.classSymbol
            ) ?? classType.args
            return (liftedArgs, receiverClassType.args.map(typeParamSymbol))
        }()
        let receiverArgs = declaredReceiver?.args ?? classType.args
        let declaredParamSymbols = declaredReceiver?.paramSymbols ?? []
        let classOwnParamSymbols = sema.types.nominalTypeParameterSymbols(for: classType.classSymbol)

        var substitution: [TypeVarID: TypeID] = [:]
        for (index, arg) in receiverArgs.enumerated() {
            let tpSymbol: SymbolID
            if index < declaredParamSymbols.count,
               let symbol = declaredParamSymbols[index],
               typeVarBySymbol[symbol] != nil
            {
                tpSymbol = symbol
            } else if index < classOwnParamSymbols.count,
                      typeVarBySymbol[classOwnParamSymbols[index]] != nil
            {
                tpSymbol = classOwnParamSymbols[index]
            } else if index < signature.classTypeParameterCount,
                      index < signature.typeParameterSymbols.count
            {
                tpSymbol = signature.typeParameterSymbols[index]
            } else {
                continue
            }
            guard let typeVar = typeVarBySymbol[tpSymbol] else { continue }
            switch arg {
            case let .invariant(t): substitution[typeVar] = t
            case let .out(t):       substitution[typeVar] = t
            case .in:               substitution[typeVar] = effectiveUpperBound(for: tpSymbol, sema: sema)
            case .star:             substitution[typeVar] = effectiveUpperBound(for: tpSymbol, sema: sema)
            }
        }

        guard !substitution.isEmpty else { return rawReturn }
        return sema.types.substituteTypeParameters(
            in: rawReturn,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }
}
