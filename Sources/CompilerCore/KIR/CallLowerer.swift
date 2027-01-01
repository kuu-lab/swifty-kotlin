import Foundation

extension CallLowerer {

    func lowerBinaryExpr(
        _ exprID: ExprID,
        op: BinaryOp,
        lhs: ExprID,
        rhs: ExprID,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        lowerBinaryExpr(
            exprID,
            op: op,
            lhs: lhs,
            rhs: rhs,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions.instructions
        )
    }
}

extension CallLowerer {
    struct CompanionConstructorGuard {
        let companion: SymbolID
        let afterArguments: Bool
    }

    func companionConstructorGuard(
        exprID: ExprID,
        args: [CallArgument],
        sema: SemaModule,
        interner: StringInterner
    ) -> CompanionConstructorGuard? {
        guard let callBinding = sema.bindings.callBinding(for: exprID),
              sema.symbols.symbol(callBinding.chosenCallee)?.kind == .constructor,
              let owner = sema.symbols.parentSymbol(for: callBinding.chosenCallee)
        else {
            return nil
        }

        let explicitCompanion = sema.symbols.companionObjectSymbol(for: owner) ?? .invalid
        let blockCompanion = sema.symbols.companionBlockObjectSymbol(for: owner, interner: interner) ?? .invalid
        let inlineArguments: [UInt64] = args.map { argument in
            guard let binding = sema.bindings.callBinding(for: argument.expr),
                  let function = sema.symbols.symbol(binding.chosenCallee)
            else {
                return 0
            }
            return function.flags.contains(.inlineFunction) ? 1 : 0
        }

        guard let result = LeanParser.runScan(CompanionConstructorInitializationInput(
            inlineArguments: inlineArguments,
            explicitCompanion: UInt32(bitPattern: explicitCompanion.rawValue),
            blockCompanion: UInt32(bitPattern: blockCompanion.rawValue)
        )) else {
            preconditionFailure("Lean companion constructor initialization planner is unavailable")
        }
        let companion = SymbolID(rawValue: Int32(bitPattern: result.companion))
        guard companion != .invalid else { return nil }
        return CompanionConstructorGuard(companion: companion, afterArguments: result.afterArguments)
    }
}

extension CallLowerer {
    func tryLowerEnumBasePropertyRead(
        propertySymbol: SymbolID?,
        receiver: KIRExprID,
        receiverType: TypeID?,
        resultType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let propertySymbol,
              let property = sema.symbols.symbol(propertySymbol),
              property.kind == .property,
              property.fqName == ["kotlin", "Enum", "name"].map(interner.intern)
                || property.fqName == ["kotlin", "Enum", "ordinal"].map(interner.intern)
        else { return nil }
        if let receiverType,
           let (_, receiverClass) = resolveClassTypeSymbol(receiverType, sema: sema),
           receiverClass.kind == .enumClass
        {
            return nil
        }
        let result = arena.appendTemporary(type: resultType)
        instructions.append(.call(
            callee: interner.intern(property.name == interner.intern("name")
                ? "__kk_enum_name" : "kk_unbox_int"),
            arguments: [receiver],
            result: result,
            canThrow: false
        ))
        return result
    }
}

extension CallLowerer {
    func tryEmitEnumHashCodeCall(
        chosenCallee: SymbolID?,
        receiver: MemberCallReceiver,
        arguments: [KIRExprID],
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Bool {
        guard let chosenCallee,
              let receiverType = receiver.type(in: sema),
              let receiverClass = resolveClassTypeSymbol(receiverType, sema: sema)
        else {
            return false
        }

        let isEnum = receiverClass.symbol.kind == .enumClass
        let classID = isEnum ? RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: receiverClass.classType.classSymbol, sema: sema, interner: interner
        ) : 0
        let fqName = sema.symbols.symbol(chosenCallee)?.fqName
        let linkName = sema.symbols.externalLinkName(for: chosenCallee)
        let firstArgument = arguments.first
        let input = EnumHashCodeInput(
            enumHashCodeName: fqName == ["kotlin", "Enum", "hashCode"].map(interner.intern) ? 1 : 0,
            anyHashCodeLink: linkName == "kk_any_member_hashCode" ? 1 : 0,
            hasFirstArgument: firstArgument == nil ? 0 : 1,
            receiver: UInt32(bitPattern: receiver.loweredID.rawValue),
            firstArgument: UInt32(bitPattern: firstArgument?.rawValue ?? 0),
            enumClass: isEnum ? 1 : 0,
            nonNullClass: receiverClass.classType.nullability == .nonNull ? 1 : 0,
            classID: UInt64(bitPattern: classID)
        )
        guard LeanParser.shouldEmitEnumHashCode(input) else { return false }

        let intType = sema.types.make(.primitive(.int, .nonNull))
        let ordinal = arena.appendTemporary(type: intType)
        instructions.append(.call(callee: interner.intern("kk_unbox_int"), arguments: [receiver.loweredID], result: ordinal, canThrow: false))

        let classIDExpr = emitConstant(.intLiteral(classID), type: intType, arena: arena, into: &instructions)
        instructions.append(.call(callee: interner.intern("kk_enum_hash_code"), arguments: [ordinal, classIDExpr], result: result, canThrow: false))
        return true
    }
}

extension CallLowerer {
    /// KUU-763: built-in floating-point range values are opaque
    /// `RuntimeDoubleRangeBox`/`RuntimeFloatRangeBox` handles that register no
    /// Kotlin vtable/itable, so `ClosedFloatingPointRange`/`ClosedRange`
    /// member calls on an interface-typed receiver cannot resolve the box
    /// through `.itableDynamic` (the lookup traps at runtime). Probe the
    /// runtime representation first and fall through to virtual dispatch only
    /// for user-defined implementations — the same pattern the endpoint
    /// properties already use via `emitRuntimeFloatingPointEndpointFastPath`
    func emitFloatingPointRangeMemberProbe<C: RangeReplaceableCollection>(
        chosenCallee: SymbolID?,
        receiverID: KIRExprID,
        sourceReceiverID: KIRExprID? = nil,
        arguments: [KIRExprID],
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        linkedOpenEndRange: Bool = false,
        instructions: inout C
    ) -> Int32? where C.Element == KIRInstruction {
        guard let chosenCallee,
              let calleeInfo = sema.symbols.symbol(chosenCallee),
              calleeInfo.kind == .function,
              let ownerID = sema.symbols.parentSymbol(for: chosenCallee),
              let ownerInfo = sema.symbols.symbol(ownerID)
        else { return nil }
        let owner = ownerInfo.fqName.map(interner.resolve)
        let isClosedFloatingPointRange = owner == [
            "kotlin", "ranges", "ClosedFloatingPointRange",
        ]
        let isClosedRange = owner == ["kotlin", "ranges", "ClosedRange"]
        // Only the dedicated caller validates the linked OpenEndRange
        // declaration and unknown carrier before requesting this probe.
        let isLinkedOpenEndRange = linkedOpenEndRange && owner == ["kotlin", "ranges", "OpenEndRange"]
        let member = interner.resolve(calleeInfo.name)
        let probeName: String
        let arity: Int
        switch member {
        case "contains":
            guard isClosedFloatingPointRange || isClosedRange || isLinkedOpenEndRange else { return nil }
            probeName = "__kk_floating_range_contains_or_null"
            arity = 1
        case "isEmpty":
            guard isClosedFloatingPointRange || isClosedRange || isLinkedOpenEndRange else { return nil }
            probeName = "__kk_floating_range_isEmpty_or_null"
            arity = 0
        case "lessThanOrEquals":
            guard isClosedFloatingPointRange else { return nil }
            probeName = "__kk_floating_range_lessThanOrEquals_or_null"
            arity = 2
        default:
            return nil
        }

        var explicitArguments = arguments
        if let first = explicitArguments.first,
           first == receiverID || first == sourceReceiverID
        {
            explicitArguments.removeFirst()
        }
        let probeArguments = [receiverID] + explicitArguments.prefix(arity)

        let probed = arena.appendTemporary(type: sema.types.nullableAnyType)
        instructions.append(.call(callee: interner.intern(probeName), arguments: probeArguments, result: probed, canThrow: false))
        let null = emitConstant(.null, type: sema.types.nullableAnyType, arena: arena, into: &instructions)
        let interfaceLabel = driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        instructions.append(.jumpIfEqual(lhs: probed, rhs: null, target: interfaceLabel))
        instructions.append(.copy(from: probed, to: result))
        instructions.append(.jump(endLabel))
        instructions.append(.label(interfaceLabel))
        return endLabel
    }
}

extension CallLowerer {
    func tryLowerLexicalExtensionCallableInvocation(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        loweredReceiverID: KIRExprID,
        calleeName: InternedString,
        args: [CallArgument],
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID? {
        let sema = shared.sema
        guard let binding = sema.bindings.callableValueCalls[exprID],
              let calleeExpr = binding.extensionCallableExpr
        else {
            return nil
        }
        let receiver: KIRExprID
        // A lexical receiver-function call consumes the explicit receiver
        // only after its later arguments have been evaluated.
        if case .memberCall = shared.ast.arena.expr(exprID),
           !sema.symbols.isRecordingOverloadReads,
           case .nameRef = shared.ast.arena.expr(calleeExpr),
           let calleeSymbol = sema.bindings.identifierSymbol(for: calleeExpr),
           let calleeInfo = sema.symbols.symbol(calleeSymbol),
           calleeInfo.kind == .local,
           !calleeInfo.flags.contains(.mutable),
           case let .functionType(functionType) = sema.types.kind(of: binding.functionType),
           functionType.nullability == .nonNull,
           !functionType.isSuspend,
           functionType.contextReceivers.isEmpty,
           binding.contextArgumentCount == 0,
           binding.receiverArgumentOffset == 1,
           binding.implicitInvokeReceiverExpr == nil,
           needsEvaluationOrderFreeze(receiverExpr, ast: shared.ast, sema: sema),
           anyExpressionMayMutateState(args.lazy.map(\.expr), ast: shared.ast),
           let receiverType = sema.bindings.exprTypes[receiverExpr],
           functionType.receiver == receiverType,
           shared.arena.exprType(loweredReceiverID) == receiverType,
           case .primitive(_, .nonNull) = sema.types.kind(of: receiverType),
           driver.ctx.callableValueInfo(for: loweredReceiverID) == nil,
           shared.arena.callableValueInfo(for: loweredReceiverID) == nil,
           shared.arena.platformNullAssertMessages[loweredReceiverID] == nil,
           !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(loweredReceiverID)
        {
            receiver = shared.arena.appendTemporary(type: shared.arena.exprType(loweredReceiverID))
            instructions.append(.copy(from: loweredReceiverID, to: receiver))
        } else {
            receiver = loweredReceiverID
        }
        let functionValue = driver.lowerExpr(calleeExpr, shared: shared, emit: &instructions)
        let loweredArgs = args.map { driver.lowerExpr($0.expr, shared: shared, emit: &instructions) }
        return lowerResolvedCallBody(
            exprID,
            args: [CallArgument(expr: receiverExpr)] + args,
            loweredArgIDs: [receiver] + loweredArgs,
            chosen: nil,
            callBinding: nil,
            callableValueCallBinding: binding,
            loweredCallable: driver.ctx.callableValueInfo(for: functionValue),
            loweredCalleeExprID: functionValue,
            sourceCalleeName: calleeName,
            boundType: sema.bindings.exprTypes[exprID],
            knownNames: KnownCompilerNames(interner: shared.interner),
            ast: shared.ast,
            sema: sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions.instructions
        )
    }

    func tryLowerFunctionTypeInvokeMemberCall(
        _ exprID: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        loweredReceiverID: KIRExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard interner.resolve(calleeName) == "invoke",
              let callableValueCallBinding = sema.bindings.callableValueCalls[exprID],
              case .functionType = sema.types.kind(
                  of: sema.types.makeNonNullable(callableValueCallBinding.functionType)
              )
        else {
            return nil
        }
        let loweredArgIDs = args.enumerated().map { argumentIndex, argument in
            let raw = driver.lowerExpr(
                argument.expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            // A later argument can overwrite an earlier mutable-local slot
            // before the callable invocation consumes the evaluated values.
            guard argumentIndex + 1 < args.count,
                  !sema.symbols.isRecordingOverloadReads,
                  needsEvaluationOrderFreeze(argument.expr, ast: ast, sema: sema),
                  anyExpressionMayMutateState(args.dropFirst(argumentIndex + 1).lazy.map(\.expr), ast: ast),
                  case let .functionType(functionType) = sema.types.kind(of: callableValueCallBinding.functionType),
                  functionType.nullability == .nonNull,
                  !functionType.isSuspend,
                  functionType.receiver == nil,
                  functionType.contextReceivers.isEmpty,
                  callableValueCallBinding.extensionCallableExpr == nil,
                  callableValueCallBinding.implicitInvokeReceiverExpr == nil,
                  callableValueCallBinding.contextArgumentCount == 0,
                  callableValueCallBinding.receiverArgumentOffset == 0,
                  let receiverType = arena.exprType(loweredReceiverID),
                  case let .functionType(receiverFunctionType) = sema.types.kind(of: receiverType),
                  receiverFunctionType.nullability == .nonNull,
                  callableValueCallBinding.parameterMapping[argumentIndex] == argumentIndex,
                  functionType.params.indices.contains(argumentIndex),
                  let argumentType = sema.bindings.exprTypes[argument.expr],
                  argumentType == functionType.params[argumentIndex],
                  arena.exprType(raw) == argumentType,
                  case .primitive(_, .nonNull) = sema.types.kind(of: argumentType),
                  driver.ctx.callableValueInfo(for: raw) == nil,
                  arena.callableValueInfo(for: raw) == nil,
                  arena.platformNullAssertMessages[raw] == nil,
                  !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(raw)
            else { return raw }
            return freezeEvaluationOrderOperand(raw, arena: arena, instructions: &instructions)
        }
        let loweredCallable = driver.ctx.callableValueInfo(for: loweredReceiverID)
        return lowerResolvedCallBody(
            exprID,
            args: args,
            loweredArgIDs: loweredArgIDs,
            chosen: nil,
            callBinding: nil,
            callableValueCallBinding: callableValueCallBinding,
            loweredCallable: loweredCallable,
            loweredCalleeExprID: loweredReceiverID,
            sourceCalleeName: calleeName,
            boundType: sema.bindings.exprTypes[exprID],
            knownNames: KnownCompilerNames(interner: interner),
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }
}

extension CallLowerer {
    func lowerIndexedAccessExpr(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        indices: [ExprID],
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        lowerIndexedAccessExpr(
            exprID,
            receiverExpr: receiverExpr,
            indices: indices,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions.instructions
        )
    }

    func lowerIndexedAssignExpr(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        indices: [ExprID],
        valueExpr: ExprID,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        lowerIndexedAssignExpr(
            exprID,
            receiverExpr: receiverExpr,
            indices: indices,
            valueExpr: valueExpr,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions.instructions
        )
    }

    func lowerIndexedCompoundAssignExpr(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        indices: [ExprID],
        valueExpr: ExprID,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        lowerIndexedCompoundAssignExpr(
            exprID,
            receiverExpr: receiverExpr,
            indices: indices,
            valueExpr: valueExpr,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions.instructions
        )
    }
}

extension CallLowerer {
    func lowerLateinitLocalCallableRead(
        symbol: SymbolID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let info = sema.symbols.symbol(symbol),
              info.kind == .local, info.flags.contains(.lateinitProperty)
        else { return nil }
        let resultType = driver.ctx.localDeclaredType(for: symbol)
            ?? driver.lambdaLowerer.typeForSymbolReference(symbol, sema: sema)
        let value: KIRExprID?
        if driver.ctx.isMutableCaptureBoxed(symbol) {
            value = driver.exprLowerer.loadMutableCaptureCellValue(
                symbol: symbol, resultType: resultType, sema: sema,
                arena: arena, interner: interner, instructions: &instructions
            )
        } else {
            value = driver.ctx.localValue(for: symbol)
        }
        guard let value else { return nil }
        return wrapLateinitReadIfNeeded(
            value, symbol: symbol, sema: sema, arena: arena,
            interner: interner, instructions: &instructions
        )
    }
}

extension CallLowerer {
    func tryLowerLateinitIsInitialized(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.isEmpty,
              calleeName == KnownCompilerNames(interner: interner).isInitialized,
              case let .callableRef(boundReceiver, _, _) = ast.arena.expr(receiverExpr),
              !sema.bindings.isUnboundCallableRef(receiverExpr),
              let propertySymbol = sema.bindings.identifierSymbol(for: receiverExpr),
              let propertyInfo = sema.symbols.symbol(propertySymbol),
              propertyInfo.kind == .property,
              propertyInfo.flags.contains(.lateinitProperty)
        else {
            return nil
        }

        let storageExpr: KIRExprID
        if let parentSymbol = sema.symbols.parentSymbol(for: propertySymbol),
           let parentInfo = sema.symbols.symbol(parentSymbol),
           parentInfo.kind != .package,
           parentInfo.kind != .object
        {
            let instanceExpr: KIRExprID
            if let boundReceiver {
                instanceExpr = driver.lowerExpr(
                    boundReceiver,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions
                )
            } else {
                guard let implicitReceiver = driver.ctx.activeImplicitReceiverExprID() else {
                    return nil
                }
                instanceExpr = implicitReceiver
            }
            guard let fieldOffset = sema.symbols.nominalLayout(for: parentSymbol)?.fieldOffsets[
                sema.symbols.backingFieldSymbol(for: propertySymbol) ?? propertySymbol
            ]
            else {
                return nil
            }
            let propertyType = sema.symbols.propertyType(for: propertySymbol) ?? sema.types.anyType
            let offsetExpr = emitConstant(.intLiteral(Int64(fieldOffset)), type: sema.types.intType, arena: arena, into: &instructions)
            let loaded = arena.appendTemporary(type: propertyType)
            instructions.append(.call(
                callee: interner.intern("kk_array_get_inbounds"),
                arguments: [instanceExpr, offsetExpr],
                result: loaded,
                canThrow: false
            ))
            storageExpr = loaded
        } else {
            let storageSymbol = sema.symbols.backingFieldSymbol(for: propertySymbol) ?? propertySymbol
            let storageType = sema.symbols.propertyType(for: storageSymbol)
                ?? sema.symbols.propertyType(for: propertySymbol)
                ?? sema.types.anyType
            let loaded = arena.appendExpr(.symbolRef(storageSymbol), type: storageType)
            instructions.append(.loadGlobal(result: loaded, symbol: storageSymbol))
            storageExpr = loaded
        }

        let resultType = sema.bindings.exprType(for: exprID)
            ?? sema.types.make(.primitive(.boolean, .nonNull))
        let result = arena.appendTemporary(type: resultType)
        emitNonThrowingCall(
            callee: interner.intern("kk_lateinit_is_initialized"),
            arg: storageExpr,
            result: result,
            into: &instructions
        )
        return result
    }

}

extension CallLowerer {
    func tryLowerNominalPropertyInvocation(
        _ exprID: ExprID, receiverExpr: ExprID, args: [CallArgument],
        precomputedReceiver: KIRExprID? = nil,
        shared: KIRLoweringSharedContext, emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID? {
        let sema = shared.sema
        guard let property = sema.bindings.invokeOperatorPropertyCalls[exprID],
              let call = sema.bindings.callBindings[exprID],
              sema.symbols.externalLinkName(for: call.chosenCallee)?.hasPrefix("kk_function_invoke") != true
        else { return nil }
        let arena = shared.arena
        let receiver = precomputedReceiver ?? driver.lowerExpr(receiverExpr, shared: shared, emit: &instructions)
        let propertyValue: KIRExprID?
        if sema.symbols.symbol(property.property)?.kind == .function,
           let bridge = sema.symbols.externalLinkName(for: property.property),
           ["kk_char_code", "kk_char_category", "kk_char_directionality"].contains(bridge)
        {
            let result = arena.appendTemporary(type: property.propertyType)
            instructions.instructions.append(.call(
                symbol: property.property, callee: shared.interner.intern(bridge),
                arguments: [receiver], result: result, canThrow: false
            ))
            propertyValue = result
        } else {
            let stored = lowerStoredMemberPropertyReadValue(
                propertySymbol: property.property, callExprID: exprID, receiverExpr: receiverExpr, loweredReceiverID: receiver,
                resultType: property.propertyType, ast: shared.ast, sema: sema, arena: arena, interner: shared.interner,
                propertyConstantInitializers: shared.propertyConstantInitializers, instructions: &instructions.instructions
            )
            if let stored {
                propertyValue = stored
            } else if let propertyInfo = sema.symbols.symbol(property.property), propertyInfo.kind == .property {
                propertyValue = tryLowerExternalMemberPropertyRead(
                    exprID, loweredReceiverID: receiver, receiverExpr: receiverExpr, calleeName: propertyInfo.name,
                    args: args, ast: shared.ast, sema: sema, arena: arena, interner: shared.interner,
                    instructions: &instructions.instructions,
                    invocationProperty: (property.property, property.propertyType)
                )
            } else {
                propertyValue = nil
            }
        }
        guard let value = propertyValue else { return nil }
        var lastMutatingArgumentIndex: Int?
        let loweredArgs = args.enumerated().map { index, argument in
            let previousAllowance = driver.ctx.pendingLambdaNonLocalReturnAllowance
            driver.ctx.pendingLambdaNonLocalReturnAllowance = allowsNonLocalReturn(
                argumentExpr: argument.expr,
                argumentIndex: index,
                ast: shared.ast,
                sema: sema,
                callBinding: call,
                chosen: call.chosenCallee
            )
            defer { driver.ctx.pendingLambdaNonLocalReturnAllowance = previousAllowance }
            let value = driver.lowerExpr(argument.expr, shared: shared, emit: &instructions)
            return needsEvaluationOrderFreeze(argument.expr, ast: shared.ast, sema: sema)
                && laterArgumentMayMutateState(
                    after: index, args: args, ast: shared.ast,
                    lastMutatingArgumentIndex: &lastMutatingArgumentIndex
                )
                ? freezeEvaluationOrderOperand(value, arena: arena, instructions: &instructions.instructions) : value
        }
        let normalized = driver.callSupportLowerer.normalizedCallArguments(
            providedArguments: loweredArgs, callBinding: call, chosenCallee: call.chosenCallee,
            spreadFlags: args.map(\.isSpread), argumentLabels: args.map(\.label), sourceArgExprs: args.map(\.expr),
            ast: shared.ast, sema: sema, arena: arena, interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers, instructions: &instructions.instructions
        )
        var arguments = normalized.arguments
        if sema.symbols.functionSignature(for: call.chosenCallee)?.receiverType != nil {
            arguments.insert(value, at: 0)
        }
        let result = arena.appendTemporary(type: property.resultType)
        emitMemberCallInstruction(
            normalized: normalized, callBinding: call, chosenCallee: call.chosenCallee,
            calleeName: shared.interner.intern("invoke"),
            receiver: MemberCallReceiver(expr: receiverExpr, loweredID: value, typeOverride: property.propertyType),
            result: result, isSuperCall: false, qualifiedSuperType: nil,
            sema: sema, arena: arena, interner: shared.interner, instructions: &instructions.instructions,
            arguments: arguments, sourceArgExprs: args.map(\.expr), sourceArgLabels: args.map(\.label), callExprID: exprID
        )
        return result
    }
}

extension CallLowerer {
    func tryLowerTableDrivenStringMemberCall(
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        sema: SemaModule,
        interner: StringInterner,
        loweredReceiverID: KIRExprID,
        loweredArgIDs: [KIRExprID],
        result: KIRExprID,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        guard let receiverKind = MemberRuntimeDispatch.stringReceiverKind(
            receiverType: receiverType,
            sema: sema) else {
            return nil
        }
        let memberName = interner.resolve(calleeName)
        let dispatchKey = MemberDispatchKey(
            receiverKind: receiverKind,
            memberName: memberName,
            arity: args.count
        )
        guard let runtimeCall = MemberRuntimeDispatch.stringRuntimeCall(for: dispatchKey) else {
            return nil
        }

        instructions.append(.call(
            callee: interner.intern(runtimeCall.runtimeLinkName),
            arguments: [loweredReceiverID] + loweredArgIDs,
            result: result,
            canThrow: runtimeCall.canThrow
        ))
        return result
    }
}

extension CallLowerer {
    func adaptSuspendFunctionValueArgument(
        _ argument: KIRExprID,
        sourceExpr: ExprID,
        parameterType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        guard let sourceType = sema.bindings.exprTypes[sourceExpr],
              let sourceFunctionType = sema.types.suspendConversionSourceFunctionType(
                  from: sourceType,
                  to: parameterType
              ),
              case let .functionType(sourceFunction) = sema.types.kind(of: sourceFunctionType),
              let convertedType = sema.types.suspendConversionType(from: sourceType, to: parameterType),
              case let .functionType(targetFunction) = sema.types.kind(of: parameterType),
              sourceFunction.contextReceivers.isEmpty
        else {
            return argument
        }

        let originalValue = materializeFunctionValueArgument(
            loweredArgID: argument, argExprID: sourceExpr,
            functionType: sourceFunction, sema: sema, arena: arena,
            interner: interner, instructions: &instructions
        )
        let symbol = driver.ctx.allocateSyntheticGeneratedSymbol()
        let name = interner.intern("kk_suspend_conversion_\(symbol.rawValue)")
        let closureParam = KIRParameter(
            symbol: driver.ctx.allocateSyntheticGeneratedSymbol(), type: sourceType
        )
        let valueTypes = (sourceFunction.receiver.map { [$0] } ?? []) + sourceFunction.params
        let valueParams = valueTypes.map { type in
            KIRParameter(symbol: driver.ctx.allocateSyntheticGeneratedSymbol(), type: type)
        }
        var body: [KIRInstruction] = [.beginBlock]
        let callArguments = ([closureParam] + valueParams).map { parameter in
            let ref = emitConstant(.symbolRef(parameter.symbol), type: parameter.type, arena: arena, into: &body)
            return ref
        }
        let binding = CallableValueCallBinding(
            target: nil,
            functionType: sourceFunctionType,
            parameterMapping: [:]
        )
        guard let invoke = runtimeCallableInvokeCallee(
            callableValueCallBinding: binding, sema: sema, interner: interner
        ) else {
            return argument
        }
        let result = arena.appendTemporary(type: sourceFunction.returnType)
        let thrown = arena.appendTemporary(type: sema.types.nullableAnyType)
        body.append(.call(callee: invoke, arguments: callArguments, result: result, canThrow: true, thrownResult: thrown))
        driver.ctx.emitRethrowIfThrown(thrown, into: &body)
        if sourceFunction.returnType == sema.types.unitType {
            body.append(.returnUnit)
        } else {
            body.append(.returnValue(result))
        }
        body.append(.endBlock)
        let decl = arena.appendDecl(.function(KIRFunction(
            symbol: symbol, name: name, params: [closureParam] + valueParams,
            returnType: sourceFunction.returnType, body: body,
            isSuspend: true, isInline: false
        )))
        driver.ctx.appendGeneratedCallableDecl(decl)
        let ref = arena.appendExpr(.symbolRef(symbol), type: convertedType)
        instructions.append(.constValue(result: ref, value: .symbolRef(symbol)))
        driver.ctx.registerCallableValue(
            ref, symbol: symbol, callee: name,
            captureArguments: [originalValue], hasClosureParam: true
        )
        return materializeFunctionValueArgument(
            loweredArgID: ref, argExprID: sourceExpr,
            functionType: targetFunction, sema: sema, arena: arena,
            interner: interner, instructions: &instructions
        )
    }
}

extension CallLowerer {
    private func canFreezeNestedConstructorArgument(
        _ argument: ExprID, index: Int, raw: KIRExprID, binding: CallBinding,
        sema: SemaModule, arena: KIRArena
    ) -> Bool {
        let chosen = binding.chosenCallee
        guard let constructor = sema.symbols.symbol(chosen),
              constructor.kind == .constructor, constructor.declSite != nil,
              !constructor.flags.contains(.synthetic),
              let ownerID = sema.symbols.parentSymbol(for: chosen),
              let owner = sema.symbols.symbol(ownerID), owner.kind == .class,
              owner.flags.intersection([.innerClass, .valueType, .synthetic]).isEmpty,
              let signature = sema.symbols.functionSignature(for: chosen),
              let parameter = binding.parameterMapping[index],
              signature.parameterTypes.indices.contains(parameter),
              let type = sema.bindings.exprTypes[argument],
              signature.parameterTypes[parameter] == type,
              arena.exprType(raw) == type,
              case .primitive(_, .nonNull) = sema.types.kind(of: type)
        else { return false }
        return driver.ctx.callableValueInfo(for: raw) == nil
            && arena.callableValueInfo(for: raw) == nil
            && arena.platformNullAssertMessages[raw] == nil
            && !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(raw)
    }

    func tryLowerTypeQualifiedConstructorCall(
        _ exprID: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        companionGuard: CompanionConstructorGuard?,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard sema.bindings.isTypeQualifiedConstructorCallExpr(exprID),
              let callBinding = sema.bindings.callBinding(for: exprID)
        else {
            return nil
        }

        let chosen = callBinding.chosenCallee
        let loweredArgIDs = lowerResolvedArgumentOperands(
            args, callBinding: callBinding, chosen: chosen,
            freezesMutableOperands: !sema.symbols.isRecordingOverloadReads,
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
        ) { index, raw in
            canFreezeNestedConstructorArgument(
                args[index].expr, index: index, raw: raw, binding: callBinding, sema: sema, arena: arena
            )
        }
        if let companionGuard, companionGuard.afterArguments {
            driver.emitObjectLazyInitGuardIfNeeded(
                objectSymbol: companionGuard.companion,
                arena: arena,
                sema: sema,
                interner: interner,
                instructions: &instructions
            )
        }

        return lowerResolvedCallBody(
            exprID,
            args: args,
            loweredArgIDs: loweredArgIDs,
            chosen: chosen,
            callBinding: callBinding,
            callableValueCallBinding: nil,
            loweredCallable: nil,
            loweredCalleeExprID: nil,
            sourceCalleeName: calleeName,
            boundType: sema.bindings.exprTypes[exprID],
            knownNames: KnownCompilerNames(interner: interner),
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }
}

final class CallLowerer {
    static func dataClassFieldSlotMask(owner ownerSymbol: SymbolID, sema: SemaModule) -> Int64? {
        guard sema.symbols.symbol(ownerSymbol) != nil,
              let fieldOffsets = sema.symbols.nominalLayout(for: ownerSymbol)?.fieldOffsets
        else {
            return nil
        }
        let children = sema.symbols.children(of: ownerSymbol).compactMap { sema.symbols.symbol($0) }
        guard let primaryConstructor = children.filter({ $0.kind == .constructor }).min(by: { lhs, rhs in
            let lhsOffset = lhs.declSite?.start.offset ?? Int.max
            let rhsOffset = rhs.declSite?.start.offset ?? Int.max
            return lhsOffset != rhsOffset ? lhsOffset < rhsOffset : lhs.id.rawValue < rhs.id.rawValue
        }) else {
            return nil
        }
        let parameterNames = sema.symbols.functionSignature(for: primaryConstructor.id)?
            .valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name } ?? []
        let properties = Dictionary(
            children.filter { $0.kind == .property && !$0.flags.contains(.synthetic) }.map { ($0.name, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var mask: Int64 = 0
        for name in parameterNames {
            guard let property = properties[name],
                  let offset = fieldOffsets[property.id],
                  offset >= 0, offset < 62
            else {
                return nil
            }
            mask |= Int64(1) << Int64(offset)
        }
        return mask
    }

    unowned let driver: KIRLoweringDriver
    private var propertyDeclIDsBySymbol: [SymbolID: DeclID] = [:]
    private var propertyDeclIDsModule: ObjectIdentifier?
    private let propertyDeclIDsLock = NSLock()

    init(driver: KIRLoweringDriver) {
        self.driver = driver
    }

    func propertyDeclID(for propertySymbol: SymbolID, ast: ASTModule, sema: SemaModule) -> DeclID? {
        let moduleID = ObjectIdentifier(ast)
        propertyDeclIDsLock.lock()
        defer { propertyDeclIDsLock.unlock() }
        if propertyDeclIDsModule != moduleID {
            var index: [SymbolID: DeclID] = [:]
            for rawDecl in ast.arena.decls.indices {
                let declID = DeclID(rawValue: Int32(rawDecl))
                guard let symbol = sema.bindings.declSymbols[declID],
                      index[symbol] == nil,
                      let decl = ast.arena.decl(declID),
                      case .propertyDecl = decl
                else {
                    continue
                }
                index[symbol] = declID
            }
            propertyDeclIDsBySymbol = index
            propertyDeclIDsModule = moduleID
        }
        return propertyDeclIDsBySymbol[propertySymbol]
    }

    func allowsNonLocalReturn(
        argumentExpr: ExprID,
        argumentIndex: Int,
        ast: ASTModule,
        sema: SemaModule,
        callBinding: CallBinding?,
        chosen: SymbolID?,
        intrinsicInline: Bool = false
    ) -> Bool {
        guard case .lambdaLiteral = ast.arena.expr(argumentExpr),
              let chosen,
              intrinsicInline || sema.symbols.symbol(chosen)?.flags.contains(.inlineFunction) == true,
              let signature = sema.symbols.functionSignature(for: chosen)
        else {
            return false
        }
        let parameterIndex = callBinding?.parameterMapping[argumentIndex] ?? argumentIndex
        guard signature.parameterTypes.indices.contains(parameterIndex) else {
            return false
        }
        let parameterType = signature.parameterTypes[parameterIndex]
        guard case .functionType = sema.types.kind(of: sema.types.makeNonNullable(parameterType)) else {
            return false
        }
        guard signature.valueParameterAllowsNonLocalReturn.indices.contains(parameterIndex) else {
            return true
        }
        return signature.valueParameterAllowsNonLocalReturn[parameterIndex]
    }
}
