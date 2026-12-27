
extension CallLowerer {
    // - findAssociatedObject takes a reified type argument,
    //   which this compiler only supports via a small special-cased
    //   allowlist (like typeOf<T>()).
    // - properties is not a real kotlin-stdlib name (only the `member`/
    //   `declaredMember`-prefixed variants exist upstream); diff cases rely
    //   on freely shadowing it with a real user-declared extension.
    static let kclassMembers: Set<String> = [
        "findAssociatedObject", "properties", "objectInstance", "sealedSubclasses", "constructors",
        "simpleName", "qualifiedName", "isInstance",
        "isFinal", "isOpen", "isAbstract", "isSealed", "isData",
        "isInner", "isCompanion", "isFun", "isValue",
        "members", "nestedClasses", "typeParameters", "supertypes", "visibility",
    ]

    func lowerMemberCallExpr(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        driver: KIRLoweringDriver,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        let ast = shared.ast
        let sema = shared.sema
        let arena = shared.arena
        let interner = shared.interner
        let propertyConstantInitializers = shared.propertyConstantInitializers

        if let binding = sema.bindings.callBindings[exprID],
           let calleeSymbol = sema.symbols.symbol(binding.chosenCallee),
           calleeSymbol.fqName == KnownCompilerNames(interner: interner).kotlinIsArrayOfFQName
        {
            let receiver = driver.lowerExpr(receiverExpr, shared: shared, emit: &instructions)
            // kotlinc's `isArrayOf` is a non-inline reified function: a
            // reified caller type parameter reaches it only through its
            // upper bound, so `useReifiedToken` stays off to keep the
            // `a.isArrayOf<T>()`-inside-`reified T` erasure semantics.
            let componentToken = runtimeArrayComponentTypeExpr(
                for: binding.substitutedTypeArguments.first ?? sema.types.anyType,
                useReifiedToken: false,
                context: driver.ctx,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions.instructions
            )
            let result = arena.appendTemporary(
                type: sema.bindings.exprType(for: exprID) ?? sema.types.booleanType
            )
            instructions.instructions.append(.call(
                callee: interner.intern("kk_array_is_array_of"),
                arguments: [receiver, componentToken],
                result: result,
                canThrow: false
            ))
            return result
        }

        if let entrySymbol = sema.bindings.enumEntryInvokeReceiverSymbol(for: exprID) {
            let receiverType = sema.symbols.propertyType(for: entrySymbol) ?? sema.types.anyType
            let entryValue = arena.appendExpr(.symbolRef(entrySymbol), type: receiverType)
            instructions.instructions.append(.constValue(result: entryValue, value: .symbolRef(entrySymbol)))
            return lowerMemberLikeCallExpr(
                exprID,
                receiverExpr: receiverExpr,
                calleeName: interner.intern("invoke"),
                args: args,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true,
                instructions: &instructions.instructions,
                loweredReceiverOverride: entryValue
            )
        }

        let companionGuard = sema.bindings.isTypeQualifiedConstructorCallExpr(exprID)
            ? companionConstructorGuard(exprID: exprID, args: args, sema: sema, interner: interner)
            : nil
        if let companionGuard, !companionGuard.afterArguments {
            driver.emitObjectLazyInitGuardIfNeeded(
                objectSymbol: companionGuard.companion,
                arena: arena,
                sema: sema,
                interner: interner,
                instructions: &instructions.instructions
            )
        }

        if sema.bindings.callableValueCalls[exprID]?.extensionCallableExpr != nil {
            let receiver = driver.lowerExpr(receiverExpr, shared: shared, emit: &instructions)
            if let result = tryLowerLexicalExtensionCallableInvocation(
                exprID,
                receiverExpr: receiverExpr,
                loweredReceiverID: receiver,
                calleeName: calleeName,
                args: args,
                shared: shared,
                emit: &instructions
            ) {
                return result
            }
        }

        if sema.bindings.isInvokeOperatorCall(exprID),
           let property = sema.bindings.identifierSymbol(for: exprID),
           sema.symbols.symbol(property)?.kind == .property,
           let propertyType = sema.symbols.propertyType(for: property),
           let chosen = sema.bindings.callBindings[exprID]?.chosenCallee,
           let signature = sema.symbols.functionSignature(for: chosen),
           signature.parameterTypes.count <= 22,
           sema.symbols.externalLinkName(for: chosen)?.hasPrefix("kk_function_invoke") == true {
            let receiver = driver.lowerExpr(receiverExpr, shared: shared, emit: &instructions)
            if let function = lowerStoredMemberPropertyReadValue(
                propertySymbol: property, callExprID: exprID, receiverExpr: receiverExpr, loweredReceiverID: receiver,
                resultType: propertyType, ast: ast, sema: sema, arena: arena, interner: interner,
                propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions.instructions
            ) {
                let values = args.map { argument in
                    let value = driver.lowerExpr(argument.expr, shared: shared, emit: &instructions)
                    return boxValueForAnySlot(value, sourceType: arena.exprType(value) ?? sema.types.anyType,
                        types: sema.types, symbols: sema.symbols, interner: interner, arena: arena,
                        requireNonNull: true, sema: sema, into: &instructions.instructions)
                }
                let callee = signature.parameterTypes.count == 1 ? "kk_function_invoke"
                    : "kk_function_invoke_\(signature.parameterTypes.count)"
                let result = arena.appendTemporary(type: sema.bindings.exprType(for: exprID))
                instructions.instructions.append(.call(callee: interner.intern(callee),
                    arguments: [function] + values, result: result, canThrow: true))
                return result
            }
        }

        if let result = tryLowerNominalPropertyInvocation(
            exprID, receiverExpr: receiverExpr, args: args, shared: shared, emit: &instructions
        ) { return result }

        // BUG-274: whichever specialized lowering strategy below actually
        // handles this member call/access, it targets a real member of
        // `chosenCallee`'s (or, for a property-like access bound only via
        // `identifierSymbol`, that symbol's) owner. When that owner is a
        // source-backed object/companion, its state must not be touched
        // before its lazy clinit-equivalent has run — and several of the
        // strategies below construct the receiver value directly instead of
        // lowering `receiverExpr` through the ordinary bare-name path
        // (`ExprLowerer`'s ``.nameRef`` case, where an external qualifier
        // like `Comp.member()` would otherwise trigger this on its own),
        // most notably a same-class-body reference such as
        // `Companion.member()`. Keying off the resolved target's owner,
        // rather than chasing every receiver-construction shortcut
        // individually, covers all of them uniformly. A no-op for anything
        // that isn't a source-backed object/companion (see `objectLazyInit`).
        //
        // A `const val` read is the exception: Kotlin inlines it at the use
        // site and never runs the owner's clinit (`O.C` must not print
        // `O`'s `init` output). The predicate mirrors
        // `tryFoldConstMemberProperty`'s, so whenever this skips the guard
        // the read is folded; any path that declines to fold still lowers
        // the receiver or the property through its own guarded route.
        if let targetSymbol = sema.bindings.callBindings[exprID]?.chosenCallee
            ?? sema.bindings.identifierSymbol(for: exprID),
           !isFoldableConstProperty(
               targetSymbol, sema: sema, propertyConstantInitializers: propertyConstantInitializers
           ),
           let ownerSymbol = sema.symbols.parentSymbol(for: targetSymbol)
        {
            // KUU-2945: a member that resolves to a nested nominal type
            // (the `P` of `O.P`, a nested class, enum, ...) is a namespace
            // qualifier, not owner state -- `O` in `O.P` is never
            // evaluated, so `O`'s lazy init must not run. The nested
            // object's own guard, when it has one, is emitted by the
            // member-value lowering paths below.
            let targetIsNominalMember = switch sema.symbols.symbol(targetSymbol)?.kind {
            case .object, .class, .interface, .enumClass, .annotationClass:
                true
            default:
                false
            }
            if !targetIsNominalMember {
                driver.emitObjectLazyInitGuardIfNeeded(
                    objectSymbol: ownerSymbol, arena: arena, sema: sema,
                    interner: interner,
                    instructions: &instructions.instructions
                )
            }
        }

        if let lateinitStatus = tryLowerLateinitIsInitialized(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return lateinitStatus
        }

        if let kPropertyResult = tryLowerKPropertyMemberAccess(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return kPropertyResult
        }

        if let kFunctionResult = tryLowerKFunctionMemberAccess(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return kFunctionResult
        }

        if let kParameterResult = tryLowerKParameterMemberAccess(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return kParameterResult
        }

        if let contextualKProperty1GetResult = tryLowerContextualKProperty1GetInvocation(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return contextualKProperty1GetResult
        }

        if let kProperty0GetResult = tryLowerKProperty0GetInvocation(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return kProperty0GetResult
        }

        if let kPropertyGetDelegateResult = tryLowerKPropertyGetDelegateInvocation(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return kPropertyGetDelegateResult
        }

        if let kFunctionCallResult = tryLowerKFunctionCallInvocation(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return kFunctionCallResult
        }

        if let primitiveCompareResult = tryLowerPrimitiveCompareTo(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return primitiveCompareResult
        }

        if let comparableCharResult = tryLowerComparableCharCompareTo(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return comparableCharResult
        }

        if let numberConversionResult = tryLowerNumberConversion(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return numberConversionResult
        }

        let callee = interner.resolve(calleeName)
        let isFlowReceiver = if sema.bindings.isFlowExpr(receiverExpr) {
            true
        } else if sema.bindings.flowElementType(forExpr: receiverExpr) != nil {
            true
        } else if case .nameRef = ast.arena.expr(receiverExpr),
                  let receiverSymbol = sema.bindings.identifierSymbol(for: receiverExpr),
                  sema.bindings.flowElementType(forSymbol: receiverSymbol) != nil
        {
            true
        } else {
            false
        }
        // KSP-499 Stage 3: skip this hard-coded Flow intrinsic dispatch when a
        // real bundled/user Kotlin declaration exists for this exact (Flow
        // owner, member name, arity) — mirrors the same priority check added
        // to the Sema layer (CallTypeChecker+MemberCallInferenceCollectionFlow.swift).
        // Without this, Sema could resolve the call to a genuine Kotlin
        // implementation while KIR lowering still silently rewrote it to the
        // native intrinsic below.
        let hasBundledFlowDeclaration: Bool = {
            guard let receiverType = sema.bindings.exprTypes[receiverExpr],
                  case let .classType(classType) = sema.types.kind(of: receiverType),
                  let ownerSymbol = sema.symbols.symbol(classType.classSymbol)
            else {
                return false
            }
            return sema.bundledIndex.contains(
                ownerFQName: ownerSymbol.fqName,
                name: calleeName
            )
        }()
        if isFlowReceiver, !hasBundledFlowDeclaration {
            if callee == "transform", args.count == 1,
               !(sema.bindings.callBindings[exprID].map { binding in
                   sema.symbols.isSourceBackedSymbol(binding.chosenCallee)
                       && !sema.symbols.isSyntheticStubSymbol(binding.chosenCallee)
               } ?? false)
            {
                let boundType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
                let result = arena.appendTemporary(type: boundType
                )
                let loweredReceiver = driver.lowerExpr(
                    receiverExpr,
                    shared: shared,
                    emit: &instructions
                )
                let loweredLambda = driver.lowerExpr(
                    args[0].expr,
                    shared: shared,
                    emit: &instructions
                )
                let transformTag: Int64 = 11
                let tagExpr = arena.appendExpr(.intLiteral(transformTag), type: sema.types.intType)
                instructions.append(.constValue(result: tagExpr, value: .intLiteral(transformTag)))
                instructions.append(.call(
                    callee: interner.intern("kk_flow_emit"),
                    arguments: [loweredReceiver, loweredLambda, tagExpr],
                    result: result,
                    canThrow: false
                ))
                return result
            }
        }

        if callee == "cancel",
           let receiverType = sema.bindings.exprTypes[receiverExpr],
           isCoroutineContextReceiverType(receiverType, sema: sema, interner: interner)
        {
            let receiverID = driver.lowerExpr(
                receiverExpr,
                shared: shared,
                emit: &instructions
            )
            let resultType = sema.bindings.exprTypes[exprID] ?? sema.types.unitType
            let result = arena.appendTemporary(type: resultType
            )
            let loweredArgs: [KIRExprID]
            switch args.count {
            case 0:
                loweredArgs = []
            case 1:
                loweredArgs = [
                    driver.lowerExpr(
                        args[0].expr,
                        shared: shared,
                        emit: &instructions
                    ),
                ]
            default:
                loweredArgs = []
            }
            let runtimeCallee = interner.intern(args.isEmpty ? "kk_context_cancel_no_cause" : "kk_context_cancel")
            instructions.append(.call(callee: runtimeCallee, arguments: [receiverID] + loweredArgs, result: result, canThrow: false))
            return result
        }

        if let chosen = sema.bindings.callBindings[exprID]?.chosenCallee,
           sema.symbols.symbol(chosen)?.fqName == ["kotlin", "reflect", "full", "findAnnotation"].map(interner.intern),
           let receiverType = sema.bindings.exprTypes[receiverExpr],
           isKClassReceiverType(receiverType, sema: sema, interner: interner) {
            return lowerKClassVarReflectMemberCall(
                exprID, receiverExpr: receiverExpr, memberName: "findAnnotation",
                args: args,
                ast: ast, sema: sema, arena: arena, interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions.instructions
            )
        }

        if case let .callableRef(_, refMember, _) = ast.arena.expr(receiverExpr),
           refMember == KnownCompilerNames(interner: interner).className,
           !sema.bindings.boundClassRefExprs.contains(receiverExpr),
           let classRefTargetType = sema.bindings.classRefTargetType(for: receiverExpr)
        {
            let callee = interner.resolve(calleeName)
            if shouldLowerKClassReflectionMember(exprID, memberName: callee, sema: sema, interner: interner)
            {
                return lowerKClassReflectMemberCall(
                    exprID,
                    classRefTargetType: classRefTargetType,
                    memberName: callee,
                    args: args,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions.instructions
                )
            }
        }

        if let receiverType = sema.bindings.exprTypes[receiverExpr],
           isKClassReceiverType(receiverType, sema: sema, interner: interner)
        {
            let callee = interner.resolve(calleeName)
            if shouldLowerKClassReflectionMember(exprID, memberName: callee, sema: sema, interner: interner)
            {
                return lowerKClassVarReflectMemberCall(
                    exprID,
                    receiverExpr: receiverExpr,
                    memberName: callee,
                    args: args,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions.instructions
                )
            }
        }

        if let scopeResult = tryScopeFunctionLowering(
            exprID,
            receiverExpr: receiverExpr,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return scopeResult
        }

        if interner.resolve(calleeName) == "invoke",
           sema.bindings.callableValueCalls[exprID] != nil,
           sema.types.uniqueStructuralFunctionType(
               for: sema.types.makeNonNullable(sema.bindings.exprType(for: receiverExpr) ?? sema.types.anyType)
           ) != nil
        {
            let loweredReceiverID = driver.lowerExpr(receiverExpr, shared: shared, emit: &instructions)
            if let invokeResult = tryLowerFunctionTypeInvokeMemberCall(
                exprID,
                calleeName: calleeName,
                args: args,
                loweredReceiverID: loweredReceiverID,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions.instructions
            ) {
                return invokeResult
            }
        }

        if let callableBinding = sema.bindings.callableValueCalls[exprID],
           case let .functionType(fnType) = sema.types.kind(of: callableBinding.functionType),
           case let .localValue(localSym) = callableBinding.target,
           let receiverExprType = sema.bindings.exprType(for: receiverExpr) {
            if sema.symbols.symbol(localSym)?.kind == .property,
               let invokeCallee = runtimeCallableInvokeCallee(
                   callableValueCallBinding: callableBinding,
                   sema: sema,
                   interner: interner
               )
            {
                let loweredReceiverID = driver.lowerExpr(
                    receiverExpr,
                    shared: shared,
                    emit: &instructions
                )
                if let functionValue = lowerStoredMemberPropertyReadValue(
                    propertySymbol: localSym, callExprID: exprID,
                    receiverExpr: receiverExpr,
                    loweredReceiverID: loweredReceiverID,
                    resultType: callableBinding.functionType,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions.instructions
                ) {
                    let loweredArgIDs = args.enumerated().map { argumentIndex, argument in
                        let raw = driver.lowerExpr(argument.expr, shared: shared, emit: &instructions)
                        // A later argument may overwrite an earlier local
                        // primitive before this stored callable consumes it.
                        guard argumentIndex + 1 < args.count,
                              !sema.symbols.isRecordingOverloadReads,
                              needsEvaluationOrderFreeze(argument.expr, ast: ast, sema: sema),
                              anyExpressionMayMutateState(args.dropFirst(argumentIndex + 1).lazy.map(\.expr), ast: ast),
                              sema.symbols.isSourceBackedSymbol(localSym),
                              !sema.symbols.isSyntheticStubSymbol(localSym),
                              let owner = sema.symbols.parentSymbol(for: localSym),
                              sema.symbols.symbol(owner)?.kind == .class,
                              sema.symbols.extensionPropertyReceiverType(for: localSym) == nil,
                              case let .classType(receiverClass) = sema.types.kind(of: receiverExprType),
                              receiverClass.nullability == .nonNull,
                              let receiverSymbol = sema.symbols.symbol(receiverClass.classSymbol),
                              receiverSymbol.kind == .class,
                              !receiverSymbol.flags.contains(.valueType),
                              fnType.nullability == .nonNull,
                              !fnType.isSuspend,
                              fnType.receiver == nil,
                              fnType.contextReceivers.isEmpty,
                              callableBinding.extensionCallableExpr == nil,
                              callableBinding.implicitInvokeReceiverExpr == nil,
                              callableBinding.contextArgumentCount == 0,
                              callableBinding.receiverArgumentOffset == 0,
                              callableBinding.parameterMapping[argumentIndex] == argumentIndex,
                              fnType.params.indices.contains(argumentIndex),
                              let argumentType = sema.bindings.exprTypes[argument.expr],
                              argumentType == fnType.params[argumentIndex],
                              arena.exprType(raw) == argumentType,
                              case .primitive(_, .nonNull) = sema.types.kind(of: argumentType),
                              driver.ctx.callableValueInfo(for: raw) == nil,
                              arena.callableValueInfo(for: raw) == nil,
                              arena.platformNullAssertMessages[raw] == nil,
                              !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(raw)
                        else { return raw }
                        let snapshot = arena.appendTemporary(type: arena.exprType(raw))
                        instructions.append(.copy(from: raw, to: snapshot))
                        return snapshot
                    }
                    var invokeArgs = normalizedCallableValueArguments(
                        providedArguments: loweredArgIDs,
                        callableValueCallBinding: callableBinding,
                        sema: sema
                    )
                    if fnType.receiver != nil,
                       callableBinding.receiverArgumentOffset == 0,
                       sema.symbols.extensionPropertyReceiverType(for: localSym) == nil
                    {
                        invokeArgs.insert(loweredReceiverID, at: 0)
                    }
                    let boundType = sema.bindings.exprTypes[exprID] ?? fnType.returnType
                    let result = arena.appendTemporary(type: boundType)
                    instructions.append(.call(
                        symbol: localSym,
                        callee: invokeCallee,
                        arguments: [functionValue] + invokeArgs,
                        result: result,
                        canThrow: false
                    ))
                    return result
                }
            }
            let callableReceiverType: TypeID? = if let receiver = fnType.receiver {
                fnType.params.count == args.count ? receiver : nil
            } else if !fnType.params.isEmpty && args.count == fnType.params.count - 1 {
                fnType.params[0]
            } else {
                nil
            }
            if let receiverType = callableReceiverType,
               sema.types.isSubtype(
                   sema.types.makeNonNullable(receiverExprType),
                   receiverType
               )
            {
                let boundType = sema.bindings.exprTypes[exprID] ?? fnType.returnType
                let loweredReceiver = driver.lowerExpr(receiverExpr, shared: shared, emit: &instructions)
                let lateinitFunction = lowerLateinitLocalCallableRead(
                    symbol: localSym, sema: sema, arena: arena,
                    interner: interner, instructions: &instructions.instructions
                )
                let loweredArgIDs = args.map { argument in
                    driver.lowerExpr(argument.expr, shared: shared, emit: &instructions)
                }
                let result = arena.appendTemporary(type: boundType)
                if let lateinitFunction,
                   let invokeCallee = runtimeCallableInvokeCallee(
                       callableValueCallBinding: callableBinding, sema: sema, interner: interner
                   )
                {
                    instructions.append(.call(
                        symbol: localSym, callee: invokeCallee,
                        arguments: [lateinitFunction, loweredReceiver] + loweredArgIDs,
                        result: result, canThrow: false
                    ))
                } else if let localExprID = driver.ctx.localValue(for: localSym),
                          let info = driver.ctx.callableValueInfo(for: localExprID)
                {
                    var allArgs = info.captureArguments
                    allArgs.append(loweredReceiver)
                    allArgs.append(contentsOf: loweredArgIDs)
                    instructions.append(.call(symbol: info.symbol, callee: info.callee, arguments: allArgs, result: result, canThrow: false))
                } else if let localExprID = driver.ctx.localValue(for: localSym),
                          let invokeCallee = runtimeCallableInvokeCallee(
                              callableValueCallBinding: callableBinding,
                              sema: sema,
                              interner: interner
                          )
                {
                    let allArgs = [localExprID, loweredReceiver] + loweredArgIDs
                    instructions.append(.call(symbol: localSym, callee: invokeCallee, arguments: allArgs, result: result, canThrow: false))
                } else {
                    let allArgs = [loweredReceiver] + loweredArgIDs
                    instructions.append(.call(symbol: localSym, callee: calleeName, arguments: allArgs, result: result, canThrow: false))
                }
                return result
            }
        }

        if let callableBinding = sema.bindings.callableValueCalls[exprID],
           callableBinding.target == nil,
           case .functionType = sema.types.kind(of: callableBinding.functionType),
           let invokeCallee = runtimeCallableInvokeCallee(
               callableValueCallBinding: callableBinding,
               sema: sema,
               interner: interner
           )
        {
            let functionValue = driver.lowerExpr(receiverExpr, shared: shared, emit: &instructions)
            let loweredArgIDs = args.map { argument in
                driver.lowerExpr(argument.expr, shared: shared, emit: &instructions)
            }
            let invokeArgs = normalizedCallableValueArguments(
                providedArguments: loweredArgIDs,
                callableValueCallBinding: callableBinding,
                sema: sema
            )
            let boundType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
            let result = arena.appendTemporary(type: boundType)
            instructions.append(.call(callee: invokeCallee, arguments: [functionValue] + invokeArgs, result: result, canThrow: false))
            return result
        }

        let effectiveCalleeName = if sema.bindings.isInvokeOperatorCall(exprID) {
            KnownCompilerNames(interner: interner).invoke
        } else {
            calleeName
        }
        if let typeQualifiedConstructorResult = tryLowerTypeQualifiedConstructorCall(
            exprID,
            calleeName: effectiveCalleeName,
            args: args,
            companionGuard: companionGuard,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) { return typeQualifiedConstructorResult }
        if args.count == 1,
           sema.bindings.isSamConversion(args[0].expr),
           sema.bindings.callBinding(for: exprID) == nil
        {
            return driver.lowerExpr(
                args[0].expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions.instructions
            )
        }
        if let objProp = tryLowerObjectMemberPropertyRead(
            exprID, receiverExpr: receiverExpr, args: args, ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) { return objProp }
        if let fqnQualifiedValue = tryLowerFQNQualifiedValue(
            exprID,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions.instructions
        ) { return fqnQualifiedValue }
        if let fqnTopLevelResult = tryLowerFQNTopLevelResolvedCall(
            exprID,
            calleeName: effectiveCalleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) { return fqnTopLevelResult }
        return lowerMemberLikeCallExpr(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: effectiveCalleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true,
            instructions: &instructions.instructions
        )
    }

}
