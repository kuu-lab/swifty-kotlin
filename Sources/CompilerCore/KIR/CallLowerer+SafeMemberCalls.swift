import RuntimeABI


extension CallLowerer {
    // The recovered defaults describe the bundled collection, sequence and
    // range APIs, not other declarations sharing their short name.
    func isSourceBackedStdlibJoinToString(
        chosenCallee: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let chosenCallee,
              sema.symbols.isSourceBackedSymbol(chosenCallee),
              let declaration = sema.symbols.symbol(chosenCallee)
        else { return false }
        let names = KnownCompilerNames(interner: interner)
        return [names.kotlinCollectionsPackage, names.kotlinSequencesPackage, names.kotlinRangesPackage].contains {
            declaration.fqName == $0 + [names.joinToString]
        }
    }

    /// Complete the null arm for an already allocated result and labels.
    /// The caller retains its original check and placeholder allocation order.
    private func emitSafeNullArm(
        _ nullValue: KIRExprID,
        result: KIRExprID,
        call callLabel: Int32,
        end endLabel: Int32,
        emit instructions: inout KIRLoweringEmitContext
    ) {
        instructions.append(.constValue(result: nullValue, value: .null))
        instructions.append(.copy(from: nullValue, to: result))
        instructions.append(.jump(endLabel))
        instructions.append(.label(callLabel))
    }

    // swiftlint:disable:next cyclomatic_complexity
    func lowerSafeMemberCallExpr(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext,
        precomputedReceiverID: KIRExprID? = nil
    ) -> KIRExprID {
        let ast = shared.ast
        let sema = shared.sema
        let arena = shared.arena
        let interner = shared.interner
        let propertyConstantInitializers = shared.propertyConstantInitializers
        let boundType = sema.bindings.exprTypes[exprID]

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

        let foldCallBinding = args.isEmpty ? sema.bindings.callBindings[exprID] : nil
        let foldCalleeIsConst: Bool = {
            guard let chosen = foldCallBinding?.chosenCallee,
                  propertyConstantInitializers[chosen] != nil,
                  let symInfo = sema.symbols.symbol(chosen)
            else { return false }
            return symInfo.flags.contains(.constValue)
        }()
        let foldReceiverNonNullable: Bool = {
            guard let receiverType = sema.bindings.exprTypes[receiverExpr] else { return false }
            return receiverType == sema.types.makeNonNullable(receiverType)
        }()
        let safeCallStrategy = LeanSafeMemberCallPlanner.decide(
            isLateinitForm: false,
            isScopeFunction: sema.bindings.scopeFunctionKind(for: exprID) != nil,
            hasNoArgs: args.isEmpty,
            isConstCallee: foldCalleeIsConst,
            receiverNonNullable: foldReceiverNonNullable
        )

        if safeCallStrategy == .scopeFunction {
            let scopeBoundType = boundType ?? sema.types.anyType
            let nullableResultType = sema.types.makeNullable(scopeBoundType)
            let result = arena.appendTemporary(type: nullableResultType
            )
            let loweredReceiver = precomputedReceiverID ?? driver.lowerExpr(
                receiverExpr,
                shared: shared,
                emit: &instructions
            )
            let nonNullLabel = driver.ctx.makeLoopLabel()
            let endLabel = driver.ctx.makeLoopLabel()
            instructions.append(.jumpIfNotNull(value: loweredReceiver, target: nonNullLabel))
            let nullVal = arena.appendExpr(.unit, type: nullableResultType)
            emitSafeNullArm(nullVal, result: result, call: nonNullLabel, end: endLabel, emit: &instructions)
            if let scopeResult = tryScopeFunctionLowering(
                exprID,
                receiverExpr: receiverExpr,
                args: args,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions.instructions,
                precomputedReceiver: loweredReceiver
            ) {
                instructions.append(.copy(from: scopeResult, to: result))
            }
            instructions.append(.label(endLabel))
            return result
        }

        // Only fold actual const val properties (constValue flag); regular
        // immutable class members must not be folded because the receiver
        // expression may have side effects that would be silently dropped.
        // Only fold when the receiver is statically non-nullable.
        // For nullable receivers, safe-call semantics (`receiver?.const`)
        // require the result to be null if the receiver is null, so we
        // must not replace the whole expression with the constant value.
        if safeCallStrategy == .constFold,
           let chosen = foldCallBinding?.chosenCallee,
           let constant = propertyConstantInitializers[chosen]
        {
            let id = arena.appendExpr(constant, type: boundType ?? sema.types.anyType)
            instructions.append(.constValue(result: id, value: constant))
            return id
        }

        var loweredReceiverID = precomputedReceiverID ?? driver.lowerExpr(
            receiverExpr,
            shared: shared, emit: &instructions
        )

        if let binding = sema.bindings.callBindings[exprID],
           let calleeSymbol = sema.symbols.symbol(binding.chosenCallee),
           calleeSymbol.fqName == KnownCompilerNames(interner: interner).kotlinIsArrayOfFQName
        {
            let resultType = boundType ?? sema.types.makeNullable(sema.types.booleanType)
            let result = arena.appendTemporary(type: resultType)
            let nonNullLabel = driver.ctx.makeLoopLabel()
            let endLabel = driver.ctx.makeLoopLabel()
            instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: nonNullLabel))
            let nullValue = arena.appendExpr(.unit, type: resultType)
            emitSafeNullArm(nullValue, result: result, call: nonNullLabel, end: endLabel, emit: &instructions)
            let componentToken = runtimeArrayComponentTypeExpr(
                for: binding.substitutedTypeArguments.first ?? sema.types.anyType,
                useReifiedToken: false,
                context: driver.ctx,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions.instructions
            )
            let nonNullResult = arena.appendTemporary(type: sema.types.booleanType)
            instructions.append(.call(
                callee: interner.intern("kk_array_is_array_of"),
                arguments: [loweredReceiverID, componentToken],
                result: nonNullResult,
                canThrow: false
            ))
            instructions.append(.copy(from: nonNullResult, to: result))
            instructions.append(.label(endLabel))
            return result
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
            instructions: &instructions.instructions,
            precomputedReceiver: loweredReceiverID,
            safeCall: true
        ) {
            return numberConversionResult
        }

        if let comparableCharResult = tryLowerComparableCharCompareToSafeCall(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            loweredReceiverID: loweredReceiverID,
            allowReceiverSnapshot: precomputedReceiverID == nil,
            boundType: boundType,
            shared: shared,
            emit: &instructions
        ) {
            return comparableCharResult
        }

        // KUU-3670: a member property declared `T` on a generic owner crosses
        // the read boundary as a raw erased handle. Keeping the safe-call
        // merge slot at the erased type preserves the handle until the
        // claim-site checkcast instead of reinterpreting it as the
        // substituted representation first.
        let safeCallDeclaresErasedProperty: Bool = {
            let memberSymbol = sema.bindings.identifierSymbol(for: exprID)
                ?? sema.bindings.callBindings[exprID]?.chosenCallee
            guard let memberSymbol,
                  let declaredType = sema.symbols.propertyType(for: memberSymbol)
                    ?? sema.symbols.propertySymbol(forAccessor: memberSymbol)
                        .flatMap({ sema.symbols.propertyType(for: $0) })
            else {
                return false
            }
            return kirIsNonReifiedErasedABIType(declaredType, sema: sema)
        }()
        let result = arena.appendTemporary(
            type: safeCallDeclaresErasedProperty
                ? sema.types.nullableAnyType
                : boundType ?? sema.types.anyType
        )
        let safeReceiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        let nonNullSafeReceiverType = sema.types.makeNonNullable(safeReceiverType)
        let isNonPrimitiveReceiver = if case .primitive = sema.types.kind(of: nonNullSafeReceiverType) {
            false
        } else {
            true
        }
        let effectiveCalleeName = if sema.bindings.isInvokeOperatorCall(exprID) {
            interner.intern("invoke")
        } else {
            calleeName
        }
        let calleeStr = interner.resolve(effectiveCalleeName)
        let isUnresolvedCoroutineHandleMember = Self.unresolvedCoroutineHandleMemberNames.contains(calleeStr)
            && ReceiverClassifier(sema: sema, interner: interner)
                .isCoroutineHandleReceiverType(nonNullSafeReceiverType)

        // KClass handles are runtime boxes with no source itable, so member
        // calls reached through `?.` must use the same runtime registry
        // bridges as the non-safe-call path in `lowerMemberCallExpr`.
        if shouldLowerKClassReflectionMember(exprID, memberName: calleeStr, sema: sema, interner: interner),
           isKClassReceiverType(nonNullSafeReceiverType, sema: sema, interner: interner)
        {
            var kclassExpr = loweredReceiverID
            let callLabel = driver.ctx.makeLoopLabel()
            let endLabel = driver.ctx.makeLoopLabel()
            instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: callLabel))
            let nullValue = arena.appendExpr(.null, type: boundType ?? sema.types.nullableAnyType)
            emitSafeNullArm(nullValue, result: result, call: callLabel, end: endLabel, emit: &instructions)
            let valueArgs: [KIRExprID] = calleeStr == "isInstance"
                ? args.map { argument in
                    // A mutable local may be overwritten by this argument.
                    // Snapshot the evaluated handle only on the nonnull arm.
                    if precomputedReceiverID == nil,
                       args.count == 1, argument.label == nil, !argument.isSpread,
                       !sema.symbols.isRecordingOverloadReads,
                       needsEvaluationOrderFreeze(receiverExpr, ast: ast, sema: sema),
                       expressionMayMutateState(argument.expr, ast: ast),
                       let symbol = sema.bindings.identifierSymbol(for: receiverExpr),
                       driver.ctx.localValue(for: symbol) == loweredReceiverID,
                       sema.bindings.exprTypes[receiverExpr] == safeReceiverType,
                       driver.ctx.localDeclaredType(for: symbol) == safeReceiverType,
                       arena.exprType(loweredReceiverID) == safeReceiverType,
                       sema.types.nullability(of: safeReceiverType) == .nullable,
                       { () -> Bool in
                           switch sema.types.kind(of: safeReceiverType) {
                           case .kClassType: return true
                           case let .classType(type): return type.classSymbol == sema.types.kClassInterfaceSymbol
                           default: return false
                           }
                       }(),
                       driver.ctx.callableValueInfo(for: loweredReceiverID) == nil,
                       arena.callableValueInfo(for: loweredReceiverID) == nil,
                       arena.platformNullAssertMessages[loweredReceiverID] == nil,
                       !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(loweredReceiverID)
                    {
                        let saved = arena.appendTemporary(type: safeReceiverType)
                        instructions.append(.copy(from: loweredReceiverID, to: saved))
                        kclassExpr = saved
                    }
                    return driver.lowerExpr(argument.expr, shared: shared, emit: &instructions)
                }
                : []
            let memberResult = lowerKClassRuntimeMemberCall(
                exprID,
                kclassExpr: kclassExpr,
                memberName: calleeStr,
                valueArgs: valueArgs,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions.instructions
            )
            instructions.append(.copy(from: memberResult, to: result))
            instructions.append(.label(endLabel))
            return result
        }

        let selectedNumericCallee = sema.bindings.callBinding(for: exprID)?.chosenCallee
        let selectsUserNumericExtension = selectsUserNumericExtension(
            calleeStr, chosenCallee: selectedNumericCallee, sema: sema, interner: interner
        )
        if !selectsUserNumericExtension, args.count == 1,
           calleeStr == "mod",
           let types = retainedFloatingModTypes(receiverExpr: receiverExpr, argumentExpr: args[0].expr, sema: sema)
        {
            let nonNullLabel = driver.ctx.makeLoopLabel()
            let endLabel = driver.ctx.makeLoopLabel()
            instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: nonNullLabel))
            let nullableResultType = sema.types.makeNullable(types.result)
            let nullValue = arena.appendExpr(.unit, type: nullableResultType)
            let nullableResult = arena.appendTemporary(type: nullableResultType)
            emitSafeNullArm(nullValue, result: nullableResult, call: nonNullLabel, end: endLabel, emit: &instructions)

            // A typed non-null snapshot both unboxes a nullable receiver and
            // preserves its original value across argument side effects.
            // Widening must never receive the nullable Float box's raw bits.
            let receiver = arena.appendTemporary(type: types.receiver)
            instructions.append(.copy(from: loweredReceiverID, to: receiver))
            let argument = driver.lowerExpr(args[0].expr, shared: shared, emit: &instructions)
            let nonNullResult = arena.appendTemporary(type: types.result)
            emitRetainedFloatingMod(
                receiver: receiver, argument: argument, result: nonNullResult,
                types: types, sema: sema, arena: arena, interner: interner, instructions: &instructions.instructions
            )
            instructions.append(.copy(from: nonNullResult, to: nullableResult))
            instructions.append(.label(endLabel))
            return nullableResult
        }

        // Primitive arithmetic member calls share the same lowering as operator
        // syntax. Keep the argument behind the safe-call null check, then feed a
        // non-null receiver to operator lowering so nullable boxing is removed
        // before the intrinsic reads its bits. Floating-point operands need the
        // operator path for the same widening conversions as non-safe calls.
        if args.count == 1,
           let binaryOp = selectedPrimitiveBinaryOperation(selectedNumericCallee, sema: sema)
        {
            let receiverType = sema.types.makeNonNullable(safeReceiverType)
            let nonNullLabel = driver.ctx.makeLoopLabel()
            let endLabel = driver.ctx.makeLoopLabel()
            let callResultType = sema.types.makeNonNullable(boundType ?? sema.types.anyType)
            let nullableResultType = sema.types.makeNullable(callResultType)
            let nullValue = arena.appendExpr(.unit, type: nullableResultType)
            instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: nonNullLabel))
            instructions.append(.constValue(result: nullValue, value: .null))
            let nullableResult = arena.appendTemporary(type: nullableResultType)
            instructions.append(.copy(from: nullValue, to: nullableResult))
            instructions.append(.jump(endLabel))
            instructions.append(.label(nonNullLabel))

            let nonNullReceiver = arena.appendTemporary(type: receiverType)
            instructions.append(.copy(from: loweredReceiverID, to: nonNullReceiver))
            let loweredArgument = driver.lowerExpr(
                args[0].expr,
                shared: shared,
                emit: &instructions
            )
            let nonNullResult = arena.appendTemporary(type: callResultType)
            instructions.append(.binary(
                op: binaryOp,
                lhs: nonNullReceiver,
                rhs: loweredArgument,
                result: nonNullResult
            ))
            instructions.append(.copy(from: nonNullResult, to: nullableResult))
            instructions.append(.label(endLabel))
            return nullableResult
        }

        if !selectsUserNumericExtension, args.count == 1,
           !isLegacyArithmeticMemberName(calleeStr)
        {
            let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
            let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
            if sema.types.isSigned(nonNullReceiverType) || sema.types.isUnsigned(nonNullReceiverType) {
                let rawRhsType = sema.bindings.exprTypes[args[0].expr] ?? sema.types.anyType
                let primitiveCallee = retainedIntegralFlooringCallee(
                    calleeStr, receiverType: nonNullReceiverType, rawRhsType: rawRhsType,
                    types: sema.types, interner: interner
                )
                if let primitiveCallee {
                    let nonNullLabel = driver.ctx.makeLoopLabel()
                    let endLabel = driver.ctx.makeLoopLabel()
                    instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: nonNullLabel))
                    let callResultType = sema.types.makeNonNullable(boundType ?? sema.types.anyType)
                    let nullableResultType = sema.types.makeNullable(callResultType)
                    let nullValue = arena.appendExpr(.unit, type: nullableResultType)
                    instructions.append(.constValue(result: nullValue, value: .null))
                    let nullableResult = arena.appendTemporary(type: nullableResultType)
                    instructions.append(.copy(from: nullValue, to: nullableResult))
                    instructions.append(.jump(endLabel))
                    instructions.append(.label(nonNullLabel))
                    let nonNullReceiver = arena.appendTemporary(type: nonNullReceiverType)
                    instructions.append(.copy(from: loweredReceiverID, to: nonNullReceiver))
                    let nonNullResult = arena.appendTemporary(type: callResultType)
                    let loweredArgID = driver.lowerExpr(
                        args[0].expr,
                        shared: shared,
                        emit: &instructions
                    )
                    instructions.append(.call(
                        callee: primitiveCallee,
                        arguments: [nonNullReceiver, loweredArgID],
                        result: nonNullResult,
                        canThrow: false
                    ))
                    instructions.append(.copy(from: nonNullResult, to: nullableResult))
                    instructions.append(.label(endLabel))
                    return nullableResult
                }
            }
        }

        // NOTE: Arguments are intentionally NOT lowered here. Each path
        // below must lower arguments only after the receiver null check so
        // that `receiver?.f(sideEffect())` does not evaluate sideEffect()
        // when receiver is null.

        // Safe integral toString shares the generic, type-tagged path
        // below. Its null branch still returns a nullable String.
        let anyFallbackReceiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        let nonNullAnyFallbackReceiverType = sema.types.makeNonNullable(anyFallbackReceiverType)
        let isKClassReceiver = isKClassReceiverType(
            anyFallbackReceiverType, sema: sema, interner: interner
        )
        let allowsAnyFallback: Bool = if isKClassReceiver
            || usesPrimitiveAnyFallbackRepresentation(for: anyFallbackReceiverType, sema: sema)
        {
            true
        } else {
            switch sema.types.kind(of: nonNullAnyFallbackReceiverType) {
            case .stringStruct:
                false
            case .primitive:
                true
            case .typeParam:
                true
            case .nothing:
                // A `Nothing?` receiver (`null` literal, `v: Nothing?`) unwraps to
                // non-null `Nothing` under a safe call. Its member scope is `Any`'s,
                // so `toString`/`hashCode`/`equals` resolve to the tagged
                // `kk_any_*` fallback, matching `Any?` receivers (KUU-3146).
                true
            default:
                nonNullAnyFallbackReceiverType == sema.types.anyType
            }
        }
        if args.isEmpty, calleeStr == "toString", allowsAnyFallback {
            // Raw Long, ULong and Double values can share the null sentinel
            // bits. When both typing and lowering prove a non-null scalar,
            // render it without inspecting those bits for null. Genuinely
            // nullable receivers still use the original boxed null check.
            if arena.exprType(loweredReceiverID) == anyFallbackReceiverType {
                switch sema.types.kind(of: anyFallbackReceiverType) {
                case .primitive(.long, .nonNull),
                     .primitive(.ulong, .nonNull),
                     .primitive(.double, .nonNull):
                    let rendered = emitAnyToStringWithNullGuard(
                        valueID: loweredReceiverID,
                        valueType: anyFallbackReceiverType,
                        sema: sema,
                        arena: arena,
                        interner: interner,
                        instructions: &instructions.instructions
                    )
                    instructions.append(.copy(from: rendered, to: result))
                    return result
                default:
                    break
                }
            }
            let tag = anyFallbackTag(for: anyFallbackReceiverType, sema: sema)
            let intType = sema.types.make(.primitive(.int, .nonNull))
            let callLabel = driver.ctx.makeLoopLabel()
            let endLabel = driver.ctx.makeLoopLabel()
            let nullExpr = arena.appendExpr(.null, type: boundType ?? sema.types.nullableAnyType)
            instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: callLabel))
            emitSafeNullArm(nullExpr, result: result, call: callLabel, end: endLabel, emit: &instructions)
            let tagID = emitConstant(.intLiteral(tag), type: intType, arena: arena, into: &instructions)
            if case .primitive = sema.types.kind(of: nonNullAnyFallbackReceiverType) {
                instructions.append(.call(
                    callee: interner.intern("kk_any_to_string"),
                    arguments: [loweredReceiverID, tagID],
                    result: result,
                    canThrow: false
                ))
            } else {
                emitRethrowingToStringCall(
                    "__kk_any_to_string_throwing", arguments: [loweredReceiverID, tagID], result: result,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
            }
            instructions.append(.label(endLabel))
            return result
        }

        if args.isEmpty, calleeStr == "hashCode", allowsAnyFallback {
            let intType = sema.types.make(.primitive(.int, .nonNull))
            let callLabel = driver.ctx.makeLoopLabel()
            let endLabel = driver.ctx.makeLoopLabel()
            let nullExpr = arena.appendExpr(.null, type: boundType ?? sema.types.nullableAnyType)
            instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: callLabel))
            emitSafeNullArm(nullExpr, result: result, call: callLabel, end: endLabel, emit: &instructions)
            let hashReceiverID = boxSentinelProneValueForAnyDispatch(
                loweredReceiverID,
                sourceType: anyFallbackReceiverType,
                sema: sema,
                interner: interner,
                arena: arena,
                into: &instructions.instructions
            )
            let receiverTag = anyFallbackTag(for: anyFallbackReceiverType, sema: sema)
            let receiverTagID = emitConstant(.intLiteral(receiverTag), type: intType, arena: arena, into: &instructions)
            emitAnyHashCodeCall(
                receiverType: anyFallbackReceiverType, arguments: [hashReceiverID, receiverTagID], result: result,
                sema: sema, arena: arena, interner: interner, instructions: &instructions.instructions
            )
            instructions.append(.label(endLabel))
            return result
        }

        if args.count == 1, calleeStr == "equals", allowsAnyFallback {
            let intType = sema.types.make(.primitive(.int, .nonNull))
            let callLabel = driver.ctx.makeLoopLabel()
            let endLabel = driver.ctx.makeLoopLabel()
            let nullExpr = arena.appendExpr(.null, type: boundType ?? sema.types.nullableAnyType)
            instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: callLabel))
            emitSafeNullArm(nullExpr, result: result, call: callLabel, end: endLabel, emit: &instructions)
            let loweredEqualsArg = driver.lowerExpr(
                args[0].expr,
                shared: shared, emit: &instructions
            )
            let receiverTag = anyFallbackTag(for: anyFallbackReceiverType, sema: sema)
            let argType = sema.bindings.exprTypes[args[0].expr] ?? sema.types.anyType
            let argTag = anyFallbackTag(for: argType, sema: sema)
            // A raw Long/ULong/Double operand whose bits collide with the null
            // sentinel (-0.0, Long.MIN_VALUE, ULong 2^63) reads as null inside
            // kk_any_equals, so `a?.equals(-0.0)` lost a legitimate value
            // (KUU-3784). Box it before the bridge.
            let equalsArgID = boxSentinelProneValueForAnyDispatch(
                loweredEqualsArg,
                sourceType: argType,
                sema: sema,
                interner: interner,
                arena: arena,
                into: &instructions.instructions
            )
            let receiverTagID = emitConstant(.intLiteral(receiverTag), type: intType, arena: arena, into: &instructions)
            let argTagID = emitConstant(.intLiteral(argTag), type: intType, arena: arena, into: &instructions)
            emitTaggedAnyEquality(
                chosenCallee: sema.bindings.callBindings[exprID]?.chosenCallee,
                receiverType: anyFallbackReceiverType,
                arguments: [loweredReceiverID, receiverTagID, equalsArgID, argTagID],
                boxedResult: result, sema: sema, arena: arena, interner: interner,
                instructions: &instructions.instructions
            )
            instructions.append(.label(endLabel))
            return result
        }

        if args.isEmpty, selectedSameTypePrimitiveIdentity(selectedNumericCallee, sema: sema) != nil {
            // Lifting an identity into a safe call preserves the already
            // lowered nullable receiver's payload and its null state.
            instructions.append(.copy(from: loweredReceiverID, to: result))
            return result
        }

        if args.isEmpty {
            let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
            let rawNonNullReceiverType = sema.types.makeNonNullable(receiverType)
            let nonNullReceiverType = smartcastNarrowedPrimitiveType(of: rawNonNullReceiverType, sema: sema)
                ?? rawNonNullReceiverType
            let resultType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
            let nonNullResultType = sema.types.makeNonNullable(resultType)
            if let plan = primitiveMemberConversionPlan(
                calleeStr, receiverType: nonNullReceiverType, resultType: nonNullResultType,
                types: sema.types, interner: interner
            ), !selectedOrdinaryConversionRequiresInvocation(selectedNumericCallee, sema: sema) {
                let nonNullLabel = driver.ctx.makeLoopLabel()
                let endLabel = driver.ctx.makeLoopLabel()
                instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: nonNullLabel))
                let nullValue = arena.appendExpr(.unit, type: resultType)
                emitSafeNullArm(nullValue, result: result, call: nonNullLabel, end: endLabel, emit: &instructions)
                // For a cross-type copy, the old nullable box has the
                // receiver's type. Unbox its payload and let the result copy
                // box it again using the conversion's result type.
                let conversionReceiverID = materializePrimitiveValue(
                    loweredReceiverID, toType: nonNullReceiverType, sema: sema,
                    arena: arena, instructions: &instructions.instructions
                ) ?? loweredReceiverID
                let nonNullResult = arena.appendTemporary(type: nonNullResultType)
                if case let .runtime(callee) = plan {
                    instructions.append(.call(callee: callee, arguments: [conversionReceiverID], result: nonNullResult, canThrow: false))
                } else {
                    instructions.append(.copy(from: conversionReceiverID, to: nonNullResult))
                }
                instructions.append(.copy(from: nonNullResult, to: result))
                instructions.append(.label(endLabel))
                return result
            }
        }

        let isSuperCall = sema.bindings.isSuperCallExpr(exprID)
        let callBinding = recoverMemberCallBinding(
            exprID: exprID,
            receiverExpr: receiverExpr,
            calleeName: effectiveCalleeName,
            argumentExprs: args.map(\.expr),
            sema: sema,
            interner: interner
        ) ?? sema.bindings.callBindings[exprID]
        let chosen: SymbolID? = if let chosenCallee = callBinding?.chosenCallee, chosenCallee != .invalid {
            chosenCallee
        } else {
            nil
        }

        // Proven non-null raw primitives can occupy the same bit pattern as
        // the nullable sentinel. A safe call on one of them is redundant.
        // Keep the check for values whose semantic or lowered type is boxed
        // and for every genuinely nullable receiver.
        let hasProvenRawNonNullReceiver: Bool = if arena.exprType(loweredReceiverID) == safeReceiverType {
            switch sema.types.kind(of: safeReceiverType) {
            case .primitive(.long, .nonNull),
                 .primitive(.ulong, .nonNull),
                 .primitive(.double, .nonNull): true
            default: false
            }
        } else {
            false
        }
        let callLabel = hasProvenRawNonNullReceiver ? nil : driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        if let callLabel {
            // Check before lowering arguments so a null receiver never
            // evaluates the argument expressions.
            let nullExpr = arena.appendExpr(.null, type: boundType ?? sema.types.nullableAnyType)
            instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: callLabel))
            emitSafeNullArm(nullExpr, result: result, call: callLabel, end: endLabel, emit: &instructions)
        }

        func finishSafeMemberCall(
            _ value: KIRExprID,
            copyIfSame: Bool = true,
            emit instructions: inout KIRLoweringEmitContext
        ) -> KIRExprID {
            if copyIfSame || value != result {
                instructions.append(.copy(from: value, to: result))
            }
            instructions.append(.label(endLabel))
            return result
        }

        if !isSuperCall, args.isEmpty,
           shouldUseCheckedCharSequenceToString(
               chosen, receiverType: safeReceiverType, sema: sema, interner: interner
           ) {
            let converted = emitAnyToStringWithNullGuard(
                valueID: loweredReceiverID, valueType: safeReceiverType, sema: sema,
                arena: arena, interner: interner, instructions: &instructions.instructions
            )
            return finishSafeMemberCall(converted, emit: &instructions)
        }

        if let invokeResult = tryLowerNominalPropertyInvocation(
            exprID, receiverExpr: receiverExpr, args: args, precomputedReceiver: loweredReceiverID,
            shared: shared, emit: &instructions
        ) {
            return finishSafeMemberCall(invokeResult, emit: &instructions)
        }

        if let invokeResult = tryLowerLexicalExtensionCallableInvocation(
            exprID,
            receiverExpr: receiverExpr,
            loweredReceiverID: loweredReceiverID,
            calleeName: effectiveCalleeName,
            args: args,
            shared: shared,
            emit: &instructions
        ) {
            return finishSafeMemberCall(invokeResult, emit: &instructions)
        }

        if let primitiveCompareResult = tryLowerPrimitiveCompareTo(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: effectiveCalleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            precomputedReceiver: loweredReceiverID,
            instructions: &instructions.instructions
        ) {
            return finishSafeMemberCall(primitiveCompareResult, emit: &instructions)
        }

        if let invokeResult = tryLowerFunctionTypeInvokeMemberCall(
            exprID,
            calleeName: effectiveCalleeName,
            args: args,
            loweredReceiverID: loweredReceiverID,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions.instructions
        ) {
            return finishSafeMemberCall(invokeResult, emit: &instructions)
        }

        if let callableBinding = sema.bindings.callableValueCalls[exprID],
           case let .functionType(fnType) = sema.types.kind(of: callableBinding.functionType),
           let invokeCallee = runtimeCallableInvokeCallee(
               callableValueCallBinding: callableBinding,
               sema: sema,
               interner: interner
           )
        {
            var callSymbol: SymbolID?
            var callCallee = invokeCallee
            var callPrefix: [KIRExprID]?
            switch callableBinding.target {
            case .localValue(let localSym):
                if sema.symbols.symbol(localSym)?.kind == .property {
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
                        callSymbol = localSym
                        var prefix = [functionValue]
                        if fnType.receiver != nil,
                           callableBinding.receiverArgumentOffset == 0,
                           sema.symbols.extensionPropertyReceiverType(for: localSym) == nil
                        {
                            prefix.append(loweredReceiverID)
                        }
                        callPrefix = prefix
                    }
                } else if let functionValue = lowerLateinitLocalCallableRead(
                    symbol: localSym, sema: sema, arena: arena,
                    interner: interner, instructions: &instructions.instructions
                ) {
                    callSymbol = localSym
                    callPrefix = [functionValue, loweredReceiverID]
                } else if let localExprID = driver.ctx.localValue(for: localSym) {
                    if let info = driver.ctx.callableValueInfo(for: localExprID) {
                        callSymbol = info.symbol
                        callCallee = info.callee
                        callPrefix = info.captureArguments + [loweredReceiverID]
                    } else {
                        callSymbol = localSym
                        callPrefix = [localExprID, loweredReceiverID]
                    }
                }
            case nil:
                callPrefix = [loweredReceiverID]
            case .symbol:
                break
            }
            if var callPrefix {
                let loweredArgIDs = args.enumerated().map { argumentIndex, argument in
                    let raw = driver.lowerExpr(argument.expr, shared: shared, emit: &instructions)
                    // The stored callable has already been loaded in the
                    // non-null arm. Preserve earlier primitive operands
                    // before a later argument can overwrite their slots.
                    guard argumentIndex + 1 < args.count,
                          callLabel != nil,
                          precomputedReceiverID == nil,
                          !sema.symbols.isRecordingOverloadReads,
                          case let .localValue(propertySymbol) = callableBinding.target,
                          callSymbol == propertySymbol,
                          callPrefix.count == 1,
                          sema.symbols.symbol(propertySymbol)?.kind == .property,
                          sema.symbols.isSourceBackedSymbol(propertySymbol),
                          !sema.symbols.isSyntheticStubSymbol(propertySymbol),
                          let owner = sema.symbols.parentSymbol(for: propertySymbol),
                          sema.symbols.symbol(owner)?.kind == .class,
                          sema.symbols.extensionPropertyReceiverType(for: propertySymbol) == nil,
                          case let .classType(receiverClass) = sema.types.kind(of: safeReceiverType),
                          receiverClass.nullability == .nullable || receiverClass.nullability == .nonNull,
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
                          needsEvaluationOrderFreeze(argument.expr, ast: ast, sema: sema),
                          anyExpressionMayMutateState(args.dropFirst(argumentIndex + 1).lazy.map(\.expr), ast: ast),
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
                callPrefix.append(contentsOf: normalizedCallableValueArguments(
                    providedArguments: loweredArgIDs,
                    callableValueCallBinding: callableBinding,
                    sema: sema
                ))
                let nonNullResult = arena.appendTemporary(type: fnType.returnType)
                instructions.append(.call(symbol: callSymbol, callee: callCallee, arguments: callPrefix, result: nonNullResult, canThrow: false))
                return finishSafeMemberCall(nonNullResult, emit: &instructions)
            }
        }

        // Handle the safe-call form here after the receiver null check;
        // otherwise the generic fallback emits an undefined `name` symbol.
        if tryLowerKCallableNameAccess(
            propertySymbol: sema.bindings.identifierSymbol(for: exprID),
            receiverType: nonNullSafeReceiverType,
            receiverID: loweredReceiverID,
            result: result,
            calleeName: effectiveCalleeName,
            sema: sema,
            interner: interner,
            instructions: &instructions.instructions
        ) {
            instructions.append(.label(endLabel))
            return result
        }

        // Keep the member's non-null primitive result separate from the safe-call
        // merge slot so ABI lowering boxes sentinel-colliding payloads.
        let memberResultType: TypeID = {
            let resultType = arena.exprType(result) ?? sema.types.nullableAnyType
            let memberSymbol = sema.bindings.identifierSymbol(for: exprID) ?? chosen
            let declaredType = memberSymbol.flatMap {
                sema.symbols.propertyType(for: $0) ?? sema.symbols.functionSignature(for: $0)?.returnType
            }
            guard let declaredType else { return resultType }
            // A nullable-underlying value class member yields the `V` payload
            // representation; splitting the merge slot lets the `V` -> `V?`
            // copy box it rather than storing the payload verbatim
            // (KUU-3115).
            if nullableUnderlyingValueClassSymbol(
                of: sema.types.kind(of: declaredType),
                types: sema.types, symbols: sema.symbols
            ) != nil,
               valueClassBoxTargetIsBoxed(
                   sema.types.kind(of: resultType), symbols: sema.symbols
               )
            {
                return declaredType
            }
            guard case let .primitive(declaredPrimitive, .nonNull) = resolveValueClassKind(
                      sema.types.kind(of: declaredType), types: sema.types, symbols: sema.symbols
                  ),
                  case let .primitive(resultPrimitive, .nonNull) = resolveValueClassKind(
                      sema.types.kind(of: sema.types.makeNonNullable(resultType)),
                      types: sema.types, symbols: sema.symbols
                  ),
                  declaredPrimitive == resultPrimitive
            else { return resultType }
            return sema.types.makeNonNullable(resultType)
        }()
        let memberResult = arena.exprType(result) == memberResultType
            ? result : arena.appendTemporary(type: memberResultType)

        // Preserve the getter or backing-field value: a platform Unit! may
        // carry null even when the property's declared type is Unit.

        if let enumProperty = tryLowerEnumEntryPropertyRead(
            exprID,
            loweredReceiverID: loweredReceiverID,
            receiverExpr: receiverExpr,
            calleeName: effectiveCalleeName,
            args: args,
            sema: sema,
            arena: arena,
            interner: interner,
            resultTypeOverride: memberResultType,
            instructions: &instructions.instructions
        ) {
            return finishSafeMemberCall(enumProperty, emit: &instructions)
        }

        if args.isEmpty, !ast.arena.isExplicitCall(exprID),
           let property = sema.bindings.identifierSymbol(for: exprID)
               ?? chosen.flatMap({ sema.symbols.accessorOwnerProperty(for: $0) }),
           let endpoint = linkedFloatingOpenRangeEndpoint(
               property: property, receiverType: nonNullSafeReceiverType, sema: sema, interner: interner
           ),
           let endpointValue = tryLowerInterfaceItablePropertyGetterRead(
               propertySymbol: property, loweredReceiverID: loweredReceiverID,
               resultType: sema.types.nullableAnyType, sema: sema, arena: arena,
               interner: interner, openFloatingEndpoint: endpoint.selector, instructions: &instructions.instructions
           )
        {
            return finishSafeMemberCall(endpointValue, emit: &instructions)
        }

        if args.isEmpty,
           let bridge = checkedCollectionSizeGetter(
               sema.bindings.identifierSymbol(for: exprID)
                   ?? sema.bindings.callBindings[exprID]?.chosenCallee,
               receiverType: sema.bindings.exprTypes[receiverExpr],
               sema: sema, interner: interner
           )
        {
            emitThrowingCall(callee: bridge, arg: loweredReceiverID, result: memberResult, into: &instructions.instructions)
            return finishSafeMemberCall(memberResult, copyIfSame: false, emit: &instructions)
        }

        if args.isEmpty,
           let propSym = sema.bindings.identifierSymbol(for: exprID),
           let extLink = sema.symbols.externalLinkName(for: propSym),
           !extLink.isEmpty,
           !shouldDeferCollectionSizePropertyRead(
               propSym,
               receiverExpr: receiverExpr,
               sema: sema,
               interner: interner
           )
        {
            var getterArguments = [loweredReceiverID]
            appendRuntimePropertyGetterResultTypeToken(
                to: &getterArguments,
                linkName: extLink,
                property: propSym,
                resultType: boundType ?? memberResultType,
                receiverType: nonNullSafeReceiverType,
                receiverDeclaration: sema.bindings.identifierSymbol(for: receiverExpr),
                usageRange: ast.arena.exprRange(exprID),
                sema: sema,
                interner: interner,
                arena: arena,
                instructions: &instructions.instructions
            )
            instructions.append(.call(
                symbol: propSym,
                callee: interner.intern(extLink),
                arguments: getterArguments,
                result: memberResult,
                canThrow: declaredExternalPropertyGetterCanThrow(
                    property: propSym, linkName: extLink, argumentCount: getterArguments.count, sema: sema
                )
            ))
            return finishSafeMemberCall(memberResult, copyIfSame: false, emit: &instructions)
        }

        if let accessorRead = tryLowerMemberPropertyAccessorRead(
            exprID,
            loweredReceiverID: loweredReceiverID,
            receiverExpr: receiverExpr,
            result: memberResult,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions.instructions
        ) {
            return finishSafeMemberCall(accessorRead, copyIfSame: false, emit: &instructions)
        }

        // Stored (field-backed) member property read, e.g. `w?.value` on a
        // class/value-class whose property has no custom getter. Without this,
        // safe-call property reads fell through to the generic call fallback
        // below, which emits a call to a callee literally named after the
        // property (e.g. "value") instead of a field-offset read — an
        // undefined symbol at link time.
        if let storedRead = tryLowerStoredMemberPropertyRead(
            exprID,
            receiverExpr: receiverExpr,
            loweredReceiverID: loweredReceiverID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            resultTypeOverride: memberResultType,
            instructions: &instructions.instructions
        ) {
            return finishSafeMemberCall(storedRead, emit: &instructions)
        }

        // The retained unbound Char/String bootstrap call has the same
        // concat operation as a direct call. Preserve the receiver payload
        // across argument effects and emit only inside the non-null arm.
        if chosen == nil, sema.bindings.callableValueCalls[exprID] == nil,
           isLegacyCharStringPlusCall(calleeStr, receiverExpr: receiverExpr, args: args, sema: sema)
        {
            let receiver = materializePrimitiveValue(
                loweredReceiverID, toType: sema.types.charType, sema: sema,
                arena: arena, instructions: &instructions.instructions
            ) ?? loweredReceiverID
            let evaluatedReceiver = if receiver == loweredReceiverID,
               needsEvaluationOrderFreeze(receiverExpr, ast: ast, sema: sema),
               expressionMayMutateState(args[0].expr, ast: ast)
            {
                freezeEvaluationOrderOperand(receiver, arena: arena, instructions: &instructions.instructions)
            } else {
                receiver
            }
            let argument = driver.lowerExpr(args[0].expr, shared: shared, emit: &instructions)
            let stringResult = arena.appendTemporary(type: sema.types.stringType)
            emitLegacyCharStringPlus(
                receiver: evaluatedReceiver, argument: argument, result: stringResult,
                sema: sema, arena: arena, interner: interner, instructions: &instructions.instructions
            )
            return finishSafeMemberCall(stringResult, emit: &instructions)
        }

        // The null guard has already selected the non-null path. Snapshot
        // an ordinary mutable class receiver before its arguments can
        // reassign the slot; specialized and metadata-bearing paths stay put.
        if callLabel != nil,
           precomputedReceiverID == nil,
           let chosen,
           sema.bindings.callBindings[exprID]?.chosenCallee == chosen,
           sema.bindings.callableValueCalls[exprID] == nil,
           !sema.symbols.isRecordingOverloadReads,
           needsEvaluationOrderFreeze(receiverExpr, ast: ast, sema: sema),
           anyExpressionMayMutateState(args.lazy.map(\.expr), ast: ast),
           sema.symbols.symbol(chosen)?.kind == .function,
           sema.symbols.isSourceBackedSymbol(chosen),
           !sema.symbols.isSyntheticStubSymbol(chosen),
           let receiverType = arena.exprType(loweredReceiverID),
           case let .classType(receiverClass) = sema.types.kind(of: receiverType),
           receiverClass.nullability == .nullable || receiverClass.nullability == .nonNull,
           let receiverSymbol = sema.symbols.symbol(receiverClass.classSymbol),
           receiverSymbol.kind == .class,
           !receiverSymbol.flags.contains(.valueType),
           driver.ctx.callableValueInfo(for: loweredReceiverID) == nil,
           arena.callableValueInfo(for: loweredReceiverID) == nil,
           arena.platformNullAssertMessages[loweredReceiverID] == nil,
           !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(loweredReceiverID)
        {
            let snapshot = arena.appendTemporary(type: arena.exprType(loweredReceiverID))
            instructions.append(.copy(from: loweredReceiverID, to: snapshot))
            loweredReceiverID = snapshot
        }

        let bootstrapWindowChunkPlan = unboundBootstrapListWindowChunkPlan(
            exprID: exprID, receiverExpr: receiverExpr, calleeName: effectiveCalleeName,
            chosenCallee: chosen, args: args, ast: ast, sema: sema, interner: interner
        )
        let bootstrapRangeWindowedPlan = unboundBootstrapRangeWindowedPlan(
            exprID: exprID, receiverExpr: receiverExpr, calleeName: effectiveCalleeName,
            chosenCallee: chosen, args: args, ast: ast, sema: sema, interner: interner
        )
        if (bootstrapWindowChunkPlan != nil || bootstrapRangeWindowedPlan != nil), precomputedReceiverID == nil,
           needsEvaluationOrderFreeze(receiverExpr, ast: ast, sema: sema),
           anyExpressionMayMutateState(args.lazy.map(\.expr), ast: ast)
        {
            loweredReceiverID = freezeEvaluationOrderOperand(
                loweredReceiverID, arena: arena, instructions: &instructions.instructions
            )
        }

        var lastBootstrapMutatingArgumentIndex: Int?
        let loweredArgIDs = args.enumerated().map { argumentIndex, argument in
            let previousAllowance = driver.ctx.pendingLambdaNonLocalReturnAllowance
            driver.ctx.pendingLambdaNonLocalReturnAllowance = allowsNonLocalReturn(
                argumentExpr: argument.expr,
                argumentIndex: argumentIndex,
                ast: ast,
                sema: sema,
                callBinding: callBinding,
                chosen: chosen
            )
            defer { driver.ctx.pendingLambdaNonLocalReturnAllowance = previousAllowance }
            let raw = driver.lowerExpr(
                argument.expr,
                shared: shared, emit: &instructions
            )
            if bootstrapWindowChunkPlan != nil || bootstrapRangeWindowedPlan != nil,
               needsEvaluationOrderFreeze(argument.expr, ast: ast, sema: sema),
               laterArgumentMayMutateState(
                   after: argumentIndex, args: args, ast: ast,
                   lastMutatingArgumentIndex: &lastBootstrapMutatingArgumentIndex
               )
            {
                return freezeEvaluationOrderOperand(raw, arena: arena, instructions: &instructions.instructions)
            }
            // Arguments are consumed after all source argument evaluations.
            // A later assignment must not change an earlier primitive value.
            guard argumentIndex + 1 < args.count,
                  callLabel != nil,
                  precomputedReceiverID == nil,
                  let chosen,
                  sema.bindings.callBindings[exprID]?.chosenCallee == chosen,
                  sema.bindings.callableValueCalls[exprID] == nil,
                  !sema.symbols.isRecordingOverloadReads,
                  needsEvaluationOrderFreeze(argument.expr, ast: ast, sema: sema),
                  anyExpressionMayMutateState(args.dropFirst(argumentIndex + 1).lazy.map(\.expr), ast: ast),
                  sema.symbols.symbol(chosen)?.kind == .function,
                  sema.symbols.isSourceBackedSymbol(chosen),
                  !sema.symbols.isSyntheticStubSymbol(chosen),
                  case let .classType(receiverClass) = sema.types.kind(of: safeReceiverType),
                  receiverClass.nullability == .nullable || receiverClass.nullability == .nonNull,
                  let receiverSymbol = sema.symbols.symbol(receiverClass.classSymbol),
                  receiverSymbol.kind == .class,
                  !receiverSymbol.flags.contains(.valueType),
                  let argumentType = sema.bindings.exprTypes[argument.expr],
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
        if let bootstrapWindowChunkPlan,
           let lowered = lowerLegacyListWindowChunkCall(
               receiverExpr: receiverExpr, calleeNameStr: calleeStr, args: args, ast: ast,
               sema: sema, arena: arena, interner: interner, chosenCallee: chosen,
               loweredReceiverID: loweredReceiverID, normalizedArgIDs: loweredArgIDs,
               parameterMapping: [:], bootstrapWindowChunkPlan: bootstrapWindowChunkPlan,
               result: memberResult, instructions: &instructions.instructions
           )
        {
            return finishSafeMemberCall(lowered, copyIfSame: false, emit: &instructions)
        }
        if let bootstrapRangeWindowedPlan {
            // Reuse direct member emission for this exact scalar range bridge.
            // This point is inside the safe call's non-null arm, after each
            // source operand has been lowered exactly once in source order.
            emitMemberCallInstruction(
                normalized: NormalizedCallResult(arguments: loweredArgIDs, defaultMask: 0),
                callBinding: nil, chosenCallee: nil, calleeName: effectiveCalleeName,
                receiver: MemberCallReceiver(expr: receiverExpr, loweredID: loweredReceiverID),
                result: memberResult, isSuperCall: false, qualifiedSuperType: nil,
                sema: sema, arena: arena, interner: interner,
                instructions: &instructions.instructions,
                arguments: [loweredReceiverID] + loweredArgIDs,
                sourceArgumentIDs: loweredArgIDs, sourceArgExprs: args.map(\.expr),
                sourceArgLabels: args.map(\.label), callExprID: exprID, ast: ast,
                bootstrapRangeWindowedPlan: bootstrapRangeWindowedPlan
            )
            return finishSafeMemberCall(memberResult, copyIfSame: false, emit: &instructions)
        }
        let safeNormalized = driver.callSupportLowerer.normalizedCallArguments(
            providedArguments: loweredArgIDs,
            callBinding: callBinding,
            chosenCallee: chosen,
            spreadFlags: args.map(\.isSpread),
            argumentLabels: args.map(\.label),
            shared: shared, emit: &instructions
        )
        var finalArguments = safeNormalized.arguments
        if let chosen,
           sema.symbols.symbol(chosen)?.kind == .constructor,
           let innerClassSymbol = sema.symbols.parentSymbol(for: chosen),
           sema.symbols.symbol(innerClassSymbol)?.flags.contains(.innerClass) == true
        {
            // BUG-inner-outer: `outer?.Inner(args)` resolves to Inner's own
            // constructor just like the non-safe `outer.Inner(args)` form
            // (see `lowerMemberLikeCallExpr`'s matching intercept) --
            // allocate a real `Inner` instance and store `outer` (confirmed
            // non-null past `callLabel` above) into its `$outer` link,
            // instead of splicing `outer`'s own value in as if it already
            // were the constructed object.
            let allocatedObj = allocateAndRegisterConstructedObject(
                chosen: chosen,
                boundType: boundType.map { sema.types.makeNonNullable($0) },
                outerReceiver: loweredReceiverID,
                driver: driver,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions.instructions
            )
            finalArguments.insert(allocatedObj, at: 0)
            materializeSourceBackedFunctionValueArguments(
                chosenCallee: chosen,
                sourceArgExprs: args.map(\.expr),
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions.instructions,
                arguments: &finalArguments,
                callBinding: callBinding
            )
        } else if let chosen,
           let signature = sema.symbols.functionSignature(for: chosen),
           let declaredReceiverType = signature.receiverType
        {
            var receiverArgument = loweredReceiverID
            if safeReceiverType != nonNullSafeReceiverType,
               case .primitive(_, .nonNull) = sema.types.kind(of: declaredReceiverType)
            {
                receiverArgument = arena.appendTemporary(type: declaredReceiverType)
                instructions.append(.copy(from: loweredReceiverID, to: receiverArgument))
            }
            if sema.symbols.isSourceBackedSymbol(chosen),
               sema.symbols.symbol(chosen)?.flags.contains(.inlineFunction) != true,
               case let .functionType(functionType) = sema.types.kind(of: declaredReceiverType),
               functionType.isSuspend {
                receiverArgument = materializeFunctionValueArgument(
                    loweredArgID: receiverArgument,
                    argExprID: receiverExpr,
                    functionType: functionType,
                    sema: sema, arena: arena, interner: interner,
                    instructions: &instructions.instructions
                )
            }
            finalArguments.insert(receiverArgument, at: 0)
        } else if chosen == nil {
            if isUnresolvedCoroutineHandleMember {
                finalArguments.insert(loweredReceiverID, at: 0)
            }
        }

        let dispatchReceiver = chosen.flatMap {
            memberExtensionDispatchReceiver(
                for: $0,
                callExprID: exprID,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions.instructions
            )
        }
        if let dispatchReceiver {
            finalArguments.insert(dispatchReceiver, at: 0)
        }

        if let chosen,
           let localValue = driver.ctx.localValue(for: chosen),
           let callable = driver.ctx.callableValueInfo(for: localValue)
        {
            finalArguments.insert(contentsOf: callable.captureArguments, at: 0)
        }

        if let chosen {
            // An inline member reached through a `.virtualCall` is never
            // inlined, so its lambda arguments need the boxed function-value
            // ABI here — a raw lambda symbolRef crosses the vtable/itable
            // boundary and crashes in `kk_function_invoke` (KUU-3818). Mirror
            // the dispatch computation the emit block below performs.
            let callDispatchesVirtually: Bool = {
                guard !isSuperCall else { return false }
                let receiverTypeForDispatch = dispatchReceiver.flatMap { arena.exprType($0) }
                    ?? sema.bindings.exprTypes[receiverExpr]
                    ?? arena.exprType(loweredReceiverID)
                return resolveVirtualDispatch(
                    callee: chosen,
                    receiverTypeID: receiverTypeForDispatch,
                    sema: sema,
                    interner: interner
                ) != nil
            }()
            materializeSourceBackedFunctionValueArguments(
                chosenCallee: chosen,
                sourceArgExprs: args.map(\.expr),
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions.instructions,
                arguments: &finalArguments,
                valueArgOffsetOverride: dispatchReceiver == nil ? nil : 2,
                callDispatchesVirtually: callDispatchesVirtually,
                callBinding: callBinding
            )
        }

        if tryEmitEnumEntryDispatchCall(
            hasOmittedDefaultArguments: safeNormalized.hasOmittedDefaultArguments,
            isSuperCall: isSuperCall,
            chosenCallee: chosen,
            receiver: MemberCallReceiver(expr: receiverExpr, loweredID: loweredReceiverID,
                                         typeOverride: nonNullSafeReceiverType),
            result: memberResult,
            sema: sema,
            interner: interner,
            arguments: finalArguments,
            instructions: &instructions.instructions
        ) {
            return finishSafeMemberCall(memberResult, copyIfSame: false, emit: &instructions)
        }

        // Safe-call collection fallback can resolve the source-backed
        // joinToString declaration without retaining its default-value flags.
        // In that case normalizedCallArguments leaves zero sentinels for the
        // omitted parameters, including the limit and truncation marker.
        // Recover the mask from the source call labels and materialize the
        // Kotlin defaults before emitting the direct source-backed call.
        if calleeStr == "joinToString",
           isSourceBackedStdlibJoinToString(chosenCallee: chosen, sema: sema, interner: interner),
           finalArguments.count >= 4
        {
            let sourceBackedJoinToStringMask: Int64 =
                args.contains(where: { ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true })
                ? 0
                : joinToStringDefaultMask(sourceArguments: args, interner: interner)
            let joinToStringMask = safeNormalized.defaultMask | sourceBackedJoinToStringMask
            if joinToStringMask != 0 {
                materializeJoinToStringDefaultArguments(
                    joinToStringMask,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions.instructions,
                    arguments: &finalArguments
                )
            }
        }

        let safeDefaultStubOwner = driver.callSupportLowerer.selectedDefaultStubOwnerSymbol(
            for: chosen, hasOmittedDefaultArguments: safeNormalized.hasOmittedDefaultArguments,
            sema: sema, callBinding: callBinding
        )
        appendReifiedTypeTokens(
            chosenCallee: chosen,
            callBinding: callBinding,
            sema: sema,
            interner: interner,
            arena: arena,
            instructions: &instructions.instructions,
            arguments: &finalArguments
        )
        if let stubOwner = safeDefaultStubOwner {
            var effectiveMasks = safeNormalized.defaultMaskWords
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
                instructions: &instructions.instructions,
                arguments: &finalArguments
            )
            let stubName = interner.intern(calleeStr + "$default")
            let stubSym = driver.callSupportLowerer.defaultStubSymbol(for: stubOwner)
            instructions.append(.call(
                symbol: stubSym,
                callee: stubName,
                arguments: finalArguments,
                result: memberResult,
                canThrow: false,
                isSuperCall: isSuperCall
            ))
        } else {
            if dispatchReceiver == nil,
               let linkedName = chosen.flatMap(sema.symbols.externalLinkName(for:)),
               linkedName == "__kk_range_contains" || linkedName == "__kk_range_isEmpty",
               emitLinkedFloatingOpenRangeDispatch(
                   chosenCallee: chosen, receiverExpr: receiverExpr,
                   receiverType: nonNullSafeReceiverType, receiverID: loweredReceiverID, ast: ast,
                   arguments: finalArguments, result: memberResult, isSuperCall: isSuperCall,
                   sema: sema, arena: arena, interner: interner, instructions: &instructions
               )
            {
                // This selected member returns Boolean, not Nothing, and the
                // receiver null guard has already run before argument evaluation.
                return finishSafeMemberCall(memberResult, copyIfSame: false, emit: &instructions)
            }
            // Matches emitMemberCallInstruction's computation exactly
            // (CallLowerer+MemberCallEmission.swift) — isCollectionHOFLambdaExpr
            // is a narrow Sema-set flag for collection HOFs, not a general "is this
            // syntactically a lambda" check. loweredMemberCalleeName's dispatch
            // key must be computed the same way here as in the regular
            // (non-safe) path, or it can resolve to a mismatched runtime entry
            // point expecting a different argument shape.
            let hasHOFLambdaArg = args.contains { sema.bindings.isCollectionHOFLambdaExpr($0.expr) }
            let receiverTypeForDispatch = sema.bindings.exprTypes[receiverExpr]
                ?? arena.exprType(loweredReceiverID)
            let hasUnboundRuntimeRangeRepresentation = chosen == nil && (receiverTypeForDispatch.map { receiverType in
                MemberRuntimeDispatch.rangeReceiverKind(
                    receiverExpr: receiverExpr, receiverType: receiverType,
                    sema: sema, interner: interner
                ) != nil
            } ?? false)
            var resolvedViaGeneralCollectionFallback = false
            var usesSpecializedRangeLink = false
            let resolvedCalleeName: InternedString
            if let chosen,
               let externalLinkName = sema.symbols.externalLinkName(for: chosen),
               !externalLinkName.isEmpty
            {
                let declaredLink = interner.intern(externalLinkName)
                // A linked OpenEndRange member names the generic carrier ABI.
                // Reuse the direct call's typed representation decision before
                // emitting a safe call's non-null arm.
                if let specializedLink = closedRangeInterfaceRuntimeName(
                    memberName: calleeStr,
                    receiverExpr: receiverExpr,
                    receiverType: nonNullSafeReceiverType,
                    chosenCallee: chosen,
                    requireLinkedOpenEndRangeMember: true,
                    sema: sema,
                    interner: interner
                ), specializedLink != declaredLink {
                    resolvedCalleeName = specializedLink
                    usesSpecializedRangeLink = true
                } else {
                    resolvedCalleeName = declaredLink
                }
            } else if chosen == nil, isNonPrimitiveReceiver || hasUnboundRuntimeRangeRepresentation {
                // Runtime range syntax can carry a primitive TypeID while
                // its range mark identifies the same ordinary unbound ABI.
                // The ordinary unresolved-member resolver owns the coroutine
                // compatibility ABI as well as the receiver classification.
                // Its coroutine arity includes the receiver inserted above.
                resolvedViaGeneralCollectionFallback = !isUnresolvedCoroutineHandleMember
                resolvedCalleeName = concreteListSortedByCompatibilityCallee(
                    memberName: effectiveCalleeName,
                    receiverType: nonNullSafeReceiverType,
                    sourceArgExprs: args.map(\.expr),
                    chosenCallee: nil,
                    sema: sema, interner: interner
                ) ?? loweredMemberCalleeName(
                    chosenCallee: nil,
                    fallback: effectiveCalleeName,
                    receiverExpr: receiverExpr,
                    argumentCount: finalArguments.count,
                    sourceArgumentCount: args.count,
                    hasHOFLambdaArg: hasHOFLambdaArg,
                    sema: sema,
                    interner: interner
                )
            } else {
                resolvedCalleeName = effectiveCalleeName
            }
            if resolvedViaGeneralCollectionFallback {
                appendReceiverToMemberArguments(
                    loweredReceiverID,
                    receiverExpr: receiverExpr,
                    calleeName: effectiveCalleeName,
                    chosenCallee: chosen,
                    prependReceiverForUnresolvedCollectionCall: true,
                    sourceArgumentCount: args.count,
                    sema: sema,
                    interner: interner,
                    arguments: &finalArguments
                )
            }
            let usesSingleCallbackRuntime = adaptSingleCallbackCollectionRuntimeArguments(
                callee: resolvedCalleeName, sourceArgExprs: args.map(\.expr),
                arguments: &finalArguments, sema: sema, arena: arena,
                interner: interner, instructions: &instructions.instructions
            )
            let isRuntimeRangeReceiver = receiverTypeForDispatch.map { receiverType in
                suppressesVirtualDispatchForRuntimeRange(
                    receiverExpr: receiverExpr,
                    receiverType: receiverType,
                    chosenCallee: chosen,
                    sema: sema,
                    interner: interner
                )
            } ?? false
            let hasExternalLink = chosen.map { kirIsRuntimeBridgedCallee($0, sema: sema) } ?? false
            adaptBufferedReaderRuntimeCallback(
                callee: resolvedCalleeName, sourceArgExprs: args.map(\.expr),
                arguments: &finalArguments, sema: sema, arena: arena,
                interner: interner, instructions: &instructions.instructions
            )
            let usesIteratorRuntimeVirtualBridge = chosen.map {
                isIteratorRuntimeVirtualBridge(
                    $0,
                    receiverTypeID: receiverTypeForDispatch,
                    sema: sema,
                    interner: interner
                )
            } ?? false
            let usesBoxedCollectionVirtualBridge = chosen.map {
                isRuntimeBoxedCollectionVirtualBridge(
                    $0,
                    receiverTypeID: receiverTypeForDispatch,
                    sema: sema,
                    interner: interner
                )
            } ?? false
            let usesClassReceiverListGetRuntimeBridge = chosen.map {
                isClassReceiverListGetRuntimeBridge(
                    $0,
                    receiverTypeID: receiverTypeForDispatch,
                    sema: sema
                )
            } ?? false
            let usesJavaIOStreamVirtualBridge = chosen.map {
                isJavaIOStreamVirtualBridge($0, sema: sema, interner: interner)
            } ?? false
            if !isSuperCall,
               !isRuntimeRangeReceiver,
               !usesSpecializedRangeLink,
               let chosen,
               (!hasExternalLink
                   || isClockRuntimeVirtualBridge(chosen, sema: sema)
                   || usesIteratorRuntimeVirtualBridge
                   || usesBoxedCollectionVirtualBridge
                   || usesClassReceiverListGetRuntimeBridge
                   || usesJavaIOStreamVirtualBridge),
               let dispatchKind = resolveVirtualDispatch(
                   callee: chosen,
                   receiverTypeID: dispatchReceiver.flatMap { arena.exprType($0) } ?? receiverTypeForDispatch,
                   sema: sema, interner: interner
               )
            {
                var vcArguments = finalArguments
                if let signature = sema.symbols.functionSignature(for: chosen),
                   signature.receiverType != nil,
                   !vcArguments.isEmpty
                {
                    vcArguments.removeFirst()
                }
                let virtualCalleeName = usesIteratorRuntimeVirtualBridge || usesClassReceiverListGetRuntimeBridge
                    ? (sema.symbols.symbol(chosen)?.name ?? resolvedCalleeName)
                    : resolvedCalleeName
                let virtualInstruction: KIRInstruction = .virtualCall(
                    symbol: chosen,
                    callee: virtualCalleeName,
                    receiver: dispatchReceiver ?? loweredReceiverID,
                    arguments: vcArguments,
                    result: memberResult,
                    // Boxed-collection bridges (`__kk_list_get` and friends)
                    // declare the outThrown channel in their ABI; the virtual
                    // call must append it so the looked-up implementation's
                    // exception path stays intact.
                    canThrow: isThrowingBootstrapCallableMember(chosen, sema: sema)
                        || ((usesBoxedCollectionVirtualBridge || usesJavaIOStreamVirtualBridge)
                            && needsThrownChannel(calleeName: virtualCalleeName, interner: interner)),
                    dispatch: dispatchKind
                )
                let probeEndLabel = emitFloatingPointRangeMemberProbe(
                    chosenCallee: chosen,
                    receiverID: dispatchReceiver ?? loweredReceiverID,
                    sourceReceiverID: loweredReceiverID,
                    arguments: finalArguments,
                    result: memberResult,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                instructions.append(virtualInstruction)
                if let probeEndLabel {
                    instructions.append(.label(probeEndLabel))
                }
            } else {
                instructions.append(.call(
                    symbol: usesSpecializedRangeLink ? nil : chosen,
                    callee: resolvedCalleeName,
                    arguments: finalArguments,
                    result: memberResult,
                    canThrow: usesSingleCallbackRuntime,
                    isSuperCall: isSuperCall
                ))
            }
        }
        if memberResult != result {
            instructions.append(.copy(from: memberResult, to: result))
        }
        // KUU-3792: a callee whose substituted return type collapses to
        // non-null `Nothing` must not produce a value — JVM throws
        // `KotlinNothingValueException` on that edge. Emitting inside the
        // non-null branch keeps the null receiver path flowing to the
        // merge slot, unlike the unconditional throw `lowerExpr` appends
        // after a direct call.
        if let callBinding = sema.bindings.callBinding(for: exprID),
           driver.exprLowerer.nothingProducingSubstitutedResultType(
               callBinding: callBinding,
               sema: sema
           ) != nil
        {
            driver.exprLowerer.emitNothingValueException(sema: sema, arena: arena, interner: interner) {
                instructions.append($0)
            }
        }
        instructions.append(.label(endLabel))
        return result
    }

    func kirIsRuntimeBridgedCallee(_ callee: SymbolID, sema: SemaModule) -> Bool {
        !Self.isSourceBackedLinkName(sema.symbols.externalLinkName(for: callee))
    }

    /// `Clock.now()` keeps a runtime bridge as its fallback for the
    /// compiler-created `TimeSource.asClock()` wrapper, but it is also a
    /// user-implementable interface member. Allow its bridge-backed
    /// declaration to use the normal itable path so a source override is not
    /// bypassed by a direct `kk_clock_now` call.
    func isClockRuntimeVirtualBridge(_ callee: SymbolID, sema: SemaModule) -> Bool {
        guard sema.symbols.externalLinkName(for: callee) == "kk_clock_now",
              let parentID = sema.symbols.parentSymbol(for: callee),
              sema.symbols.symbol(parentID)?.kind == .interface
        else { return false }
        return true
    }

    func isJavaIOStreamVirtualBridge(
        _ callee: SymbolID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let member = sema.symbols.symbol(callee),
              member.kind == .function,
              member.flags.contains(.openType),
              let linkName = sema.symbols.externalLinkName(for: callee),
              let owner = sema.symbols.parentSymbol(for: callee).flatMap(sema.symbols.symbol)
        else {
            return false
        }
        switch owner.fqName.map(interner.resolve) {
        case ["java", "io", "InputStream"]:
            guard owner.kind == .class,
                  let rawSlot = sema.symbols.nominalLayout(for: owner.id)?.vtableSlots[callee],
                  let slot = RuntimeInputStreamVTableSlot(rawValue: rawSlot),
                  let signature = sema.symbols.functionSignature(for: callee)
            else { return false }
            let row = InputStreamMemberContract.virtual(slot)
            func matches(_ type: TypeID, _ expected: InputStreamMemberContract.MemberType) -> Bool {
                switch expected {
                case .int: return type == sema.types.intType
                case .unit: return type == sema.types.unitType
                case .boolean: return type == sema.types.booleanType
                case .string: return type == sema.types.stringType
                case .buffered: return false
                case .bytes, .list:
                    guard case let .classType(nominal) = sema.types.kind(of: type),
                          nominal.nullability == .nonNull,
                          nominal.enclosingTypeArgs.isEmpty,
                          let symbol = sema.symbols.symbol(nominal.classSymbol)
                    else { return false }
                    switch expected {
                    case .bytes:
                        return symbol.fqName.map(interner.resolve) == ["kotlin", "ByteArray"] && nominal.args.isEmpty
                    case .list:
                        return symbol.fqName.map(interner.resolve) == ["kotlin", "collections", "List"]
                            && nominal.args == [.out(sema.types.intType)]
                    default:
                        return false
                    }
                }
            }
            guard let receiver = signature.receiverType,
                  case let .classType(nominal) = sema.types.kind(of: receiver),
                  nominal.classSymbol == owner.id,
                  nominal.nullability == .nonNull,
                  nominal.enclosingTypeArgs.isEmpty,
                  nominal.args.isEmpty
            else { return false }
            return row.link == linkName
                && row.name == interner.resolve(member.name)
                && !signature.isSuspend
                && signature.contextReceiverTypes.isEmpty
                && signature.contextParameterTypes.isEmpty
                && signature.typeParameterSymbols.isEmpty
                && signature.parameterTypes.count == row.parameters.count
                && zip(signature.parameterTypes, row.parameters).allSatisfy { matches($0.0, $0.1.1) }
                && matches(signature.returnType, row.result)
        case ["java", "io", "OutputStream"]:
            guard owner.kind == .class,
                  let rawSlot = sema.symbols.nominalLayout(for: owner.id)?.vtableSlots[callee],
                  let slot = RuntimeOutputStreamVTableSlot(rawValue: rawSlot),
                  let signature = sema.symbols.functionSignature(for: callee)
            else { return false }
            let row = OutputStreamMemberContract.virtual(slot)
            func matches(_ type: TypeID, _ expected: OutputStreamMemberContract.MemberType) -> Bool {
                switch expected {
                case .int: return type == sema.types.intType
                case .unit: return type == sema.types.unitType
                case .string: return type == sema.types.stringType
                case .bytes, .list, .output:
                    guard case let .classType(nominal) = sema.types.kind(of: type),
                          nominal.nullability == .nonNull,
                          nominal.enclosingTypeArgs.isEmpty,
                          let symbol = sema.symbols.symbol(nominal.classSymbol)
                    else { return false }
                    switch expected {
                    case .bytes:
                        return symbol.fqName.map(interner.resolve) == ["kotlin", "ByteArray"] && nominal.args.isEmpty
                    case .list:
                        return symbol.fqName.map(interner.resolve) == ["kotlin", "collections", "List"]
                            && nominal.args == [.out(sema.types.intType)]
                    case .output:
                        return symbol.id == owner.id && nominal.args.isEmpty
                    default:
                        return false
                    }
                }
            }
            return row.link == linkName
                && row.name == interner.resolve(member.name)
                && !signature.isSuspend
                && signature.contextReceiverTypes.isEmpty
                && signature.contextParameterTypes.isEmpty
                && signature.typeParameterSymbols.isEmpty
                && signature.receiverType.map { matches($0, .output) } == true
                && signature.parameterTypes.count == row.parameters.count
                && zip(signature.parameterTypes, row.parameters).allSatisfy { matches($0.0, $0.1.1) }
                && matches(signature.returnType, row.result)
        case ["java", "io", "Writer"], ["java", "io", "BufferedWriter"]:
            // Writer-family members all link to the shared __kk_buffered_writer_*
            // bridges, which accept any RuntimeJavaWriter handle. Covering
            // BufferedWriter too keeps overrides on user subclasses (e.g.
            // `class W : BufferedWriter(w) { override fun flush() }`)
            // reachable through a BufferedWriter-typed receiver instead of
            // handing the raw object to the bridge (KSWIFTK-RUNTIME-0001).
            return linkName.hasPrefix("__kk_buffered_writer_")
        default:
            return false
        }
    }

    /// Iterator's runtime links also back the source-declared Iterator
    /// interface. A source-backed class receiver still needs its itable so an
    /// override such as CharSequenceCharIterator.hasNext() is not bypassed.
    /// Runtime collection iterator boxes keep the direct bridge because their
    /// static receiver type is the Iterator interface or a type parameter.
    func isIteratorRuntimeVirtualBridge(
        _ callee: SymbolID,
        receiverTypeID: TypeID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let linkName = sema.symbols.externalLinkName(for: callee),
              linkName == "kk_iterator_hasNext" || linkName == "kk_iterator_next",
              let parentID = sema.symbols.parentSymbol(for: callee),
              let parentSymbol = sema.symbols.symbol(parentID),
              parentSymbol.kind == .interface,
              parentSymbol.fqName == KnownCompilerNames(interner: interner).kotlinCollectionsIteratorFQName,
              let receiverTypeID,
              case let .classType(receiverClassType) = sema.types.kind(of: sema.types.makeNonNullable(receiverTypeID)),
              sema.symbols.symbol(receiverClassType.classSymbol)?.kind == .class
        else { return false }
        return true
    }

    /// Collection nominals whose own constructor is rewritten to a runtime box
    /// factory (`ArrayList()` → `__kk_array_list_of`, `HashSet()` →
    /// `__kk_hash_set_of`, `TreeMap()` → `__kk_tree_map_of`, and so on) produce
    /// `Runtime*Box` handles rather than `kk_object_new` objects, so a bridged
    /// member such as `ArrayList.get` (`__kk_list_get`) must keep its direct
    /// runtime call for receivers typed by those nominals. The synthetic
    /// `java.io` stream classes (`ByteArrayInputStream`, `SequenceInputStream`,
    /// `BufferedInputStream`, `ByteArrayOutputStream`) are box handles in the
    /// same way — their inherited `InputStream`/`OutputStream` members must
    /// call the `__kk_*` bridge directly because the box never registered a
    /// vtable (KUU-3846). A source subclass of them — `class StringList :
    /// ArrayList<String>` — still allocates a real object and registers its
    /// vtable overrides at construction, so the same bridged member must
    /// dispatch through the inherited vtable slot to reach the override
    /// (KUU-3669). The receiver's own nominal layout is the membership
    /// oracle: only a class that actually inherits the callee's slot carries
    /// an object vtable entry for it.
    func isRuntimeBoxedCollectionVirtualBridge(
        _ callee: SymbolID,
        receiverTypeID: TypeID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard kirIsRuntimeBridgedCallee(callee, sema: sema),
              let receiverTypeID,
              let owner = sema.symbols.parentSymbol(for: callee),
              case let .classType(receiverClassType) = sema.types.kind(
                  of: sema.types.makeNonNullable(receiverTypeID)
              ),
              let receiverSymbol = sema.symbols.symbol(receiverClassType.classSymbol),
              receiverSymbol.kind == .class,
              // A value-class receiver is its unboxed payload, never a
              // `kk_object_new` object, so its inherited Any-member slots
              // must not be dispatched through a vtable the payload does
              // not carry (KSWIFTK-RUNTIME-0001 / KUU-3726).
              !receiverSymbol.flags.contains(.valueType),
              receiverClassType.classSymbol != owner,
              !isRuntimeBoxedCollectionNominal(
                  receiverClassType.classSymbol, sema: sema, interner: interner
              ),
              !isRuntimeBoxedJavaIOStreamNominal(
                  receiverClassType.classSymbol, sema: sema, interner: interner
              ),
              sema.symbols.nominalLayout(for: receiverClassType.classSymbol)?
                  .vtableSlots[callee] != nil
        else { return false }
        return true
    }

    private func isRuntimeBoxedCollectionNominal(
        _ classSymbol: SymbolID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let symbol = sema.symbols.symbol(classSymbol) else { return false }
        switch symbol.fqName.map(interner.resolve) {
        case ["kotlin", "collections", "ArrayList"],
             ["kotlin", "collections", "ArrayDeque"],
             ["kotlin", "collections", "HashSet"],
             ["kotlin", "collections", "LinkedHashSet"],
             ["kotlin", "collections", "HashMap"],
             ["kotlin", "collections", "LinkedHashMap"],
             ["java", "util", "TreeSet"],
             ["java", "util", "TreeMap"]:
            return true
        default:
            return false
        }
    }

    /// Synthetic `java.io` stream nominals whose constructors lower to
    /// `__kk_*` runtime factories returning `Runtime*Box` handles
    /// (`RuntimeInputStreamBox`, `RuntimeSequenceInputStreamBox`, …) instead
    /// of `kk_object_new` objects. They are final, so no real-object subtype
    /// can ever carry a Kotlin vtable, and their inherited `InputStream` /
    /// `OutputStream` members (`read`, `available`, `close`, `toString`, …)
    /// resolve to `__kk_*` bridges whose dispatch must stay on direct calls —
    /// a `.vtable` lookup on the raw handle traps with
    /// KSWIFTK-RUNTIME-0001 (KUU-3846). The abstract bases themselves
    /// (`InputStream`/`OutputStream`) are not listed: their member calls
    /// resolve owner == receiver and already stay direct.
    ///
    /// `BufferedReader`/`InputStreamReader` are `open` (user subclasses are
    /// real `kk_object_new` receivers and are handled by the receiver-class
    /// check above), but their own values are `RuntimeBufferedReaderBox`
    /// handles registered through `runtimeRegisterJavaReader` — which
    /// installs only `Reader.read(CharArray, Int, Int)` at vtable slot 0.
    /// Other inherited `Reader` members such as `read(CharArray)` (KUU-4044)
    /// must stay on direct `__kk_reader_*` bridge calls; the bridge then
    /// resolves the char-source contract, so a user `Reader` subclass
    /// receiver still reaches its 3-arg override through that indirection.
    private func isRuntimeBoxedJavaIOStreamNominal(
        _ classSymbol: SymbolID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let symbol = sema.symbols.symbol(classSymbol) else { return false }
        switch symbol.fqName.map(interner.resolve) {
        case ["java", "io", "ByteArrayInputStream"],
             ["java", "io", "SequenceInputStream"],
             ["java", "io", "BufferedInputStream"],
             ["java", "io", "ByteArrayOutputStream"],
             ["java", "io", "BufferedReader"],
             ["java", "io", "InputStreamReader"]:
            return true
        default:
            return false
        }
    }

    func isClassReceiverListGetRuntimeBridge(
        _ callee: SymbolID,
        receiverTypeID: TypeID?,
        sema: SemaModule
    ) -> Bool {
        guard sema.symbols.externalLinkName(for: callee) == "__kk_list_get",
              let parent = sema.symbols.parentSymbol(for: callee),
              sema.symbols.symbol(parent)?.kind == .class,
              let receiverTypeID,
              let (_, receiverSymbol) = resolveClassTypeSymbol(receiverTypeID, sema: sema),
              receiverSymbol.kind == .class
        else {
            return false
        }
        return true
    }

    func resolveVirtualDispatch(
        callee: SymbolID,
        receiverTypeID: TypeID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> KIRDispatchKind? {
        resolveVirtualDispatchKind(
            callee: callee, receiverTypeID: receiverTypeID, sema: sema,
            interner: interner, sourceManager: driver.ctx.sourceManager
        )
    }
}
