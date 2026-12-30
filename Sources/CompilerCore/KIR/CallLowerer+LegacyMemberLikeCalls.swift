// swiftlint:disable file_length

extension CallLowerer {
    static func isSourceBackedLinkName(_ linkName: String?) -> Bool {
        guard let linkName, !linkName.isEmpty else { return true }
        return linkName.hasPrefix("kk_fn_")
    }

    /// The AST is fixed throughout operand lowering. Query the last potentially
    /// mutating sibling only when a mutable local first needs the answer.
    /// Subsequent operands compare their position without scanning another suffix.
    func laterArgumentMayMutateState(
        after index: Int, args: [CallArgument], ast: ASTModule,
        lastMutatingArgumentIndex: inout Int?
    ) -> Bool {
        if let lastMutatingArgumentIndex { return index < lastMutatingArgumentIndex }
        let last = args.indices.dropFirst(index + 1).reversed().first {
            expressionMayMutateState(args[$0].expr, ast: ast)
        } ?? -1
        lastMutatingArgumentIndex = last
        return index < last
    }

    static let sourceBackedIterableCollectionMemberNames: Set<String> = [
        "all", "any", "none", "firstNotNullOf", "firstNotNullOfOrNull", "joinTo", "joinToString",
        "containsAll", "count", "isNotEmpty", "intersect", "last", "lastIndexOf", "lastOrNull",
        "minus", "minusElement", "plusElement", "random", "randomOrNull",
        "min", "minBy", "minByOrNull", "minOf", "minOfOrNull", "minOfWith",
        "minOfWithOrNull", "minOrNull", "minWith", "minWithOrNull",
        "requireNoNulls", "reduceRight", "reduceRightIndexed", "reduceRightIndexedOrNull",
        "reduceRightOrNull", "sumBy", "sumByDouble", "subtract", "toCollection", "toHashSet",
        "toBooleanArray", "toByteArray", "toCharArray", "toDoubleArray", "toFloatArray", "toIntArray",
        "toList", "toLongArray", "toMap", "toMutableList", "toMutableSet", "toSet", "toShortArray",
        "toTypedArray", "toUByteArray", "toUIntArray", "toULongArray", "toUShortArray", "union", "zipWithNext",
        "filter", "filterIndexed", "filterIndexedTo", "filterIsInstance",
        "filterIsInstanceTo", "filterNot", "filterNotNull", "filterNotNullTo", "filterNotTo", "filterTo",
        "indexOf", "indexOfFirst", "indexOfLast",
        "shuffled",
        "distinct", "distinctBy", "flatten",
        "max", "maxBy", "maxByOrNull", "maxOf", "maxOfOrNull", "maxOfWith",
        "maxOfWithOrNull", "maxOrNull", "maxWith", "maxWithOrNull",
        "groupBy", "groupByTo",
    ]

    static let sourceBackedStringMemberNames: Set<String> = [
        "get", "compareTo", "equals",
        "first", "firstOrNull", "last", "lastOrNull",
        "single", "singleOrNull",
        "plus",
        "lowercase", "uppercase", "normalize", "isNormalized",
        "codePointCount", "toByteArray", "encodeToByteArray",
    ]

    static let sourceBackedListSearchNames: Set<String> = [
        "find", "findLast", "contains", "binarySearch", "binarySearchBy",
    ]

    func sourceBackedMemberFunctionSelection(
        _ candidate: SymbolID?,
        sema: SemaModule
    ) -> (SymbolID, SemanticSymbol)? {
        guard let candidate, candidate != .invalid,
              let symbol = sema.symbols.symbol(candidate),
              symbol.kind == .function,
              sema.symbols.isSourceBackedSymbol(candidate)
        else {
            return nil
        }
        return (candidate, symbol)
    }

    // swiftlint:disable cyclomatic_complexity function_body_length
    func lowerMemberLikeCallExpr(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        requireNonNullableReceiverForConstFold: Bool,
        prependReceiverForUnresolvedCollectionCall: Bool,
        instructions: inout [KIRInstruction],
        loweredReceiverOverride: KIRExprID? = nil
    ) -> KIRExprID {
        // swiftlint:enable cyclomatic_complexity function_body_length
        // BUG-inner-outer: `outer.Inner(args)` resolves to Inner's own
        // constructor (`collectInnerClassConstructorCandidates`), but every
        // path below treats a resolved `chosenCallee` as an ordinary member
        // function and splices the *lowered receiver itself* in as the
        // call's first argument (`appendReceiverToMemberArguments`) --
        // which for a constructor means using `outer`'s own instance as if
        // it already were the freshly allocated `Inner`, instead of
        // allocating a real `Inner` object and storing `outer` into its
        // `$outer` link. Intercept before any of the special cases below
        // lower `receiverExpr` for their own (inapplicable, for a
        // constructor target) purposes.
        if let chosenCallee = sema.bindings.callBindings[exprID]?.chosenCallee,
           chosenCallee != .invalid,
           sema.symbols.symbol(chosenCallee)?.kind == .constructor,
           let innerClassSymbol = sema.symbols.parentSymbol(for: chosenCallee),
           sema.symbols.symbol(innerClassSymbol)?.flags.contains(.innerClass) == true
        {
            return lowerInnerClassConstructorMemberCall(
                exprID,
                receiverExpr: receiverExpr,
                chosenCtor: chosenCallee,
                args: args,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }
        if let foldedConst = tryFoldConstMemberProperty(
            exprID,
            receiverExpr: receiverExpr,
            args: args,
            requireNonNullableReceiver: requireNonNullableReceiverForConstFold,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return foldedConst
        }
        if let constValue = sema.bindings.constExprValue(for: exprID) {
            let constResult = arena.appendExpr(
                constValue,
                type: sema.bindings.exprTypes[exprID] ?? sema.types.anyType
            )
            instructions.append(.constValue(result: constResult, value: constValue))
            return constResult
        }
        if let foldedString = tryFoldBuiltinStringIndentTrimCall(
            exprID,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            return foldedString
        }
        if let staticMemberValue = tryLowerClassNameMemberValueExpr(
            exprID,
            receiverExpr: receiverExpr,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            return staticMemberValue
        }

        let boundType = sema.bindings.exprTypes[exprID]
        let calleeNameStr = interner.resolve(calleeName)
        let rawReceiverID = loweredReceiverOverride ?? driver.lowerExpr(
            receiverExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        // A real source declaration selected via callableTarget must control
        // argument adaptation even when its full CallBinding is absent.
        // Preserve the existing bootstrap treatment of synthetic targets;
        // nominal recovery still runs only at the late lookup.
        let selectedCallBinding = recoverSelectedMemberCallBinding(
            exprID: exprID, argumentCount: args.count, sema: sema
        )
        var lastMutatingArgumentIndex: Int?
        let selectedSourceBinding: CallBinding? = selectedCallBinding.flatMap { binding in
            sema.symbols.isSourceBackedSymbol(binding.chosenCallee)
                && !sema.symbols.isSyntheticStubSymbol(binding.chosenCallee) ? binding : nil
        }
        let argumentCallBinding = selectedSourceBinding ?? sema.bindings.callBindings[exprID]
        let bootstrapRangeWindowedPlan = unboundBootstrapRangeWindowedPlan(
            exprID: exprID, receiverExpr: receiverExpr, calleeName: calleeName,
            chosenCallee: argumentCallBinding?.chosenCallee, args: args,
            ast: ast, sema: sema, interner: interner
        )
        // An ordinary class receiver may be an uncaptured mutable local
        // register. Preserve its evaluated value before an argument writes
        // that register; leave callable/marked and precomputed routes alone.
        let loweredReceiverID: KIRExprID
        if loweredReceiverOverride == nil, bootstrapRangeWindowedPlan != nil,
           needsEvaluationOrderFreeze(receiverExpr, ast: ast, sema: sema),
           anyExpressionMayMutateState(args.lazy.map(\.expr), ast: ast)
        {
            loweredReceiverID = freezeEvaluationOrderOperand(rawReceiverID, arena: arena, instructions: &instructions)
        } else if loweredReceiverOverride == nil,
           selectedSourceBinding != nil,
           sema.bindings.callableValueCalls[exprID] == nil,
           !sema.symbols.isRecordingOverloadReads,
           needsEvaluationOrderFreeze(receiverExpr, ast: ast, sema: sema),
           anyExpressionMayMutateState(args.lazy.map(\.expr), ast: ast),
           let receiverType = arena.exprType(rawReceiverID),
           case let .classType(receiverClass) = sema.types.kind(of: receiverType),
           receiverClass.nullability == .nonNull,
           let receiverSymbol = sema.symbols.symbol(receiverClass.classSymbol),
           receiverSymbol.kind == .class,
           !receiverSymbol.flags.contains(.valueType),
           driver.ctx.callableValueInfo(for: rawReceiverID) == nil,
           arena.callableValueInfo(for: rawReceiverID) == nil,
           arena.platformNullAssertMessages[rawReceiverID] == nil,
           !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(rawReceiverID)
        {
            loweredReceiverID = freezeEvaluationOrderOperand(rawReceiverID, arena: arena, instructions: &instructions)
        } else {
            loweredReceiverID = rawReceiverID
        }
        let loweredArgIDs = args.enumerated().map { argumentIndex, argument in
            let previousAllowance = driver.ctx.pendingLambdaNonLocalReturnAllowance
            driver.ctx.pendingLambdaNonLocalReturnAllowance = allowsNonLocalReturn(
                argumentExpr: argument.expr,
                argumentIndex: argumentIndex,
                ast: ast,
                sema: sema,
                callBinding: argumentCallBinding,
                chosen: argumentCallBinding?.chosenCallee
            )
            defer { driver.ctx.pendingLambdaNonLocalReturnAllowance = previousAllowance }
            let rawArgID = driver.lowerExpr(
                argument.expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            // see needsEvaluationOrderFreeze's doc comment for why an
            // unconditional freeze here is unsafe for trailing-lambda
            // arguments to inline functions (e.g. range `fold`/`reduce`).
            return needsEvaluationOrderFreeze(argument.expr, ast: ast, sema: sema)
                && laterArgumentMayMutateState(
                    after: argumentIndex, args: args, ast: ast,
                    lastMutatingArgumentIndex: &lastMutatingArgumentIndex
                )
                ? freezeEvaluationOrderOperand(rawArgID, arena: arena, instructions: &instructions)
                : rawArgID
        }
        let memberReceiverType = sema.bindings.exprTypes[receiverExpr]
            ?? arena.exprType(loweredReceiverID)
        if let memberReceiverType,
           shouldLowerKClassReflectionMember(exprID, memberName: calleeNameStr, sema: sema, interner: interner),
           isKClassReceiverType(memberReceiverType, sema: sema, interner: interner)
        {
            return lowerKClassRuntimeMemberCall(
                exprID,
                kclassExpr: loweredReceiverID,
                memberName: calleeNameStr,
                valueArgs: calleeNameStr == "isInstance" ? loweredArgIDs : [],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
        }
        let chosenCalleeForArgumentAdaptation = argumentCallBinding?.chosenCallee
        let isSourceBackedMemberCall: Bool = {
            guard let (chosenCallee, symbol) = sourceBackedMemberFunctionSelection(
                chosenCalleeForArgumentAdaptation, sema: sema
            ) else {
                return false
            }
            let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
            let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
            guard sema.types.isSubtype(nonNullReceiverType, sema.types.stringType) else {
                return false
            }
            // The runtime String name/arity table describes stdlib APIs,
            // not a selected user extension with the same short name.
            // The extension can have a different result type or behavior.
            if !sema.symbols.isSyntheticStubSymbol(chosenCallee),
               sema.symbols.functionSignature(for: chosenCallee)?.receiverType != nil,
               symbol.fqName.first != interner.intern("kotlin") {
                return true
            }
            // KUU-1766: a range call with one omitted index must retain its
            // selected Kotlin overload/default stub. The name/arity table
            // otherwise treats that Int argument as a Charset tag.
            if calleeNameStr == "encodeToByteArray",
               sema.symbols.functionSignature(for: chosenCallee)?.parameterTypes
                    == [sema.types.intType, sema.types.intType]
            {
                return true
            }
            return Self.sourceBackedStringMemberNames.contains(calleeNameStr)
        }()
        let isSourceBackedIterableCollectionCall: Bool = {
            guard let (chosenCallee, _) = sourceBackedMemberFunctionSelection(
                chosenCalleeForArgumentAdaptation, sema: sema
            ) else {
                return false
            }
            let memberName = calleeNameStr
            let knownNames = KnownCompilerNames(interner: interner)
            if memberName == "plus" {
                guard let signature = sema.symbols.functionSignature(for: chosenCallee),
                      let declaredReceiver = signature.receiverType,
                      let (_, declaredReceiverSymbol) = resolveClassTypeSymbol(
                          sema.types.makeNonNullable(declaredReceiver),
                          sema: sema
                      )
                else {
                    return false
                }
                return declaredReceiverSymbol.fqName == knownNames.kotlinCollectionsIterableFQName
            }
            if memberName == "contains",
               let signature = sema.symbols.functionSignature(for: chosenCallee),
               let declaredReceiver = signature.receiverType,
               let (_, declaredReceiverSymbol) = resolveClassTypeSymbol(
                   sema.types.makeNonNullable(declaredReceiver),
                   sema: sema
               ),
               declaredReceiverSymbol.fqName == knownNames.kotlinCollectionsIterableFQName
            {
                return true
            }
            if Self.sourceBackedIterableCollectionMemberNames.contains(memberName) {
                return true
            }
            if calleeNameStr == "zip" {
                if args.count >= 2 {
                    return true
                }
                guard let firstArgument = args.first,
                      let firstArgumentType = sema.bindings.exprTypes[firstArgument.expr]
                else {
                    return false
                }
                let otherType = sema.types.makeNonNullable(firstArgumentType)
                if isGenericKotlinArrayType(otherType, sema: sema, interner: interner) {
                    return true
                }
                // The bridge reads materialized containers, not arbitrary
                // Iterable objects. Keep the source iterator loop for a
                // proven Iterable RHS without a known container representation.
                if !isConcreteListLikeType(otherType, sema: sema, interner: interner),
                   !isSetLikeType(otherType, sema: sema, interner: interner),
                   !isConcreteArrayLikeType(otherType, sema: sema, interner: interner),
                   ReceiverClassifier(sema: sema, interner: interner).isNominalIterableType(otherType)
                {
                    return true
                }

                let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
                return isIterableOrCollectionInterfaceType(
                    sema.types.makeNonNullable(receiverType),
                    sema: sema,
                    interner: interner
                )
            }
            guard Self.sourceBackedListSearchNames.contains(calleeNameStr) else {
                return false
            }
            let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
            return isConcreteListLikeType(
                sema.types.makeNonNullable(receiverType),
                sema: sema,
                interner: interner
            )
        }()
        let isSourceBackedArrayIterableCall: Bool = {
            guard let chosenCallee = chosenCalleeForArgumentAdaptation,
                  sema.symbols.isSourceBackedSymbol(chosenCallee),
                  let declaredReceiver = sema.symbols.functionSignature(for: chosenCallee)?.receiverType
            else {
                return false
            }
            return isConcreteArrayLikeType(declaredReceiver, sema: sema, interner: interner)
        }()
        let shouldAdaptCollectionHOFArguments: Bool = {
            guard isCollectionHOFCallee(calleeName, interner: interner) else {
                return false
            }
            guard let chosenCallee = chosenCalleeForArgumentAdaptation, chosenCallee != .invalid else {
                return true
            }
            // `Result.fold(onSuccess, onFailure)` takes two callbacks, but the
            // (fnPtr, closureRaw) pairs produced here are still subject to
            // parameter-mapping normalization, which keeps one argument per
            // declared parameter and therefore drops the onFailure pair.
            // emitMemberCallInstruction expands both callbacks after
            // normalization, so leave the lambdas untouched here.
            if sema.symbols.externalLinkName(for: chosenCallee) == "kk_runtime_result_fold" {
                return false
            }
            if !Self.isSourceBackedLinkName(sema.symbols.externalLinkName(for: chosenCallee)) {
                return true
            }
            return !sema.symbols.isSourceBackedSymbol(chosenCallee)
        }()
        let bootstrapWindowChunkPlan = unboundBootstrapListWindowChunkPlan(
            exprID: exprID, receiverExpr: receiverExpr, calleeName: calleeName,
            chosenCallee: chosenCalleeForArgumentAdaptation, args: args, ast: ast,
            sema: sema, interner: interner
        )
        let normalizedArgIDs: [KIRExprID] = {
            // The typed bootstrap plan needs source-order operands, then
            // expands just its selected callback after argument mapping.
            guard shouldAdaptCollectionHOFArguments, bootstrapWindowChunkPlan == nil else {
                return loweredArgIDs
            }
            let closureAdapted = addCollectionHOFClosureArguments(
                loweredArgIDs: loweredArgIDs,
                argExprIDs: args.map(\.expr),
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            return adaptComparatorFactoryArgumentsForCollectionHOF(
                calleeName: calleeName,
                loweredArgIDs: closureAdapted,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
        }()
        let callBinding = selectedCallBinding ?? recoverMemberCallBinding(
            exprID: exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            argumentExprs: args.map(\.expr),
            sema: sema,
            interner: interner
        ) ?? sema.bindings.callBindings[exprID]
        let preservesErasedGenericResult = kirShouldCheckErasedGenericCallResult(
            exprID: exprID,
            boundType: boundType,
            sema: sema,
            erasedLambdaReturnClaims: driver.ctx.erasedLambdaReturnClaimStack
        )
        let result = arena.appendTemporary(
            type: preservesErasedGenericResult
                ? sema.types.nullableAnyType
                : (boundType ?? sema.types.anyType)
        )
        let chosenBase64Callee: SymbolID? = {
            guard let selected = argumentCallBinding?.chosenCallee, selected != .invalid else {
                return nil
            }
            return selected
        }()

        let isSourceBackedTerminalCall = sourceBackedMemberFunctionSelection(
            chosenBase64Callee, sema: sema
        ) != nil

        if let storedObjectProperty = tryLowerObjectLiteralStoredPropertyRead(
            exprID,
            loweredReceiverID: loweredReceiverID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            return storedObjectProperty
        }

        if let enumEntryProperty = tryLowerEnumEntryPropertyRead(
            exprID,
            loweredReceiverID: loweredReceiverID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            return enumEntryProperty
        }

        if let externalMemberProperty = tryLowerExternalMemberPropertyRead(
            exprID,
            loweredReceiverID: loweredReceiverID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        ) {
            return externalMemberProperty
        }

        if let storedMemberProperty = tryLowerStoredMemberPropertyRead(
            exprID,
            receiverExpr: receiverExpr,
            loweredReceiverID: loweredReceiverID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) {
            return storedMemberProperty
        }

        if let lowered = lowerLegacyPrimitiveMemberOperatorCall(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            calleeNameStr: calleeNameStr,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            chosenCalleeForArgumentAdaptation: chosenCalleeForArgumentAdaptation,
            requireNonNullableReceiverForConstFold: requireNonNullableReceiverForConstFold,
            loweredReceiverID: loweredReceiverID,
            loweredArgIDs: loweredArgIDs,
            result: result,
            instructions: &instructions
        ) {
            return lowered
        }

        let selectedNullablePrimitiveExtension = chosenCalleeForArgumentAdaptation.map { selected in
            guard sema.symbols.isSourceBackedSymbol(selected),
                  !sema.symbols.isSyntheticStubSymbol(selected),
                  let receiver = sema.symbols.functionSignature(for: selected)?.receiverType,
                  case .primitive(_, .nullable) = sema.types.kind(of: receiver)
            else { return false }
            return true
        } ?? false

        // Use the same primitive rendering path as interpolation. In
        // particular, an Int must not be interpreted as an erased heap
        // handle, and a non-null Long.MIN_VALUE must remain distinct from null.
        if !selectedNullablePrimitiveExtension,
           args.isEmpty, calleeName == interner.intern("toString"),
           let receiverType = sema.bindings.exprTypes[receiverExpr],
           case let .primitive(primitive, _) = sema.types.kind(of: sema.types.makeNonNullable(receiverType)),
           primitive == .int || primitive == .long
        {
            return emitAnyToStringWithNullGuard(
                valueID: loweredReceiverID, valueType: receiverType,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }

        // A nullable primitive extension is an ordinary selected declaration,
        // not the intrinsic conversion on a non-null primitive member.
        if !selectedNullablePrimitiveExtension,
           let lowered = lowerPrimitiveMemberConversionCall(
            exprID,
            receiverExpr: receiverExpr,
            calleeNameStr: calleeNameStr,
            args: args,
            sema: sema,
            interner: interner,
            arena: arena,
            selectedCallee: callBinding?.chosenCallee,
            loweredReceiverID: loweredReceiverID,
            result: result,
            instructions: &instructions
        ) {
            return lowered
        }

        if !isSourceBackedMemberCall,
           let tableDrivenStringMember = tryLowerTableDrivenStringMemberCall(
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            sema: sema,
            interner: interner,
            loweredReceiverID: loweredReceiverID,
            loweredArgIDs: loweredArgIDs,
            result: result,
            instructions: &instructions
        ) {
            return tableDrivenStringMember
        }

        if !isSourceBackedMemberCall, !isSourceBackedIterableCollectionCall, !isSourceBackedArrayIterableCall {
            if let lowered = lowerLegacySequenceIterableSingleArgFallback(
                receiverExpr: receiverExpr,
                calleeName: calleeName,
                args: args,
                sema: sema,
                arena: arena,
                interner: interner,
                isSourceBackedTerminalCall: isSourceBackedTerminalCall,
                loweredReceiverID: loweredReceiverID,
                normalizedArgIDs: normalizedArgIDs,
                result: result,
                instructions: &instructions
            ) {
                return lowered
            }
            if let lowered = lowerLegacyListWindowChunkCall(
                receiverExpr: receiverExpr,
                calleeNameStr: calleeNameStr,
                args: args,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                chosenCallee: callBinding?.chosenCallee,
                loweredReceiverID: loweredReceiverID,
                normalizedArgIDs: normalizedArgIDs,
                parameterMapping: callBinding?.parameterMapping ?? [:],
                bootstrapWindowChunkPlan: bootstrapWindowChunkPlan,
                result: result,
                instructions: &instructions
            ) {
                return lowered
            }
            if let lowered = lowerLegacySequenceIterableZeroArgFallback(
                receiverExpr: receiverExpr,
                calleeName: calleeName,
                args: args,
                sema: sema,
                arena: arena,
                interner: interner,
                isSourceBackedTerminalCall: isSourceBackedTerminalCall,
                loweredReceiverID: loweredReceiverID,
                result: result,
                instructions: &instructions
            ) {
                return lowered
            }
        }

        // A tentative/recovered binding is not authoritative for the
        // compatibility call. Drop it before the normal receiver and KIR
        // emission steps, rather than emitting a separate direct call.
        let usesSequenceCompatibility = !isSourceBackedTerminalCall
            && !isSourceBackedMemberCall
            && !isSourceBackedIterableCollectionCall
            && !isSourceBackedArrayIterableCall
            && sequenceMemberCompatibilityCallee(
                memberName: calleeName,
                receiverExpr: receiverExpr,
                receiverType: sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType,
                sourceArgumentCount: args.count,
                sema: sema,
                interner: interner
            ) != nil
        // The bootstrap concrete reduction route has no authoritative Sema
        // binding. Keep the previous unbound eligibility, but use normal
        // receiver placement, callable ABI adaptation and call emission.
        let unboundReductionCallee = chosenBase64Callee == nil
            ? unboundConcreteCollectionReduceRightOrNullCallee(
                memberName: calleeName,
                receiverType: sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType,
                sourceArgumentCount: args.count,
                sema: sema,
                interner: interner
            ) : nil
        let unboundSortCallee = if !isSourceBackedMemberCall,
                                   !isSourceBackedIterableCollectionCall,
                                   !isSourceBackedArrayIterableCall
        {
            concreteListSortedByCompatibilityCallee(
                memberName: calleeName,
                receiverType: sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType,
                sourceArgExprs: args.map(\.expr),
                chosenCallee: chosenBase64Callee,
                sema: sema,
                interner: interner
            )
        } else {
            nil as InternedString?
        }
        let unboundCompatibilityCallee = unboundReductionCallee ?? unboundSortCallee
        let usesCompatibility = usesSequenceCompatibility || unboundCompatibilityCallee != nil
        let emissionBinding = usesCompatibility ? nil : callBinding
        let isSuperCall = !usesCompatibility && sema.bindings.isSuperCallExpr(exprID)

        var qualifiedSuperType: SymbolID?
        if isSuperCall,
           case .superRef(.some, _, _) = ast.arena.expr(receiverExpr),
           let receiverType = sema.bindings.exprTypes[receiverExpr],
           let classType = resolveClassType(receiverType, sema: sema)
        {
            qualifiedSuperType = classType.classSymbol
        }

        let chosen: SymbolID? = if let chosenCallee = emissionBinding?.chosenCallee, chosenCallee != .invalid {
            chosenCallee
        } else {
            SymbolID?.none
        }
        let normalized = driver.callSupportLowerer.normalizedCallArguments(
            providedArguments: normalizedArgIDs,
            callBinding: emissionBinding,
            chosenCallee: chosen,
            spreadFlags: args.map(\.isSpread),
            argumentLabels: args.map(\.label),
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )

        var finalArguments = normalized.arguments
        appendReceiverToMemberArguments(
            loweredReceiverID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            chosenCallee: chosen,
            prependReceiverForUnresolvedCollectionCall: prependReceiverForUnresolvedCollectionCall,
            sourceArgumentCount: args.count,
            sema: sema,
            interner: interner,
            arguments: &finalArguments
        )
        emitMemberCallInstruction(
            normalized: normalized,
            callBinding: emissionBinding,
            chosenCallee: chosen,
            calleeName: calleeName,
            receiver: MemberCallReceiver(expr: receiverExpr, loweredID: loweredReceiverID),
            result: result,
            isSuperCall: isSuperCall,
            qualifiedSuperType: qualifiedSuperType,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions,
            arguments: finalArguments,
            sourceArgumentIDs: loweredArgIDs,
            sourceArgExprs: args.map(\.expr),
            sourceArgLabels: args.map(\.label),
            callExprID: exprID,
            ast: ast,
            unboundCompatibilityCallee: unboundCompatibilityCallee,
            bootstrapRangeWindowedPlan: bootstrapRangeWindowedPlan
        )
        return result
    }

    private func tryFoldBuiltinStringIndentTrimCall(
        _ exprID: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard ConstantCollector.isBuiltinStringIndentTrimCall(
            exprID, ast: ast, sema: sema, interner: interner
        ) else {
            return nil
        }
        var collector = driver.constantCollector
        collector.resolvedConstant = { constantExpr in
            ConstantCollector.compileTimeConstantRef(constantExpr, ast: ast, sema: sema)
        }
        collector.canFoldMemberCall = { candidate in
            ConstantCollector.isBuiltinStringIndentTrimCall(
                candidate, ast: ast, sema: sema, interner: interner
            )
        }
        guard let value = collector.literalConstantExpr(exprID, ast: ast, interner: interner),
              case .stringLiteral = value
        else {
            return nil
        }
        let result = arena.appendExpr(
            value,
            type: sema.bindings.exprType(for: exprID) ?? sema.types.stringType
        )
        instructions.append(.constValue(result: result, value: value))
        return result
    }
}
