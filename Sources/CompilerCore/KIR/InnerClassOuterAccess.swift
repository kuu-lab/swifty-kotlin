func resolveOuterChainValue(
    from receiver: KIRExprID,
    to target: SymbolID,
    allowSubtypeMatch: Bool = true,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) -> KIRExprID? {
    func receiverClassSymbol(for symbol: SymbolID) -> SymbolID? {
        guard let info = sema.symbols.symbol(symbol) else { return nil }
        switch info.kind {
        case .class, .interface, .object, .enumClass:
            return symbol
        case .field:
            guard let owner = sema.symbols.parentSymbol(for: symbol),
                  sema.symbols.symbol(owner)?.kind == .enumClass
            else {
                return nil
            }
            return owner
        default:
            return nil
        }
    }

    func nominalType(_ symbol: SymbolID) -> TypeID {
        sema.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
    }

    guard let receiverType = arena.exprType(receiver) else { return nil }
    let targetClass = receiverClassSymbol(for: target)
    let targetType = targetClass.map(nominalType)

    func matchKind(_ type: TypeID, classSymbol: SymbolID) -> UInt64 {
        if classSymbol == targetClass { return 1 }
        if allowSubtypeMatch, let targetType, sema.types.isSubtype(type, targetType) { return 2 }
        return 0
    }

    var loads: [(offset: Int, type: TypeID)] = []
    func registerLoad(offset: Int, type: TypeID) -> UInt64 {
        loads.append((offset, type))
        return UInt64(loads.count)
    }

    var words: [UInt64] = []
    var visited: Set<TypeID> = []
    var currentType = sema.types.makeNonNullable(receiverType)
    for _ in 0...64 {
        guard let (_, currentClass) = resolveClassTypeSymbol(currentType, sema: sema) else { break }
        let typeWord = UInt64(UInt32(bitPattern: currentType.rawValue))
        // Each node encodes its type, match kind, direct capture, outer link, and
        // a count followed by (load, match kind) pairs. Load IDs are one-based.
        let rowStart = words.count
        words.append(contentsOf: [typeWord, 0, 0, 0, 0])
        guard visited.insert(currentType).inserted else { break }

        words[rowStart + 1] = matchKind(currentType, classSymbol: currentClass.id)
        let captureSymbols = sema.bindings.objectLiteralCaptureSymbols(for: currentClass.id)
        let isInner = currentClass.flags.contains(.innerClass)
        let offsets = isInner || !captureSymbols.isEmpty
            ? sema.symbols.nominalLayout(for: currentClass.id)?.fieldOffsets
            : nil
        if captureSymbols.contains(target), let offset = offsets?[target] {
            let type = sema.bindings.capturedLocalType(for: target) ?? targetType ?? sema.types.anyType
            words[rowStart + 2] = registerLoad(offset: offset, type: type)
        }

        var outerType: TypeID?
        if isInner,
           let field = sema.symbols.outerInstanceFieldSymbol(for: currentClass.id),
           let offset = offsets?[field],
           let rawOwner = sema.symbols.parentSymbol(for: currentClass.id),
           let owner = receiverClassSymbol(for: rawOwner)
        {
            let type = nominalType(owner)
            outerType = type
            words[rowStart + 3] = registerLoad(offset: offset, type: type)
        }

        if targetClass != nil {
            for symbol in captureSymbols {
                guard let offset = offsets?[symbol] else { continue }
                let capturedType: TypeID?
                if SyntheticSymbolScheme.receiverParameterOwner(for: symbol) != nil {
                    capturedType = sema.bindings.capturedLocalType(for: symbol)
                } else if receiverClassSymbol(for: symbol) == symbol {
                    capturedType = sema.bindings.capturedLocalType(for: symbol) ?? nominalType(symbol)
                } else {
                    capturedType = nil
                }
                guard let capturedType else { continue }
                let type = sema.types.makeNonNullable(capturedType)
                guard let (_, capturedClass) = resolveClassTypeSymbol(type, sema: sema) else { continue }
                let kind = matchKind(type, classSymbol: capturedClass.id)
                guard kind != 0 else { continue }
                words.append(registerLoad(offset: offset, type: type))
                words.append(kind)
                words[rowStart + 4] += 1
            }
        }

        guard let outerType else { break }
        currentType = outerType
    }

    guard let plan = LeanParser.runScan(
        OuterChainResolutionInput(words: words, allowSubtype: allowSubtypeMatch)
    ) else {
        preconditionFailure("Lean outer chain resolution is unavailable")
    }
    guard plan.words.first == 1 else { return nil }
    let loadIDs = plan.words.dropFirst()
    precondition(loadIDs.allSatisfy { $0 > 0 && $0 <= UInt64(loads.count) })

    var value = receiver
    for loadID in loadIDs {
        let load = loads[Int(loadID) - 1]
        let offsetExpr = arena.appendExpr(.intLiteral(Int64(load.offset)), type: sema.types.intType)
        instructions.append(.constValue(result: offsetExpr, value: .intLiteral(Int64(load.offset))))
        let nextValue = arena.appendTemporary(type: load.type)
        instructions.append(.call(
            callee: interner.intern("kk_array_get_inbounds"),
            arguments: [value, offsetExpr],
            result: nextValue,
            canThrow: false
        ))
        value = nextValue
    }
    return value
}

func resolvePropertyOwnerReceiver(
    _ receiver: KIRExprID,
    ownerOf propertySymbol: SymbolID,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) -> KIRExprID {
    guard let ownerSymbol = sema.symbols.parentSymbol(for: propertySymbol),
          let ownerKind = sema.symbols.symbol(ownerSymbol)?.kind,
          ownerKind == .class || ownerKind == .interface
    else {
        return receiver
    }
    return resolveOuterChainValue(
        from: receiver,
        to: ownerSymbol,
        sema: sema,
        arena: arena,
        interner: interner,
        instructions: &instructions
    ) ?? receiver
}

func resolveImmediateOuterInstance(
    from receiver: KIRExprID,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) -> KIRExprID? {
    guard let receiverType = arena.exprType(receiver),
          let (_, receiverClass) = resolveClassTypeSymbol(receiverType, sema: sema),
          receiverClass.flags.contains(.innerClass),
          let outerFieldSymbol = sema.symbols.outerInstanceFieldSymbol(for: receiverClass.id),
          let outerOffset = sema.symbols.nominalLayout(for: receiverClass.id)?.fieldOffsets[outerFieldSymbol],
          let rawOuterOwnerSymbol = sema.symbols.parentSymbol(for: receiverClass.id),
          let outerOwner = sema.symbols.symbol(rawOuterOwnerSymbol),
          [.class, .interface, .object, .enumClass].contains(outerOwner.kind)
    else {
        return nil
    }

    let outerType = sema.types.make(.classType(ClassType(
        classSymbol: rawOuterOwnerSymbol,
        args: [],
        nullability: .nonNull
    )))
    let offsetExpr = arena.appendExpr(.intLiteral(Int64(outerOffset)), type: sema.types.intType)
    instructions.append(.constValue(result: offsetExpr, value: .intLiteral(Int64(outerOffset))))
    let outerValue = arena.appendTemporary(type: outerType)
    instructions.append(.call(
        callee: interner.intern("kk_array_get_inbounds"),
        arguments: [receiver, offsetExpr],
        result: outerValue,
        canThrow: false
    ))
    return outerValue
}

func allocateAndRegisterConstructedObject(
    chosen: SymbolID,
    boundType: TypeID?,
    outerReceiver: KIRExprID?,
    driver: KIRLoweringDriver,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) -> KIRExprID {
    let allocType = boundType ?? sema.types.anyType
    let intType = sema.types.make(.primitive(.int, .nonNull))
    var slotCount: Int64 = 1
    var ownerNominalSymbol: SymbolID?
    if let parentClassID = sema.symbols.parentSymbol(for: chosen),
       let layout = sema.symbols.nominalLayout(for: parentClassID)
    {
        ownerNominalSymbol = parentClassID
        slotCount = Int64(max(layout.instanceSizeWords, 1))
    }
    let slotCountExpr = arena.appendExpr(.intLiteral(slotCount), type: intType)
    instructions.append(.constValue(result: slotCountExpr, value: .intLiteral(slotCount)))
    let classIDValue: Int64 = if let ownerNominalSymbol {
        RuntimeTypeCheckToken.stableNominalTypeID(symbol: ownerNominalSymbol, sema: sema, interner: interner)
    } else {
        0
    }
    let classIDExpr = arena.appendExpr(.intLiteral(classIDValue), type: intType)
    instructions.append(.constValue(result: classIDExpr, value: .intLiteral(classIDValue)))
    let allocatedObj = arena.appendTemporary(type: allocType)
    instructions.append(.call(
        callee: interner.intern("kk_object_new"),
        arguments: [slotCountExpr, classIDExpr],
        result: allocatedObj,
        canThrow: false
    ))
    guard let ownerNominalSymbol else { return allocatedObj }
    if sema.symbols.symbol(ownerNominalSymbol)?.flags.contains(.dataType) == true {
        let registerDataClassResult = arena.appendTemporary(type: intType)
        emitNonThrowingCall(
            callee: interner.intern("kk_runtime_register_data_class"),
            arg: classIDExpr,
            result: registerDataClassResult,
            into: &instructions
        )
        if let fieldMask = CallLowerer.dataClassFieldSlotMask(owner: ownerNominalSymbol, sema: sema) {
            let maskExpr = arena.appendExpr(.intLiteral(fieldMask), type: intType)
            instructions.append(.constValue(result: maskExpr, value: .intLiteral(fieldMask)))
            let registerFieldsResult = arena.appendTemporary(type: intType)
            instructions.append(.call(
                callee: interner.intern("kk_runtime_register_data_class_fields"),
                arguments: [classIDExpr, maskExpr],
                result: registerFieldsResult,
                canThrow: false
            ))
        }
    }
    let childTypeID = RuntimeTypeCheckToken.stableNominalTypeID(
        symbol: ownerNominalSymbol,
        sema: sema,
        interner: interner
    )
    appendNominalSupertypeEdgeRegistrations(
        childSymbol: ownerNominalSymbol,
        sema: sema,
        arena: arena,
        interner: interner,
        instructions: &instructions
    )
    appendObjectItableMethodRegistrations(
        objectValue: allocatedObj,
        nominalSymbol: ownerNominalSymbol,
        driver: driver,
        sema: sema,
        cache: driver.ctx.nominalDispatchCache,
        arena: arena,
        interner: interner,
        instructions: &instructions
    )
    appendObjectItablePropertyGetterRegistrations(
        objectValue: allocatedObj,
        nominalSymbol: ownerNominalSymbol,
        sema: sema,
        cache: driver.ctx.nominalDispatchCache,
        arena: arena,
        interner: interner,
        instructions: &instructions
    )
    appendObjectItablePropertySetterRegistrations(
        objectValue: allocatedObj,
        nominalSymbol: ownerNominalSymbol,
        sema: sema,
        cache: driver.ctx.nominalDispatchCache,
        arena: arena,
        interner: interner,
        instructions: &instructions
    )
    appendObjectVtableMethodRegistrations(
        objectValue: allocatedObj,
        nominalSymbol: ownerNominalSymbol,
        driver: driver,
        sema: sema,
        cache: driver.ctx.nominalDispatchCache,
        arena: arena,
        interner: interner,
        instructions: &instructions
    )
    appendObjectAnyToStringRegistration(
        objectValue: allocatedObj,
        nominalSymbol: ownerNominalSymbol,
        driver: driver,
        sema: sema,
        arena: arena,
        interner: interner,
        instructions: &instructions
    )
    driver.callLowerer.emitKClassMetadataRegistration(
        objectSymbol: ownerNominalSymbol,
        typeID: childTypeID,
        sema: sema,
        arena: arena,
        interner: interner,
        instructions: &instructions
    )
    if let throwableSymbol = sema.symbols.lookup(
        fqName: [interner.intern("kotlin"), interner.intern("Throwable")]
    ) {
        let ownerType = sema.types.make(.classType(ClassType(
            classSymbol: ownerNominalSymbol,
            args: [],
            nullability: .nonNull
        )))
        let throwableType = sema.types.make(.classType(ClassType(
            classSymbol: throwableSymbol,
            args: [],
            nullability: .nonNull
        )))
        if sema.types.isSubtype(ownerType, throwableType) {
            let captureResult = arena.appendTemporary(type: intType)
            emitNonThrowingCall(
                callee: interner.intern("__kk_throwable_captureStackTrace"),
                arg: allocatedObj,
                result: captureResult,
                into: &instructions
            )
        }
    }
    if let layout = sema.symbols.nominalLayout(for: ownerNominalSymbol) {
        for capturedSymbol in sema.bindings.objectLiteralCaptureSymbols(for: ownerNominalSymbol) {
            guard let fieldOffset = layout.fieldOffsets[capturedSymbol],
                  let captureValue = driver.lambdaLowerer.captureValueExpr(
                      for: capturedSymbol,
                      sema: sema,
                      arena: arena,
                      interner: interner,
                      instructions: &instructions
                  )
            else {
                continue
            }
            storeInstanceSlot(
                allocatedObj, offset: Int64(fieldOffset), value: captureValue, offsetType: intType,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }
    }
    if sema.symbols.symbol(ownerNominalSymbol)?.flags.contains(.innerClass) == true {
        storeOuterInstanceLinkIfNeeded(
            allocatedObject: allocatedObj,
            innerClassSymbol: ownerNominalSymbol,
            outerReceiver: outerReceiver,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }
    storeInheritedOuterInstanceLinks(
        allocatedObject: allocatedObj,
        constructedClassSymbol: ownerNominalSymbol,
        outerReceiver: outerReceiver,
        driver: driver,
        sema: sema,
        arena: arena,
        interner: interner,
        instructions: &instructions
    )
    return allocatedObj
}

private func storeInstanceSlot(
    _ object: KIRExprID, offset: Int64, value: KIRExprID, offsetType: TypeID,
    sema: SemaModule, arena: KIRArena, interner: StringInterner,
    instructions: inout [KIRInstruction]
) {
    let offsetExpr = arena.appendExpr(.intLiteral(offset), type: offsetType)
    instructions.append(.constValue(result: offsetExpr, value: .intLiteral(offset)))
    let storeResult = arena.appendTemporary(type: sema.types.anyType)
    instructions.append(.call(
        callee: interner.intern("kk_array_set"),
        arguments: [object, offsetExpr, value],
        result: storeResult,
        canThrow: true
    ))
}

func storeOuterInstanceLinkIfNeeded(
    allocatedObject: KIRExprID,
    innerClassSymbol: SymbolID,
    outerReceiver: KIRExprID?,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) {
    guard let outerFieldSymbol = sema.symbols.outerInstanceFieldSymbol(for: innerClassSymbol),
          let outerOffset = sema.symbols.nominalLayout(for: innerClassSymbol)?.fieldOffsets[outerFieldSymbol],
          let declaredOuterSymbol = sema.symbols.parentSymbol(for: innerClassSymbol),
          let outerReceiver,
          let outerValue = resolveOuterChainValue(
              from: outerReceiver,
              to: declaredOuterSymbol,
              sema: sema,
              arena: arena,
              interner: interner,
              instructions: &instructions
          )
    else {
        return
    }
    storeInstanceSlot(
        allocatedObject, offset: Int64(outerOffset), value: outerValue, offsetType: sema.types.intType,
        sema: sema, arena: arena, interner: interner, instructions: &instructions
    )
}

func storeInheritedOuterInstanceLinks(
    allocatedObject: KIRExprID,
    constructedClassSymbol: SymbolID,
    outerReceiver: KIRExprID?,
    driver: KIRLoweringDriver,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) {
    guard let layout = sema.symbols.nominalLayout(for: constructedClassSymbol) else { return }
    var visited: Set<SymbolID> = []
    var pendingAncestors = sema.symbols.directSupertypes(for: constructedClassSymbol)
    while let ancestor = pendingAncestors.popLast() {
        guard visited.insert(ancestor).inserted,
              let info = sema.symbols.symbol(ancestor),
              info.kind == .class || info.kind == .enumClass
        else { continue }
        pendingAncestors.append(contentsOf: sema.symbols.directSupertypes(for: ancestor))
        let innerAncestor = if info.flags.contains(.expectDeclaration),
                               let actualSymbol = sema.symbols.actualSymbol(for: ancestor)
        {
            actualSymbol
        } else {
            ancestor
        }
        guard let ancestorInfo = sema.symbols.symbol(innerAncestor),
              ancestorInfo.flags.contains(.innerClass),
              let outerFieldSymbol = sema.symbols.outerInstanceFieldSymbol(for: innerAncestor),
              let fieldOffset = layout.fieldOffsets[outerFieldSymbol],
              let outerOwner = sema.symbols.parentSymbol(for: innerAncestor),
              [.class, .object, .enumClass, .interface].contains(
                  sema.symbols.symbol(outerOwner)?.kind ?? .class
              )
        else { continue }
        var outerValue = outerReceiver.flatMap {
            resolveOuterChainValue(
                from: $0,
                to: outerOwner,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
        }
        if outerValue == nil, sema.symbols.symbol(outerOwner)?.kind == .object {
            driver.emitObjectLazyInitGuardIfNeeded(
                objectSymbol: outerOwner,
                arena: arena,
                sema: sema,
                interner: interner,
                instructions: &instructions
            )
            let objectRef = emitObjectReference(
                outerOwner, sema: sema, arena: arena, instructions: &instructions
            )
            outerValue = objectRef
        }
        if outerValue == nil {
            outerValue = driver.lambdaLowerer.captureValueExpr(
                for: outerOwner,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
        }
        guard let outerValue else { continue }
        storeInstanceSlot(
            allocatedObject, offset: Int64(fieldOffset), value: outerValue, offsetType: sema.types.intType,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
    }
}

extension CallLowerer {
    func lowerInnerClassConstructorMemberCall(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        chosenCtor: SymbolID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let loweredReceiverID = driver.lowerExpr(
            receiverExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let boundType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
        let allocatedObj = allocateAndRegisterConstructedObject(
            chosen: chosenCtor,
            boundType: boundType,
            outerReceiver: loweredReceiverID,
            driver: driver,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        let loweredArgIDs = args.enumerated().map { index, argument in
            let raw = driver.lowerExpr(
                argument.expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            // The outer instance is already stored, but argument values are
            // consumed only after all source arguments have been evaluated.
            guard index + 1 < args.count,
                  !sema.symbols.isRecordingOverloadReads,
                  needsEvaluationOrderFreeze(argument.expr, ast: ast, sema: sema),
                  anyExpressionMayMutateState(args.dropFirst(index + 1).lazy.map(\.expr), ast: ast),
                  sema.symbols.isSourceBackedSymbol(chosenCtor),
                  !sema.symbols.isSyntheticStubSymbol(chosenCtor),
                  let argumentType = sema.bindings.exprTypes[argument.expr],
                  arena.exprType(raw) == argumentType,
                  case .primitive(_, .nonNull) = sema.types.kind(of: argumentType),
                  driver.ctx.callableValueInfo(for: raw) == nil,
                  arena.callableValueInfo(for: raw) == nil,
                  arena.platformNullAssertMessages[raw] == nil,
                  !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(raw)
            else { return raw }
            return freezeEvaluationOrderOperand(raw, arena: arena, instructions: &instructions)
        }
        let normalized = driver.callSupportLowerer.normalizedCallArguments(
            providedArguments: loweredArgIDs,
            callBinding: sema.bindings.callBindings[exprID],
            chosenCallee: chosenCtor,
            spreadFlags: args.map(\.isSpread),
            argumentLabels: args.map(\.label),
            sourceArgExprs: args.map(\.expr),
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        var finalArguments = normalized.arguments
        finalArguments.insert(allocatedObj, at: 0)
        materializeSourceBackedFunctionValueArguments(
            chosenCallee: chosenCtor,
            sourceArgExprs: args.map(\.expr),
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions,
            arguments: &finalArguments,
            callBinding: sema.bindings.callBindings[exprID]
        )
        appendReifiedTypeTokens(
            chosenCallee: chosenCtor,
            callBinding: sema.bindings.callBindings[exprID],
            sema: sema,
            interner: interner,
            arena: arena,
            instructions: &instructions,
            arguments: &finalArguments
        )
        let result = arena.appendTemporary(type: boundType)
        let calleeName = sema.symbols.symbol(chosenCtor)?.name ?? interner.intern("<init>")
        let stubOwner = driver.callSupportLowerer.defaultStubOwnerSymbol(for: chosenCtor, sema: sema)
        if normalized.hasOmittedDefaultArguments,
           sema.symbols.externalLinkName(for: chosenCtor)?.isEmpty ?? true ||
            sema.symbols.externalLinkName(for: driver.callSupportLowerer.defaultStubSymbol(for: stubOwner)) != nil
        {
            appendDefaultMaskArguments(
                normalized.defaultMaskWords,
                sema: sema,
                arena: arena,
                instructions: &instructions,
                arguments: &finalArguments
            )
            instructions.append(.call(
                symbol: driver.callSupportLowerer.defaultStubSymbol(for: stubOwner),
                callee: interner.intern(interner.resolve(calleeName) + "$default"),
                arguments: finalArguments,
                result: result,
                canThrow: false
            ))
            return result
        }
        instructions.append(.call(symbol: chosenCtor, callee: calleeName, arguments: finalArguments, result: result, canThrow: true))
        return result
    }
}
