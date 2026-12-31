// swiftlint:disable file_length

import RuntimeABI

extension CallLowerer {
    func memberExtensionOwnerSymbol(for callee: SymbolID, sema: SemaModule) -> SymbolID? {
        sema.symbols.memberExtensionOwnerSymbol(for: callee)
    }

    func contextArgumentValue(
        matching requestedType: TypeID,
        callExprID: ExprID?,
        signature: FunctionSignature? = nil,
        callBinding: CallBinding? = nil,
        preferredReceiverSymbol: SymbolID? = nil,
        receiverTypeHint: TypeID? = nil,
        ownerSymbolHint: SymbolID? = nil,
        sema: SemaModule,
        arena: KIRArena
    ) -> KIRExprID? {
        var resolvedType = requestedType
        if let signature {
            let typeVariables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            var substitution: [TypeVarID: TypeID] = [:]
            if let callBinding {
                for (symbol, argument) in zip(signature.typeParameterSymbols, callBinding.substitutedTypeArguments) {
                    if let variable = typeVariables[symbol] {
                        substitution[variable] = argument
                    }
                }
            }
            // Member-property reads bind the property identifier rather than a
            // call binding, so no `substitutedTypeArguments` reach lowering.
            // Recover the owner-class type arguments from the actual receiver
            // value (e.g. `A<String>` supplies `X -> String` for `A<X>.p`).
            if signature.classTypeParameterCount > 0,
               let receiverTypeHint,
               let ownerSymbol = ownerSymbolHint
                   ?? signature.receiverType.flatMap({ receiverType in
                       guard case let .classType(receiverClass) = sema.types.kind(
                           of: sema.types.makeNonNullable(receiverType)
                       ) else { return nil }
                       return receiverClass.classSymbol
                   }),
               case let .classType(hintClass) = sema.types.kind(
                   of: sema.types.makeNonNullable(receiverTypeHint)
               ),
               let ownerArgs = sema.types.liftedNominalSupertypeArgs(
                   from: hintClass, to: ownerSymbol
               )
            {
                for (index, paramSymbol) in signature.typeParameterSymbols
                    .prefix(signature.classTypeParameterCount)
                    .enumerated()
                {
                    guard index < ownerArgs.count,
                          let variable = typeVariables[paramSymbol],
                          substitution[variable] == nil
                    else { continue }
                    switch ownerArgs[index] {
                    case let .invariant(type), let .in(type), let .out(type):
                        substitution[variable] = type
                    case .star:
                        break
                    }
                }
            }
            resolvedType = sema.types.substituteTypeParameters(
                in: requestedType,
                substitution: substitution,
                typeVarBySymbol: typeVariables
            )
        }
        if let preferredReceiverSymbol,
           let value = driver.ctx.localValue(for: preferredReceiverSymbol)
        {
            return value
        }
        if let value = driver.ctx.contextReceiverValue(matching: resolvedType, sema: sema) {
            return value
        }

        let markedReceiver = callExprID.flatMap { sema.bindings.implicitReceiverOuterReceiver(for: $0) }
            .flatMap { driver.ctx.localValue(for: $0) }
            ?? callExprID.flatMap { sema.bindings.implicitExtensionReceiver(for: $0) }
                .flatMap { driver.ctx.localValue(for: $0) }
        let candidates = [markedReceiver, driver.ctx.activeImplicitReceiverExprID()].compactMap { $0 }
        let target = sema.types.makeNonNullable(resolvedType)
        return candidates.first { candidate in
            guard let candidateType = arena.exprType(candidate) else { return false }
            return sema.types.isSubtype(sema.types.makeNonNullable(candidateType), target)
        }
    }

    func contextArgumentValues(
        for signature: FunctionSignature,
        callExprID: ExprID?,
        callBinding: CallBinding?,
        sourceArgumentIDs: [KIRExprID] = [],
        receiverTypeHint: TypeID? = nil,
        ownerSymbolHint: SymbolID? = nil,
        sema: SemaModule,
        arena: KIRArena
    ) -> [KIRExprID] {
        signature.contextParameterTypes.enumerated().compactMap { index, type in
            if let explicitArgumentIndex = callBinding?.contextParameterArgumentMapping.first(where: {
                $0.value == index
            })?.key,
               sourceArgumentIDs.indices.contains(explicitArgumentIndex)
            {
                return sourceArgumentIDs[explicitArgumentIndex]
            }
            let receiverSymbol: SymbolID? = if let receiverSymbols = callBinding?.contextParameterReceiverSymbols,
                                               receiverSymbols.indices.contains(index)
            {
                receiverSymbols[index]
            } else {
                nil
            }
            return contextArgumentValue(
                matching: type,
                callExprID: callExprID,
                signature: signature,
                callBinding: callBinding,
                preferredReceiverSymbol: receiverSymbol,
                receiverTypeHint: receiverTypeHint,
                ownerSymbolHint: ownerSymbolHint,
                sema: sema,
                arena: arena
            )
        }
    }

    func memberExtensionDispatchReceiver(
        for callee: SymbolID,
        callExprID: ExprID?,
        dispatchReceiverSymbol: SymbolID? = nil,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let owner = memberExtensionOwnerSymbol(for: callee, sema: sema),
              let ownerInfo = sema.symbols.symbol(owner)
        else { return nil }
        func resolveToOwner(_ exprID: KIRExprID?) -> KIRExprID? {
            exprID.flatMap {
                resolveOuterChainValue(
                    from: $0,
                    to: owner,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
            }
        }
        let boundDispatchReceiverSymbol = dispatchReceiverSymbol ?? callExprID.flatMap { expression in
            (sema.bindings.extensionPropertyGetterCalls[expression] ?? sema.bindings.callBindings[expression])?
                .dispatchReceiverSymbol
        }
        if let selectedSymbol = boundDispatchReceiverSymbol,
           sema.symbols.symbol(selectedSymbol)?.kind == .object
        {
            driver.emitObjectLazyInitGuardIfNeeded(
                objectSymbol: selectedSymbol,
                arena: arena,
                sema: sema,
                interner: interner,
                instructions: &instructions
            )
            let selectedType = sema.types.make(.classType(ClassType(
                classSymbol: selectedSymbol,
                args: [],
                nullability: .nonNull
            )))
            let selected = arena.appendExpr(.symbolRef(selectedSymbol), type: selectedType)
            instructions.append(.constValue(result: selected, value: .symbolRef(selectedSymbol)))
            if let resolved = resolveToOwner(selected) {
                return resolved
            }
        }
        if let selected = boundDispatchReceiverSymbol.flatMap({ driver.ctx.localValue(for: $0) }),
           let resolved = resolveToOwner(selected)
        {
            return resolved
        }
        if let marked = callExprID
            .flatMap({ sema.bindings.implicitReceiverOuterReceiver(for: $0) })
            .flatMap({ driver.ctx.localValue(for: $0) }),
           let resolved = resolveToOwner(marked)
        {
            return resolved
        }
        if let direct = driver.ctx.capturedOuterReceiverExprID(for: owner) {
            return direct
        }
        if let reachingOwner = driver.ctx.capturedOuterReceiverOwner(reaching: owner, sema: sema),
           let resolved = resolveToOwner(driver.ctx.capturedOuterReceiverExprID(for: reachingOwner))
        {
            return resolved
        }
        if let receiver = resolveToOwner(driver.ctx.qualifiedThisReceiverExprID(for: ownerInfo.name))
            ?? resolveToOwner(driver.ctx.activeImplicitReceiverExprID())
        {
            return receiver
        }
        if ownerInfo.kind == .object {
            driver.emitObjectLazyInitGuardIfNeeded(
                objectSymbol: owner, arena: arena, sema: sema, interner: interner, instructions: &instructions
            )
            let ownerType = sema.types.make(.classType(ClassType(
                classSymbol: owner, args: [], nullability: .nonNull
            )))
            let receiver = arena.appendExpr(.symbolRef(owner), type: ownerType)
            instructions.append(.constValue(result: receiver, value: .symbolRef(owner)))
            return receiver
        }
        if boundDispatchReceiverSymbol == nil,
           callExprID.flatMap({ sema.bindings.implicitExtensionReceiver(for: $0) }) == nil,
           callExprID.flatMap({ sema.bindings.implicitReceiverOuterReceiver(for: $0) }) == nil,
           let declaredReceiver = sema.symbols.functionSignature(for: callee)?.receiverType,
           let activeReceiver = driver.ctx.activeImplicitReceiverExprID()
        {
            let ownerType = sema.types.make(.classType(ClassType(
                classSymbol: owner, args: [], nullability: .nonNull
            )))
            if sema.types.isSubtype(
                sema.types.makeNonNullable(declaredReceiver),
                ownerType
            ) {
                return activeReceiver
            }
        }
        return nil
    }

    func propertyAccessorArguments(
        for accessor: SymbolID,
        arguments: [KIRExprID],
        callExprID: ExprID?,
        bindingOverride: CallBinding? = nil,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> [KIRExprID] {
        var result = arguments
        let binding = bindingOverride ?? callExprID.flatMap {
            sema.bindings.extensionPropertyGetterCalls[$0] ?? sema.bindings.callBindings[$0]
        }
        if let receiver = memberExtensionDispatchReceiver(
            for: accessor, callExprID: callExprID,
            dispatchReceiverSymbol: binding?.dispatchReceiverSymbol,
            sema: sema, arena: arena,
            interner: interner, instructions: &instructions
        ) { result.insert(receiver, at: 0) }
        if let signature = sema.symbols.functionSignature(for: accessor),
           !signature.contextParameterTypes.isEmpty
        {
            let ownerSymbol = memberExtensionOwnerSymbol(for: accessor, sema: sema)
            let receiverCount = (signature.receiverType == nil ? 0 : 1)
                + (ownerSymbol == nil ? 0 : 1)
            let receiverTypeHint = receiverCount > 0 && result.count >= receiverCount
                ? arena.exprType(result[receiverCount - 1])
                : nil
            let ownerReceiverTypeHint = ownerSymbol == nil
                ? receiverTypeHint
                : result.first.flatMap { arena.exprType($0) }
            let contextArguments = contextArgumentValues(
                for: signature, callExprID: callExprID, callBinding: binding,
                receiverTypeHint: ownerReceiverTypeHint,
                ownerSymbolHint: ownerSymbol,
                sema: sema, arena: arena
            )
            result.insert(contentsOf: contextArguments, at: min(receiverCount, result.count))
        }
        appendReifiedTypeTokens(chosenCallee: accessor, callBinding: binding, sema: sema,
                                       interner: interner, arena: arena, instructions: &instructions, arguments: &result)
        return result
    }

    // This ABI adapter implements the standard floating range coercion
    // overload. A real lexical overload owns its own arguments and result.
    func shouldLowerFloatingRangeCoercion(
        chosenCallee: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let chosenCallee,
              sema.symbols.isSourceBackedSymbol(chosenCallee),
              !sema.symbols.isSyntheticStubSymbol(chosenCallee)
        else { return true }
        let names = KnownCompilerNames(interner: interner)
        return sema.symbols.symbol(chosenCallee)?.fqName == names.kotlinRangesPackage + [names.coerceIn]
    }

    func sequenceBuilderRuntimeCalleeName(
        chosenCallee: SymbolID?,
        calleeName: InternedString,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let knownNames = KnownCompilerNames(interner: interner)
        guard let chosenCallee,
              let symbol = sema.symbols.symbol(chosenCallee),
              symbol.fqName.count == 4,
              symbol.fqName[0] == knownNames.kotlin,
              symbol.fqName[1] == knownNames.sequences,
              symbol.fqName[2] == knownNames.sequenceScope
        else {
            return nil
        }

        switch calleeName {
        case knownNames.yield:
            return interner.intern("__kk_sequence_builder_yield")
        case knownNames.yieldAll:
            return interner.intern("__kk_sequence_builder_yieldAll_checked")
        default:
            return nil
        }
    }

    func isFoldableConstProperty(
        _ symbol: SymbolID,
        sema: SemaModule,
        propertyConstantInitializers: [SymbolID: KIRExprKind]
    ) -> Bool {
        guard let symInfo = sema.symbols.symbol(symbol),
              symInfo.flags.contains(.constValue)
        else {
            return false
        }
        return propertyConstantInitializers[symbol] != nil
            || sema.symbols.constValueExprKind(for: symbol) != nil
    }

    func tryFoldConstMemberProperty(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        args: [CallArgument],
        requireNonNullableReceiver: Bool,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.isEmpty else { return nil }
        let callBinding = sema.bindings.callBindings[exprID]
        guard let chosen = callBinding?.chosenCallee,
              isFoldableConstProperty(
                  chosen, sema: sema, propertyConstantInitializers: propertyConstantInitializers
              )
        else {
            return nil
        }
        let constant = propertyConstantInitializers[chosen] ?? sema.symbols.constValueExprKind(for: chosen)
        guard let constant else { return nil }
        if requireNonNullableReceiver {
            guard let receiverType = sema.bindings.exprTypes[receiverExpr],
                  receiverType == sema.types.makeNonNullable(receiverType)
            else {
                return nil
            }
        }
        let boundType = sema.bindings.exprTypes[exprID]
        lowerConstMemberReceiverIfNeeded(
            exprID: exprID,
            receiverExpr: receiverExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let id = arena.appendExpr(constant, type: boundType ?? sema.types.anyType)
        instructions.append(.constValue(result: id, value: constant))
        return id
    }

    func shouldLowerPrimitiveInv(
        receiverExpr: ExprID,
        sema: SemaModule,
        nullableReceiverAllowed: Bool
    ) -> Bool {
        var receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        if nullableReceiverAllowed {
            receiverType = sema.types.makeNonNullable(receiverType)
        }
        guard case let .primitive(primitive, .nonNull) = sema.types.kind(of: receiverType) else { return false }
        switch primitive {
        case .int, .long, .uint, .ulong, .ubyte, .ushort, .byte, .short: return true
        default: return false
        }
    }

    func isNumericPrimitiveOperand(_ exprID: ExprID, sema: SemaModule) -> Bool {
        let type = sema.types.makeNonNullable(sema.bindings.exprTypes[exprID] ?? sema.types.anyType)
        if case .primitive = sema.types.kind(of: type) {
            return true
        }
        return false
    }

    func appendReceiverToMemberArguments(
        _ loweredReceiverID: KIRExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        chosenCallee: SymbolID?,
        prependReceiverForUnresolvedCollectionCall: Bool,
        sourceArgumentCount: Int? = nil,
        sema: SemaModule,
        interner: StringInterner,
        arguments: inout [KIRExprID]
    ) {
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        let calleeText = interner.resolve(calleeName)
        let needsReceiver: Bool = {
            if sema.bindings.isRangeExpr(receiverExpr) {
                let rangeMembers: Set<String> = [
                    "first", "last", "endExclusive", "step", "contains", "isEmpty", "sum", "count",
                    "toList", "forEach", "map", "mapIndexed", "mapNotNull",
                    "filter", "filterIndexed", "filterNot", "reduce", "reduceIndexed",
                    "fold", "foldIndexed", "find", "findLast", "firstOrNull",
                    "lastOrNull", "any", "all", "none", "chunked", "windowed",
                    "reversed",
                    "take", "drop", "average", "sorted",
                    "random",
                ]
                if rangeMembers.contains(calleeText) {
                    return true
                }
            }
            if let chosenCallee {
                return sema.symbols.functionSignature(for: chosenCallee)?.receiverType != nil
            }
            if unresolvedAnyMemberLinkName(
                memberName: calleeName,
                receiverType: receiverType,
                argumentCount: arguments.count,
                sema: sema,
                interner: interner
            ) != nil {
                return true
            }
            guard prependReceiverForUnresolvedCollectionCall else {
                return false
            }
            if sequenceMemberCompatibilityCallee(
                memberName: calleeName, receiverExpr: receiverExpr, receiverType: receiverType,
                sourceArgumentCount: sourceArgumentCount ?? arguments.count, sema: sema, interner: interner
            ) != nil {
                return true
            }
            if Self.unresolvedCollectionMemberNames.contains(calleeText) {
                return true
            }
            if calleeText == "length" {
                return true
            }
            if calleeText == "name" || calleeText == "ordinal",
               let (_, classSym) = resolveClassTypeSymbol(receiverType, sema: sema),
               classSym.kind == .enumClass
            {
                return true
            }
            let receiverClassifier = ReceiverClassifier(sema: sema, interner: interner)
            let isCoroutineHandleReceiver = receiverClassifier.isCoroutineHandleReceiverType(receiverType)
            if isCoroutineHandleReceiver,
               Self.unresolvedCoroutineHandleMemberNames.contains(calleeText)
            {
                return true
            }
            let isChannelReceiver = receiverClassifier.isChannelReceiverType(receiverType)
            if isChannelReceiver,
               Self.unresolvedChannelMemberNames.contains(calleeText)
            {
                return true
            }
            if Self.unresolvedFlowMemberNames.contains(calleeText),
               isFlowReceiverType(receiverType, sema: sema, interner: interner)
            {
                return true
            }
            return false
        }()
        if needsReceiver {
            arguments.insert(loweredReceiverID, at: 0)
        }
    }

    func tryEmitEnumEntryDispatchCall(
        hasOmittedDefaultArguments: Bool,
        isSuperCall: Bool,
        chosenCallee: SymbolID?,
        receiver: MemberCallReceiver,
        result: KIRExprID,
        sema: SemaModule,
        interner: StringInterner,
        arguments: [KIRExprID],
        instructions: inout [KIRInstruction]
    ) -> Bool {
        // BUG-A: `chosenCallee` may name a *shared* base (`kotlin.Enum.toString`,
        // or any interface member) that more than one enum class in this
        // compilation registers entry-body dispatch for. A single
        // base-symbol-keyed reverse lookup (`SymbolID -> dispatch helper`)
        // would have the second such enum processed silently overwrite the
        // first's registration. Resolve the helper directly under the
        // *receiver's own* enum class fqName instead (deterministic from
        // `chosenCallee`'s mangled name, same as `enumToStringOverrideHelper`),
        // so `firstEnum.X.toString()` and `secondEnum.Y.toString()` never
        if !hasOmittedDefaultArguments,
           !isSuperCall,
           let chosenCallee,
           let chosenCalleeInfo = sema.symbols.symbol(chosenCallee),
           let receiverType = receiver.type(in: sema),
           let (_, receiverClassSymbol) = resolveClassTypeSymbol(
               sema.types.makeNonNullable(receiverType), sema: sema
           ),
           receiverClassSymbol.kind == .enumClass,
           let dispatchSymbol = {
               let helperName = NameMangler.enumEntryDispatchHelperName(for: chosenCalleeInfo, interner: interner)
               return sema.symbols.lookupAll(fqName: receiverClassSymbol.fqName + [helperName]).first { id in
                   sema.symbols.symbol(id).map { $0.kind == .function } ?? false
               }
           }(),
           let dispatchInfo = sema.symbols.symbol(dispatchSymbol),
           let dispatchSignature = sema.symbols.functionSignature(for: dispatchSymbol),
           dispatchSignature.typeParameterSymbols.isEmpty,
           dispatchSignature.reifiedTypeParameterIndices.isEmpty,
           !dispatchSignature.isSuspend,
           arguments.first == receiver.loweredID
        {
            instructions.append(.call(symbol: dispatchSymbol, callee: dispatchInfo.name, arguments: arguments, result: result, canThrow: false))
            return true
        }
        return false
    }

    private func emitScopeHandleIfAvailable(
        _ scope: @autoclosure () -> KIRExprID,
        sema: SemaModule, arena: KIRArena, interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let handleSymbol = sema.symbols.lookupAll(fqName: ["kotlinx", "coroutines", "__kkScopeHandle"].map { interner.intern($0) }).first(where: {
            sema.symbols.symbol($0)?.kind == .function
        }),
              let handleInfo = sema.symbols.symbol(handleSymbol)
        else { return nil }
        let scopeHandle = arena.appendTemporary(type: sema.types.anyType)
        instructions.append(.call(
            symbol: handleSymbol, callee: handleInfo.name, arguments: [scope()],
            result: scopeHandle, canThrow: true
        ))
        return scopeHandle
    }

    func emitMemberCallInstruction(
        normalized: NormalizedCallResult,
        callBinding: CallBinding?,
        chosenCallee: SymbolID?,
        calleeName: InternedString,
        receiver: MemberCallReceiver,
        result: KIRExprID,
        isSuperCall: Bool,
        qualifiedSuperType: SymbolID?,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction],
        arguments: [KIRExprID],
        sourceArgumentIDs: [KIRExprID] = [],
        sourceArgExprs: [ExprID] = [],
        sourceArgLabels: [InternedString?] = [],
        callExprID: ExprID? = nil,
        ast: ASTModule? = nil,
        unboundCompatibilityCallee: InternedString? = nil,
        bootstrapRangeWindowedPlan: BootstrapListWindowChunkArguments? = nil
    ) {
        let knownNames = KnownCompilerNames(interner: interner)
        // An explicit range extremum is a throwing operation, even when
        // Sema left it unbound or selected the similarly named property.
        // Progression functions retain their Kotlin body and exception text.
        // A genuine selected user/project member is not a numeric range
        // operation merely because its receiver has a canonical spelling.
        if sourceArgExprs.isEmpty,
           calleeName == knownNames.first || calleeName == knownNames.last,
           let callExprID, ast?.arena.isExplicitCall(callExprID) == true,
           chosenCallee.map({ callee in
               guard let symbol = sema.symbols.symbol(callee) else { return false }
               return symbol.fqName.starts(with: knownNames.kotlinRangesPackageFQName)
           }) ?? true,
           let kind = MemberRuntimeDispatch.rangeReceiverKind(
               receiverExpr: receiver.expr, receiverType: receiver.type(in: sema) ?? sema.types.anyType,
               sema: sema, interner: interner
           ),
           !kind.isProgression,
           !isUserOwnedNominalVirtualMember(
               callee: chosenCallee, receiverType: receiver.type(in: sema),
               sema: sema, sourceManager: driver.ctx.sourceManager
           )
        {
            let runtime = MemberRuntimeDispatch.rangeFirstLastOrThrowLinkName(
                kind: kind, wantLast: calleeName == knownNames.last
            )
            instructions.append(.call(
                callee: interner.intern(runtime),
                arguments: [receiver.loweredID], result: result, canThrow: true
            ))
            return
        }
        var finalArguments = arguments
        let memberExtensionDispatchReceiver = chosenCallee.flatMap {
            self.memberExtensionDispatchReceiver(
                for: $0,
                callExprID: callExprID,
                dispatchReceiverSymbol: callBinding?.dispatchReceiverSymbol,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
        }
        if let memberExtensionDispatchReceiver {
            finalArguments.insert(memberExtensionDispatchReceiver, at: 0)
        }
        if let chosenCallee,
           let signature = sema.symbols.functionSignature(for: chosenCallee),
           !signature.contextParameterTypes.isEmpty
        {
            let contextArguments = contextArgumentValues(
                for: signature, callExprID: callExprID, callBinding: callBinding,
                sourceArgumentIDs: sourceArgumentIDs,
                sema: sema, arena: arena
            )
            let receiverCount = (signature.receiverType == nil ? 0 : 1)
                + (memberExtensionDispatchReceiver == nil ? 0 : 1)
            finalArguments.insert(contentsOf: contextArguments, at: min(receiverCount, finalArguments.count))
        }
        if let chosenCallee,
           let localValue = driver.ctx.localValue(for: chosenCallee),
           let callable = driver.ctx.callableValueInfo(for: localValue)
        {
            finalArguments.insert(contentsOf: callable.captureArguments, at: 0)
        }
        if let chosenCallee,
           let scopeBuilderLink = sema.symbols.externalLinkName(for: chosenCallee),
           (scopeBuilderLink == "kk_coroutine_scope_async" || scopeBuilderLink == "__kk_coroutine_scope_launch_context"),
           finalArguments.count == 4
        {
            for parameterIndex in 0 ..< 2 where normalized.defaultMask & (1 << parameterIndex) != 0 {
                let zero = arena.appendExpr(.intLiteral(0), type: sema.types.intType)
                instructions.append(.constValue(result: zero, value: .intLiteral(0)))
                finalArguments[parameterIndex + 1] = zero
            }
            if let scopeHandle = emitScopeHandleIfAvailable(
                finalArguments[0], sema: sema, arena: arena, interner: interner,
                instructions: &instructions
            ) {
                finalArguments[0] = scopeHandle
            }
            finalArguments.append(contentsOf: driver.ctx.callableValueInfo(for: finalArguments[3])?.captureArguments ?? [])
            instructions.append(.call(
                symbol: chosenCallee, callee: interner.intern(scopeBuilderLink),
                arguments: finalArguments, result: result,
                canThrow: false
            ))
            return
        }
        if tryEmitEnumHashCodeCall(
            chosenCallee: chosenCallee,
            receiver: receiver,
            arguments: finalArguments,
            result: result,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            return
        }
        if tryEmitEnumEntryDispatchCall(
            hasOmittedDefaultArguments: normalized.hasOmittedDefaultArguments,
            isSuperCall: isSuperCall,
            chosenCallee: chosenCallee,
            receiver: receiver,
            result: result,
            sema: sema,
            interner: interner,
            arguments: finalArguments,
            instructions: &instructions
        ) {
            return
        }
        if !isSuperCall, finalArguments.count == 1,
           finalArguments.first == receiver.loweredID, sourceArgExprs.isEmpty,
           let receiverType = receiver.type(in: sema),
           shouldUseCheckedCharSequenceToString(
               chosenCallee, receiverType: receiverType, sema: sema, interner: interner
           ) {
            let converted = emitAnyToStringWithNullGuard(
                valueID: receiver.loweredID, valueType: receiverType, sema: sema,
                arena: arena, interner: interner, instructions: &instructions
            )
            instructions.append(.copy(from: converted, to: result))
            return
        }
        if !isSuperCall, finalArguments.first == receiver.loweredID,
           emitAnyMemberCall(
               chosenCallee: chosenCallee,
               calleeName: calleeName,
               receiver: receiver,
               result: result,
               arguments: finalArguments,
               sourceArgExprs: sourceArgExprs,
               sema: sema,
               arena: arena,
               interner: interner,
               instructions: &instructions
           )
        {
            return
        }
        // Enum values are raw ordinals while they remain statically enum-typed.
        // Enum.equals(Any?) is an Any-boundary call, so box the receiver with
        // its nominal class ID before reaching the shared Any bridge. Without
        // this, Direction.NORTH.equals(Color.RED) compares two bare ordinals
        // and incorrectly reports equality for matching entry positions.
        if finalArguments.first == receiver.loweredID,
           let chosenCallee,
           sema.symbols.externalLinkName(for: chosenCallee) == "kk_any_member_equals",
           let receiverType = receiver.type(in: sema),
           let (receiverClassType, receiverClassSymbol) = resolveClassTypeSymbol(receiverType, sema: sema),
           receiverClassType.nullability == .nonNull,
           receiverClassSymbol.kind == .enumClass,
           !receiverClassSymbol.flags.contains(.synthetic)
        {
            let boxedReceiver = arena.appendTemporary(type: sema.types.anyType)
            emitEnumOrdinalBoxCall(
                ordinal: receiver.loweredID,
                classSymbol: receiverClassType.classSymbol,
                result: boxedReceiver,
                types: sema.types,
                symbols: sema.symbols,
                interner: interner,
                arena: arena,
                sema: sema,
                into: &instructions
            )
            finalArguments[0] = boxedReceiver
        }
        let hasHOFLambdaArg = sourceArgExprs.contains { sema.bindings.isCollectionHOFLambdaExpr($0) }
        // Must run before the "$default" stub dispatch below (which returns
        // early): the stub forwards its own `transform`-shaped parameter
        // straight to the real source-backed function (e.g.
        // `Sequence.windowed(size, step = 1, partialWindows = false,
        // transform)`), which expects the normal wrapped function-value
        // convention. Without materializing here, a call like
        // `windowed(3) { it.sum() + bonus }` (defaults skipped, so this path
        // is taken) forwarded the lambda as a bare, unwrapped symbol
        // reference -- fine for a non-capturing lambda (closureRaw is unused
        // either way), but silently dropping any captured values (`bonus`)
        // for one that does capture, since nothing ever threaded the actual
        // closure environment through.
        // Member-extension calls carry TWO leading receiver slots here --
        // [dispatch, extension, ...valueArgs] once the dispatch receiver was
        // inserted above -- while the callee signature counts only the
        // extension receiver. Without the override, value-parameter index 0
        // (e.g. a `suspend (E) -> R` block) would be matched against the
        // extension receiver slot, so its function value silently stayed a
        // raw `symbolRef` and crossed the kklib boundary with an ABI the
        // callee's kk_suspend_function_invoke cannot drive (aggregate
        // params, KUU-962).
        adaptCoroutineLauncherBlock(
            chosenCallee: chosenCallee,
            sourceArgExprs: sourceArgExprs,
            sema: sema, arena: arena, interner: interner,
            instructions: &instructions, arguments: &finalArguments
        )
        if let chosenCallee,
           sema.symbols.isSourceBackedSymbol(chosenCallee),
           let receiverType = sema.symbols.functionSignature(for: chosenCallee)?.receiverType,
           case let .functionType(functionType) = sema.types.kind(of: receiverType),
           functionType.isSuspend,
           sema.symbols.symbol(chosenCallee)?.flags.contains(.inlineFunction) != true {
            let receiverIndex = memberExtensionDispatchReceiver == nil ? 0 : 1
            finalArguments[receiverIndex] = materializeFunctionValueArgument(
                loweredArgID: finalArguments[receiverIndex],
                argExprID: receiver.expr,
                functionType: functionType,
                sema: sema, arena: arena, interner: interner,
                instructions: &instructions
            )
        }
        // An inline member reached through a `.virtualCall` is never inlined
        // (`InlineLoweringPass` expands only `.call` instructions), so its
        // lambda arguments need the boxed function-value ABI here — passing a
        // raw lambda symbolRef across the vtable boundary crashes inside
        // `kk_function_invoke` for capturing lambdas (KUU-3818). Mirror the
        // receiver-type inputs `tryEmitVirtualDispatch` uses below so the
        // check matches the dispatch that is actually emitted.
        let callDispatchesVirtually: Bool = {
            guard !isSuperCall, let chosenCallee else { return false }
            let dispatchReceiverExpr: ExprID? = memberExtensionDispatchReceiver == nil && receiver.typeOverride == nil
                ? receiver.expr : nil
            let dispatchReceiverType = dispatchReceiverExpr.flatMap { sema.bindings.exprTypes[$0] }
                ?? arena.exprType(memberExtensionDispatchReceiver ?? receiver.loweredID)
            return resolveVirtualDispatch(
                callee: chosenCallee,
                receiverTypeID: dispatchReceiverType,
                sema: sema,
                interner: interner
            ) != nil
        }()
        materializeSourceBackedFunctionValueArguments(
            chosenCallee: chosenCallee,
            sourceArgExprs: sourceArgExprs,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions,
            arguments: &finalArguments,
            valueArgOffsetOverride: memberExtensionDispatchReceiver != nil ? 2 : nil,
            callDispatchesVirtually: callDispatchesVirtually,
            callBinding: callBinding
        )
        if normalized.hasOmittedDefaultArguments,
           let chosenCallee,
           let externalLinkName = sema.symbols.externalLinkName(for: chosenCallee),
           externalLinkName.hasSuffix("_joinToString")
        {
            materializeJoinToStringDefaultArguments(
                normalized.defaultMask,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions,
                arguments: &finalArguments
            )
        }
        if normalized.defaultMask != 0,
           let chosenCallee
        {
            let stubOwner = driver.callSupportLowerer.defaultStubOwnerSymbol(for: chosenCallee, sema: sema, callBinding: callBinding)
            if sema.symbols.externalLinkName(for: chosenCallee)?.isEmpty ?? true ||
                sema.symbols.externalLinkName(for: driver.callSupportLowerer.defaultStubSymbol(for: stubOwner)) != nil
            {
                appendReifiedTypeTokens(
                    chosenCallee: chosenCallee,
                    callBinding: callBinding,
                    sema: sema,
                    interner: interner,
                    arena: arena,
                    instructions: &instructions,
                    arguments: &finalArguments
                )
                var effectiveMasks = normalized.defaultMaskWords
                if isSuperCall, !effectiveMasks.isEmpty {
                    if effectiveMasks.count > 1 {
                        effectiveMasks[effectiveMasks.count - 1] = 1
                    } else {
                        effectiveMasks[0] |= Int64(1) << DefaultArgumentMask.superCallMarkerBitIndex
                    }
                }
                appendDefaultMaskArguments(
                    effectiveMasks,
                    sema: sema,
                    arena: arena,
                    instructions: &instructions,
                    arguments: &finalArguments
                )
                let stubName = interner.intern(interner.resolve(calleeName) + "$default")
                let stubSym = driver.callSupportLowerer.defaultStubSymbol(for: stubOwner)
                instructions.append(.call(
                    symbol: stubSym,
                    callee: stubName,
                    arguments: finalArguments,
                    result: result,
                    canThrow: false,
                    isSuperCall: isSuperCall,
                    qualifiedSuperType: qualifiedSuperType
                ))
                return
            }
        }

        appendReifiedTypeTokens(
            chosenCallee: chosenCallee,
            callBinding: callBinding,
            sema: sema,
            interner: interner,
            arena: arena,
            instructions: &instructions,
            arguments: &finalArguments
        )

        if memberExtensionDispatchReceiver == nil, receiver.typeOverride == nil,
           let linkedName = chosenCallee.flatMap(sema.symbols.externalLinkName(for:)),
           linkedName == "__kk_range_contains" || linkedName == "__kk_range_isEmpty",
           let receiverType = receiver.type(in: sema),
           emitLinkedFloatingOpenRangeDispatch(
               chosenCallee: chosenCallee, receiverExpr: receiver.expr,
               receiverType: receiverType, receiverID: receiver.loweredID, ast: ast,
               arguments: finalArguments, result: result, isSuperCall: isSuperCall,
               sema: sema, arena: arena, interner: interner, instructions: &instructions
           ) {
            return
        }

        // An authoritative selected declaration must not be replaced by a
        // bootstrap selector. The supplied compatibility route is unbound.
        let loweredCallee = (chosenCallee == nil ? unboundCompatibilityCallee : nil) ?? loweredMemberCalleeName(
            chosenCallee: chosenCallee,
            fallback: calleeName,
            receiverExpr: receiver.expr,
            argumentCount: finalArguments.count,
            sourceArgumentCount: sourceArgExprs.count,
            hasHOFLambdaArg: hasHOFLambdaArg,
            sema: sema,
            interner: interner,
            receiverTypeOverride: receiver.typeOverride
        )
        let loweredCalleeText = interner.resolve(loweredCallee)
        let usesSingleCallbackRuntime = adaptSingleCallbackCollectionRuntimeArguments(
            callee: loweredCallee, sourceArgExprs: sourceArgExprs,
            arguments: &finalArguments, sema: sema, arena: arena,
            interner: interner, instructions: &instructions
        )
        if loweredCalleeText == "__kk_range_windowed",
           chosenCallee == nil, let plan = bootstrapRangeWindowedPlan,
           let sizeIndex = plan.argumentByParameter[0],
           sourceArgumentIDs.indices.contains(sizeIndex)
        {
            func argument(_ parameter: Int, defaultValue: Int64) -> KIRExprID {
                if let index = plan.argumentByParameter[parameter] {
                    return sourceArgumentIDs[index]
                }
                let value = arena.appendExpr(.intLiteral(defaultValue), type: sema.types.intType)
                instructions.append(.constValue(result: value, value: .intLiteral(defaultValue)))
                return value
            }
            finalArguments = [receiver.loweredID, sourceArgumentIDs[sizeIndex],
                              argument(1, defaultValue: 1), argument(2, defaultValue: 0)]
        }
        if loweredCalleeText == "__kk_double_range_contains",
           sourceArgExprs.count == 1,
           finalArguments.count >= 2,
           sema.types.makeNonNullable(
               sema.bindings.exprTypes[sourceArgExprs[0]] ?? sema.types.anyType
           ) == sema.types.floatType
        {
            // OpenEndRange<Double>.contains(Float) widens the argument before
            // reaching the Double range ABI; the raw Float bits are not a valid
            // Double bit pattern and must not be passed through unchanged.
            let converted = arena.appendTemporary(type: sema.types.doubleType)
            instructions.append(.call(
                callee: interner.intern("__kk_float_to_double_bits"),
                arguments: [finalArguments[1]],
                result: converted,
                canThrow: false
            ))
            finalArguments[1] = converted
        }
        if loweredCalleeText == "__kk_float_range_contains",
           sourceArgExprs.count == 1,
           finalArguments.count >= 2,
           sema.types.makeNonNullable(
               sema.bindings.exprTypes[sourceArgExprs[0]] ?? sema.types.anyType
           ) == sema.types.doubleType
        {
            let converted = arena.appendTemporary(type: sema.types.floatType)
            instructions.append(.call(
                callee: interner.intern("kk_double_to_float"),
                arguments: [finalArguments[1]],
                result: converted,
                canThrow: false
            ))
            finalArguments[1] = converted
        }
        if loweredCalleeText == "__kk_regex_replace_lambda",
           finalArguments.count == 3,
           sourceArgExprs.count == 2
        {
            let (fnPtrExpr, envPtrExpr) = splitCallableLambdaArgument(
                finalArguments[2],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            finalArguments = [finalArguments[0], finalArguments[1], fnPtrExpr, envPtrExpr]
        }
        if (loweredCalleeText == "kk_coroutine_scope_launch" || loweredCalleeText == "kk_coroutine_scope_async"),
           !finalArguments.isEmpty,
           let scopeHandle = emitScopeHandleIfAvailable(
               finalArguments[0], sema: sema, arena: arena, interner: interner,
               instructions: &instructions
           )
        {
            finalArguments[0] = scopeHandle
        }
        if loweredCalleeText == "kk_coroutine_scope_launch",
           finalArguments.count >= 2,
           let callableInfo = driver.ctx.callableValueInfo(for: finalArguments[1]),
           !callableInfo.captureArguments.isEmpty
        {
            finalArguments.insert(contentsOf: callableInfo.captureArguments, at: 2)
        }
        let runtimeSetMemberCallee = runtimeBackedSetMemberCallee(
            memberName: calleeName,
            receiverType: receiver.type(in: sema) ?? sema.types.anyType,
            chosenCallee: chosenCallee,
            sema: sema,
            interner: interner
        )
        let receiverType = receiver.type(in: sema) ?? sema.types.anyType
        let runtimeProgressionMemberCallee = runtimeBackedULongProgressionMemberCallee(
            memberName: calleeName,
            receiverType: receiverType,
            chosenCallee: chosenCallee,
            sema: sema,
            interner: interner
        )
        let usesRuntimeSetMember = runtimeSetMemberCallee.map { $0 == loweredCallee } == true
            && isSourceBackedHashSetType(receiverType, sema: sema, interner: interner)
        let usesRuntimeSetContains = runtimeSetMemberCallee.map { $0 == loweredCallee } == true
            && calleeName == knownNames.contains
            && isSetLikeType(receiverType, sema: sema, interner: interner)
        let usesRuntimeProgressionMember = runtimeProgressionMemberCallee.map { $0 == loweredCallee } == true
        let rangeInterfaceCallee = closedRangeInterfaceRuntimeName(
            memberName: interner.resolve(calleeName),
            receiverExpr: receiver.expr,
            receiverType: receiverType,
            chosenCallee: chosenCallee,
            sema: sema,
            interner: interner
        )
        let usesRuntimeRangeMember = rangeInterfaceCallee.map { $0 == loweredCallee } == true
        let callSymbol: SymbolID? = usesRuntimeSetMember || usesRuntimeProgressionMember || usesRuntimeRangeMember
            ? nil
            : chosenCallee
        if calleeName == knownNames.coerceIn,
           sourceArgExprs.count == 1,
           sema.bindings.isFloatingPointRangeExpr(sourceArgExprs[0]),
           shouldLowerFloatingRangeCoercion(chosenCallee: chosenCallee, sema: sema, interner: interner)
        {
            let receiverType = sema.types.makeNonNullable(
                receiver.type(in: sema) ?? sema.types.anyType
            )
            let floatingRangeCallee: InternedString? = if receiverType == sema.types.floatType {
                interner.intern("__kk_float_coerceIn_range")
            } else if receiverType == sema.types.doubleType {
                interner.intern("__kk_double_coerceIn_range")
            } else {
                nil
            }
            if let floatingRangeCallee {
                var rangeArguments = finalArguments
                if rangeArguments.count == 1 {
                    rangeArguments.insert(receiver.loweredID, at: 0)
                }
                guard rangeArguments.count == 2 else {
                    preconditionFailure("KSP-641 range coerceIn must lower to receiver and range arguments")
                }
                let thrownResult = arena.appendTemporary(type: sema.types.nullableAnyType)
                instructions.append(.call(
                    callee: floatingRangeCallee,
                    arguments: rangeArguments,
                    result: result,
                    canThrow: true,
                    thrownResult: thrownResult,
                    isSuperCall: isSuperCall,
                    qualifiedSuperType: qualifiedSuperType
                ))
                driver.ctx.emitRethrowIfThrown(thrownResult, into: &instructions)
                return
            }
        }
        if loweredCalleeText == "kk_worker_execute",
           finalArguments.count == 4,
           sourceArgExprs.count == 3
        {
            let producerArgs = makeClosureThunkExpandedArguments(
                loweredArgID: finalArguments[2],
                argExprID: sourceArgExprs[1],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            let jobArgs = makeCollectionHOFExpandedArguments(
                loweredArgID: finalArguments[3],
                argExprID: sourceArgExprs[2],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            finalArguments = [finalArguments[0], finalArguments[1]] + producerArgs + jobArgs
        }
        if loweredCalleeText == "kk_worker_execute_after",
           finalArguments.count == 3,
           sourceArgExprs.count == 2,
           let operation = workerExecuteAfterOperationExpr(
               sourceArgExprs: sourceArgExprs, callBinding: callBinding
           )
        {
            let operationArgs = makeClosureThunkExpandedArguments(
                loweredArgID: finalArguments[2],
                argExprID: operation,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            finalArguments = [finalArguments[0], finalArguments[1]] + operationArgs
        }
        // CoroutineContext.fold(initial, operation): the kk_context_fold cdecl
        // takes (contextRaw, initial, fnPtr, closureRaw, outThrown), so the
        // operation lambda must expand to a (fnPtr, closureRaw) pair like the
        // collection-HOF callable arguments.
        if loweredCalleeText == "kk_context_fold",
           finalArguments.count == 3,
           sourceArgExprs.count == 2
        {
            let operationArgs = makeCollectionHOFExpandedArguments(
                loweredArgID: finalArguments[2],
                argExprID: sourceArgExprs[1],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            finalArguments = [finalArguments[0], finalArguments[1]] + operationArgs
        }
        if loweredCalleeText == "binarySearch" {
            let signature = chosenCallee.flatMap { sema.symbols.functionSignature(for: $0) }
            let comparatorOverload = signature?.parameterTypes.contains { parameterType in
                resolveClassTypeSymbol(parameterType, sema: sema)?.1.name == knownNames.comparator
            } ?? false
            materializeBinarySearchDefaultArguments(
                normalized.defaultMask,
                comparatorOverload: comparatorOverload,
                receiverExpr: receiver.expr,
                loweredReceiverID: receiver.loweredID,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions,
                arguments: &finalArguments,
                lastArgumentLabel: sourceArgLabels.last ?? nil
            )
        }
        if normalized.defaultMask != 0,
           loweredCalleeText == "__kk_byteArray_toKString"
        {
            materializeByteArrayToKStringDefaultArguments(
                normalized.defaultMask,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions,
                arguments: &finalArguments
            )
        }
        adaptBufferedReaderRuntimeCallback(
            callee: loweredCallee, sourceArgExprs: sourceArgExprs,
            arguments: &finalArguments, sema: sema, arena: arena,
            interner: interner, instructions: &instructions
        )
        let splitsSingleCallback = switch loweredCalleeText {
        case "kk_string_indexOfFirst",
             "kk_string_indexOfLast",
             "kk_sequence_firstNotNullOf",
             "kk_sequence_firstNotNullOfOrNull",
             "kk_sequence_indexOfFirst",
             "kk_sequence_indexOfLast",
             "__kk_iterable_firstNotNullOf",
             "__kk_iterable_firstNotNullOfOrNull",
             "__kk_iterable_any",
             "__kk_iterable_all":
            true
        default:
            false
        }
        if splitsSingleCallback,
           finalArguments.count == 2
        {
            let (fnPtrExpr, envPtrExpr) = splitCallableLambdaArgument(
                finalArguments[1],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            finalArguments = [finalArguments[0], fnPtrExpr, envPtrExpr]
        }
        if loweredCalleeText == "kk_sequence_elementAtOrElse",
           finalArguments.count == 3
        {
            let (fnPtrExpr, envPtrExpr) = splitCallableLambdaArgument(
                finalArguments[2],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            finalArguments = [finalArguments[0], finalArguments[1], fnPtrExpr, envPtrExpr]
        }
        if Self.resultFunction1CalleeNames.contains(loweredCalleeText),
           finalArguments.count == 2,
           sourceArgExprs.count == 1
        {
            let callbackArgs = makeCollectionHOFExpandedArguments(
                loweredArgID: finalArguments[1],
                argExprID: sourceArgExprs[0],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            finalArguments = [finalArguments[0]] + callbackArgs
        }
        if loweredCalleeText == "kk_runtime_result_fold",
           finalArguments.count == 3,
           sourceArgExprs.count == 2
        {
            let successArgs = makeCollectionHOFExpandedArguments(
                loweredArgID: finalArguments[1],
                argExprID: sourceArgExprs[0],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            let failureArgs = makeCollectionHOFExpandedArguments(
                loweredArgID: finalArguments[2],
                argExprID: sourceArgExprs[1],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            finalArguments = [finalArguments[0]] + successArgs + failureArgs
        }
        if loweredCalleeText == "kk_channel_send"
            || loweredCalleeText == "kk_channel_receive"
            || loweredCalleeText == "__kk_channel_receive_catching"
            || loweredCalleeText == "kk_mutex_lock"
            || loweredCalleeText == "__kk_mutex_lock_owner"
            || loweredCalleeText == "kk_semaphore_acquire"
        {
            let continuationExpr = arena.appendExpr(
                .intLiteral(0),
                type: sema.types.intType
            )
            instructions.append(.constValue(result: continuationExpr, value: .intLiteral(0)))
            finalArguments.append(continuationExpr)
        }
        // Skip virtual dispatch when loweredMemberCalleeName remapped the callee
        // to a concrete runtime function (e.g. iterator → kk_list_iterator).
        // Virtual dispatch is only correct when no remapping occurred; a
        // declaration imported from a precompiled library is always named by
        // its own mangled link name, which is not such a remapping. KSP-611: for
        // an abstract imported interface member that link name is an empty stub,
        // so itable dispatch must be attempted there as well;
        // tryEmitVirtualDispatch falls back to the link name when the receiver
        // has no resolvable itable entry.
        // Source-backed ListIterator inherits hasNext/next from Iterator, but
        // loweredMemberCalleeName intentionally retains those names so the
        // implementation can be selected through its dynamic itable.
        let listIteratorInheritedDispatch = listIteratorInheritedDispatchCallee(
            selectedCallee: chosenCallee,
            receiverType: receiver.type(in: sema),
            calleeName: loweredCallee,
            sema: sema,
            interner: interner
        ) != nil
        let isImportedLibraryLink = chosenCallee.map { symbol in
            // Imported source-backed interface members (kk_fn_* links) still
            // need itable dispatch, but runtime-bridged interface members must
            // call their ABI entry point directly. The latter can now be
            // source-declared and serialized into a stdlib artifact (for
            // example Collection.isEmpty), so treating every imported
            // interface link as virtual dispatch breaks runtime collection
            // boxes that intentionally have no Kotlin itable entry.
            let linkMatches = sema.symbols.externalLinkName(for: symbol)
                .map { interner.intern($0) == loweredCallee } == true
            return linkMatches && !kirIsRuntimeBridgedCallee(symbol, sema: sema)
        } ?? false
        let isRuntimeBridgedCallee = chosenCallee.map {
            kirIsRuntimeBridgedCallee($0, sema: sema)
        } ?? false
        let usesClassReceiverListGetRuntimeBridge = chosenCallee.map {
            isClassReceiverListGetRuntimeBridge(
                $0,
                receiverTypeID: receiver.type(in: sema),
                sema: sema
            )
        } ?? false
        let usesBroadcastChannelVirtualBridge =
            receiver.type(in: sema).map {
                isBroadcastChannelReceiverType($0, sema: sema, interner: interner)
            } == true
            && chosenCallee.map { isChannelRuntimeBridgeCallee($0, sema: sema) } == true
        if let chosenCallee,
           (loweredCallee == calleeName && !isRuntimeBridgedCallee)
           || usesBroadcastChannelVirtualBridge
           || usesRuntimeSetContains
           || listIteratorInheritedDispatch
           || isImportedLibraryLink
           || isClockRuntimeVirtualBridge(chosenCallee, sema: sema)
           || isIteratorRuntimeVirtualBridge(
               chosenCallee,
               receiverTypeID: receiver.type(in: sema),
               sema: sema,
               interner: interner
           )
           || isRuntimeBoxedCollectionVirtualBridge(
               chosenCallee,
               receiverTypeID: receiver.type(in: sema),
               sema: sema,
               interner: interner
           )
           || usesClassReceiverListGetRuntimeBridge
           || isJavaIOStreamVirtualBridge(chosenCallee, sema: sema, interner: interner),
           let inst = tryEmitVirtualDispatch(
               chosenCallee: chosenCallee, calleeName: loweredCallee,
               receiverExpr: memberExtensionDispatchReceiver == nil && receiver.typeOverride == nil ? receiver.expr : nil,
               loweredReceiverID: memberExtensionDispatchReceiver ?? receiver.loweredID,
               isSuperCall: isSuperCall, finalArguments: finalArguments,
               result: result, sema: sema, arena: arena, interner: interner
           )
        {
            let probeEndLabel = emitFloatingPointRangeMemberProbe(
                chosenCallee: chosenCallee,
                receiverID: memberExtensionDispatchReceiver ?? receiver.loweredID,
                sourceReceiverID: receiver.loweredID,
                arguments: finalArguments,
                result: result,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            instructions.append(inst)
            if let probeEndLabel { instructions.append(.label(probeEndLabel)) }
            return
        }
        var callArguments = finalArguments
        if let chosenCallee, runtimeExternalOmitsObjectReceiver(chosenCallee, sema: sema) {
            callArguments = Array(callArguments.dropFirst())
        } else if loweredCalleeText == "__kk_system_currentTimeMillis"
            || loweredCalleeText == "__kk_system_nanoTime"
            || loweredCalleeText == "__kk_system_process_start_nanos"
            || loweredCalleeText == "__kk_system_gc"
            || loweredCalleeText == "__kk_runtime_getRuntime"
            || loweredCalleeText == "__kk_runtime_totalMemory"
            || loweredCalleeText == "__kk_runtime_freeMemory"
            || loweredCalleeText == "__kk_runtime_maxMemory"
            || loweredCalleeText == "kk_instant_now"
            || loweredCalleeText == "kk_clock_system_now" {
            callArguments = []
        }
        if let bridgeCall = listWindowChunkMemberSourceBridgeCall(
            chosenCallee: chosenCallee,
            calleeName: loweredCallee,
            receiverExpr: receiver.expr,
            argumentCount: callArguments.count,
            sourceArgExprs: sourceArgExprs,
            sema: sema,
            interner: interner
        ) {
            var bridgeArguments = callArguments
            // The `*_transform` bridges store the callback's raw return into
            // `List<R>` verbatim. When the args were already expanded to a
            // `(fnPtr, closureRaw)` pair, the fnPtr still has to present the
            // erased-`R` (boxed) ABI — re-split it through the adapter so a
            // concrete Boolean/Char result does not render as `0`/`1`
            // (KUU-1434).
            if bridgeCall.callee == interner.intern("__kk_list_chunked_transform")
                || bridgeCall.callee == interner.intern("__kk_list_windowed_transform")
                || bridgeCall.callee == interner.intern("__kk_list_zipWithNextTransform"),
               bridgeArguments.count >= 3,
               let transformArgExprID = sourceArgExprs.last
            {
                let split = splitErasedTransformBridgeArgument(
                    bridgeArguments[bridgeArguments.count - 2],
                    existingEnvPtrID: bridgeArguments[bridgeArguments.count - 1],
                    argExprID: transformArgExprID,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                bridgeArguments[bridgeArguments.count - 2] = split.fnPtrExpr
                bridgeArguments[bridgeArguments.count - 1] = split.envPtrExpr
            }
            let bridgeThrownResult = bridgeCall.canThrow
                ? arena.appendTemporary(type: sema.types.nullableAnyType)
                : nil
            instructions.append(.call(
                callee: bridgeCall.callee,
                arguments: bridgeArguments,
                result: result,
                canThrow: bridgeCall.canThrow,
                thrownResult: bridgeThrownResult,
                isSuperCall: isSuperCall,
                qualifiedSuperType: qualifiedSuperType
            ))
            // Without a rethrow the callee's thrown value would stay in the
            // temp forever: outside an explicit try region nobody reads the
            // thrownResult slot, so `list.chunked(0)` silently produced the
            // exception sentinel instead of throwing. Inside a try this is a
            // no-op — the guarded copy+check already diverted on a throw.
            if let bridgeThrownResult {
                driver.ctx.emitRethrowIfThrown(bridgeThrownResult, into: &instructions)
            }
            return
        }
        // No predicate: use one untyped zero for both fnPtr and closureRaw.
        // The runtime ABI pass still supplies its existing thrown channel
        // later; an explicitly bound source call needs neither sentinel.
        if chosenCallee == nil, sourceArgExprs.isEmpty,
           callArguments == [receiver.loweredID],
           loweredCalleeText == "kk_sequence_any" || loweredCalleeText == "kk_sequence_none"
        {
            let zero = arena.appendExpr(.intLiteral(0), type: nil)
            instructions.append(.constValue(result: zero, value: .intLiteral(0)))
            callArguments.append(contentsOf: [zero, zero])
        }
        let throwingCallees = Self.throwingMemberCalleeNames
        let needsOutThrown = needsThrownChannel(calleeName: loweredCallee, interner: interner)
        let thrownResult: KIRExprID? = needsOutThrown
            ? arena.appendTemporary(type: sema.types.nullableAnyType)
            : nil
        let canThrow = usesSingleCallbackRuntime
            || throwingCallees.contains(loweredCalleeText) || thrownResult != nil
        let unsignedElement = loweredCalleeText == "kk_array_get"
            ? UnsignedArrayElement(arrayType: arena.exprType(receiver.loweredID), sema: sema, interner: interner)
            : nil
        let callTarget = unsignedElement == nil ? result : arena.appendTemporary(type: sema.types.intType)
        instructions.append(.call(
            symbol: callSymbol,
            callee: loweredCallee,
            arguments: callArguments,
            result: callTarget,
            canThrow: canThrow,
            thrownResult: thrownResult,
            isSuperCall: isSuperCall,
            qualifiedSuperType: qualifiedSuperType
        ))
        if let thrownResult,
           shouldRethrowThrownChannelResult(calleeName: loweredCallee, interner: interner)
        {
            driver.ctx.emitRethrowIfThrown(thrownResult, into: &instructions)
        }
        if let unsignedElement {
            UnsignedElementRead.narrow(
                callTarget, as: unsignedElement, into: result,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }
    }

    private static let throwingMemberCalleeNames: Set<String> = [
        "kk_list_random",
        "kk_iterable_iterator",
        "kk_iterator_next",
        "kk_list_iterator_next",
        "__kk_iterable_firstNotNullOf",
        "__kk_iterable_firstNotNullOfOrNull",
        "__kk_iterable_any",
        "__kk_iterable_all",
        "__kk_iterable_requireNoNulls",
        "__kk_string_codePointCount_from",
        "__kk_string_codePointCount_range",
        "__kk_kclass_cast",
        "__kk_range_first_predicate",
        "__kk_range_last_predicate",
        "__kk_range_first_orThrow",
        "__kk_range_last_orThrow",
        "__kk_uint_range_first_orThrow",
        "__kk_uint_range_last_orThrow",
        "__kk_ulong_range_first_orThrow",
        "__kk_ulong_range_last_orThrow",
        "__kk_range_random",
        "__kk_char_range_random",
        "__kk_random_nextInt_rangeObject",
        "__kk_random_nextLong_rangeObject",
        "__kk_range_reduce",
        "__kk_range_reduceIndexed",
        "__kk_long_range_random",
        "__kk_uint_range_random",
        "__kk_ulong_range_random",
        "__kk_int_progression_fromClosedRange",
        "__kk_long_progression_fromClosedRange",
        "__kk_uint_progression_fromClosedRange",
        "__kk_ulong_progression_fromClosedRange",
        "__kk_char_progression_fromClosedRange",
        "__kk_op_step",
        "__kk_char_range_step",
        "kk_sequence_reduceOrNull",
        "kk_sequence_reduceRight",
        "kk_sequence_reduce",
        "kk_sequence_reduceIndexed",
        "kk_sequence_reduceIndexedOrNull",
        "kk_sequence_reduceRightIndexed",
        "kk_sequence_reduceRightOrNull",
        "kk_sequence_reduceRightIndexedOrNull",
        "kk_sequence_sortedBy",
        "kk_sequence_sortedByDescending",
        "kk_sequence_firstNotNullOf",
        "kk_sequence_firstNotNullOfOrNull",
        "kk_sequence_indexOfFirst",
        "kk_sequence_indexOfLast",
        "kk_sequence_mapNotNull",
        "kk_sequence_mapIndexedNotNull",
        "kk_sequence_mapIndexed",
        "kk_sequence_filterIndexed",
        "kk_sequence_elementAt",
        "kk_sequence_min",
        "kk_sequence_ifEmpty",
        "kk_sequence_first",
        "kk_sequence_last",
        "kk_sequence_max",
        "kk_sequence_firstOrNull",
        "kk_sequence_single",
        "kk_sequence_singleOrNull",
        "kk_sequence_count",
        "kk_sequence_to_list",
    ]

    private static let resultFunction1CalleeNames: Set<String> = [
        "kk_runtime_result_get_or_else",
        "kk_runtime_result_map",
        "kk_runtime_result_on_success",
        "kk_runtime_result_on_failure",
        "kk_runtime_result_recover",
        "kk_runtime_result_recover_catching",
    ]

    func hasTaggedAnyMemberReceiver(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        if usesPrimitiveAnyFallbackRepresentation(for: receiverType, sema: sema)
            || isKClassReceiverType(receiverType, sema: sema, interner: interner)
            || nonNullReceiver == sema.types.anyType
        {
            return true
        }
        if case .typeParam = sema.types.kind(of: nonNullReceiver) { return true }
        return false
    }

    // Explicit erased Any.equals needs the tagged bridge, not structural
    // equality or Objects.equals's reference-identity short circuit.
    func emitTaggedAnyEquality(
        chosenCallee: SymbolID?, receiverType: TypeID, arguments: [KIRExprID],
        boxedResult: KIRExprID, sema: SemaModule, arena: KIRArena,
        interner: StringInterner, instructions: inout [KIRInstruction]
    ) {
        let receiver = sema.types.makeNonNullable(receiverType)
        let erasedReceiver: Bool = if case .typeParam = sema.types.kind(of: receiver) {
            true
        } else {
            receiver == sema.types.anyType
        }
        let genuineBuiltin: Bool = if erasedReceiver, let anyClass = sema.types.anyClassSymbol {
            isCanonicalAnyEquals(chosenCallee, anyClass: anyClass, sema: sema, interner: interner)
        } else {
            false
        }
        if genuineBuiltin {
            let thrown = arena.appendTemporary(type: sema.types.nullableAnyType)
            instructions.append(.call(
                callee: interner.intern("__kk_any_equals_throwing"),
                arguments: arguments, result: boxedResult, canThrow: true, thrownResult: thrown
            ))
            driver.ctx.emitRethrowIfThrown(thrown, into: &instructions)
        } else {
            // Leave already-supported concrete primitive and other member
            // bindings on their original tagged path.
            instructions.append(.call(
                callee: interner.intern("kk_any_equals"),
                arguments: arguments, result: boxedResult, canThrow: false
            ))
        }
    }

    private func isCanonicalAnyEquals(
        _ selected: SymbolID?, anyClass: SymbolID, sema: SemaModule, interner: StringInterner
    ) -> Bool {
        func isDeclaredBuiltin(_ symbol: SymbolID) -> Bool {
            guard sema.symbols.parentSymbol(for: symbol) == anyClass,
                  sema.symbols.externalLinkName(for: symbol) == "kk_any_member_equals",
                  let signature = sema.symbols.functionSignature(for: symbol)
            else { return false }
            return signature.parameterTypes == [sema.types.nullableAnyType] &&
                signature.returnType == sema.types.booleanType
        }
        if let selected, selected != .invalid { return isDeclaredBuiltin(selected) }
        // The current Sema Any fallback validates equals without creating a
        // call binding. Only this already-selected tagged fallback may recover
        // the unique canonical declaration; a bound override cannot enter it.
        guard let owner = sema.symbols.symbol(anyClass) else { return false }
        let candidates = sema.symbols.lookupAll(fqName: owner.fqName + [interner.intern("equals")])
        return candidates.count == 1 && isDeclaredBuiltin(candidates[0])
    }

    private func emitAnyMemberCall(
        chosenCallee: SymbolID?,
        calleeName: InternedString,
        receiver: MemberCallReceiver,
        result: KIRExprID,
        arguments: [KIRExprID],
        sourceArgExprs: [ExprID],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Bool {
        let receiverType = receiver.type(in: sema) ?? sema.types.anyType
        if let chosenCallee,
           sema.symbols.externalLinkName(for: chosenCallee) == "kk_any_member_equals",
           OperatorLoweringPass.isListEqualityReceiver(
               receiverType, types: sema.types,
               listEqualitySymbol: driver.ctx.listEqualityNominalSymbol(symbols: sema.symbols, interner: interner)
           ),
           arguments.count == 2, sourceArgExprs.count == 1 {
            // Only the inherited builtin equals uses the runtime List path;
            // a selected user/source override retains ordinary dispatch.
            let rhsType = sema.bindings.exprTypes[sourceArgExprs[0]] ?? sema.types.anyType
            let rhs = boxSentinelProneValueForAnyDispatch(
                arguments[1], sourceType: rhsType, sema: sema, interner: interner,
                arena: arena, into: &instructions
            )
            let thrown = arena.appendTemporary(type: sema.types.nullableAnyType)
            instructions.append(.call(
                callee: interner.intern("__kk_structural_eq_throwing"),
                arguments: [receiver.loweredID, rhs], result: result,
                canThrow: true, thrownResult: thrown
            ))
            driver.ctx.emitRethrowIfThrown(thrown, into: &instructions)
            return true
        }
        let linkName: String?
        if let chosenCallee {
            guard hasTaggedAnyMemberReceiver(receiverType, sema: sema, interner: interner)
            else { return false }
            let knownNames = KnownCompilerNames(interner: interner)
            if let member = sema.symbols.symbol(chosenCallee),
               member.kind == .function,
               member.flags.contains(.abstractType),
               member.fqName == knownNames.kotlinReflectKClassFQName + [knownNames.equals],
               sema.bundledIndex.contains(ownerFQName: knownNames.kotlinReflectKClassFQName,
                                          name: knownNames.equals, arity: 1),
               isKClassReceiverType(receiverType, sema: sema, interner: interner)
            {
                // The bundled KClass declaration is abstract; its identity
                // implementation is the same tagged runtime route as Any.
                // A direct call to the abstract artifact stub returns false.
                linkName = "kk_any_member_equals"
            } else {
                guard let selectedLink = sema.symbols.externalLinkName(for: chosenCallee),
                      selectedLink == "kk_any_member_to_string"
                          || selectedLink == "kk_any_member_hashCode"
                          || selectedLink == "kk_any_member_equals"
                else { return false }
                linkName = selectedLink
            }
        } else {
            linkName = unresolvedAnyMemberLinkName(
                memberName: calleeName,
                receiverType: receiverType,
                argumentCount: sourceArgExprs.count,
                sema: sema,
                interner: interner
            )
        }
        guard let linkName else { return false }

        func makeTag(_ type: TypeID, into instructions: inout [KIRInstruction]) -> KIRExprID {
            let tag = anyFallbackTag(for: type, sema: sema)
            let tagID = arena.appendExpr(.intLiteral(tag), type: sema.types.intType)
            instructions.append(.constValue(result: tagID, value: .intLiteral(tag)))
            return tagID
        }

        switch (linkName, arguments.count, sourceArgExprs.count) {
        case ("kk_any_member_to_string", 1, 0):
            let nonNullReceiver = sema.types.makeNonNullable(receiverType)
            let hasValueClassReceiver: Bool =
                if case let .classType(classType) = sema.types.kind(of: nonNullReceiver) {
                    sema.symbols.valueClassUnderlyingType(for: classType.classSymbol) != nil
                } else {
                    false
                }
            // Nullable primitives with sentinel-prone bits and value classes
            // need the same null checks and override handling as interpolation.
            if usesPrimitiveAnyFallbackRepresentation(for: receiverType, sema: sema)
                || hasValueClassReceiver
                || nonNullReceiver == sema.types.stringType
            {
                let value = emitAnyToStringWithNullGuard(
                    valueID: receiver.loweredID,
                    valueType: receiverType,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                instructions.append(.copy(from: value, to: result))
            } else if nonNullReceiver == sema.types.anyType {
                emitRethrowingToStringCall(
                    "__kk_any_member_to_string_throwing", arguments: [receiver.loweredID], result: result,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
            } else {
                let tag = makeTag(receiverType, into: &instructions)
                emitRethrowingToStringCall(
                    "__kk_any_to_string_throwing", arguments: [receiver.loweredID, tag], result: result,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
            }
        case ("kk_any_member_hashCode", 1, 0):
            let value = boxSentinelProneValueForAnyDispatch(
                receiver.loweredID, sourceType: receiverType,
                sema: sema, interner: interner, arena: arena, into: &instructions
            )
            let tag = makeTag(receiverType, into: &instructions)
            instructions.append(.call(
                callee: interner.intern("kk_any_hashCode"),
                arguments: [value, tag], result: result, canThrow: false
            ))
        case ("kk_any_member_equals", 2, 1):
            let argType = sema.bindings.exprTypes[sourceArgExprs[0]] ?? sema.types.anyType
            // Box sentinel-colliding non-null values on both sides, even
            // when the receiver itself is already erased to Any (KUU-3784).
            let lhs = boxSentinelProneValueForAnyDispatch(
                receiver.loweredID, sourceType: receiverType,
                sema: sema, interner: interner, arena: arena, into: &instructions
            )
            let rhs = boxSentinelProneValueForAnyDispatch(
                arguments[1], sourceType: argType,
                sema: sema, interner: interner, arena: arena, into: &instructions
            )
            let lhsTag = makeTag(receiverType, into: &instructions)
            let rhsTag = makeTag(argType, into: &instructions)
            let boxedResult = arena.appendTemporary(type: sema.types.makeNullable(sema.types.booleanType))
            emitTaggedAnyEquality(
                chosenCallee: chosenCallee, receiverType: receiverType,
                arguments: [lhs, lhsTag, rhs, rhsTag], boxedResult: boxedResult,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
            instructions.append(.call(
                callee: interner.intern("kk_unbox_bool_static"),
                arguments: [boxedResult], result: result, canThrow: false
            ))
        default:
            return false
        }
        return true
    }

    private func listWindowChunkMemberSourceBridgeCall(
        chosenCallee: SymbolID?,
        calleeName: InternedString,
        receiverExpr: ExprID,
        argumentCount: Int,
        sourceArgExprs: [ExprID],
        sema: SemaModule,
        interner: StringInterner
    ) -> (callee: InternedString, canThrow: Bool)? {
        let receiverType = sema.types.makeNonNullable(sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType)
        let isListWindowChunkReceiver = isConcreteListLikeType(receiverType, sema: sema, interner: interner)
            || isSetLikeType(receiverType, sema: sema, interner: interner)
            || isIterableOrCollectionInterfaceType(receiverType, sema: sema, interner: interner)
            || isConcreteArrayLikeType(receiverType, sema: sema, interner: interner)
        let knownNames = KnownCompilerNames(interner: interner)
        guard isListWindowChunkReceiver else {
            return nil
        }

        // KUU-4108: overload resolution may select a same-named user
        // extension instead of a bundled ListWindowChunk declaration. The
        // runtime bridges below only implement the stdlib signatures and
        // would feed a non-collection argument to a collection callee.
        if let chosenCallee,
           let chosenSymbol = sema.symbols.symbol(chosenCallee),
           !chosenSymbol.flags.contains(.synthetic),
           chosenSymbol.fqName != knownNames.kotlinCollectionsPackage + [calleeName]
        {
            return nil
        }

        if calleeName == knownNames.windowed || calleeName == knownNames.chunked,
           let chosenCallee, sema.symbols.isSourceBackedSymbol(chosenCallee),
           !sema.symbols.isSyntheticStubSymbol(chosenCallee)
        {
            return nil
        }

        if calleeName == knownNames.zip, argumentCount == 4 {
            return nil
        }

        if calleeName == knownNames.zip,
           let chosenCallee,
           sema.symbols.isSourceBackedSymbol(chosenCallee),
           let declaredReceiver = sema.symbols.functionSignature(for: chosenCallee)?.receiverType,
           isConcreteArrayLikeType(declaredReceiver, sema: sema, interner: interner)
        {
            return nil
        }

        // Preserve the selected Kotlin array overload. An unresolved or
        // synthetic pair call can still use the bridge, which can read arrays.
        if calleeName == knownNames.zip,
           usesKotlinZipPairOverload(chosenCallee, sema: sema),
           let firstArgument = sourceArgExprs.first,
           let firstArgumentType = sema.bindings.exprTypes[firstArgument],
           isGenericKotlinArrayType(
               sema.types.makeNonNullable(firstArgumentType),
               sema: sema,
               interner: interner
           )
        {
            return nil
        }

        let callee: String
        switch (calleeName, argumentCount) {
        case (knownNames.chunked, 2):
            callee = "__kk_list_chunked"
        case (knownNames.chunked, 4):
            callee = "__kk_list_chunked_transform"
        case (knownNames.windowed, 4):
            callee = "__kk_list_windowed"
        case (knownNames.windowed, 6):
            callee = "__kk_list_windowed_transform"
        case (knownNames.zip, 2):
            guard !usesKotlinZipPairOverload(chosenCallee, sema: sema) else { return nil }
            callee = "__kk_list_zip"
        case (knownNames.zipWithNext, 1):
            guard !usesKotlinZipPairOverload(chosenCallee, sema: sema) else { return nil }
            callee = "__kk_list_zipWithNext"
        case (knownNames.zipWithNext, 3):
            callee = "__kk_list_zipWithNextTransform"
        default:
            return nil
        }
        let spec = RuntimeABISpec.byName[callee]
        // A throwing effect requires the explicit exception-result slot at
        // this runtime call site, rather than a second per-name flag table.
        let canThrow = spec?.isThrowing == true && spec?.parameters.last?.isThrownResult == true
        return (interner.intern(callee), canThrow)
    }

    /// These compatibility HOFs take (receiver, [initial value], function,
    /// environment) plus the implicit thrown channel. A source callback may
    /// already be split by HOF adaptation, or be a single raw/boxed function value.
    /// Share the same normalization after ordinary and safe-call selection.
    @discardableResult
    func adaptSingleCallbackCollectionRuntimeArguments(
        callee: InternedString,
        sourceArgExprs: [ExprID],
        arguments: inout [KIRExprID],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Bool {
        let valuePrefixCount = sourceArgExprs.count
        guard (1...2).contains(valuePrefixCount), let sourceCallback = sourceArgExprs.last else { return false }
        let legacyCollectionCallback = valuePrefixCount == 1 && (
            callee == interner.intern("kk_sequence_reduceRightOrNull")
                || callee == interner.intern("kk_sequence_reduce")
                || callee == interner.intern("kk_sequence_reduceOrNull")
                || callee == interner.intern("kk_list_sortedBy")
        )
        // The range ABI records the callback, environment and optional
        // initial-value roles. Normalize only these exact registered shapes.
        let rangeCallback: Bool = {
            guard let spec = RuntimeABISpec.byName[interner.resolve(callee)],
                  spec.section == "Range", spec.isThrowing,
                  spec.parameters.count == valuePrefixCount + 3,
                  spec.parameters.dropLast().allSatisfy({ $0.type == .intptr }),
                  spec.parameters.last?.type == .nullableIntptrPointer,
                  let argumentType = sema.bindings.exprType(for: sourceCallback),
                  sema.types.uniqueStructuralFunctionType(for: argumentType) != nil
                    || sema.types.nominalFunctionType(for: argumentType) != nil
                    || sema.bindings.isCollectionHOFLambdaExpr(sourceCallback)
            else { return false }
            let roles = spec.parameters.map(\.name)
            let prefix = valuePrefixCount == 1 ? ["rangeRaw"] : ["rangeRaw", "initialValue"]
            guard roles.prefix(valuePrefixCount).elementsEqual(prefix) else { return false }
            let callbackRoles = roles.dropFirst(valuePrefixCount)
            return callbackRoles.elementsEqual(["lambdaRaw", "captureRaw", "outThrown"])
                || callbackRoles.elementsEqual(["fnPtr", "closureRaw", "outThrown"])
        }()
        guard legacyCollectionCallback || rangeCallback else { return false }
        if valuePrefixCount == 2,
           arguments.count != valuePrefixCount + 1 && arguments.count != valuePrefixCount + 2
        {
            return false
        }
        if arguments.count == valuePrefixCount + 1 {
            let callback = arguments[valuePrefixCount]
            // Known references need the normal collection callable adapter
            // (including multi-capture boxing), exactly as a direct lambda
            // does before normalization. Only an opaque value still needs
            // the runtime box-or-raw pair extraction.
            let expanded = addCollectionHOFClosureArguments(
                loweredArgIDs: [callback], argExprIDs: [sourceCallback],
                sema: sema, arena: arena, interner: interner,
                instructions: &instructions
            )
            if expanded.count == 2 {
                arguments = Array(arguments.prefix(valuePrefixCount)) + expanded
            } else {
                let (fnPtr, envPtr) = splitCallableLambdaArgument(
                    callback, sema: sema, arena: arena, interner: interner,
                    instructions: &instructions
                )
                arguments = Array(arguments.prefix(valuePrefixCount)) + [fnPtr, envPtr]
            }
        }
        return true
    }

    func splitCallableLambdaArgument(
        _ lambdaID: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> (fnPtrExpr: KIRExprID, envPtrExpr: KIRExprID) {
        let fnPtrExpr: KIRExprID
        let envPtrExpr: KIRExprID
        if let callableInfo = driver.ctx.callableValueInfo(for: lambdaID) {
            fnPtrExpr = arena.appendExpr(
                .symbolRef(callableInfo.symbol),
                type: sema.types.anyType
            )
            instructions.append(.constValue(result: fnPtrExpr, value: .symbolRef(callableInfo.symbol)))
            if callableInfo.captureArguments.count >= 2 {
                let intType = sema.types.intType
                let anyType = sema.types.anyType
                let kkObjectNew = interner.intern("kk_object_new")
                let kkArraySet = interner.intern("kk_array_set")
                let slotCount = Int64(2 + callableInfo.captureArguments.count)
                let slotCountExpr = arena.appendExpr(.intLiteral(slotCount), type: intType)
                instructions.append(.constValue(result: slotCountExpr, value: .intLiteral(slotCount)))
                let classIDExpr = arena.appendExpr(.intLiteral(0), type: intType)
                instructions.append(.constValue(result: classIDExpr, value: .intLiteral(0)))
                let closureObjExpr = arena.appendTemporary(type: anyType)
                instructions.append(.call(callee: kkObjectNew, arguments: [slotCountExpr, classIDExpr], result: closureObjExpr, canThrow: false))
                for (captureIndex, captureArg) in callableInfo.captureArguments.enumerated() {
                    let fieldOffset = Int64(captureIndex + 2)
                    let offsetExpr = arena.appendExpr(.intLiteral(fieldOffset), type: intType)
                    instructions.append(.constValue(result: offsetExpr, value: .intLiteral(fieldOffset)))
                    let unusedResult = arena.appendTemporary(type: anyType)
                    instructions.append(.call(
                        callee: kkArraySet,
                        arguments: [closureObjExpr, offsetExpr, captureArg],
                        result: unusedResult,
                        canThrow: false
                    ))
                }
                envPtrExpr = closureObjExpr
            } else if let closureRaw = callableInfo.captureArguments.first {
                envPtrExpr = closureRaw
            } else {
                let zeroExpr = arena.appendExpr(.intLiteral(0), type: sema.types.intType)
                instructions.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
                envPtrExpr = zeroExpr
            }
        } else {
            // Fallback when callableValueInfo is unavailable (e.g. stored lambda /
            // function reference forwarded as an ordinary argument to a bundled
            // Kotlin-source HOF, which boxes it via kk_function_create_1 rather
            // than lowering it with the raw closure-trampoline shape). lambdaID
            // may be a boxed Function1 object or an already-raw function
            // reference; kk_function_value_fn_ptr/closure_raw resolve either
            // shape at runtime (naively treating a boxed value as a raw fnPtr
            // and invoking it directly crashes — see BUG-... Sequence
            // chunked/windowed transform).
            let intType = sema.types.intType
            let fnPtrResult = arena.appendTemporary(type: intType)
            instructions.append(.call(
                callee: interner.intern("kk_function_value_fn_ptr"),
                arguments: [lambdaID],
                result: fnPtrResult,
                canThrow: false
            ))
            fnPtrExpr = fnPtrResult
            let closureRawResult = arena.appendTemporary(type: intType)
            instructions.append(.call(
                callee: interner.intern("kk_function_value_closure_raw"),
                arguments: [lambdaID],
                result: closureRawResult,
                canThrow: false
            ))
            envPtrExpr = closureRawResult
        }
        return (fnPtrExpr, envPtrExpr)
    }
}
