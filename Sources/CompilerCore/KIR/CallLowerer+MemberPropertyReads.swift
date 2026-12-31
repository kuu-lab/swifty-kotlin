import RuntimeABI

/// Emit a stored field read after receiver and layout resolution. Some
/// implicit-name routes already allocated the result before resolving outer
/// receivers; retain that expression identity rather than allocating again.
func emitStoredPropertyFieldRead(
    receiver: KIRExprID, fieldOffset: Int, propertySymbol: SymbolID,
    resultType: TypeID, preallocatedResult: KIRExprID? = nil,
    sema: SemaModule, arena: KIRArena, interner: StringInterner,
    instructions: inout [KIRInstruction]
) -> KIRExprID {
    let offsetExpr = emitConstant(.intLiteral(Int64(fieldOffset)), type: sema.types.intType, arena: arena, into: &instructions)
    let result = preallocatedResult ?? arena.appendTemporary(type: resultType)
    instructions.append(.call(
        callee: interner.intern("kk_array_get_inbounds"),
        arguments: [receiver, offsetExpr],
        result: result,
        canThrow: false
    ))
    return wrapLateinitReadIfNeeded(
        result, symbol: propertySymbol, sema: sema, arena: arena,
        interner: interner, instructions: &instructions
    )
}

extension CallLowerer {
    func appendPropertyGetterCall(
        getterSymbol: SymbolID,
        dispatch: KIRDispatchKind? = nil,
        receiver: KIRExprID,
        callExprID: ExprID?,
        bindingOverride: CallBinding? = nil,
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        // Linked generic properties use the same concrete token contract
        // even when a normal accessor (e.g. the read half of an assignment)
        // is selected instead of the direct member-read route.
        if dispatch == nil,
           let property = sema.symbols.accessorOwnerProperty(for: getterSymbol),
           let link = sema.symbols.externalLinkName(for: property),
           RuntimeABISpec.byName[link]?.propertyGetterResultTypeToken != nil
        {
            var arguments = [receiver]
            let resultType = callExprID.flatMap { sema.bindings.exprTypes[$0] }
                ?? arena.exprType(result) ?? sema.types.anyType
            appendRuntimePropertyGetterResultTypeToken(
                to: &arguments, linkName: link, property: property,
                resultType: resultType, receiverType: arena.exprType(receiver),
                receiverDeclaration: nil, usageRange: nil,
                sema: sema, interner: interner, arena: arena, instructions: &instructions
            )
            instructions.append(.call(
                symbol: property, callee: interner.intern(link), arguments: arguments,
                result: result, canThrow: false
            ))
            return
        }
        let getterArguments = propertyAccessorArguments(
            for: getterSymbol,
            arguments: [receiver],
            callExprID: callExprID,
            bindingOverride: bindingOverride,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        if let dispatch {
            instructions.append(.virtualCall(
                symbol: getterSymbol,
                callee: interner.intern("get"),
                receiver: getterArguments[0],
                arguments: Array(getterArguments.dropFirst()),
                result: result,
                canThrow: false,
                dispatch: dispatch
            ))
        } else {
            instructions.append(.call(symbol: getterSymbol, callee: interner.intern("get"), arguments: getterArguments, result: result, canThrow: false))
        }
    }

    func appendVirtualPropertyGetterCall(
        getterSymbol: SymbolID,
        getterSlot: Int,
        receiver: KIRExprID,
        callExprID: ExprID?,
        bindingOverride: CallBinding? = nil,
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        appendPropertyGetterCall(
            getterSymbol: getterSymbol, dispatch: .vtable(slot: getterSlot),
            receiver: receiver, callExprID: callExprID,
            bindingOverride: bindingOverride, result: result,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
    }

    func tryLowerCoroutineElementKeyRead(
        propertySymbol: SymbolID,
        loweredReceiverID: KIRExprID,
        resultType: TypeID,
        existingResult: KIRExprID? = nil,
        arena: KIRArena? = nil,
        sema: SemaModule,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let knownNames = KnownCompilerNames(interner: interner)
        guard let property = sema.symbols.symbol(propertySymbol),
              property.name == interner.intern("key"),
              let owner = sema.symbols.parentSymbol(for: propertySymbol),
              let ownerFQName = sema.symbols.symbol(owner)?.fqName,
              ownerFQName == knownNames.kotlinCoroutinesCoroutineContextElementFQName
                  || ownerFQName == knownNames.kotlinxCoroutinesJobFQName
                  || ownerFQName == knownNames.kotlinxCoroutinesCoroutineDispatcherFQName,
              let helperSymbol = sema.symbols.lookupAll(fqName: [
                  interner.intern("kotlinx"), interner.intern("coroutines"),
                  interner.intern("__kkCoroutineElementKey"),
              ]).first(where: { sema.symbols.symbol($0)?.kind == .function }),
              driver.ctx.activeFunctionSymbol() != helperSymbol,
              let helperInfo = sema.symbols.symbol(helperSymbol),
              let result = existingResult ?? arena?.appendTemporary(type: resultType)
        else { return nil }
        instructions.append(.call(symbol: helperSymbol, callee: helperInfo.name, arguments: [loweredReceiverID], result: result, canThrow: true))
        return result
    }

    func tryLowerCoroutineScopeContextRead(
        propertySymbol: SymbolID,
        loweredReceiverID: KIRExprID,
        resultType: TypeID,
        existingResult: KIRExprID? = nil,
        arena: KIRArena? = nil,
        sema: SemaModule,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard sema.symbols.symbol(propertySymbol)?.fqName == [
            interner.intern("kotlinx"), interner.intern("coroutines"),
            interner.intern("CoroutineScope"), interner.intern("coroutineContext"),
        ],
        let helperSymbol = sema.symbols.lookupAll(fqName: [
            interner.intern("kotlinx"), interner.intern("coroutines"), interner.intern("__kkScopeContext"),
        ]).first(where: { sema.symbols.symbol($0)?.kind == .function }),
        driver.ctx.activeFunctionSymbol() != helperSymbol,
        let helperInfo = sema.symbols.symbol(helperSymbol)
        else { return nil }
        guard let result = existingResult ?? arena?.appendTemporary(type: resultType) else { return nil }
        instructions.append(.call(symbol: helperSymbol, callee: helperInfo.name, arguments: [loweredReceiverID], result: result, canThrow: true))
        return result
    }

    func tryResolvePropertyAccessorVirtualDispatch(
        propertySymbol: SymbolID,
        receiverExpr: ExprID,
        receiverTypeOverride: TypeID? = nil,
        accessorKind: PropertyAccessorKind,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> (accessorSymbol: SymbolID, dispatch: KIRDispatchKind)? {
        if case .superRef = ast.arena.expr(receiverExpr) {
            return nil
        }
        let receiverType = receiverTypeOverride
            ?? sema.bindings.exprTypes[receiverExpr]
            ?? sema.types.anyType
        if MemberRuntimeDispatch.rangeReceiverKind(
            for: receiverType,
            sema: sema,
            interner: interner
        ) != nil {
            return nil
        }
        return resolvePropertyAccessorVirtualDispatch(
            propertySymbol: propertySymbol,
            accessorKind: accessorKind,
            sema: sema
        )
    }

    func resolvePropertyAccessorVirtualDispatch(
        propertySymbol: SymbolID,
        accessorKind: PropertyAccessorKind,
        sema: SemaModule
    ) -> (accessorSymbol: SymbolID, dispatch: KIRDispatchKind)? {
        guard let propInfo = sema.symbols.symbol(propertySymbol),
              let ownerID = sema.symbols.parentSymbol(for: propertySymbol),
              let ownerInfo = sema.symbols.symbol(ownerID),
              ownerInfo.kind == .class,
              (propInfo.flags.contains(.openType)
                  || propInfo.flags.contains(.abstractType)
                  || propInfo.flags.contains(.overrideMember)
                  || ownerInfo.flags.contains(.abstractType)),
              (propInfo.flags.contains(.abstractType)
                  || ownerInfo.flags.contains(.abstractType)
                  || !sema.symbols.directSubtypes(of: ownerID).isEmpty),
              let layout = sema.symbols.nominalLayout(for: ownerID)
        else {
            return nil
        }
        let accessorSymbol = SyntheticSymbolScheme.propertyAccessorSymbol(for: propertySymbol, kind: accessorKind)
        guard let slot = layout.vtableSlots[accessorSymbol] else {
            return nil
        }
        let implementationSymbol: SymbolID = switch accessorKind {
        case .getter: sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol) ?? accessorSymbol
        case .setter: sema.symbols.extensionPropertySetterAccessor(for: propertySymbol) ?? accessorSymbol
        }
        return (implementationSymbol, .vtable(slot: slot))
    }

    func lowerConstMemberReceiverIfNeeded(
        exprID: ExprID,
        receiverExpr: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) {
        guard !sema.bindings.isFQNQualifiedValueExpr(exprID),
              !isNominalQualifierReceiver(receiverExpr, ast: ast, sema: sema)
        else {
            return
        }
        _ = driver.lowerExpr(
            receiverExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    private func isNominalQualifierReceiver(_ expr: ExprID, ast: ASTModule, sema: SemaModule) -> Bool {
        switch ast.arena.expr(expr) {
        case .nameRef:
            let symbol = sema.bindings.identifierSymbol(for: expr)
                ?? bareNameRefClassLikeSymbol(expr, ast: ast, sema: sema)
            guard let symbol else {
                return true
            }
            return isClassLikeQualifierSymbol(symbol, sema: sema)

        case let .memberCall(ownerExpr, _, _, args, _):
            guard args.isEmpty else { return false }
            if let symbol = sema.bindings.identifierSymbol(for: expr) {
                return isClassLikeQualifierSymbol(symbol, sema: sema)
            }
            guard let ownerSymbol = sema.bindings.identifierSymbol(for: ownerExpr)
                      ?? bareNameRefClassLikeSymbol(ownerExpr, ast: ast, sema: sema),
                  isClassLikeQualifierSymbol(ownerSymbol, sema: sema),
                  let nestedSymbol = nestedClassLikeMemberSymbol(
                      expr, ownerSymbol: ownerSymbol, ast: ast, sema: sema
                  )
            else {
                return false
            }
            return isClassLikeQualifierSymbol(nestedSymbol, sema: sema)

        default:
            return false
        }
    }

    private func isUnboundNameRef(_ expr: ExprID, ast: ASTModule, sema: SemaModule) -> Bool {
        guard case .nameRef = ast.arena.expr(expr) else { return false }
        return sema.bindings.identifierSymbol(for: expr) == nil
    }

    private func isClassLikeQualifierSymbol(_ symbol: SymbolID, sema: SemaModule) -> Bool {
        switch sema.symbols.symbol(symbol)?.kind {
        case .class, .interface, .object, .enumClass, .annotationClass:
            true
        default:
            false
        }
    }

    func tryLowerObjectMemberPropertyRead(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.isEmpty else { return nil }
        let chosenSym = sema.bindings.callBindings[exprID]?.chosenCallee
        let valueSym = chosenSym ?? sema.bindings.identifierSymbol(for: exprID)
        guard let valueSym,
              let info = sema.symbols.symbol(valueSym),
              info.kind == .property,
              // KUU-555: a local `object`'s member properties keep
              // `.object`-parented symbols too, but their storage lives in
              // the materialized instance's field array — reading them must
              // continue to `tryLowerObjectLiteralStoredPropertyRead`'s
              // field-offset load, not the object-global slot this path
              // emits for file-scope object members.
              !sema.bindings.isObjectLiteralPropertySymbol(valueSym),
              let parent = sema.symbols.parentSymbol(for: valueSym),
              sema.symbols.symbol(parent)?.kind == .object
        else { return nil }
        if info.flags.contains(.constValue),
           let constant = sema.symbols.constValueExprKind(for: valueSym)
        {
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
            let propType = sema.bindings.exprTypes[exprID]
                ?? sema.symbols.propertyType(for: valueSym)
                ?? sema.types.anyType
            let id = arena.appendExpr(constant, type: propType)
            instructions.append(.constValue(result: id, value: constant))
            return id
        }
        let isFQNQualifiedValue = sema.bindings.isFQNQualifiedValueExpr(exprID)
        let receiverIsUnboundNameRef = isUnboundNameRef(receiverExpr, ast: ast, sema: sema)
        let receiverIsNestedObjectQualifier: Bool = {
            guard case let .memberCall(ownerExpr, _, _, args, _) = ast.arena.expr(receiverExpr),
                  args.isEmpty,
                  let ownerSymbol = sema.bindings.identifierSymbol(for: ownerExpr)
                      ?? bareNameRefClassLikeSymbol(ownerExpr, ast: ast, sema: sema),
                  let nestedSymbol = nestedClassLikeMemberSymbol(
                      receiverExpr, ownerSymbol: ownerSymbol, ast: ast, sema: sema
                  ),
                  sema.symbols.symbol(nestedSymbol)?.kind == .object,
                  let nestedOwner = sema.symbols.parentSymbol(for: nestedSymbol),
                  let nestedOwnerKind = sema.symbols.symbol(nestedOwner)?.kind,
                  nestedOwnerKind == .class || nestedOwnerKind == .object
            else {
                return false
            }
            return true
        }()
        let loweredReceiverID: KIRExprID?
        if !objectMemberPropertyUsesGetterAccessor(valueSym, sema: sema),
           !isFQNQualifiedValue,
           !receiverIsUnboundNameRef,
           !receiverIsNestedObjectQualifier
        {
            loweredReceiverID = driver.lowerExpr(
                receiverExpr,
                ast: ast, sema: sema, arena: arena, interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        } else {
            loweredReceiverID = nil
        }
        driver.emitObjectLazyInitGuardIfNeeded(
            objectSymbol: parent, arena: arena, sema: sema, interner: interner, instructions: &instructions
        )
        let knownNames = KnownCompilerNames(interner: interner)
        if let parentInfo = sema.symbols.symbol(parent),
           parentInfo.name == knownNames.charsets,
           parentInfo.fqName == knownNames.kotlinTextCharsetsFQName,
           !sema.symbols.isSourceBackedSymbol(valueSym)
        {
            let runtimeCallee = interner.intern("__kk_charset_\(interner.resolve(info.name).lowercased())")
            let result = arena.appendTemporary(type: sema.bindings.exprTypes[exprID]
                    ?? sema.symbols.propertyType(for: valueSym)
                    ?? sema.types.anyType
            )
            instructions.append(.call(callee: runtimeCallee, arguments: [], result: result, canThrow: false))
            return result
        }
        let propType = sema.bindings.exprTypes[exprID]
            ?? sema.symbols.propertyType(for: valueSym)
            ?? sema.types.anyType
        return lowerObjectMemberPropertyReadValue(
            propertySymbol: valueSym,
            receiverExpr: receiverExpr,
            loweredReceiverID: loweredReceiverID,
            resultType: propType,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            isFQNQualifiedValue: isFQNQualifiedValue,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    private func objectMemberPropertyUsesGetterAccessor(
        _ propertySymbol: SymbolID,
        sema: SemaModule
    ) -> Bool {
        sema.symbols.propertyHasCustomGetter(for: propertySymbol)
            || sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol) != nil
            || sema.symbols.classDelegationForwardingPropertyInfo(for: propertySymbol) != nil
            || sema.symbols.delegateGetValueSymbol(for: propertySymbol) != nil
    }

    func lowerObjectMemberPropertyReadValue(
        propertySymbol: SymbolID,
        receiverExpr: ExprID,
        loweredReceiverID: KIRExprID?,
        resultType: TypeID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        isFQNQualifiedValue: Bool = false,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        // Object-member delegated properties have generated getter accessors
        // too. Reading their backing global bypasses getValue and can return a
        // stale default value after setValue has updated the delegate.
        if objectMemberPropertyUsesGetterAccessor(propertySymbol, sema: sema) {
            let receiverID: KIRExprID
            let receiverIsUnboundNameRef = isUnboundNameRef(receiverExpr, ast: ast, sema: sema)
            if let loweredReceiverID {
                receiverID = loweredReceiverID
            } else if isFQNQualifiedValue || receiverIsUnboundNameRef,
                      let ownerSymbol = sema.symbols.parentSymbol(for: propertySymbol)
            {
                let ownerType = sema.types.make(.classType(ClassType(
                    classSymbol: ownerSymbol, args: [], nullability: .nonNull
                )))
                receiverID = arena.appendExpr(.symbolRef(ownerSymbol), type: ownerType)
                instructions.append(.constValue(result: receiverID, value: .symbolRef(ownerSymbol)))
            } else {
                receiverID = driver.lowerExpr(
                    receiverExpr,
                    ast: ast, sema: sema, arena: arena, interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions
                )
            }
            let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
            let result = arena.appendTemporary(type: resultType)
            appendPropertyGetterCall(
                getterSymbol: getterSymbol,
                receiver: receiverID,
                callExprID: nil,
                result: result,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            return result
        }
        let storageSymbol: SymbolID
        if sema.symbols.parentSymbol(for: propertySymbol).flatMap({ sema.symbols.symbol($0) })?.kind == .object,
           let backingField = sema.symbols.backingFieldSymbol(for: propertySymbol)
        {
            storageSymbol = backingField
        } else {
            storageSymbol = propertySymbol
        }
        let id = arena.appendExpr(.symbolRef(storageSymbol), type: resultType)
        instructions.append(.loadGlobal(result: id, symbol: storageSymbol))
        return wrapLateinitReadIfNeeded(
            id,
            symbol: propertySymbol,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    func tryLowerObjectLiteralStoredPropertyRead(
        _ exprID: ExprID,
        loweredReceiverID: KIRExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.isEmpty,
              let propertySymbol = sema.bindings.identifierSymbol(for: exprID),
              sema.bindings.isObjectLiteralPropertySymbol(propertySymbol)
        else {
            return nil
        }

        let resultType = sema.bindings.exprTypes[exprID] ?? sema.symbols.propertyType(for: propertySymbol) ?? sema.types.anyType
        if objectLiteralPropertyUsesAccessor(propertySymbol, ast: ast, sema: sema) {
            if let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol) {
                let result = arena.appendTemporary(type: resultType)
                appendPropertyGetterCall(
                    getterSymbol: getterSymbol,
                    receiver: loweredReceiverID,
                    callExprID: exprID,
                    result: result,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                return result
            }
            let result = arena.appendTemporary(type: resultType)
            instructions.append(.call(
                symbol: propertySymbol,
                callee: interner.intern("get"),
                arguments: [loweredReceiverID],
                result: result,
                canThrow: false
            ))
            return result
        }

        guard let ownerSymbol = sema.symbols.parentSymbol(for: propertySymbol),
              let fieldOffset = sema.symbols.nominalLayout(for: ownerSymbol)?.fieldOffsets[
                  sema.symbols.backingFieldSymbol(for: propertySymbol) ?? propertySymbol
              ]
        else {
            return nil
        }

        return emitStoredPropertyFieldRead(
            receiver: loweredReceiverID, fieldOffset: fieldOffset, propertySymbol: propertySymbol,
            resultType: resultType,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
    }

    func tryLowerStoredMemberPropertyRead(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        loweredReceiverID: KIRExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        resultTypeOverride: TypeID? = nil,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.isEmpty,
              let propertySymbol = sema.bindings.identifierSymbol(for: exprID)
                  ?? sema.bindings.callBindings[exprID]?.chosenCallee,
              sema.symbols.symbol(propertySymbol)?.kind == .property,
              !isExplicitRangeExtremumBoundAsProperty(
                  exprID, property: propertySymbol, ast: ast, sema: sema, interner: interner
              )
        else {
            return nil
        }
        let readResultType = resultTypeOverride ?? sema.bindings.exprTypes[exprID]
            ?? sema.symbols.propertyType(for: propertySymbol)
            ?? sema.types.anyType
        return lowerStoredMemberPropertyReadValue(
            propertySymbol: propertySymbol,
            callExprID: exprID,
            receiverExpr: receiverExpr,
            loweredReceiverID: loweredReceiverID,
            resultType: readResultType,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    func lowerStoredMemberPropertyReadValue(
        propertySymbol: SymbolID,
        callExprID: ExprID? = nil,
        receiverExpr: ExprID,
        loweredReceiverID: KIRExprID,
        resultType: TypeID,
        receiverTypeOverride: TypeID? = nil,
        isSuperQualifiedReceiverOverride: Bool? = nil,
        callBindingOverride: CallBinding? = nil,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        // KUU-3670: a property whose declared type erases to a non-reified
        // type parameter crosses the read boundary in its raw erased
        // representation (a heap handle), not the claim site's substituted
        // representation. Materializing `val s: T` directly into a `String`
        // result would reinterpret a foreign object before the boundary
        // checkcast emitted by `checkedErasedGenericCallResult` can reject
        // it, so the read produces the erased slot type and the claim-side
        // cast performs the conversion.
        let resultType: TypeID = if let declaredType = sema.symbols.propertyType(for: propertySymbol),
                                    kirIsNonReifiedErasedABIType(declaredType, sema: sema)
        {
            sema.types.nullableAnyType
        } else {
            resultType
        }
        let isSuperQualifiedReceiver: Bool
        if let isSuperQualifiedReceiverOverride {
            isSuperQualifiedReceiver = isSuperQualifiedReceiverOverride
        } else if case .superRef = ast.arena.expr(receiverExpr) {
            isSuperQualifiedReceiver = true
        } else {
            isSuperQualifiedReceiver = false
        }
        let isCheckedPropertyReadExpression: Bool = if let callExprID,
                                                        !ast.arena.isExplicitCall(callExprID),
                                                        case let .memberCall(_, _, _, args, _) = ast.arena.expr(callExprID)
        {
            args.isEmpty
        } else {
            false
        }
        let propertyCallResultType: TypeID = if isCheckedPropertyReadExpression,
                                                let callExprID,
                                                kirShouldCheckErasedGenericCallResult(
                                                    exprID: callExprID,
                                                    boundType: resultType,
                                                    sema: sema,
                                                    erasedLambdaReturnClaims: driver.ctx.erasedLambdaReturnClaimStack
                                                )
        {
            sema.types.nullableAnyType
        } else {
            resultType
        }
        if !isSuperQualifiedReceiver, let result = tryLowerCoroutineElementKeyRead(
            propertySymbol: propertySymbol, loweredReceiverID: loweredReceiverID,
            resultType: propertyCallResultType, arena: arena, sema: sema, interner: interner,
            instructions: &instructions
        ) { return result }
        if let result = tryLowerCoroutineScopeContextRead(
            propertySymbol: propertySymbol, loweredReceiverID: loweredReceiverID,
            resultType: propertyCallResultType, arena: arena, sema: sema, interner: interner,
            instructions: &instructions
        ) { return result }
        if sema.symbols.extensionPropertyReceiverType(for: propertySymbol) != nil,
           let getter = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
        {
            let result = arena.appendTemporary(type: propertyCallResultType)
            if !isSuperQualifiedReceiver,
               !kirIsRuntimeBridgedCallee(getter, sema: sema),
               let owner = sema.symbols.parentSymbol(for: propertySymbol),
               sema.symbols.symbol(owner)?.kind == .interface,
               let slot = kirInterfacePropertyGetterSlot(
                   interfaceProperty: propertySymbol, interfaceSymbol: owner, sema: sema,
                   interner: interner, cache: driver.ctx.nominalDispatchCache
               ),
               let dispatchReceiver = memberExtensionDispatchReceiver(
                   for: getter,
                   callExprID: callExprID,
                   dispatchReceiverSymbol: callBindingOverride?.dispatchReceiverSymbol,
                   sema: sema, arena: arena,
                   interner: interner, instructions: &instructions
               ) {
                let typeID = RuntimeTypeCheckToken.stableNominalTypeID(
                    symbol: owner, sema: sema, interner: interner
                )
                instructions.append(.virtualCall(
                    symbol: getter, callee: interner.intern("get"), receiver: dispatchReceiver,
                    arguments: [loweredReceiverID], result: result, canThrow: false,
                    dispatch: .itableDynamic(interfaceTypeID: typeID, methodSlot: slot)
                ))
            } else if !isSuperQualifiedReceiver,
               let (accessor, dispatch) = resolvePropertyAccessorVirtualDispatch(
                   propertySymbol: propertySymbol, accessorKind: .getter, sema: sema
               ) {
                appendPropertyGetterCall(
                    getterSymbol: accessor, dispatch: dispatch,
                    receiver: loweredReceiverID, callExprID: callExprID,
                    bindingOverride: callBindingOverride,
                    result: result, sema: sema, arena: arena,
                    interner: interner, instructions: &instructions
                )
            } else {
                appendPropertyGetterCall(
                    getterSymbol: getter, receiver: loweredReceiverID, callExprID: callExprID,
                    bindingOverride: callBindingOverride,
                    result: result,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
            }
            return result
        }
        guard let ownerSymbol = sema.symbols.parentSymbol(for: propertySymbol),
              let ownerInfo = sema.symbols.symbol(ownerSymbol)
        else {
            return nil
        }
        if ownerInfo.kind == .object {
            return lowerObjectMemberPropertyReadValue(
                propertySymbol: propertySymbol,
                receiverExpr: receiverExpr,
                loweredReceiverID: loweredReceiverID,
                resultType: propertyCallResultType,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }
        if enumClassOwnerSymbol(forEntryField: ownerSymbol, sema: sema) != nil,
           let propertyInfo = sema.symbols.symbol(propertySymbol),
           propertyInfo.kind == .property,
           let getterPlaceholder = enumPropertyGetterPlaceholder(
               for: propertySymbol, sema: sema, interner: interner
           )
        {
            let result = arena.appendTemporary(type: propertyCallResultType)
            instructions.append(.call(callee: getterPlaceholder, arguments: [loweredReceiverID], result: result, canThrow: false))
            return result
        }
        guard ownerInfo.kind == .class || ownerInfo.kind == .interface
            || ownerInfo.kind == .enumClass || ownerInfo.kind == .annotationClass
        else {
            return nil
        }

        // KSP-933: ArrayList is a concrete list class, but inherited
        // Collection.size can otherwise look like a stored field on the
        // source-backed nominal class. Let the list runtime fallback handle
        // the property instead of indexing the opaque collection handle.
        let receiverType = receiverTypeOverride
            ?? sema.bindings.exprTypes[receiverExpr]
            ?? sema.types.anyType
        let isRuntimeRangeReceiver = MemberRuntimeDispatch.rangeReceiverKind(
            for: receiverType,
            sema: sema,
            interner: interner
        ) != nil
        if isConcreteListLikeType(receiverType, sema: sema, interner: interner) {
            return nil
        }

        let knownNames = KnownCompilerNames(interner: interner)
        if ownerInfo.fqName.isEmpty
            || ownerInfo.fqName == [interner.intern("kotlin"), ownerInfo.name],
           knownNames.isArrayLikeName(ownerInfo.name)
        {
            return nil
        }

        // HashSet inherits synthetic collection properties while its storage is
        // a RuntimeSetBox, not a nominal object-field array. Keep size and
        // isEmpty on the shared collection dispatch path for the source-backed
        // HashSet surface, including when the receiver comes from a .kklib.
        let hashSetFQName = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("HashSet")
        ]
        if let propertyInfo = sema.symbols.symbol(propertySymbol),
           propertyInfo.name == interner.intern("size")
               || propertyInfo.name == interner.intern("isEmpty"),
           let receiverType = arena.exprType(loweredReceiverID),
           let (_, receiverSymbol) = resolveClassTypeSymbol(
               sema.types.makeNonNullable(receiverType), sema: sema
           ),
           receiverSymbol.fqName == hashSetFQName
        {
            return nil
        }

        // Runtime-backed interface properties (for example Collection.size)
        // may now carry a bundled source declaration while retaining their
        // external ABI link. Keep those reads on the direct bridge path below;
        // registering them as source property getters would require runtime
        // boxes to provide an itable getter they do not own.
        if let externalLinkName = sema.symbols.externalLinkName(for: propertySymbol),
           !externalLinkName.isEmpty
        {
            // A source-backed BroadcastChannel overrides the runtime channel
            // property bridges; keep the read on the interface itable path so
            // the override's getter runs instead of kk_channel_* (KUU-4376).
            let isBroadcastChannelBridgeRead =
                isChannelRuntimeBridgeName(externalLinkName)
                && isBroadcastChannelReceiverType(
                    receiverType, sema: sema, interner: interner
                )
            if !isBroadcastChannelBridgeRead {
                return nil
            }
        }

        if !isSuperQualifiedReceiver,
           let (_, receiverClassSymbol) = resolveClassTypeSymbol(
               sema.types.makeNonNullable(receiverType), sema: sema
           ),
           receiverClassSymbol.kind == .enumClass
        {
            let getter = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
            if let dispatch = kirEnumEntryDispatchHelper(
                for: getter,
                in: receiverClassSymbol.id,
                sema: sema,
                interner: interner
            ), let dispatchInfo = sema.symbols.symbol(dispatch) {
                let result = arena.appendTemporary(type: resultType)
                instructions.append(.call(
                    symbol: dispatch,
                    callee: dispatchInfo.name,
                    arguments: [loweredReceiverID],
                    result: result,
                    canThrow: true
                ))
                return result
            }
        }

        // KSP-928: an abstract/open class property is a getter dispatch point,
        // not an instance field or a direct abstract getter stub. In
        // particular, AbstractMap's skeletal methods must observe a concrete
        // subclass's `entries` override.
        // KUU-556: HashMap.kt is now `open` so LinkedHashMap can subclass it.
        // That gives HashMap its first-ever direct subtype, which makes the
        // condition below (KSP-928's abstract/open-property vtable dispatch)
        // start matching HashMap's own materialized realization of the four
        // Map interface properties it never overrides in source
        // (size/keys/values/entries -- @KsSymbolName isn't wired for
        // `.property` symbols yet, so only Map's original declaration carries
        // the external link). LayoutSynthesis assigns the HashMap realization
        // a vtable slot, but every Map-family value shares one RuntimeMapBox
        // representation with no true per-class vtable. Dispatching through
        // that slot therefore panics instead of reaching the Map bridge.
        let isHashMapRealizedRuntimeBridgedMapProperty =
            ownerInfo.fqName == [
                interner.intern("kotlin"),
                interner.intern("collections"),
                interner.intern("HashMap"),
            ]
            && [
                interner.intern("size"), interner.intern("keys"),
                interner.intern("values"), interner.intern("entries"),
            ].contains(sema.symbols.symbol(propertySymbol)?.name ?? interner.intern(""))
        if !isSuperQualifiedReceiver,
           ownerInfo.fqName == ["kotlinx", "coroutines", "MainCoroutineDispatcher"].map(interner.intern),
           sema.symbols.symbol(propertySymbol)?.name == interner.intern("immediate"),
           let getterSlot = sema.symbols.nominalLayout(for: ownerSymbol)?.vtableSlots[
               SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
           ]
        {
            let slot = emitConstant(.intLiteral(Int64(getterSlot)), type: sema.types.intType, arena: arena, into: &instructions)
            let result = arena.appendTemporary(type: propertyCallResultType)
            instructions.append(.call(
                callee: interner.intern("__kk_dispatcher_immediate"),
                arguments: [loweredReceiverID, slot], result: result,
                canThrow: true
            ))
            return result
        }

        if ownerInfo.kind == .class,
           !isSuperQualifiedReceiver,
           !isRuntimeRangeReceiver,
           !isHashMapRealizedRuntimeBridgedMapProperty,
           !sema.symbols.directSubtypes(of: ownerSymbol).isEmpty,
           let propertyInfo = sema.symbols.symbol(propertySymbol),
           let getterSlot = sema.symbols.nominalLayout(for: ownerSymbol)?.vtableSlots[
               SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
           ],
           propertyInfo.flags.contains(.abstractType)
               || propertyInfo.flags.contains(.openType)
        {
            let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
            let result = arena.appendTemporary(type: propertyCallResultType)
            appendVirtualPropertyGetterCall(
                getterSymbol: getterSymbol,
                getterSlot: getterSlot,
                receiver: loweredReceiverID,
                callExprID: callExprID,
                bindingOverride: callBindingOverride,
                result: result,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            return result
        }

        if memberPropertyUsesAccessor(propertySymbol, ast: ast, sema: sema) {
            if !isHashMapRealizedRuntimeBridgedMapProperty,
               let (accessorSymbol, dispatch) = tryResolvePropertyAccessorVirtualDispatch(
                propertySymbol: propertySymbol,
                receiverExpr: receiverExpr,
                receiverTypeOverride: receiverTypeOverride,
                accessorKind: .getter,
                ast: ast,
                sema: sema,
                interner: interner
            ) {
                let result = arena.appendTemporary(type: propertyCallResultType)
                appendPropertyGetterCall(
                    getterSymbol: accessorSymbol, dispatch: dispatch,
                    receiver: loweredReceiverID, callExprID: callExprID,
                    bindingOverride: callBindingOverride,
                    result: result, sema: sema, arena: arena,
                    interner: interner, instructions: &instructions
                )
                return result
            }
            let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
            let getterUsesRuntimeBridge = kirIsRuntimeBridgedCallee(getterSymbol, sema: sema)
            let isBroadcastChannelBridgeRead = getterUsesRuntimeBridge
                && isChannelRuntimeBridgeCallee(propertySymbol, sema: sema)
                && isBroadcastChannelReceiverType(receiverType, sema: sema, interner: interner)
            if isSuperQualifiedReceiver || ownerInfo.kind != .interface
                || (getterUsesRuntimeBridge && !isBroadcastChannelBridgeRead)
            {
                let result = arena.appendTemporary(type: propertyCallResultType)
                appendPropertyGetterCall(
                    getterSymbol: getterSymbol,
                    receiver: loweredReceiverID,
                    callExprID: callExprID,
                    bindingOverride: callBindingOverride,
                    result: result,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                return result
            }
        }

        if ownerInfo.kind == .interface {
            return tryLowerInterfaceItablePropertyGetterRead(
                propertySymbol: propertySymbol,
                loweredReceiverID: loweredReceiverID,
                resultType: propertyCallResultType,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
        }

        if ownerInfo.kind == .enumClass,
           let propertyInfo = sema.symbols.symbol(propertySymbol),
           propertyInfo.kind == .property || propertyInfo.kind == .field
        {
            if propertyInfo.flags.contains(.static) {
                let result = arena.appendExpr(.symbolRef(propertySymbol), type: propertyCallResultType)
                instructions.append(.constValue(result: result, value: .symbolRef(propertySymbol)))
                return result
            }
            let propertyName = propertyInfo.name
            let helperName = interner.intern("$enumConstructorProperty$\(ownerSymbol.rawValue)$\(interner.resolve(propertyName))")
            let result = arena.appendTemporary(type: propertyCallResultType)
            instructions.append(.call(callee: helperName, arguments: [loweredReceiverID], result: result, canThrow: false))
            return result
        }

        if let (accessorSymbol, dispatch) = tryResolvePropertyAccessorVirtualDispatch(
            propertySymbol: propertySymbol,
            receiverExpr: receiverExpr,
            receiverTypeOverride: receiverTypeOverride,
            accessorKind: .getter,
            ast: ast,
            sema: sema,
            interner: interner
        ) {
            let result = arena.appendTemporary(type: propertyCallResultType)
            appendPropertyGetterCall(
                getterSymbol: accessorSymbol, dispatch: dispatch,
                receiver: loweredReceiverID, callExprID: callExprID,
                bindingOverride: callBindingOverride,
                result: result, sema: sema, arena: arena,
                interner: interner, instructions: &instructions
            )
            return result
        }

        guard let fieldOffset = sema.symbols.nominalLayout(for: ownerSymbol)?.fieldOffsets[
            sema.symbols.backingFieldSymbol(for: propertySymbol) ?? propertySymbol
        ] else {
            return nil
        }

        return emitStoredPropertyFieldRead(
            receiver: loweredReceiverID, fieldOffset: fieldOffset, propertySymbol: propertySymbol,
            resultType: propertyCallResultType,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
    }

    func tryLowerInterfaceItablePropertyGetterRead(
        propertySymbol: SymbolID,
        loweredReceiverID: KIRExprID,
        resultType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        openEndpoint: LinkedOpenRangeEndpoint? = nil,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        if let result = tryLowerCoroutineElementKeyRead(
            propertySymbol: propertySymbol, loweredReceiverID: loweredReceiverID,
            resultType: resultType, arena: arena, sema: sema, interner: interner,
            instructions: &instructions
        ) { return result }
        if let result = tryLowerCoroutineScopeContextRead(
            propertySymbol: propertySymbol, loweredReceiverID: loweredReceiverID,
            resultType: resultType, arena: arena, sema: sema, interner: interner,
            instructions: &instructions
        ) { return result }
        guard let propertyInfo = sema.symbols.symbol(propertySymbol),
              let ownerSymbol = sema.symbols.parentSymbol(for: propertySymbol),
              let ownerInfo = sema.symbols.symbol(ownerSymbol),
              ownerInfo.kind == .interface,
              (propertyInfo.declSite != nil
                  || propertyInfo.flags.contains(.importedLibrary)
                  || ownerInfo.fqName == ["kotlin", "ranges", "ClosedFloatingPointRange"].map(interner.intern)),
              let methodSlot = kirInterfacePropertyGetterSlot(
                  interfaceProperty: propertySymbol,
                  interfaceSymbol: ownerSymbol,
                  sema: sema,
                  interner: interner,
                  cache: driver.ctx.nominalDispatchCache
              )
        else {
            return nil
        }
        // KUU-4454: an implicit-receiver read of an interface property
        // declared on an *enclosing* class must dispatch on the `$outer`
        // instance, not the inner `this`. Resolve only after the
        // applicability guard so speculative callers never emit stray
        // `$outer` hops for properties this path will not handle.
        let loweredReceiverID = resolvePropertyOwnerReceiver(
            loweredReceiverID,
            ownerOf: propertySymbol,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        let interfaceTypeID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: ownerSymbol, sema: sema, interner: interner
        )
        let getterSymbol = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
        let result = arena.appendTemporary(type: resultType)
        let annotationEndLabel = emitRuntimeKAnnotatedElementAnnotationsFastPath(
            propertyInfo: propertyInfo, ownerInfo: ownerInfo,
            loweredReceiverID: loweredReceiverID, result: result,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
        if emitRuntimeKClassConstructorsFastPath(
            propertyInfo: propertyInfo,
            ownerInfo: ownerInfo,
            loweredReceiverID: loweredReceiverID,
            result: result,
            interner: interner,
            instructions: &instructions
        ) {
            return result
        }
        if emitRuntimeKClassMemberPropertyFastPath(
            propertyInfo: propertyInfo,
            ownerInfo: ownerInfo,
            loweredReceiverID: loweredReceiverID,
            result: result,
            interner: interner,
            instructions: &instructions
        ) {
            return result
        }
        let runtimeKTypeParameterNameEndLabel = emitRuntimeKTypeParameterNameFastPath(
            propertyInfo: propertyInfo,
            ownerInfo: ownerInfo,
            loweredReceiverID: loweredReceiverID,
            result: result,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        let runtimeNameEndLabel = emitRuntimeKCallableNameFastPath(
            propertyInfo: propertyInfo,
            ownerInfo: ownerInfo,
            loweredReceiverID: loweredReceiverID,
            result: result,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        let rangeEndLabel = emitRuntimeRangeEndpointFastPath(
            propertyInfo: propertyInfo, ownerInfo: ownerInfo,
            loweredReceiverID: loweredReceiverID, result: result,
            resultType: resultType, sema: sema, arena: arena,
            interner: interner, openEndpoint: openEndpoint,
            instructions: &instructions
        )
        instructions.append(.virtualCall(
            symbol: getterSymbol,
            callee: interner.intern("get"),
            receiver: loweredReceiverID,
            arguments: [],
            result: result,
            canThrow: false,
            dispatch: .itableDynamic(interfaceTypeID: interfaceTypeID, methodSlot: methodSlot)
        ))
        if let runtimeKTypeParameterNameEndLabel {
            instructions.append(.label(runtimeKTypeParameterNameEndLabel))
        }
        if let runtimeNameEndLabel {
            instructions.append(.label(runtimeNameEndLabel))
        }
        if let rangeEndLabel {
            instructions.append(.label(rangeEndLabel))
        }
        if let annotationEndLabel {
            instructions.append(.label(annotationEndLabel))
        }
        return result
    }

    /// Runtime KTypeParameter boxes need a typed String fast path on AArch64,
    /// where a Swift C shim cannot synthesize the source interface's flattened
    /// String aggregate return value.
    private func emitRuntimeKTypeParameterNameFastPath(
        propertyInfo: SemanticSymbol,
        ownerInfo: SemanticSymbol,
        loweredReceiverID: KIRExprID,
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Int32? {
        guard ownerInfo.fqName == ["kotlin", "reflect", "KTypeParameter"].map(interner.intern),
              interner.resolve(propertyInfo.name) == "name"
        else {
            return nil
        }

        let isRuntime = emitNonThrowingCall(
            callee: interner.intern("__kk_ktypeparameter_is_runtime"),
            arg: loweredReceiverID,
            resultType: sema.types.intType,
            arena: arena,
            into: &instructions
        )
        let runtimeLabel = driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        let interfaceLabel = driver.ctx.makeLoopLabel()
        let one = emitConstant(.intLiteral(1), type: sema.types.intType, arena: arena, into: &instructions)
        instructions.append(.jumpIfEqual(lhs: isRuntime, rhs: one, target: runtimeLabel))
        instructions.append(.jump(interfaceLabel))
        instructions.append(.label(runtimeLabel))
        emitNonThrowingCall(
            callee: interner.intern("__kk_ktypeparameter_get_name"),
            arg: loweredReceiverID,
            result: result,
            into: &instructions
        )
        instructions.append(.jump(endLabel))
        instructions.append(.label(interfaceLabel))
        return endLabel
    }

    private func emitRuntimeKAnnotatedElementAnnotationsFastPath(
        propertyInfo: SemanticSymbol, ownerInfo: SemanticSymbol,
        loweredReceiverID: KIRExprID, result: KIRExprID,
        sema: SemaModule, arena: KIRArena, interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Int32? {
        guard ownerInfo.fqName == ["kotlin", "reflect", "KAnnotatedElement"].map(interner.intern),
              interner.resolve(propertyInfo.name) == "annotations" else { return nil }
        let isClass = emitNonThrowingCall(
            callee: interner.intern("__kk_kclass_is_runtime"), arg: loweredReceiverID,
            resultType: sema.types.intType, arena: arena, into: &instructions
        )
        let one = emitConstant(.intLiteral(1), type: sema.types.intType, arena: arena, into: &instructions)
        let classLabel = driver.ctx.makeLoopLabel()
        let callableLabel = driver.ctx.makeLoopLabel()
        let parameterLabel = driver.ctx.makeLoopLabel()
        let typeLabel = driver.ctx.makeLoopLabel()
        let interfaceLabel = driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        instructions.append(.jumpIfEqual(lhs: isClass, rhs: one, target: classLabel))
        let isCallable = emitNonThrowingCall(
            callee: interner.intern("__kk_kcallable_is_runtime"), arg: loweredReceiverID,
            resultType: sema.types.intType, arena: arena, into: &instructions
        )
        instructions.append(.jumpIfEqual(lhs: isCallable, rhs: one, target: callableLabel))
        let isParameter = emitNonThrowingCall(
            callee: interner.intern("__kk_kparameter_is_runtime"), arg: loweredReceiverID,
            resultType: sema.types.intType, arena: arena, into: &instructions
        )
        instructions.append(.jumpIfEqual(lhs: isParameter, rhs: one, target: parameterLabel))
        let isType = emitNonThrowingCall(
            callee: interner.intern("__kk_ktype_is_runtime"), arg: loweredReceiverID,
            resultType: sema.types.intType, arena: arena, into: &instructions
        )
        instructions.append(.jumpIfEqual(lhs: isType, rhs: one, target: typeLabel))
        instructions.append(.jump(interfaceLabel))
        instructions.append(.label(classLabel))
        // Native reads must materialize producer-owned annotation instances.
        // The legacy entry points return metadata boxes and cannot satisfy
        // typed casts, property getters, or annotation equality.
        instructions.append(.call(callee: interner.intern("__kk_kclass_get_annotations_typed"),
                                  arguments: [loweredReceiverID], result: result,
                                  canThrow: true))
        instructions.append(.jump(endLabel))
        instructions.append(.label(callableLabel))
        instructions.append(.call(callee: interner.intern("__kk_kcallable_get_annotations_typed"),
                                  arguments: [loweredReceiverID], result: result,
                                  canThrow: true))
        instructions.append(.jump(endLabel))
        instructions.append(.label(parameterLabel))
        instructions.append(.call(callee: interner.intern("__kk_kparameter_get_annotations_typed"),
                                  arguments: [loweredReceiverID], result: result,
                                  canThrow: true))
        instructions.append(.jump(endLabel))
        instructions.append(.label(typeLabel))
        instructions.append(.call(callee: interner.intern("__kk_ktype_get_annotations_typed"),
                                  arguments: [loweredReceiverID], result: result,
                                  canThrow: true))
        instructions.append(.jump(endLabel))
        instructions.append(.label(interfaceLabel))
        return endLabel
    }

    private func emitRuntimeKClassConstructorsFastPath(
        propertyInfo: SemanticSymbol,
        ownerInfo: SemanticSymbol,
        loweredReceiverID: KIRExprID,
        result: KIRExprID,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Bool {
        guard ownerInfo.fqName == KnownCompilerNames(interner: interner).kotlinReflectKClassFQName,
              interner.resolve(propertyInfo.name) == "constructors"
        else {
            return false
        }

        emitNonThrowingCall(
            callee: interner.intern("__kk_kclass_constructors"),
            arg: loweredReceiverID,
            result: result,
            into: &instructions
        )
        return true
    }

    private func emitRuntimeKClassMemberPropertyFastPath(
        propertyInfo: SemanticSymbol,
        ownerInfo: SemanticSymbol,
        loweredReceiverID: KIRExprID,
        result: KIRExprID,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: interner)
        guard ownerInfo.fqName == knownNames.kotlinReflectKClassFQName
            || ownerInfo.fqName == knownNames.kotlinReflectKDeclarationContainerFQName
        else {
            return false
        }
        let member = interner.resolve(propertyInfo.name)
        let callee: String
        switch member {
        case "simpleName": callee = "__kk_kclass_simple_name"
        case "qualifiedName": callee = "__kk_kclass_qualified_name"
        case "isFinal": callee = "__kk_kclass_is_final"
        case "isOpen": callee = "__kk_kclass_is_open"
        case "isAbstract": callee = "__kk_kclass_is_abstract"
        case "isSealed": callee = "__kk_kclass_is_sealed"
        case "isData": callee = "__kk_kclass_is_data"
        case "isInner": callee = "__kk_kclass_is_inner"
        case "isCompanion": callee = "__kk_kclass_is_companion"
        case "isFun": callee = "__kk_kclass_is_fun"
        case "isValue": callee = "__kk_kclass_is_value"
        case "members": callee = "__kk_kclass_members"
        case "nestedClasses": callee = "__kk_kclass_nested_classes"
        case "typeParameters": callee = "__kk_kclass_type_parameters"
        case "supertypes": callee = "__kk_kclass_supertypes"
        case "visibility": callee = "__kk_kclass_visibility"
        default: return false
        }
        emitNonThrowingCall(
            callee: interner.intern(callee),
            arg: loweredReceiverID,
            result: result,
            into: &instructions
        )
        return true
    }

    private func emitRuntimeRangeEndpointFastPath(
        propertyInfo: SemanticSymbol,
        ownerInfo: SemanticSymbol,
        loweredReceiverID: KIRExprID,
        result: KIRExprID,
        resultType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        openEndpoint: LinkedOpenRangeEndpoint? = nil,
        instructions: inout [KIRInstruction]
    ) -> Int32? {
        let knownNames = KnownCompilerNames(interner: interner)
        let member = interner.resolve(propertyInfo.name)
        let selector: RuntimeFloatingRangeEndpointSelector
        switch openEndpoint {
        case let .int(link, canThrow):
            return emitIntRangeBoxProbe(
                receiverID: loweredReceiverID, sema: sema, arena: arena,
                interner: interner, instructions: &instructions
            ) { arm in
                let raw = arena.appendTemporary(type: sema.types.intType)
                arm.append(.call(callee: link, arguments: [loweredReceiverID], result: raw, canThrow: canThrow))
                let boxed = boxValueForAnySlot(
                    raw, sourceType: sema.types.intType, types: sema.types, symbols: sema.symbols,
                    interner: interner, arena: arena, resultType: resultType, requireNonNull: true,
                    sema: sema, into: &arm
                )
                arm.append(.copy(from: boxed, to: result))
            }
        case let .floating(endpoint):
            selector = endpoint
        case nil:
            guard ownerInfo.fqName == knownNames.kotlinRangesClosedFloatingPointRangeFQName
                || ownerInfo.fqName == knownNames.kotlinRangesClosedRangeFQName,
                member == "start" || member == "endInclusive"
            else { return nil }
            selector = member == "start" ? .closedStart : .closedEndInclusive
        }
        let selectorValue = Int64(selector.rawValue)
        let endpoint = arena.appendExpr(.intLiteral(selectorValue), type: sema.types.intType)
        instructions.append(.constValue(result: endpoint, value: .intLiteral(selectorValue)))
        let boxed = arena.appendTemporary(type: sema.types.nullableAnyType)
        instructions.append(.call(
            callee: interner.intern("__kk_floating_range_endpoint_or_null"),
            arguments: [loweredReceiverID, endpoint], result: boxed,
            canThrow: false
        ))
        let null = emitConstant(.null, type: sema.types.nullableAnyType, arena: arena, into: &instructions)
        let interfaceLabel = driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        instructions.append(.jumpIfEqual(lhs: boxed, rhs: null, target: interfaceLabel))
        switch sema.types.kind(of: resultType) {
        case .primitive(.double, .nonNull), .primitive(.float, .nonNull):
            let callee = resultType == sema.types.doubleType ? "kk_unbox_double" : "kk_unbox_float"
            emitNonThrowingCall(callee: interner.intern(callee), arg: boxed, result: result, into: &instructions)
        default:
            instructions.append(.copy(from: boxed, to: result))
        }
        instructions.append(.jump(endLabel))
        instructions.append(.label(interfaceLabel))
        return endLabel
    }

    /// Runtime reflection values (tagged callable references, delegate
    /// `property:` stubs, KClass member boxes) register a Swift C-convention
    /// shim for `KCallable.name` in their itable. That shim returns the raw
    /// String handle, but itable String members are invoked with the flat
    /// `{ptr, i64, i64, i64}` aggregate return. x86-64 SysV demotes that return
    /// to a hidden pointer in the first argument register, which the shim
    /// detects; AArch64 returns it in x0-x3, which no Swift or C function can
    /// produce, so the read yielded garbage or crashed. Ask the runtime first
    /// and only fall through to interface dispatch for user implementations,
    /// for which `__kk_kcallable_get_name` returns null.
    ///
    /// Emits the fast path and returns the label the caller must place after
    /// its own itable call, or `nil` when `propertyInfo` is not `KCallable.name`.
    private func emitRuntimeKCallableNameFastPath(
        propertyInfo: SemanticSymbol,
        ownerInfo: SemanticSymbol,
        loweredReceiverID: KIRExprID,
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Int32? {
        let member = interner.resolve(propertyInfo.name)
        let knownNames = KnownCompilerNames(interner: interner)
        let ownerFQName = ownerInfo.fqName
        let metadataMembers = ["parameters", "typeParameters", "visibility", "isFinal", "isOpen", "isAbstract", "isSuspend",
                               "isConst", "isLateinit", "getter", "setter", "property", "annotations"]
        guard ownerFQName.starts(with: knownNames.kotlinReflectPackage),
              ownerFQName.count >= 3,
              ["KCallable", "KProperty", "KMutableProperty", "KProperty0", "KProperty1", "KProperty2", "KMutableProperty0", "KMutableProperty1", "KMutableProperty2"].contains(interner.resolve(ownerFQName[2])),
              member == "name" || member == "returnType" || metadataMembers.contains(member)
        else {
            return nil
        }
        let getNameCallee = interner.intern(member == "name" ? "__kk_kcallable_get_name" : "__kk_kcallable_get_return_type")
        let runtimeName = emitNonThrowingCall(
            callee: interner.intern("__kk_kcallable_is_runtime"),
            arg: loweredReceiverID,
            resultType: sema.types.intType,
            arena: arena,
            into: &instructions
        )
        let runtimeLabel = driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        let interfaceLabel = driver.ctx.makeLoopLabel()
        let one = emitConstant(.intLiteral(1), type: sema.types.intType, arena: arena, into: &instructions)
        instructions.append(.jumpIfEqual(lhs: runtimeName, rhs: one, target: runtimeLabel))
        instructions.append(.jump(interfaceLabel))
        instructions.append(.label(runtimeLabel))
        if let index = metadataMembers.firstIndex(of: member) {
            let ordinal = emitConstant(.intLiteral(Int64(index)), type: sema.types.intType, arena: arena, into: &instructions)
            instructions.append(.call(callee: interner.intern(member == "annotations"
                                          ? "__kk_kcallable_get_annotations_typed" : "__kk_kcallable_get_metadata"),
                                      arguments: member == "annotations" ? [loweredReceiverID] : [loweredReceiverID, ordinal],
                                      result: result, canThrow: member == "annotations"))
        } else {
            emitNonThrowingCall(callee: getNameCallee, arg: loweredReceiverID, result: result, into: &instructions)
        }
        instructions.append(.jump(endLabel))
        instructions.append(.label(interfaceLabel))
        return endLabel
    }

    func tryLowerMemberPropertyAccessorRead(
        _ exprID: ExprID,
        loweredReceiverID: KIRExprID,
        receiverExpr: ExprID,
        result: KIRExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        if args.isEmpty,
           let propertySymbol = sema.bindings.identifierSymbol(for: exprID),
           let keyRead = tryLowerCoroutineElementKeyRead(
               propertySymbol: propertySymbol, loweredReceiverID: loweredReceiverID,
               resultType: sema.symbols.propertyType(for: propertySymbol) ?? sema.types.anyType,
               existingResult: result, sema: sema, interner: interner,
               instructions: &instructions
           ) { return keyRead }
        if args.isEmpty,
           let propertySymbol = sema.bindings.identifierSymbol(for: exprID),
           let contextRead = tryLowerCoroutineScopeContextRead(
               propertySymbol: propertySymbol, loweredReceiverID: loweredReceiverID,
               resultType: sema.symbols.propertyType(for: propertySymbol) ?? sema.types.anyType,
               existingResult: result, sema: sema, interner: interner,
               instructions: &instructions
           ) { return contextRead }
        guard args.isEmpty,
              let propertySymbol = sema.bindings.identifierSymbol(for: exprID),
              memberPropertyUsesAccessor(propertySymbol, ast: ast, sema: sema)
        else {
            return nil
        }

        if sema.symbols.symbol(propertySymbol)?.name == interner.intern("immediate"),
           let owner = sema.symbols.parentSymbol(for: propertySymbol),
           sema.symbols.symbol(owner)?.fqName == ["kotlinx", "coroutines", "MainCoroutineDispatcher"].map(interner.intern)
        {
            return nil
        }

        if let (accessorSymbol, dispatch) = tryResolvePropertyAccessorVirtualDispatch(
            propertySymbol: propertySymbol,
            receiverExpr: receiverExpr,
            accessorKind: .getter,
            ast: ast,
            sema: sema,
            interner: interner
        ) {
            appendPropertyGetterCall(
                getterSymbol: accessorSymbol, dispatch: dispatch,
                receiver: loweredReceiverID, callExprID: exprID,
                result: result, sema: sema, arena: arena,
                interner: interner, instructions: &instructions
            )
            return result
        }

        let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)

        // An interface-owned property whose getter link is not a runtime
        // bridge has no single concrete implementation to call directly --
        // like `MatchGroupCollection.size`, it must dispatch through the
        // interface's itable to reach whichever type actually implements it.
        // This function's only caller always retries the read through
        // tryLowerStoredMemberPropertyRead next, which already carries that
        // itable fallback; defer to it here instead of duplicating it, so a
        // property whose consumer-side accessor link exists only for
        // inline-body call-site remapping (KSP-472) is not miscompiled into
        // a direct, non-virtual call to that placeholder accessor symbol.
        if sema.symbols.parentSymbol(for: propertySymbol).flatMap({ sema.symbols.symbol($0) })?.kind == .interface,
           !kirIsRuntimeBridgedCallee(getterSymbol, sema: sema)
        {
            return nil
        }

        if kirIsRuntimeBridgedCallee(getterSymbol, sema: sema),
           isChannelRuntimeBridgeCallee(propertySymbol, sema: sema),
           isBroadcastChannelReceiverType(
               sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType,
               sema: sema,
               interner: interner
           )
        {
            return nil
        }

        appendPropertyGetterCall(
            getterSymbol: getterSymbol,
            receiver: loweredReceiverID,
            callExprID: exprID,
            result: result,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        return result
    }

    func tryLowerEnumEntryPropertyRead(
        _ exprID: ExprID,
        loweredReceiverID: KIRExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        resultTypeOverride: TypeID? = nil,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.isEmpty else { return nil }
        if let selected = sema.bindings.callBindings[exprID]?.chosenCallee,
           sema.symbols.symbol(selected)?.kind == .function,
           sema.symbols.isSourceBackedSymbol(selected),
           !sema.symbols.isSyntheticStubSymbol(selected)
        {
            return nil
        }
        let calleeStr = interner.resolve(calleeName)
        guard calleeStr == "name" || calleeStr == "ordinal" else { return nil }
        let resultType = resultTypeOverride ?? sema.bindings.exprTypes[exprID]
            ?? (calleeStr == "name"
                ? sema.types.stringType
                : sema.types.make(.primitive(.int, .nonNull)))
        if case let .symbolRef(entrySym) = arena.expr(loweredReceiverID),
           isEnumEntryField(entrySym, sema: sema),
           let entryInfo = sema.symbols.symbol(entrySym)
        {
            // KUU-3196: `E.OK.name` is a compile-time constant on the JVM
            // (intrinsic const evaluation) — the enum entry is never loaded,
            // so the enum's <clinit> does not run. Drop the receiver's
            // now-dead materialization: keeping its `.symbolRef` constValue /
            // loadGlobal would let insertEnumLazyInitTriggers emit a
            // `$enumEnsureInit$` call whose init blocks then run. `.ordinal`
            // is not const-folded by kotlinc — its entry load (and <clinit>)
            // must stay.
            if calleeStr == "name" {
                dropDeadEnumEntryMaterialization(
                    of: loweredReceiverID,
                    entrySymbol: entrySym,
                    instructions: &instructions
                )
            }
            let helperName = calleeStr == "name"
                ? NameMangler.enumEntryNameHelperName(for: entryInfo, interner: interner)
                : NameMangler.enumEntryOrdinalHelperName(for: entryInfo, interner: interner)
            let ownerFQName = Array(entryInfo.fqName.dropLast())
            let helperSymbol = sema.symbols.lookupAll(fqName: ownerFQName + [helperName]).first { id in
                sema.symbols.symbol(id).map { $0.kind == .function } ?? false
            }
            let result = arena.appendTemporary(type: resultType)
            instructions.append(.call(symbol: helperSymbol, callee: helperName, arguments: [], result: result, canThrow: false))
            return result
        }
        if let result = tryLowerEnumBasePropertyRead(
            propertySymbol: sema.bindings.identifierSymbol(for: exprID)
                ?? sema.bindings.callBindings[exprID]?.chosenCallee,
            receiver: loweredReceiverID,
            receiverType: sema.bindings.exprTypes[receiverExpr],
            resultType: resultType,
            sema: sema, arena: arena, interner: interner,
            instructions: &instructions
        ) {
            return result
        }
        // The receiver isn't a compile-time-known entry (e.g. a reassigned
        // `var` or a function parameter) — fall back to a dynamic lookup
        // keyed off the receiver's own runtime value instead of returning
        // nil. Returning nil here would fall through to the generic
        // member-call path, which silently drops the receiver argument for
        // this synthetic property (it has no FunctionSignature.receiverType
        // for appendReceiverToMemberArguments to key off), producing an
        // unresolved "name"/"ordinal" external symbol at link time.
        guard let receiverType = sema.bindings.exprTypes[receiverExpr],
              let (_, classSym) = resolveClassTypeSymbol(receiverType, sema: sema),
              classSym.kind == .enumClass
        else {
            return nil
        }
        if calleeStr == "ordinal" {
            return emitNonThrowingCall(
                callee: ABILoweringPass.primitiveUnboxingCallee(for: .int, interner: interner),
                arg: loweredReceiverID,
                resultType: resultType,
                arena: arena,
                into: &instructions
            )
        }
        // "name": the $enumOrdinalToName helper doesn't exist yet at
        // KIR-build time (DataEnumSealedSynthesisPass synthesizes it during
        // the later Lowering phase) — emit a receiverless-named placeholder
        // call carrying the receiver as its sole argument, matching what
        // EnumNameAccessLoweringPass rewrites into a real call to that
        // helper once it exists.
        let result = arena.appendTemporary(type: resultType)
        instructions.append(.call(callee: calleeName, arguments: [loweredReceiverID], result: result, canThrow: false))
        return result
    }

    /// Only a *trailing* producer is dropped — one this read's own receiver
    /// lowering just emitted. A `.symbolRef` produced earlier is the value a
    /// `val`/parameter/smart-cast slot itself holds (locals bind their
    /// initializer's expr id directly via `setLocalValue`), so dropping it
    private func dropDeadEnumEntryMaterialization(
        of exprID: KIRExprID,
        entrySymbol: SymbolID,
        instructions: inout [KIRInstruction]
    ) {
        guard let last = instructions.last else { return }
        let isProducer = switch last {
        case let .constValue(result, .symbolRef(symbol)),
             let .loadGlobal(result, symbol):
            result == exprID && symbol == entrySymbol
        default:
            false
        }
        if isProducer {
            instructions.removeLast()
        }
    }

    // Sema can bind an explicit first()/last() to an inherited Range
    // property; parentheses must take the throwing call route, not its getter.
    private func isExplicitRangeExtremumBoundAsProperty(
        _ exprID: ExprID,
        property: SymbolID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard ast.arena.isExplicitCall(exprID),
              let symbol = sema.symbols.symbol(property)
        else { return false }
        let names = KnownCompilerNames(interner: interner)
        return (symbol.name == names.first || symbol.name == names.last)
            && symbol.fqName.starts(with: names.kotlinRangesPackageFQName)
    }

    /// The nominal spelling alone does not establish a RuntimeRangeBox ABI.
    /// An unmarked receiver from a user-owned final class (including a project
    /// library) must retain its selected ordinary getter. Marked range values
    /// remain on the existing representation-sensitive path.
    private func isUnmarkedUserNominalRangeGetter(
        property: SymbolID,
        receiverExpr: ExprID,
        receiverType: TypeID,
        ast: ASTModule,
        sema: SemaModule
    ) -> Bool {
        let symbols = sema.symbols
        let bindings = sema.bindings
        guard !bindings.isRangeExpr(receiverExpr),
              !(bindings.identifierSymbol(for: receiverExpr).map(bindings.isRangeSymbol) ?? false),
              case let .classType(receiver) = sema.types.kind(of: sema.types.makeNonNullable(receiverType)),
              let propertyInfo = symbols.symbol(property), propertyInfo.kind == .property,
              let ownerID = symbols.parentSymbol(for: property),
              ownerID == receiver.classSymbol,
              let owner = symbols.symbol(ownerID), owner.kind == .class,
              owner.flags.intersection([.openType, .abstractType]).isEmpty,
              memberPropertyUsesAccessor(property, ast: ast, sema: sema)
        else { return false }
        let getter = symbols.extensionPropertyGetterAccessor(for: property)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
        guard !kirIsRuntimeBridgedCallee(getter, sema: sema) else { return false }
        if owner.flags.contains(.importedLibrary), propertyInfo.flags.contains(.importedLibrary) {
            return !symbols.isImportedStdlibSymbol(ownerID) && !symbols.isImportedStdlibSymbol(property)
        }
        guard let declaration = owner.declSite, let propertyDeclaration = propertyInfo.declSite,
              let sourceManager = driver.ctx.sourceManager
        else { return false }
        return sourceManager.origin(of: symbols.sourceFileID(for: ownerID) ?? declaration.start.file) == .user
            && sourceManager.origin(of: symbols.sourceFileID(for: property) ?? propertyDeclaration.start.file) == .user
    }

    enum LinkedOpenRangeEndpoint {
        case int(link: InternedString, canThrow: Bool)
        case floating(RuntimeFloatingRangeEndpointSelector)
    }

    func linkedOpenRangeEndpoint(
        property: SymbolID?, receiverType: TypeID,
        sema: SemaModule, interner: StringInterner
    ) -> (selector: LinkedOpenRangeEndpoint, element: TypeID)? {
        let symbols = sema.symbols
        let types = sema.types
        guard let property, let propertyInfo = symbols.symbol(property), propertyInfo.kind == .property,
              let ownerID = symbols.parentSymbol(for: property), let owner = symbols.symbol(ownerID),
              owner.kind == .interface,
              owner.fqName == KnownCompilerNames(interner: interner).kotlinRangesOpenEndRangeFQName,
              propertyInfo.fqName == owner.fqName + [propertyInfo.name],
              isBundledOpenRangeDeclaration(owner, sema: sema),
              isBundledOpenRangeDeclaration(propertyInfo, sema: sema),
              symbols.extensionPropertyReceiverType(for: property) == nil,
              let declaredType = symbols.propertyType(for: property),
              case let .classType(receiver) = types.kind(of: types.makeNonNullable(receiverType)),
              receiver.classSymbol == ownerID, receiver.args.count == 1,
              case let .invariant(element)? = receiver.args.first
        else { return nil }
        let member = interner.resolve(propertyInfo.name)
        guard member == "start" || member == "endExclusive" else { return nil }
        let exclusive = member == "endExclusive"
        if element == types.intType {
            guard case let .typeParam(parameter) = types.kind(of: declaredType),
                  parameter.nullability == .nonNull, parameter.capture == nil,
                  types.nominalTypeParameterSymbols(for: ownerID) == [parameter.symbol]
            else { return nil }
            let link = exclusive ? "__kk_range_endExclusive" : MemberRuntimeDispatch.rangeFirstLastPropertyLinkName(wantLast: false)
            return (.int(link: interner.intern(link), canThrow: exclusive), element)
        }
        guard kirIsNonReifiedErasedABIType(declaredType, sema: sema),
              element == types.floatType || element == types.doubleType
        else { return nil }
        return (.floating(exclusive ? .openEndExclusive : .openStart), element)
    }

    private func rangePropertyBridge(
        _ name: InternedString,
        exprID: ExprID,
        receiverExpr: ExprID,
        property: SymbolID?,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> (callee: InternedString, canThrow: Bool)? {
        let member = interner.resolve(name)
        switch member {
        case "start", "endInclusive", "endExclusive", "first", "last", "step": break
        default: return nil
        }
        guard !ast.arena.isExplicitCall(exprID) else { return nil }
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        if let property,
           isUnmarkedUserNominalRangeGetter(
               property: property, receiverExpr: receiverExpr, receiverType: receiverType,
               ast: ast, sema: sema
           )
        {
            return nil
        }
        if member == "start" || member == "endInclusive" || member == "endExclusive",
           let endpoint = closedRangeInterfaceRuntimeName(
               memberName: member, receiverExpr: receiverExpr,
               receiverType: receiverType, chosenCallee: property, sema: sema, interner: interner
           )
        {
            return (endpoint, false)
        }
        guard let kind = MemberRuntimeDispatch.rangeReceiverKind(
            receiverExpr: receiverExpr, receiverType: receiverType, sema: sema, interner: interner
        ) else { return nil }
        if let property {
            let names = KnownCompilerNames(interner: interner)
            guard let owner = sema.symbols.parentSymbol(for: property).flatMap(sema.symbols.symbol),
                  owner.fqName.starts(with: names.kotlinRangesPackageFQName)
            else { return nil }
            // Preserve the ULongRange Kotlin getter and its overflow check.
            if (member == "endInclusive" || member == "endExclusive"),
               owner.fqName == names.kotlinRangesULongRangeFQName,
               sema.symbols.isSourceBackedSymbol(property)
            {
                return nil
            }
        }

        let link: String
        switch member {
        case "start", "first":
            link = MemberRuntimeDispatch.rangeFirstLastPropertyLinkName(wantLast: false)
        case "endInclusive", "last":
            link = MemberRuntimeDispatch.rangeFirstLastPropertyLinkName(wantLast: true)
        case "endExclusive":
            return (interner.intern("__kk_range_endExclusive"), true)
        case "step":
            // Char progression stores an Int step; its two-argument step
            // operator is not a getter.
            switch kind {
            case .longRange, .longProgression: link = "__kk_long_range_step"
            case .uintRange, .uintProgression: link = "__kk_uint_range_step"
            case .ulongRange, .ulongProgression: link = "__kk_ulong_range_step"
            default: link = "__kk_range_step"
            }
        default:
            return nil
        }
        return (interner.intern(link), false)
    }

    func tryLowerExternalMemberPropertyRead(
        _ exprID: ExprID,
        loweredReceiverID: KIRExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction],
        invocationProperty: (symbol: SymbolID, type: TypeID)? = nil
    ) -> KIRExprID? {
        let property = invocationProperty?.symbol ?? sema.bindings.identifierSymbol(for: exprID)
        let chosen = sema.bindings.callBindings[exprID]?.chosenCallee
        let endpointProperty = property ?? chosen.flatMap { callee in
            sema.symbols.accessorOwnerProperty(for: callee) ?? (callee == .invalid ? nil : callee)
        }
        if invocationProperty == nil, args.isEmpty, !ast.arena.isExplicitCall(exprID),
           let property = endpointProperty,
           let receiverType = sema.bindings.exprTypes[receiverExpr],
           let endpoint = linkedOpenRangeEndpoint(
               property: property, receiverType: receiverType, sema: sema, interner: interner
           ),
           !isProvenImmediateFloatingOpenRangeFactory(
               receiverExpr: receiverExpr, receiverID: loweredReceiverID, element: endpoint.element,
               ast: ast, sema: sema, interner: interner, instructions: instructions
           )
        {
            // The generic endpoint getter returns an erased boxed value.
            // Keep the ordinary claim-side cast and actual selected itable
            // fallback; a semantic range mark does not prove a native box.
            return tryLowerInterfaceItablePropertyGetterRead(
                propertySymbol: property, loweredReceiverID: loweredReceiverID,
                resultType: sema.types.nullableAnyType, sema: sema, arena: arena,
                interner: interner, openEndpoint: endpoint.selector, instructions: &instructions
            )
        }
        if invocationProperty == nil, args.isEmpty,
           endpointProperty.map({ sema.symbols.symbol($0)?.kind == .property }) ?? true,
           let bridge = rangePropertyBridge(
               calleeName, exprID: exprID, receiverExpr: receiverExpr, property: endpointProperty,
               ast: ast, sema: sema, interner: interner
           )
        {
            let result = arena.appendTemporary(type: sema.bindings.exprTypes[exprID] ?? sema.types.anyType)
            instructions.append(.call(
                callee: bridge.callee, arguments: [loweredReceiverID], result: result, canThrow: bridge.canThrow
            ))
            return result
        }
        if invocationProperty == nil, args.isEmpty,
           let bridge = checkedCollectionSizeGetter(
               endpointProperty, receiverType: sema.bindings.exprTypes[receiverExpr],
               sema: sema, interner: interner
           )
        {
            let result = arena.appendTemporary(type: sema.types.intType)
            emitThrowingCall(callee: bridge, arg: loweredReceiverID, result: result, into: &instructions)
            return result
        }
        guard invocationProperty != nil || args.isEmpty,
              let propertySymbol = property,
              !isExplicitRangeExtremumBoundAsProperty(
                  exprID, property: propertySymbol, ast: ast, sema: sema, interner: interner
              ),
              let externalLinkName = sema.symbols.externalLinkName(for: propertySymbol),
              !externalLinkName.isEmpty
        else {
            return nil
        }

        if isChannelRuntimeBridgeName(externalLinkName),
           isBroadcastChannelReceiverType(
               sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType,
               sema: sema,
               interner: interner
           )
        {
            return nil
        }

        if shouldDeferCollectionSizePropertyRead(
            propertySymbol,
            receiverExpr: receiverExpr,
            sema: sema,
            interner: interner
        ) {
            return nil
        }

        let resultType = invocationProperty?.type ?? sema.bindings.exprTypes[exprID]
            ?? sema.symbols.propertyType(for: propertySymbol)
            ?? sema.types.anyType
        let result = arena.appendTemporary(type: resultType)
        var propertyReadArguments = [loweredReceiverID]
        if let dispatchReceiver = memberExtensionDispatchReceiver(
            for: propertySymbol,
            callExprID: exprID,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            propertyReadArguments.insert(dispatchReceiver, at: 0)
        }
        appendRuntimePropertyGetterResultTypeToken(
            to: &propertyReadArguments,
            linkName: externalLinkName,
            property: propertySymbol,
            resultType: resultType,
            receiverType: sema.bindings.exprTypes[receiverExpr],
            receiverDeclaration: sema.bindings.identifierSymbol(for: receiverExpr),
            usageRange: ast.arena.exprRange(exprID),
            sema: sema,
            interner: interner,
            arena: arena,
            instructions: &instructions
        )
        instructions.append(.call(
            symbol: propertySymbol,
            callee: interner.intern(externalLinkName),
            arguments: propertyReadArguments,
            result: result,
            canThrow: declaredExternalPropertyGetterCanThrow(
                property: propertySymbol, linkName: externalLinkName,
                argumentCount: propertyReadArguments.count, sema: sema
            )
        ))
        return wrapLateinitReadIfNeeded(
            result,
            symbol: propertySymbol,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }


    /// Prefer the actual selected source-linked checked property contract.
    /// Keep the older Collection compatibility route only when the selected
    /// declaration has no explicit checked ABI of its own.
    func checkedCollectionSizeGetter(
        _ property: SymbolID?,
        receiverType: TypeID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let names = KnownCompilerNames(interner: interner)
        guard let property,
              let symbol = sema.symbols.symbol(sema.symbols.accessorOwnerProperty(for: property) ?? property),
              symbol.kind == .property, symbol.name == names.size,
              let owner = sema.symbols.parentSymbol(for: symbol.id),
              let ownerFQName = sema.symbols.symbol(owner)?.fqName
        else { return nil }
        // Use the selected declaration's own ABI rather than deriving a
        // callee from its nominal receiver spelling. The old Collection
        // compatibility route below remains for unlinked declarations.
        if ownerFQName == names.kotlinCollectionsListFQName || ownerFQName == names.kotlinCollectionsCollectionFQName,
           let link = sema.symbols.externalLinkName(for: symbol.id),
           declaredExternalPropertyGetterCanThrow(property: symbol.id, linkName: link, argumentCount: 1, sema: sema)
        {
            return interner.intern(link)
        }
        guard ownerFQName == names.kotlinCollectionsCollectionFQName,
              let receiverType,
              unresolvedCollectionMemberCallee(
                  memberName: names.size, receiverType: sema.types.makeNonNullable(receiverType),
                  sema: sema, interner: interner
              ) == interner.intern("__kk_collection_size")
        else {
            return nil
        }
        return interner.intern("__kk_collection_size_checked")
    }

    func shouldDeferCollectionSizePropertyRead(
        _ propertySymbol: SymbolID,
        receiverExpr: ExprID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let property = sema.symbols.symbol(propertySymbol),
              property.name == interner.intern("size"),
              let ownerID = sema.symbols.parentSymbol(for: propertySymbol)
        else {
            return false
        }
        // `Collection.size` (and, since KSP-1063, the `List.size` redeclaration
        // that claims the `__kk_collection_size` link) must defer when the
        // receiver is not a concrete list box: for a user interface extending
        // List, the direct `__kk_*_size` call would read 0 on Kotlin-defined
        // implementations instead of dispatching through the interface itable.
        let ownerFQName = sema.symbols.symbol(ownerID)?.fqName
        let kotlin = interner.intern("kotlin")
        let collections = interner.intern("collections")
        let isListFamilySizeOwner = ownerFQName == [kotlin, collections, interner.intern("Collection")]
            || ownerFQName == [kotlin, collections, interner.intern("List")]
        guard isListFamilySizeOwner,
              let receiverType = sema.bindings.exprTypes[receiverExpr]
        else {
            return false
        }
        return unresolvedCollectionMemberCallee(
            memberName: interner.intern("size"),
            receiverType: receiverType,
            sema: sema,
            interner: interner
        ) != nil
    }

    /// Shared by the explicit-receiver read (`tryLowerObjectLiteralStoredPropertyRead`)
    /// and the implicit-receiver one (`ExprLowerer+ControlFlowAndBlocks.swift`)
    /// so the two cannot disagree: a `call get` that
    /// `ObjectLiteralLowerer.lowerObjectLiteralPropertyAccessors` never emits
    /// becomes an undefined-`_get` link error, and a field load on a computed
    /// property reads a slot nothing ever writes (KSP-CAP-018 symptom 2 — the
    /// implicit path used to always take the field load).
    ///
    /// The `getter.body != .unit` test matches that emitter's own condition
    /// exactly. Delegated properties are included because the same emitter
    /// synthesizes their getValue/setValue-forwarding accessors via
    /// `MemberLowerer.lowerDelegateAccessor` (BUG-267) — keeping them in this
    /// predicate is what makes explicit and implicit reads agree.
    func objectLiteralPropertyUsesAccessor(
        _ propertySymbol: SymbolID,
        ast: ASTModule,
        sema: SemaModule
    ) -> Bool {
        guard let declID = propertyDeclID(for: propertySymbol, ast: ast, sema: sema),
              let decl = ast.arena.decl(declID),
              case let .propertyDecl(propertyDecl) = decl
        else {
            return false
        }
        if let getter = propertyDecl.getter, getter.body != .unit {
            return true
        }
        return propertyDecl.delegateExpression != nil
    }

    func memberPropertyUsesAccessor(
        _ propertySymbol: SymbolID,
        ast: ASTModule,
        sema: SemaModule
    ) -> Bool {
        if sema.symbols.propertyHasCustomGetter(for: propertySymbol) {
            return true
        }
        if sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol) != nil {
            return true
        }
        if sema.symbols.classDelegationForwardingPropertyInfo(for: propertySymbol) != nil {
            return true
        }
        return objectLiteralPropertyUsesAccessor(propertySymbol, ast: ast, sema: sema)
    }

    func tryLowerClassNameMemberValueExpr(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.isEmpty,
              let receiverSymbolID = sema.bindings.identifierSymbol(for: receiverExpr)
                  ?? bareNameRefClassLikeSymbol(receiverExpr, ast: ast, sema: sema),
              let receiverSymbol = sema.symbols.symbol(receiverSymbolID),
              receiverSymbol.kind == .class || receiverSymbol.kind == .interface
                  || receiverSymbol.kind == .object
                  || receiverSymbol.kind == .enumClass || receiverSymbol.kind == .annotationClass
        else {
            return nil
        }
        guard let valueSymbolID = sema.bindings.identifierSymbol(for: exprID)
            ?? sema.bindings.callBindings[exprID]?.chosenCallee
            ?? nestedClassLikeMemberSymbol(exprID, ownerSymbol: receiverSymbolID, ast: ast, sema: sema),
            let valueSymbol = sema.symbols.symbol(valueSymbolID)
        else {
            return nil
        }

        func emitStaticMemberReference() -> KIRExprID {
            let valueType = sema.bindings.exprTypes[exprID]
                ?? sema.symbols.propertyType(for: valueSymbolID)
                ?? sema.types.anyType
            return emitConstant(.symbolRef(valueSymbolID), type: valueType, arena: arena, into: &instructions)
        }

        switch valueSymbol.kind {
        case .property where valueSymbol.flags.contains(.static)
            && receiverSymbol.kind == .enumClass:
            return emitStaticMemberReference()

        case .property where valueSymbol.flags.contains(.constValue):
            guard let constant = sema.symbols.constValueExprKind(for: valueSymbolID) else {
                return nil
            }
            let valueType = sema.bindings.exprTypes[exprID]
                ?? sema.symbols.propertyType(for: valueSymbolID)
                ?? sema.types.anyType
            let valueID = arena.appendExpr(constant, type: valueType)
            instructions.append(.constValue(result: valueID, value: constant))
            return valueID

        case .field:
            guard isEnumEntryField(valueSymbolID, sema: sema) else {
                return nil
            }
            return emitStaticMemberReference()

        case .object, .class, .interface, .enumClass, .annotationClass:
            // the same way: otherwise this falls through to the generic
            // `driver.lowerExpr(receiverExpr, ...)` path below, which emits a
            // `.call` using the qualifier's bare short name expecting a 0-arg
            // instance accessor that was never synthesized, leaving an
            // undefined symbol at link time.
            //
            // binding for it. Without the guard here, a nested named
            // object's superclass constructor (and its own property
            // initializers) never ran, silently keeping every inherited
            // property at its zeroed default.
            if valueSymbol.kind == .object {
                if let linkName = sema.symbols.externalLinkName(for: valueSymbolID), !linkName.isEmpty {
                    let resultType = sema.symbols.propertyType(for: valueSymbolID) ?? sema.types.anyType
                    let result = arena.appendTemporary(type: resultType)
                    instructions.append(.call(
                        symbol: valueSymbolID,
                        callee: interner.intern(linkName),
                        arguments: [],
                        result: result,
                        canThrow: false
                    ))
                    return result
                }
                driver.emitObjectLazyInitGuardIfNeeded(
                    objectSymbol: valueSymbolID, arena: arena, sema: sema, interner: interner, instructions: &instructions
                )
            }
            let valueType = sema.bindings.exprTypes[exprID] ?? sema.types.make(.classType(ClassType(
                classSymbol: valueSymbolID,
                args: [],
                nullability: .nonNull
            )))
            let valueID = arena.appendExpr(.symbolRef(valueSymbolID), type: valueType)
            instructions.append(.constValue(result: valueID, value: .symbolRef(valueSymbolID)))
            return valueID

        default:
            return nil
        }
    }

    private func nestedClassLikeMemberSymbol(_ expr: ExprID, ownerSymbol: SymbolID, ast: ASTModule, sema: SemaModule) -> SymbolID? {
        guard case let .memberCall(_, calleeName, _, memberArgs, _) = ast.arena.expr(expr), memberArgs.isEmpty,
              let owner = sema.symbols.symbol(ownerSymbol)
        else {
            return nil
        }
        return sema.symbols.lookupAll(fqName: owner.fqName + [calleeName]).first { candidate in
            guard sema.symbols.parentSymbol(for: candidate) == ownerSymbol else {
                return false
            }
            return isClassLikeQualifierSymbol(candidate, sema: sema)
        }
    }

    private func bareNameRefClassLikeSymbol(_ expr: ExprID, ast: ASTModule, sema: SemaModule) -> SymbolID? {
        guard case let .nameRef(name, _) = ast.arena.expr(expr) else {
            return nil
        }
        return sema.symbols.lookupByShortName(name).first { candidate in
            isClassLikeQualifierSymbol(candidate, sema: sema)
        }
    }

    func isEnumEntryField(_ fieldSymbol: SymbolID, sema: SemaModule) -> Bool {
        guard let field = sema.symbols.symbol(fieldSymbol) else { return false }
        return sema.symbols.enumOwnerSymbol(for: field) != nil
    }

    func enumClassOwnerSymbol(forEntryField fieldSymbol: SymbolID, sema: SemaModule) -> SymbolID? {
        guard isEnumEntryField(fieldSymbol, sema: sema),
              let fieldInfo = sema.symbols.symbol(fieldSymbol)
        else {
            return nil
        }
        if let parentSymbol = sema.symbols.parentSymbol(for: fieldSymbol),
           sema.symbols.symbol(parentSymbol)?.kind == .enumClass
        {
            return parentSymbol
        }
        let ownerFQName = Array(fieldInfo.fqName.dropLast())
        return sema.symbols.lookupAll(fqName: ownerFQName).first { candidate in
            sema.symbols.symbol(candidate)?.kind == .enumClass
        }
    }

    func lowerDestructuringPropertyRead(
        _ binding: DestructuringPropertyBinding,
        receiverExpr: ExprID,
        receiverType: TypeID,
        loweredReceiverID: KIRExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        if let result = lowerStoredMemberPropertyReadValue(
            propertySymbol: binding.propertySymbol,
            receiverExpr: receiverExpr,
            loweredReceiverID: loweredReceiverID,
            resultType: binding.type,
            receiverTypeOverride: receiverType,
            isSuperQualifiedReceiverOverride: false,
            callBindingOverride: binding.getterCall,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return result
        }

        let getter = sema.symbols.extensionPropertyGetterAccessor(for: binding.propertySymbol)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: binding.propertySymbol)
        let result = arena.appendTemporary(type: binding.type)
        appendPropertyGetterCall(
            getterSymbol: getter,
            receiver: loweredReceiverID,
            callExprID: nil,
            bindingOverride: binding.getterCall,
            result: result,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        return result
    }
}
