extension ExprLowerer {
    /// Ordinary FunctionN slots that can hold materialized values and be
    /// invoked through the existing runtime callable path.
    func ordinaryLocalFunctionStorageType(
        for symbol: SymbolID, type: TypeID, sema: SemaModule
    ) -> FunctionType? {
        guard sema.symbols.symbol(symbol)?.kind == .local,
              case let .functionType(function) = sema.types.kind(of: sema.types.makeNonNullable(type)),
              !function.isSuspend, function.contextReceivers.isEmpty,
              function.receiver == nil, function.params.count <= 6
        else { return nil }
        return function
    }

    func lowerLocalAssign(
        valueExpr: ExprID,
        exprID: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        if let assignInfo = sema.pluginOverloadedAssignments[exprID],
           case let .localAssign(name, _, _) = ast.arena.expr(exprID)
        {
            let targetID = lowerNameRefExpr(
                name: name,
                exprID: exprID,
                boundType: assignInfo.targetType,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            let valueID = lowerExpr(
                valueExpr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            return driver.callLowerer.emitPluginOverloadedAssignCall(
                assignInfo: assignInfo,
                targetReceiverID: targetID,
                valueID: valueID,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }
        let valueID = lowerExpr(
            valueExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        if let symbol = sema.bindings.identifierSymbols[exprID] {
            // Writes to mutable or deferred immutable locals must store the
            // runtime callable, not a target that only exists on the path
            // currently being lowered. Materialize before captured-cell
            // storage as well as ordinary local-slot storage.
            let localFunctionType = if driver.ctx.localDelegateStorage(for: symbol) == nil,
                                       sema.symbols.symbol(symbol)?.kind == .local
            {
                ordinaryLocalFunctionStorageType(
                    for: symbol,
                    type: driver.ctx.localDeclaredType(for: symbol)
                        ?? driver.lambdaLowerer.typeForSymbolReference(symbol, sema: sema),
                    sema: sema
                )
            } else {
                nil as FunctionType?
            }
            let valueID = if let functionType = localFunctionType {
                driver.callLowerer.materializeFunctionValueArgument(
                    loweredArgID: valueID, argExprID: valueExpr, functionType: functionType,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
            } else {
                valueID
            }
            if let extensionReceiver = sema.symbols.extensionPropertyReceiverType(for: symbol),
               let setter = sema.symbols.extensionPropertySetterAccessor(for: symbol),
               sema.bindings.callBinding(for: exprID)?.chosenCallee == setter,
               let receiverID = implicitExtensionPropertyReceiverExpr(
                   for: exprID, extensionReceiverType: extensionReceiver, sema: sema, arena: arena
               )
            {
                driver.callLowerer.appendMemberPropertySetterCall(
                    setterSymbol: setter, receiverID: receiverID, valueID: valueID,
                    callExprID: exprID, sema: sema, arena: arena,
                    interner: interner, instructions: &instructions
                )
            } else if let delegateStorageID = driver.ctx.localDelegateStorage(for: symbol),
               let setValueSymbol = sema.symbols.delegateSetValueSymbol(for: symbol)
            {
                let setterArgs = driver.memberLowerer.buildLocalDelegateAccessorArgs(
                    localSymbol: symbol,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                let setResultExprID = arena.appendTemporary(type: sema.types.unitType)
                instructions.append(driver.memberLowerer.dispatchedDelegateMemberCall(
                    symbol: setValueSymbol,
                    callee: interner.intern("setValue"),
                    receiver: delegateStorageID,
                    extraArguments: setterArgs + [valueID],
                    result: setResultExprID,
                    sema: sema,
                    interner: interner
                ))
                // Reads always dispatch a fresh getValue (see
                // readLocalDelegateValue) rather than caching, so a
                // vetoable-style delegate rejecting this write is
                // observed correctly with no extra bookkeeping here.
            } else if sema.symbols.classDelegationForwardingPropertyInfo(for: symbol) != nil,
                      let ownerSymbol = sema.symbols.parentSymbol(for: symbol),
                      sema.symbols.symbol(ownerSymbol)?.kind == .object
            {
                let receiver = emitObjectReference(
                    ownerSymbol, sema: sema, arena: arena, instructions: &instructions
                )
                instructions.append(.call(
                    symbol: SyntheticSymbolScheme.propertySetterAccessorSymbol(for: symbol),
                    callee: interner.intern("set"),
                    arguments: [receiver, valueID],
                    result: nil,
                    canThrow: false
                ))
            } else if let symInfo = sema.symbols.symbol(symbol), symInfo.kind == .backingField,
                      isGloballyOwned(symbol, sema: sema) {
                // Accessor `field` references bind directly to a backing-field
                // symbol. Store global-backed fields directly because copies
                // to backing-field symbols are rewritten as property setter calls.
                let storedValueID = valueForPropertySlot(
                    valueID,
                    slotType: sema.symbols.propertyType(for: symbol) ?? sema.types.anyType,
                    sema: sema,
                    interner: interner,
                    arena: arena,
                    into: &instructions
                )
                instructions.append(.storeGlobal(value: storedValueID, symbol: symbol))
            } else if let symInfo = sema.symbols.symbol(symbol), symInfo.kind == .property,
                      isGloballyOwned(symbol, sema: sema),
                      driver.callLowerer.memberPropertyUsesSetterAccessor(symbol, ast: ast, sema: sema) {
                let setterSymbol = sema.symbols.extensionPropertySetterAccessor(for: symbol)
                    ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: symbol)
                var setterInputs = [valueID]
                if let ownerSymbol = sema.symbols.parentSymbol(for: symbol),
                   sema.symbols.symbol(ownerSymbol)?.kind == .object
                {
                    if sema.bindings.isObjectLiteralPropertySymbol(symbol) {
                        if let receiverExprID = driver.ctx.activeImplicitReceiverExprID() {
                            setterInputs.insert(receiverExprID, at: 0)
                        }
                    } else {
                        driver.emitObjectLazyInitGuardIfNeeded(
                            objectSymbol: ownerSymbol,
                            arena: arena,
                            sema: sema,
                            interner: interner,
                            instructions: &instructions
                        )
                        let receiver = emitObjectReference(
                            ownerSymbol, sema: sema, arena: arena, instructions: &instructions
                        )
                        setterInputs.insert(receiver, at: 0)
                    }
                }
                let setterArguments = driver.callLowerer.propertyAccessorArguments(
                    for: setterSymbol,
                    arguments: setterInputs,
                    callExprID: exprID,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                instructions.append(.call(
                    symbol: setterSymbol,
                    callee: interner.intern("set"),
                    arguments: setterArguments,
                    result: arena.appendTemporary(type: sema.types.unitType),
                    canThrow: false
                ))
            } else if let symInfo = sema.symbols.symbol(symbol), symInfo.kind == .property || symInfo.kind == .field,
                      isGloballyOwned(symbol, sema: sema) {
                if symInfo.kind == .property,
                   let ownerSymbol = sema.symbols.parentSymbol(for: symbol),
                   sema.symbols.symbol(ownerSymbol)?.kind == .object,
                   !sema.bindings.isObjectLiteralPropertySymbol(symbol)
                {
                    // A bare imported property still triggers object initialization,
                    // just like a qualified object-member write. Otherwise a later
                    // read can run the initializer and overwrite this assignment.
                    driver.emitObjectLazyInitGuardIfNeeded(
                        objectSymbol: ownerSymbol,
                        arena: arena,
                        sema: sema,
                        interner: interner,
                        instructions: &instructions
                    )
                }
                if sema.symbols.symbol(symbol)?.kind == .property,
                   let backingFieldSymbol = sema.symbols.backingFieldSymbol(for: symbol)
                {
                    let backingFieldType = sema.symbols.propertyType(for: backingFieldSymbol)
                        ?? sema.symbols.propertyType(for: symbol)
                        ?? sema.types.anyType
                    let storedValueID = valueForPropertySlot(
                        valueID,
                        slotType: backingFieldType,
                        sema: sema,
                        interner: interner,
                        arena: arena,
                        into: &instructions
                    )
                    instructions.append(.storeGlobal(value: storedValueID, symbol: backingFieldSymbol))
                } else if symInfo.kind == .property,
                          symInfo.declSite != nil,
                          symInfo.flags.contains(.mutable),
                          !symInfo.flags.contains(.importedLibrary),
                          sema.symbols.externalLinkNameIfKnown(for: symbol) == nil,
                          sema.symbols.parentSymbol(for: symbol).flatMap({ sema.symbols.symbol($0)?.kind }) != .object
                {
                    // Keep the declared slot type for ABI conversion, but make
                    // the storage effect a separate, explicit instruction.
                    let slotType = sema.symbols.propertyType(for: symbol) ?? sema.types.anyType
                    let storedValueID = arena.appendTemporary(type: slotType)
                    instructions.append(.copy(from: valueID, to: storedValueID))
                    instructions.append(.storeGlobal(value: storedValueID, symbol: symbol))
                } else {
                    let propType = sema.symbols.propertyType(for: symbol) ?? sema.types.anyType
                    let globalRef = emitConstant(.symbolRef(symbol), type: propType, arena: arena, into: &instructions)
                    instructions.append(.copy(from: valueID, to: globalRef))
                }
            } else if let slotSymbol = driver.ctx.enumEntryStorageSlots[symbol] {
                let propType = sema.symbols.propertyType(for: symbol) ?? sema.types.anyType
                let slotRef = emitConstant(.symbolRef(slotSymbol), type: propType, arena: arena, into: &instructions)
                instructions.append(.copy(from: valueID, to: slotRef))
            } else if sema.symbols.symbol(symbol)?.kind == .property,
                      !driver.callLowerer.memberPropertyUsesSetterAccessor(symbol, ast: ast, sema: sema),
                      let setterCallee = driver.callLowerer.enumPropertySetterPlaceholder(
                          for: symbol, sema: sema, interner: interner
                      ),
                      let receiverExprID = driver.ctx.activeImplicitReceiverExprID()
            {
                instructions.append(.call(
                    callee: setterCallee,
                    arguments: [receiverExprID, valueID],
                    result: arena.appendTemporary(type: sema.types.unitType),
                    canThrow: false
                ))
            } else if storeMutableCaptureCellValue(
                valueID,
                for: symbol,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            ) {
            } else if let receiverExprID = driver.objectLiteralLowerer.implicitReceiverExprID(
                forProperty: symbol,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            ),
                      let ownerSymbol = sema.symbols.parentSymbol(for: symbol),
                      sema.symbols.symbol(ownerSymbol)?.kind == .interface,
                      driver.callLowerer.tryLowerInterfaceItablePropertySetterWrite(
                          propertySymbol: symbol,
                          loweredReceiverID: receiverExprID,
                          loweredValueID: valueID,
                          sema: sema,
                          cache: driver.ctx.nominalDispatchCache,
                          arena: arena,
                          interner: interner,
                          instructions: &instructions
                      ) != nil
            {
            } else if let receiverExprID = driver.objectLiteralLowerer.implicitReceiverExprID(
                forProperty: symbol,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            ),
                      let ownerSymbol = sema.symbols.parentSymbol(for: symbol),
                      let ownerInfo = sema.symbols.symbol(ownerSymbol),
                      ownerInfo.kind == .class || ownerInfo.kind == .interface,
                      !(
                          sema.symbols.symbol(symbol)?.kind == .property
                              && driver.callLowerer.memberPropertyUsesSetterAccessor(symbol, ast: ast, sema: sema)
                      ),
                      // KUU-4437: an open/override member property must write
                      // through its setter's vtable slot — the field offset
                      // below is only this declaration's own storage, which a
                      // subclass override shadows (mirrors the explicit-
                      // receiver BUG-227 ordering in lowerMemberAssignExpr).
                      driver.callLowerer.resolvePropertyAccessorVirtualDispatch(
                          propertySymbol: symbol,
                          accessorKind: .setter,
                          sema: sema
                      ) == nil,
                      let fieldOffset = sema.symbols.nominalLayout(for: ownerSymbol)?.fieldOffsets[
                          sema.symbols.backingFieldSymbol(for: symbol) ?? symbol
                      ]
            {
                // BUG-inner-outer: see the read-side fix above -- a
                // bare `counter = value` referencing a property
                // declared on an *enclosing* class must write through
                // the `$outer` chain instead of applying
                // `ownerSymbol`'s field offset to the wrong object.
                let fieldReceiverExprID = resolveOuterChainValue(
                    from: receiverExprID,
                    to: ownerSymbol,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                ) ?? receiverExprID
                let offsetExpr = emitConstant(.intLiteral(Int64(fieldOffset)), type: sema.types.intType, arena: arena, into: &instructions)
                let storedValueID = valueForPropertySlot(
                    valueID,
                    slotType: sema.symbols.propertyType(for: symbol) ?? sema.types.anyType,
                    sema: sema,
                    interner: interner,
                    arena: arena,
                    into: &instructions
                )
                instructions.append(.call(
                    callee: interner.intern("kk_array_set"),
                    arguments: [fieldReceiverExprID, offsetExpr, storedValueID],
                    result: nil,
                    canThrow: false
                ))
            } else if let receiverExprID = driver.objectLiteralLowerer.implicitReceiverExprID(
                forProperty: symbol,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            ),
                      let symInfo = sema.symbols.symbol(symbol),
                      symInfo.kind == .property,
                      let ownerSymbol = sema.symbols.parentSymbol(for: symbol),
                      let ownerInfo = sema.symbols.symbol(ownerSymbol),
                      ownerInfo.kind == .class || ownerInfo.kind == .interface
            {
                if ownerInfo.kind == .interface,
                   driver.callLowerer.tryLowerInterfaceItablePropertySetterWrite(
                       propertySymbol: symbol,
                       loweredReceiverID: receiverExprID,
                       loweredValueID: valueID,
                       sema: sema,
                       cache: driver.ctx.nominalDispatchCache,
                       arena: arena,
                       interner: interner,
                       instructions: &instructions
                   ) != nil
                {
                } else if let virtualSetterDispatch = driver.callLowerer.resolvePropertyAccessorVirtualDispatch(
                    propertySymbol: symbol,
                    accessorKind: .setter,
                    sema: sema
                ) {
                    // KUU-4437: an abstract/open class `var` has no backing
                    // field or field offset of its own; the write must
                    // dispatch through the setter's vtable slot to the
                    // concrete override instead of falling through to the
                    // local-value cache below (which silently dropped it).
                    // Checked before the custom-setter/backing-field paths so
                    // an overridable property always dispatches virtually,
                    // matching lowerMemberAssignExpr's BUG-227 ordering.
                    let setterResult = arena.appendTemporary(type: sema.types.unitType)
                    let setterValueID = driver.callLowerer.erasedVirtualSetterValue(
                        valueID, propertySymbol: symbol,
                        sema: sema, arena: arena, interner: interner,
                        instructions: &instructions
                    )
                    let virtualSetterReceiverID = resolvePropertyOwnerReceiver(
                        receiverExprID,
                        ownerOf: symbol,
                        sema: sema,
                        arena: arena,
                        interner: interner,
                        instructions: &instructions
                    )
                    let virtualAccessorArguments = driver.callLowerer.propertyAccessorArguments(
                        for: virtualSetterDispatch.accessorSymbol,
                        arguments: [virtualSetterReceiverID, setterValueID],
                        callExprID: exprID,
                        sema: sema, arena: arena, interner: interner,
                        instructions: &instructions
                    )
                    instructions.append(.virtualCall(
                        symbol: virtualSetterDispatch.accessorSymbol,
                        callee: interner.intern("set"),
                        receiver: virtualAccessorArguments[0],
                        arguments: Array(virtualAccessorArguments.dropFirst()),
                        result: setterResult,
                        canThrow: false,
                        dispatch: virtualSetterDispatch.dispatch
                    ))
                } else if driver.callLowerer.memberPropertyUsesSetterAccessor(symbol, ast: ast, sema: sema) {
                    let setterSymbol = sema.symbols.extensionPropertySetterAccessor(for: symbol)
                        ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: symbol)
                    let setterReceiverExprID = resolvePropertyOwnerReceiver(
                        receiverExprID,
                        ownerOf: symbol,
                        sema: sema,
                        arena: arena,
                        interner: interner,
                        instructions: &instructions
                    )
                    let setterValueID = driver.callLowerer.erasedVirtualSetterValue(
                        valueID, propertySymbol: symbol,
                        sema: sema, arena: arena, interner: interner,
                        instructions: &instructions
                    )
                    let setterArguments = driver.callLowerer.propertyAccessorArguments(
                        for: setterSymbol, arguments: [setterReceiverExprID, setterValueID], callExprID: exprID,
                        sema: sema, arena: arena, interner: interner, instructions: &instructions
                    )
                    instructions.append(.call(
                        symbol: setterSymbol,
                        callee: interner.intern("set"),
                        arguments: setterArguments,
                        result: nil,
                        canThrow: false
                    ))
                } else if let backingFieldSym = sema.symbols.backingFieldSymbol(for: symbol) {
                    // Deliberately `.storeGlobal`, not `.copy(to: .symbolRef(...))`:
                    // PropertyLoweringPass rewrites any `.copy` targeting a
                    // `.backingField`-kind symbolRef into a setter-accessor
                    // call, which would misfire here since no setter
                    // accessor function was emitted for this property. The
                    // value still goes through a property-typed `.copy`
                    // temporary first so a `P?` backing field keeps its
                    // box-or-sentinel invariant (KUU-854).
                    let storedValueID = valueForPropertySlot(
                        valueID,
                        slotType: sema.symbols.propertyType(for: symbol) ?? sema.types.anyType,
                        sema: sema,
                        interner: interner,
                        arena: arena,
                        into: &instructions
                    )
                    instructions.append(.storeGlobal(value: storedValueID, symbol: backingFieldSym))
                } else if let storageID = driver.ctx.localValue(for: symbol) {
                    instructions.append(.copy(from: valueID, to: storageID))
                } else {
                    driver.ctx.setLocalValue(valueID, for: symbol)
                }
            } else {
                let localType = driver.ctx.localDeclaredType(for: symbol)
                    ?? driver.lambdaLowerer.typeForSymbolReference(symbol, sema: sema)
                let storedCallableInfo = localFunctionType == nil
                    ? driver.ctx.callableValueInfo(for: valueID)
                    : nil
                if let storageID = driver.ctx.localValue(for: symbol) {
                    instructions.append(.copy(from: valueID, to: storageID))
                    // Ordinary stored callable locals remain opaque; other
                    // storage contracts retain their current metadata policy.
                    driver.ctx.callableValueInfoByExprID[storageID] = storedCallableInfo
                } else {
                    // An initializer-less local has no storage until this
                    // assignment. Bind it to a slot of its declared type
                    // instead of aliasing the RHS register: later writes to
                    // either variable update that register in place.
                    let localSlot = arena.appendTemporary(type: localType)
                    instructions.append(.copy(from: valueID, to: localSlot))
                    driver.ctx.setLocalValue(localSlot, for: symbol)
                    driver.ctx.callableValueInfoByExprID[localSlot] = storedCallableInfo
                }
            }
        }
        return emitConstant(.unit, type: sema.types.unitType, arena: arena, into: &instructions)
    }
}
