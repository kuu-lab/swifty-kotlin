private enum VirtualFunctionReferenceThunkCallee {
    case runtimeBackedList(InternedString)
    case enumEntryDispatch(symbol: SymbolID, name: InternedString)
    case virtualDispatch(KIRDispatchKind)
}

/// A currently published project member has real Kotlin object dispatch
/// metadata even though its imported symbol carries the synthetic flag.
/// Limit the callable-reference exception to ordinary vararg targets; the
/// caller still requires a bound receiver and ordinary virtual eligibility.
func isImportedProjectVarargReferenceTarget(
    _ symbol: SymbolID, sema: SemaModule, interner: StringInterner
) -> Bool {
    guard let target = sema.symbols.symbol(symbol), target.kind == .function,
          let provider = sema.symbols.importedProjectProvider(for: symbol),
          let owner = sema.symbols.parentSymbol(for: symbol),
          sema.symbols.importedProjectProvider(for: owner) == provider,
          let ownerInfo = sema.symbols.symbol(owner),
          ownerInfo.kind == .class || ownerInfo.kind == .interface,
          !sema.symbols.isSyntheticStubSymbol(symbol),
          let link = sema.symbols.externalLinkName(for: symbol), !link.isEmpty,
          CallLowerer.isSourceBackedLinkName(link),
          let signature = sema.symbols.functionSignature(for: symbol),
          signature.receiverType != nil, signature.valueParameterIsVararg.contains(true),
          !signature.isSuspend, signature.contextReceiverTypes.isEmpty,
          signature.contextParameterTypes.isEmpty, signature.reifiedTypeParameterIndices.isEmpty,
          !TypeCheckHelpers().declaresExtensionReceiver(symbol, sema: sema, interner: interner)
    else { return false }
    return true
}

extension LambdaLowerer {
    func virtualFunctionReferenceThunk(
        targetSymbol: SymbolID,
        receiverStaticType: TypeID?,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner
    ) -> (symbol: SymbolID, name: InternedString)? {
        let targetInfo = sema.symbols.symbol(targetSymbol)
        let signature = sema.symbols.functionSignature(for: targetSymbol)
        let owner = sema.symbols.parentSymbol(for: targetSymbol)
        let ownerInfo = owner.flatMap { sema.symbols.symbol($0) }
        let ownerKind: VirtualFunctionReferenceOwnerKind = if let ownerInfo {
            switch ownerInfo.kind {
            case .class: .classType
            case .interface: .interfaceType
            case .enumClass: .enumClass
            default: .other
            }
        } else {
            .none
        }
        let ownerType = signature?.receiverType
        let declaresExtensionReceiver = TypeCheckHelpers().declaresExtensionReceiver(
            targetSymbol, sema: sema, interner: interner
        )
        // An enum-owned symbol can be an abstract stub even when an entry supplies the concrete override.
        let enumDispatchCallee: (symbol: SymbolID, name: InternedString)? = {
            guard let ownerInfo,
                  let targetInfo
            else {
                return nil
            }
            let helperName = NameMangler.enumEntryDispatchHelperName(
                for: targetInfo, interner: interner
            )
            guard let helper = sema.symbols.lookupAll(
                fqName: ownerInfo.fqName + [helperName]
            ).first(where: {
                sema.symbols.symbol($0)?.kind == .function
            }), let helperInfo = sema.symbols.symbol(helper),
               let helperSignature = sema.symbols.functionSignature(for: helper),
               helperSignature.typeParameterSymbols.isEmpty,
               helperSignature.reifiedTypeParameterIndices.isEmpty,
               !helperSignature.isSuspend
            else {
                return nil
            }
            return (helper, helperInfo.name)
        }()
        let runtimeBackedListCallee: InternedString? = {
            guard let receiverStaticType, let targetInfo else { return nil }
            // Runtime-backed MutableList boxes have no Kotlin itable, so add references need the member-call bridge.
            return driver.callLowerer.runtimeBackedListMemberCallee(
                memberName: targetInfo.name,
                receiverType: receiverStaticType,
                chosenCallee: targetSymbol,
                sema: sema,
                interner: interner
            )
        }()
        let dispatch: KIRDispatchKind? = ownerType.flatMap { ownerType in
            driver.callLowerer.resolveVirtualDispatch(
                callee: targetSymbol,
                receiverTypeID: receiverStaticType ?? ownerType,
                sema: sema,
                interner: interner
            )
        }
        guard let plan = LeanParser.virtualFunctionReferencePlan(VirtualFunctionReferenceFacts(
            targetIsFunction: targetInfo?.kind == .function,
            hasSignature: signature != nil,
            contextFree: signature.map {
                $0.contextReceiverTypes.isEmpty && $0.contextParameterTypes.isEmpty
            } ?? false,
            hasNoExtensionReceiver: !declaresExtensionReceiver,
            hasOwnerReceiverType: ownerType != nil,
            ownerKind: ownerKind,
            parameterCountMatches: signature.map {
                $0.valueParameterSymbols.count == $0.parameterTypes.count
            } ?? false,
            ownerIsSyntheticOrImported: ownerInfo.map {
                $0.flags.contains(.synthetic) || $0.flags.contains(.importedLibrary)
            } ?? false,
            isAddMember: targetInfo?.name == interner.intern("add"),
            hasSingleValueParameter: signature?.parameterTypes.count == 1,
            returnsBoolean: signature?.returnType == sema.types.booleanType,
            runtimeBackedListMemberAvailable: runtimeBackedListCallee != nil,
            enumDispatchHelperAvailable: enumDispatchCallee != nil,
            virtualDispatchAvailable: dispatch != nil
        )) else {
            return nil
        }
        let selectedCallee: VirtualFunctionReferenceThunkCallee
        switch plan {
        case .ineligible:
            return nil
        case .runtimeBackedList:
            guard let runtimeBackedListCallee else { return nil }
            selectedCallee = .runtimeBackedList(runtimeBackedListCallee)
        case .enumEntryDispatch:
            guard let enumDispatchCallee else { return nil }
            selectedCallee = .enumEntryDispatch(
                symbol: enumDispatchCallee.symbol,
                name: enumDispatchCallee.name
            )
        case .virtualDispatch:
            guard let dispatch else { return nil }
            selectedCallee = .virtualDispatch(dispatch)
        }
        guard let targetInfo, let signature, let ownerType else { return nil }
        let dispatchReceiverType = receiverStaticType ?? ownerType
        let name = targetInfo.name
        let thunkFQName = [
            interner.intern("kk_function_virtual_thunk_\(targetSymbol.rawValue)_\(dispatchReceiverType.rawValue)"),
            name,
        ]
        if let existing = sema.symbols.lookup(fqName: thunkFQName) {
            return (existing, name)
        }
        let thunkSymbol = sema.symbols.define(
            kind: .function,
            name: name,
            fqName: thunkFQName,
            declSite: nil,
            visibility: .private,
            flags: [.synthetic]
        )
        let receiverSymbol = driver.callSupportLowerer.syntheticReceiverParameterSymbol(functionSymbol: thunkSymbol)
        var params = [KIRParameter(symbol: receiverSymbol, type: ownerType)]
        var parameterSymbols: [SymbolID] = []
        var argExprs: [KIRExprID] = []
        var body: [KIRInstruction] = [.beginBlock]
        let receiverExpr = emitConstant(.symbolRef(receiverSymbol), type: ownerType, arena: arena, into: &body)
        for (index, elementType) in signature.parameterTypes.enumerated() {
            let type = signature.valueParameterIsVararg.indices.contains(index) && signature.valueParameterIsVararg[index]
                ? primitiveVarargArrayType(elementType: elementType, sema: sema, interner: interner)
                    ?? referenceVarargArrayType(elementType: elementType, sema: sema, interner: interner) ?? elementType
                : elementType
            let paramSymbol = sema.symbols.define(
                kind: .valueParameter,
                name: interner.intern("$p\(index)"),
                fqName: thunkFQName + [interner.intern("$p\(index)")],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            sema.symbols.setPropertyType(type, for: paramSymbol)
            parameterSymbols.append(paramSymbol)
            params.append(KIRParameter(symbol: paramSymbol, type: type))
            let argExpr = emitConstant(.symbolRef(paramSymbol), type: type, arena: arena, into: &body)
            argExprs.append(argExpr)
        }
        switch selectedCallee {
        case let .runtimeBackedList(callee):
            let boxedResult = arena.appendTemporary(type: sema.types.anyType)
            let thrownResult = arena.appendTemporary(type: sema.types.nullableAnyType)
            body.append(.constValue(result: thrownResult, value: .null))
            body.append(.call(
                callee: callee,
                arguments: [receiverExpr] + argExprs,
                result: boxedResult,
                canThrow: true,
                thrownResult: thrownResult
            ))
            let rethrowLabel = driver.ctx.makeLoopLabel()
            let continuationLabel = driver.ctx.makeLoopLabel()
            body.append(.jumpIfNotNull(value: thrownResult, target: rethrowLabel))
            let result = arena.appendTemporary(type: signature.returnType)
            body.append(.call(callee: interner.intern("__kk_unbox_bool_static"), arguments: [boxedResult], result: result, canThrow: false))
            body.append(.jump(continuationLabel))
            body.append(.label(rethrowLabel))
            body.append(.rethrow(value: thrownResult))
            body.append(.label(continuationLabel))
            body.append(.returnValue(result))
        case let .enumEntryDispatch(symbol, callee):
            let result = arena.appendTemporary(type: signature.returnType)
            body.append(.call(
                symbol: symbol,
                callee: callee,
                arguments: [receiverExpr] + argExprs,
                result: result,
                canThrow: false
            ))
            switch sema.types.kind(of: signature.returnType) {
            case .unit, .nothing(.nonNull):
                body.append(.returnUnit)
            default:
                body.append(.returnValue(result))
            }
        case let .virtualDispatch(dispatch):
            let result = arena.appendTemporary(type: signature.returnType)
            let probeEndLabel = driver.callLowerer.emitFloatingPointRangeMemberProbe(
                chosenCallee: targetSymbol,
                receiverID: receiverExpr,
                arguments: argExprs,
                result: result,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &body
            )
            body.append(.virtualCall(
                symbol: targetSymbol,
                callee: name,
                receiver: receiverExpr,
                arguments: argExprs,
                result: result,
                canThrow: false,
                dispatch: dispatch
            ))
            if let probeEndLabel {
                body.append(.label(probeEndLabel))
            }
            switch sema.types.kind(of: signature.returnType) {
            case .unit, .nothing(.nonNull):
                body.append(.returnUnit)
            default:
                body.append(.returnValue(result))
            }
        }
        body.append(.endBlock)
        sema.symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: ownerType,
                parameterTypes: signature.parameterTypes,
                returnType: signature.returnType,
                isSuspend: signature.isSuspend,
                valueParameterSymbols: parameterSymbols,
                valueParameterIsVararg: signature.valueParameterIsVararg,
                typeParameterSymbols: signature.typeParameterSymbols,
                typeParameterUpperBoundsList: signature.typeParameterUpperBoundsList,
                classTypeParameterCount: signature.classTypeParameterCount
            ),
            for: thunkSymbol
        )
        driver.ctx.appendGeneratedCallableDecl(arena.appendDecl(.function(KIRFunction(
            symbol: thunkSymbol,
            name: name,
            params: params,
            returnType: signature.returnType,
            body: body,
            isSuspend: signature.isSuspend,
            isInline: false
        ))))
        return (thunkSymbol, name)
    }

    func packOrdinaryCallableVarargValues(
        _ arguments: [KIRExprID], targetSymbol: SymbolID, parameterOffset: Int,
        resultType: TypeID,
        sema: SemaModule, arena: KIRArena, interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> [KIRExprID] {
        guard let signature = sema.symbols.functionSignature(for: targetSymbol),
              signature.valueParameterIsVararg.contains(true),
              !signature.isSuspend, signature.contextReceiverTypes.isEmpty,
              signature.reifiedTypeParameterIndices.isEmpty,
              !driver.callLowerer.kirIsRuntimeBridgedCallee(targetSymbol, sema: sema),
              parameterOffset >= 0, arguments.count == parameterOffset + signature.parameterTypes.count
        else { return arguments }
        let expected = sema.types.make(.functionType(FunctionType(
            params: arguments.dropFirst(parameterOffset).map { arena.exprType($0) ?? sema.types.anyType },
            returnType: resultType, isCallableReference: true
        )))
        let boundReceiver: (symbol: SymbolID, receiverType: TypeID)? = signature.receiverType != nil
            && parameterOffset > 0
            ? arena.exprType(arguments[parameterOffset - 1]).map { (targetSymbol, $0) } : nil
        let helpers = TypeCheckHelpers()
        if helpers.contextualCallableFunctionType(
            for: signature, bindReceiver: true, boundReceiver: boundReceiver, expectedFunctionType: expected,
            interner: interner, allowScalarVarargAdaptation: false, sema: sema
        ) != nil { return arguments }
        let scalarParameters: [TypeID]? = helpers.contextualCallableFunctionType(
            for: signature, bindReceiver: true, boundReceiver: boundReceiver, expectedFunctionType: expected,
            interner: interner, sema: sema
        ).flatMap { type in
            guard case let .functionType(function) = sema.types.kind(of: type) else { return nil }
            return function.params
        }
        var result = arguments
        for index in signature.parameterTypes.indices
            where signature.valueParameterIsVararg.indices.contains(index) && signature.valueParameterIsVararg[index] {
            let elementType = signature.parameterTypes[index]
            let allocatedElement = scalarParameters.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? elementType
            let primitiveArray = primitiveVarargArrayType(elementType: elementType, sema: sema, interner: interner)
            let arrayType = primitiveArray
                ?? referenceVarargArrayType(elementType: allocatedElement, sema: sema, interner: interner)
            let packed = driver.callSupportLowerer.packVarargArguments(
                argIndices: [parameterOffset + index], providedArguments: arguments,
                spreadFlags: Array(repeating: false, count: arguments.count),
                listifyResult: arrayType == nil, boxPrimitiveElements: primitiveArray == nil,
                resultType: arrayType, arena: arena, interner: interner,
                intType: sema.types.intType, anyType: sema.types.anyType,
                types: sema.types, symbols: sema.symbols, sema: sema, instructions: &instructions
            )
            let storageType = arrayType ?? driver.constructorParameterStorageType(
                at: index, signature: signature, sema: sema, interner: interner
            )
            let typed = arena.appendTemporary(type: storageType)
            instructions.append(.copy(from: packed, to: typed))
            result[parameterOffset + index] = typed
        }
        return result
    }
}
