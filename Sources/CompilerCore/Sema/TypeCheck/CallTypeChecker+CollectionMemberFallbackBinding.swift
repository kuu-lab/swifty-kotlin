// swiftlint:disable file_length

extension CallTypeChecker {
    /// An actual scoped seed + callback signature, rather than the receiver
    /// and short name alone, owns applicability and argument inference.
    func hasScopedSeededAggregate(
        named name: InternedString,
        receiverType: TypeID,
        ctx: TypeInferenceContext
    ) -> Bool {
        let names = KnownCompilerNames(interner: ctx.interner)
        guard name == names.scan || name == names.runningFold else { return false }
        let sema = ctx.sema
        let types = sema.types
        let lookupReceiver = types.makeNonNullable(receiverType)
        return ctx.filterByVisibility(ctx.scope.lookupMergingChain(name)).visible.contains { candidate in
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  !sema.symbols.isSyntheticStubSymbol(candidate),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let receiver = signature.receiverType,
                  signature.parameterTypes.count == 2,
                  case let .typeParam(seed) = types.kind(of: signature.parameterTypes[0]),
                  signature.typeParameterSymbols.contains(seed.symbol),
                  case let .functionType(operation) = types.kind(of: signature.parameterTypes[1]),
                  operation.params.count == 2,
                  operation.params[0] == signature.parameterTypes[0],
                  operation.returnType == signature.parameterTypes[0]
            else { return false }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: lookupReceiver, declaredReceiver: receiver, sema: sema
            )
        }
    }

    func tryCollectionMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        expectedType: TypeID? = nil,
        // Only set by call sites reached when ordinary symbol lookup already
        // found zero candidates (see CallTypeChecker+MemberCallInferenceRegularNoCandidateFallbacks.swift).
        // Call sites reached while real overload candidates exist (e.g.
        // Iterable.reduceRightIndexed, which is a registered symbol) must NOT
        // set this, or this fallback would short-circuit ahead of the normal
        // overload resolver for members it does not model precisely.
        admitNominalIterableReceiver: Bool = false,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        let memberName = interner.resolve(calleeName)
        // A `super.<member>` call binds here without ever reaching
        // `bindChosenRegularMemberCall`, so nothing would record the
        // super-call marker. Without it KIR lowering emits a virtual
        // dispatch that re-invokes the override on `this` instead of the
        // selected supertype implementation (KUU-3220).
        let isSuperReceiver = if case .superRef = ctx.ast.arena.expr(receiverID) { true } else { false }
        if !safeCall, isSuperReceiver {
            sema.bindings.markSuperCall(id)
        }
        guard calleeName != knownNames.contains else { return nil }

        if sema.requiresResolvedLibraryCalls, knownNames.jvmSourceCollectionCalls.contains(calleeName) { return nil }
        if sema.bindings.exprTypes[receiverID] == nil {
            _ = driver.inferExpr(receiverID, ctx: ctx, locals: &locals)
        }
        let receiverClassifier = ReceiverClassifier(sema: sema, interner: interner)
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        if hasScopedSeededAggregate(named: calleeName, receiverType: receiverType, ctx: ctx) {
            return nil
        }
        // JVM callbacks with explicit argument names must reach the resolver
        // when a visible extension declares a compatible callback slot. The
        // nominal fallback's positional mapping otherwise binds an unrelated
        // member even when none of its parameters has that name.
        if sema.requiresResolvedLibraryCalls,
           !sema.bindings.isSuperCallExpr(id),
           args.count == 1,
           let arg = args.first,
           arg.label != nil,
           ctx.ast.arena.expr(arg.expr)?.isLambdaOrCallableRef == true
        {
            func hasCallbackSlot(_ candidate: SymbolID) -> Bool {
                guard let signature = sema.symbols.functionSignature(for: candidate),
                      signature.parameterTypes.count == 1,
                      let parameter = signature.parameterTypes.first,
                      case .functionType = sema.types.kind(of: sema.types.makeNonNullable(parameter))
                else { return false }
                return true
            }
            let candidates = collectExtensionCallCandidates(
                named: calleeName,
                memberLookupType: receiverType,
                isSuperCall: false,
                supertypeSymbols: [],
                ctx: ctx,
                locals: locals,
                sema: sema,
                interner: interner,
                callShapeMatches: hasCallbackSlot
            )
            let (visible, _) = ctx.filterByVisibility(candidates)
            if visible.contains(where: hasCallbackSlot) { return nil }
        }
        // List.reduce must keep normal overload applicability and the distinct
        // S/T callback types; this fallback only models an erased accumulator.
        if calleeName == knownNames.reduce,
           let listOwner = sema.symbols.lookupNominal(fqName: knownNames.kotlinCollectionsListFQName),
           driver.helpers.allNominalSymbols(of: receiverType, types: sema.types, symbols: sema.symbols).contains(where: {
               sema.types.isNominalSubtypeSymbol($0, of: listOwner)
           })
        {
            return nil
        }
        if calleeName == knownNames.containsAll {
            guard let collectionSymbol = sema.symbols.lookup(fqName: knownNames.kotlinCollectionsCollectionFQName),
                  driver.helpers.allNominalSymbols(of: receiverType, types: sema.types, symbols: sema.symbols).contains(where: {
                      sema.types.isNominalSubtypeSymbol($0, of: collectionSymbol)
                  })
            else {
                return nil
            }
        }
        let receiverClassification = receiverClassifier.classify(receiverID: receiverID)
        if prefersDeclaredSort(
            named: calleeName, receiverID: receiverID, receiverType: receiverType,
            ctx: ctx, locals: locals
        ) {
            return nil
        }
        // Once List.slice has source declarations, argument labels and
        // receiver/parameter applicability belong to normal overload resolution.
        // The legacy range-vs-indices shortcut otherwise binds even an unknown
        // argument label; retain it only for stdlib-free configurations.
        if calleeName == knownNames.slice,
           receiverClassification.isListReceiver,
           hasDeclaredListSlice(sema: sema, knownNames: knownNames) {
            return nil
        }
        let isArrayReceiver = receiverClassification.isArrayReceiver
        let isIterableWindowedTransformCall: Bool = {
            guard memberName == "windowed",
                  (2...4).contains(args.count),
                  receiverClassification.isIterableReceiver,
                  let lastArgExpr = args.last?.expr,
                  let lastArgExprNode = ctx.ast.arena.expr(lastArgExpr)
            else {
                return false
            }
            return lastArgExprNode.isLambdaOrCallableRef
        }()
        let isIterableChunkedTransformCall: Bool = {
            guard memberName == "chunked",
                  args.count == 2,
                  receiverClassification.isIterableReceiver,
                  let lastArgExpr = args.last?.expr,
                  let lastArgExprNode = ctx.ast.arena.expr(lastArgExpr)
            else {
                return false
            }
            return lastArgExprNode.isLambdaOrCallableRef
        }()
        let isIterableFirstNotNullOfCall: Bool = {
            guard memberName == "firstNotNullOf",
                  args.count == 1,
                  receiverClassification.isIterableReceiver || isArrayReceiver,
                  let firstArgExpr = args.first?.expr,
                  let firstArgNode = ctx.ast.arena.expr(firstArgExpr)
            else {
                return false
            }
            return firstArgNode.isLambdaOrCallableRef
        }()
        let isIterableFirstNotNullOfOrNullCall: Bool = {
            guard memberName == "firstNotNullOfOrNull",
                  args.count == 1,
                  receiverClassification.isIterableReceiver || isArrayReceiver,
                  let firstArgExpr = args.first?.expr,
                  let firstArgNode = ctx.ast.arena.expr(firstArgExpr)
            else {
                return false
            }
            return firstArgNode.isLambdaOrCallableRef
        }()
        let isIterableRequireNoNullsCall =
            memberName == "requireNoNulls"
            && args.isEmpty
            && receiverClassification.isIterableReceiver
        let isCollectionReceiver = receiverClassification.isCollectionReceiver
        let isSequenceReceiver = receiverClassification.isSequenceReceiver
        if calleeName == knownNames.toCollection,
           hasBundledToCollectionDeclaration(isSequenceReceiver: isSequenceReceiver, ctx: ctx) {
            return nil
        }
        let admitIterableReceiver = admitNominalIterableReceiver
            && receiverClassification.isIterableReceiver
        guard !isClassNameReceiver,
              !(isArrayReceiver && isSupportedArrayMember(calleeName, knownNames: knownNames)),
              isCollectionReceiver
                || isSequenceReceiver
                // Array factories intentionally stay out of the generic
                // collection-expression marker so List-only extensions do not
                // receive an Array runtime representation. Keep the safe
                // conversion members available from their static Array type.
                || (isArrayReceiver && (memberName == "asSequence" || memberName == "joinToString"))
                || admitIterableReceiver
                || isIterableWindowedTransformCall
                || isIterableChunkedTransformCall
                || isIterableFirstNotNullOfCall
                || isIterableFirstNotNullOfOrNullCall
                || isIterableRequireNoNullsCall
        else {
            return nil
        }

        let isIterableReceiver = receiverClassification.isIterableReceiver
        let isMapReceiver = receiverClassification.isMapReceiver
        let isSetReceiver = receiverClassification.isSetReceiver
        let isMutableCollectionReceiverFlag = receiverClassification.isMutableCollectionReceiver
        let isMutableListReceiver = receiverClassification.isMutableListReceiver
        let isMutableSetReceiver = receiverClassification.isMutableSetReceiver
        let isMutableMapReceiver = receiverClassification.isMutableMapReceiver
        let isListReceiver = receiverClassification.isListReceiver
        if memberName == "average", isIterableReceiver, !isSequenceReceiver, !isArrayReceiver {
            let receiverElementType = collectionFallbackElementType(
                receiverID: receiverID,
                sema: sema,
                interner: interner
            )
            let numericAverageElementTypes: Set<TypeID> = [
                sema.types.byteType,
                sema.types.shortType,
                sema.types.intType,
                sema.types.longType,
                sema.types.floatType,
                sema.types.doubleType,
            ]
            guard numericAverageElementTypes.contains(receiverElementType) else {
                return nil
            }
        }
        let addAllFirstArgumentExpr: ExprID? = if memberName == "addAll",
                                                  args.count == 1,
                                                  let firstArg = args.first {
            firstArg.expr
        } else {
            nil
        }
        if let addAllFirstArgumentExpr,
           sema.bindings.exprTypes[addAllFirstArgumentExpr] == nil
        {
            var argumentCtx = ctx
            argumentCtx.callArgumentExprBeingInferred = addAllFirstArgumentExpr
            _ = driver.inferExpr(addAllFirstArgumentExpr, ctx: argumentCtx, locals: &locals)
        }
        let addAllArgumentClassification = addAllFirstArgumentExpr.map {
            receiverClassifier.classify(receiverID: $0)
        }
        let isAddAllArrayArgument = addAllArgumentClassification?.isArrayReceiver ?? false
        let addAllFirstArgumentType = addAllFirstArgumentExpr.flatMap { sema.bindings.exprTypes[$0] }
        let isAddAllSequenceArgument: Bool = if let firstArgType = addAllFirstArgumentType {
            receiverClassifier.isSequenceLikeType(firstArgType)
        } else {
            false
        }
        let isAddAllIterableArgument: Bool = if let firstArgType = addAllFirstArgumentType {
            addAllArgumentClassification?.isIterableReceiver == true
                && !receiverClassifier.isCollectionLikeType(firstArgType)
                && !receiverClassifier.isSequenceLikeType(firstArgType)
        } else {
            false
        }

        if let sourceType = bindMutableSetPredicateSourceExtension(
            exprID: id,
            memberName: calleeName,
            receiverID: receiverID,
            args: args,
            safeCall: safeCall,
            ctx: ctx,
            locals: &locals
        ) {
            return sourceType
        }

        if let sourceType = bindMutableCollectionSourceExtension(
            exprID: id,
            memberName: calleeName,
            receiverID: receiverID,
            args: args,
            safeCall: safeCall,
            ctx: ctx,
            locals: &locals
        ) {
            return sourceType
        }

        if calleeName == knownNames.add, !isSuperReceiver, args.count == 1, args[0].label != nil,
           hasDeclaredExactMutableListElementAdd(
               receiverType: receiverType, sema: sema, knownNames: knownNames
           ) {
            // Do not let the legacy element-add path erase an unknown label.
            // Concrete user receivers and super dispatch keep their own routes.
            return nil
        }
        let isSupportedLegacyCollectionFallback = isSupportedCollectionFallbackMember(
            calleeName,
            isIterableReceiver: isIterableReceiver,
            isListReceiver: isListReceiver,
            isSequenceReceiver: isSequenceReceiver,
            isMapReceiver: isMapReceiver,
            isSetReceiver: isSetReceiver,
            isMutableCollectionReceiver: isMutableCollectionReceiverFlag,
            isMutableListReceiver: isMutableListReceiver,
            isMutableSetReceiver: isMutableSetReceiver,
            isMutableMapReceiver: isMutableMapReceiver,
            isAddAllArrayArgument: isAddAllArrayArgument,
            isAddAllSequenceArgument: isAddAllSequenceArgument,
            isAddAllIterableArgument: isAddAllIterableArgument,
            interner: interner
        ) && isValidCollectionFallbackArity(
            calleeName,
            argCount: args.count,
            isMapReceiver: isMapReceiver,
            isSetReceiver: isSetReceiver,
            isSequenceReceiver: isSequenceReceiver,
            isListReceiver: isListReceiver,
            isMutableCollectionReceiver: isMutableCollectionReceiverFlag,
            isMutableMapReceiver: isMutableMapReceiver,
            isMutableSetReceiver: isMutableSetReceiver,
            isMutableListReceiver: isMutableListReceiver,
            isAddAllArrayArgument: isAddAllArrayArgument,
            isAddAllSequenceArgument: isAddAllSequenceArgument,
            isAddAllIterableArgument: isAddAllIterableArgument,
            interner: interner
        )
        guard isSupportedLegacyCollectionFallback else {
            return nil
        }

        if args.isEmpty, hasApplicableScopedZeroParameterExtension(
            callID: id, named: calleeName, receiverType: receiverType, safeCall: safeCall, ctx: ctx
        ) {
            // The applicable declaration must go through ordinary resolution;
            // do not let a receiver-only runtime fallback bind ahead of it.
            return nil
        }

        let receiverElementType = collectionFallbackElementType(receiverID: receiverID, sema: sema, interner: interner)

        // KUU-4318: containsAll/addAll/removeAll/retainAll bind synthetically
        // below without consulting their real Collection-parameter signatures;
        // decline arguments that cannot conform so regular overload resolution
        // reports the mismatch like kotlinc instead of letting the call reach
        // a runtime bridge and crash with ClassCastException.
        if !collectionFallbackBulkCallArgumentIsAdmissible(
            memberName: calleeName,
            args: args,
            receiverElementType: receiverElementType,
            isMapReceiver: isMapReceiver,
            ctx: ctx,
            locals: &locals
        ) {
            return nil
        }

        // KUU-4330: Map key/value members bind synthetically below without
        // consulting their real K/V-parameter signatures; decline arguments
        // that provably cannot conform so regular overload resolution
        // reports the mismatch like kotlinc.
        if isMapReceiver, !collectionFallbackMapCallArgumentsAreAdmissible(
            memberName: calleeName,
            args: args,
            receiverElementType: receiverElementType,
            ctx: ctx,
            locals: &locals
        ) {
            return nil
        }

        // KUU-4435: shuffled(random:) binds synthetically below without
        // consulting its real `Random` parameter signature; decline arguments
        // that provably cannot conform so regular overload resolution
        // reports the mismatch like kotlinc instead of letting an Int reach
        // the runtime bridge and crash on vtable dispatch.
        if calleeName == knownNames.shuffled,
           !collectionFallbackShuffledArgumentIsAdmissible(
               args: args,
               ctx: ctx,
               locals: &locals
           ) {
            return nil
        }

        if let expectation = collectionFallbackLambdaExpectation(
            memberName: calleeName,
            argCount: args.count,
            receiverElementType: receiverElementType,
            isMapReceiver: isMapReceiver,
            isSetReceiver: isSetReceiver,
            isMutableMapReceiver: isMutableMapReceiver,
            args: args,
            ctx: ctx,
            interner: interner,
            sema: sema
        ),
            args.indices.contains(expectation.argumentIndex)
        {
            let lambdaArgExpr = args[expectation.argumentIndex].expr
            if let lambdaExpr = ctx.ast.arena.expr(lambdaArgExpr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(lambdaArgExpr)
            }
            if memberName == "firstNotNullOf" || memberName == "firstNotNullOfOrNull" {
                inferFirstNotNullTransformArgument(
                    lambdaArgExpr,
                    parameterTypes: [receiverElementType],
                    expectedCallResultType: expectedType,
                    fallbackReturnType: sema.types.nullableAnyType,
                    ctx: ctx,
                    locals: &locals
                )
            } else {
                _ = driver.inferExpr(
                    lambdaArgExpr,
                    ctx: ctx,
                    locals: &locals,
                    expectedType: expectation.expectedType
                )
            }
        }
        if (memberName == "add" || memberName == "remove"), args.count == 1 {
            let argumentType = driver.inferExpr(
                args[0].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: receiverElementType
            )
            if memberName == "add",
               isMutableCollectionReceiverFlag || isMutableListReceiver || isMutableSetReceiver,
               !sema.types.isSubtype(argumentType, receiverElementType) {
                sema.diagnostics.error(
                    "KSWIFTK-SEMA-0002",
                    "Argument type mismatch: expected '\(sema.types.renderType(receiverElementType))', got '\(sema.types.renderType(argumentType))'.",
                    range: ctx.ast.arena.exprRange(args[0].expr)
                )
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
        }
        if memberName == "addAll" || memberName == "putAll", args.count == 1 {
            var argumentCtx = ctx
            argumentCtx.callArgumentExprBeingInferred = args[0].expr
            _ = driver.inferExpr(args[0].expr, ctx: argumentCtx, locals: &locals)
        }

        if isCollectionReturningMember(
            calleeName,
            isMapReceiver: isMapReceiver,
            isListReceiver: isListReceiver,
            isSetReceiver: isSetReceiver,
            interner: interner
        ) {
            sema.bindings.markCollectionExpr(id)
        }

        if let fallbackCallee = resolveCollectionFallbackCallee(
            memberName: calleeName,
            receiverID: receiverID,
            argExprs: args.map(\.expr),
            argLabels: args.map(\.label),
            argCount: args.count,
            ctx: ctx,
            sema: sema,
            interner: interner
        ) {
            if let invalidFallbackType = validateCollectionFallbackCallee(
                fallbackCallee,
                exprID: id,
                calleeName: calleeName,
                safeCall: safeCall,
                receiverID: receiverID,
                ctx: ctx
            ) {
                return invalidFallbackType
            }
            let parameterMapping = buildCollectionFallbackParameterMapping(
                args: args,
                fallbackCallee: fallbackCallee,
                sema: sema
            )
            sema.bindings.bindCall(
                id,
                binding: CallBinding(
                    chosenCallee: fallbackCallee,
                    substitutedTypeArguments: [],
                    parameterMapping: parameterMapping
                )
            )
            sema.bindings.bindCallableTarget(id, target: .symbol(fallbackCallee))
        }

        var resultType = collectionFallbackResultType(
            memberName: calleeName,
            receiverElementType: receiverElementType,
            isMapReceiver: isMapReceiver,
            isListReceiver: isListReceiver,
            isSetReceiver: isSetReceiver,
            isSequenceReceiver: isSequenceReceiver,
            // Real Kotlin declares a covariant `iterator(): MutableIterator<E>`
            // override on MutableIterable/MutableCollection (inherited by
            // MutableList/MutableSet) and `subList(...): MutableList<E>` on
            // MutableList. This fallback binds ahead of the normal overload
            // resolver for these well-known members (see the `!hasSourceBackedCandidate`
            // short-circuit in CallTypeChecker+MemberCallInferenceRegularResolution.swift),
            // so it must report the mutable-aware type itself.
            isMutableReceiver: isMutableCollectionReceiverFlag || isMutableListReceiver || isMutableSetReceiver,
            args: args,
            ctx: ctx,
            sema: sema,
            expectedType: expectedType,
            interner: interner
        )
        if isSequenceReceiver,
           isCollectionReturningMember(calleeName, isMapReceiver: false, isListReceiver: false, isSetReceiver: false, interner: interner),
           resultType == sema.types.anyType
        {
            resultType = makeSyntheticSequenceType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: receiverElementType
            )
        }
        let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    private func hasDeclaredListSlice(sema: SemaModule, knownNames: KnownCompilerNames) -> Bool {
        let fqName = knownNames.kotlinCollectionsPackage + [knownNames.slice]
        return sema.symbols.lookupAll(fqName: fqName).contains { candidate in
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  let receiver = sema.symbols.functionSignature(for: candidate)?.receiverType,
                  let owner = driver.helpers.nominalSymbol(of: receiver, types: sema.types)
            else { return false }
            return sema.symbols.symbol(owner)?.fqName == knownNames.kotlinCollectionsListFQName
        }
    }

    func bindMutableCollectionSourceExtension(
        exprID: ExprID,
        memberName: InternedString,
        receiverID: ExprID,
        args: [CallArgument],
        safeCall: Bool,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        guard args.count == 1 else { return nil }
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        guard let (receiverClassType, receiverSymbol) = resolveClassTypeSymbol(
            sema.types.makeNonNullable(receiverType),
            sema: sema
        ) else {
            return nil
        }
        let receiverFQName = receiverSymbol.fqName
        let mutableSetArguments = sema.symbols.lookup(fqName: knownNames.kotlinCollectionsMutableSetFQName).flatMap {
            sema.types.liftedNominalSupertypeArgs(
                from: receiverClassType.classSymbol,
                childArgs: receiverClassType.args.map { argument in
                    switch argument {
                    case .out, .star: .invariant(sema.types.nothingType)
                    case let .in(type): .invariant(type)
                    case .invariant: argument
                    }
                },
                to: $0
            )
        }
        let isMutableSetReceiver = mutableSetArguments != nil
        let mutableCollectionArguments = sema.requiresResolvedLibraryCalls
            ? sema.symbols.lookup(fqName: knownNames.kotlinCollectionsMutableCollectionFQName).flatMap {
                sema.types.liftedNominalSupertypeArgs(
                    from: receiverClassType.classSymbol,
                    childArgs: receiverClassType.args.map { argument in
                        switch argument {
                        case .out, .star: .invariant(sema.types.nothingType)
                        case let .in(type): .invariant(type)
                        case .invariant: argument
                        }
                    },
                    to: $0
                )
            } : nil
        guard receiverFQName == knownNames.kotlinCollectionsMutableCollectionFQName
            || receiverFQName == knownNames.kotlinCollectionsMutableListFQName
            || isMutableSetReceiver
        else {
            return nil
        }

        guard memberName == knownNames.addAll || memberName == knownNames.removeAll || memberName == knownNames.retainAll else {
            return nil
        }
        if isMutableSetReceiver || sema.requiresResolvedLibraryCalls, !safeCall, sema.types.nullability(of: receiverType) == .nullable {
            sema.diagnostics.error(
                "KSWIFTK-SEMA-0026",
                "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                range: ctx.ast.arena.exprRange(receiverID)
            )
            sema.bindings.bindExprType(exprID, type: sema.types.errorType)
            return sema.types.errorType
        }

        let argument = args[0].expr
        if sema.bindings.exprTypes[argument] == nil {
            var argumentCtx = ctx
            argumentCtx.callArgumentExprBeingInferred = argument
            _ = driver.inferExpr(argument, ctx: argumentCtx, locals: &locals)
        }
        let argumentType = sema.bindings.exprTypes[argument] ?? sema.types.anyType
        // Range expressions keep a scalar element-type handle during inference
        // (KUU-569), so `removeAll(2..4)` arrives here as `Int` with no nominal
        // `Iterable` supertype and the `Collection` member would win — the JVM
        // bridge then fails with a ClassCastException (KUU-4302). Recover the
        // nominal range type for classification and the element constraint,
        // matching `sourceLevelRangeArgumentType`'s contract for regular
        // argument checks. Non-range arguments are returned unchanged.
        let argumentConstraintType = sourceLevelRangeArgumentType(
            argument,
            inferredType: argumentType,
            ctx: ctx
        )
        let classifier = ReceiverClassifier(sema: sema, interner: interner)
        var argumentNominalSymbols = driver.helpers.allNominalSymbols(
            of: sema.types.makeNonNullable(argumentConstraintType),
            types: sema.types,
            symbols: sema.symbols
        )
        var visitedArgumentSymbols = Set<SymbolID>(argumentNominalSymbols)
        var argumentSymbolIndex = 0
        while argumentSymbolIndex < argumentNominalSymbols.count {
            let symbol = argumentNominalSymbols[argumentSymbolIndex]
            argumentNominalSymbols.append(contentsOf: sema.symbols.directSupertypes(for: symbol).filter {
                visitedArgumentSymbols.insert($0).inserted
            })
            argumentSymbolIndex += 1
        }
        func hasNominalType(_ fqName: [InternedString]) -> Bool {
            argumentNominalSymbols.contains { symbolID in
                guard let symbol = sema.symbols.symbol(symbolID) else { return false }
                return symbol.fqName == fqName
            }
        }
        let parameterID: InternedString?
        if classifier.isArrayLikeType(argumentConstraintType)
            || hasNominalType(knownNames.kotlinArrayFQName)
        {
            parameterID = knownNames.array
        } else if classifier.isSequenceLikeType(argumentConstraintType)
                    || hasNominalType(knownNames.kotlinSequenceFQName)
        {
            parameterID = knownNames.sequence
        } else if classifier.isCollectionLikeType(argumentConstraintType)
                    || hasNominalType(knownNames.kotlinCollectionsCollectionFQName)
                    || hasNominalType(knownNames.kotlinCollectionsMutableCollectionFQName)
        {
            parameterID = nil
        } else if classifier.isIterableLikeType(argumentConstraintType)
                    || hasNominalType(knownNames.kotlinCollectionsIterableFQName)
                    || hasNominalType(knownNames.kotlinCollectionsMutableIterableFQName)
        {
            parameterID = knownNames.iterable
        } else {
            parameterID = nil
        }
        guard let parameterID else {
            return nil
        }
        // The Collection overload remains a member; other bulk argument
        // shapes use the bundled MutableCollection extension declarations.
        let sourceFQName = knownNames.kotlinCollectionsPackage + [memberName]
        let candidate = sema.symbols.lookupAll(fqName: sourceFQName).first { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  (!symbol.flags.contains(.synthetic) || symbol.flags.contains(.importedLibrary)),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == 1,
                  let signatureReceiver = signature.receiverType,
                  let (_, signatureReceiverSymbol) = resolveClassTypeSymbol(
                      sema.types.makeNonNullable(signatureReceiver),
                      sema: sema
                  ),
                  signatureReceiverSymbol.fqName == knownNames.kotlinCollectionsMutableCollectionFQName,
                  let parameterType = signature.parameterTypes.first,
                  let (_, parameterSymbol) = resolveClassTypeSymbol(
                      sema.types.makeNonNullable(parameterType),
                      sema: sema
                  )
            else {
                return false
            }
            return parameterSymbol.name == parameterID
        }
        guard let candidate else {
            return nil
        }
        guard let signature = sema.symbols.functionSignature(for: candidate) else {
            return nil
        }
        let checkArgumentLabel = sema.requiresResolvedLibraryCalls
            || (isMutableSetReceiver && memberName == knownNames.addAll && parameterID == knownNames.array)
        if checkArgumentLabel,
           let label = args[0].label,
           signature.valueParameterSymbols.first.flatMap({ sema.symbols.symbol($0)?.name }) != label
        {
            sema.diagnostics.error(
                "KSWIFTK-SEMA-0002",
                "No parameter with the supplied name exists for this collection bulk overload.",
                range: ctx.ast.arena.exprRange(argument)
            )
            sema.bindings.bindExprType(exprID, type: sema.types.errorType)
            return sema.types.errorType
        }
        // The source declaration is generic in the receiver element type. The
        // regular resolver cannot unify that type parameter reliably when the
        // declaration came from imported stdlib metadata, so bind the exact
        // source overload after the nominal receiver/argument classification
        // above has selected it.
        let receiverElementType: TypeID
        if let elementArgument = (sema.requiresResolvedLibraryCalls ? mutableCollectionArguments : mutableSetArguments)?.first {
            let elementType = switch elementArgument {
            case let .invariant(type), let .in(type): type
            case .out, .star: sema.types.nothingType
            }
            if sema.requiresResolvedLibraryCalls,
               case let .typeParam(parameter) = sema.types.kind(of: elementType), let capture = parameter.capture {
                let receiverDeclaration = sema.bindings.identifierSymbol(for: receiverID)
                    ?? sema.bindings.callBinding(for: receiverID)?.chosenCallee
                let declaredReceiverType = receiverDeclaration.flatMap {
                    sema.symbols.propertyType(for: $0) ?? sema.symbols.functionSignature(for: $0)?.returnType
                }
                let nullableTemplate = declaredReceiverType.flatMap { declared -> Bool? in
                    guard let (declaredClass, _) = resolveClassTypeSymbol(declared, sema: sema),
                          let mutableCollection = sema.symbols.lookup(fqName: knownNames.kotlinCollectionsMutableCollectionFQName),
                          let declaredArguments = sema.types.liftedNominalSupertypeArgs(from: declaredClass, to: mutableCollection),
                          let declaredArgument = declaredArguments.first else { return nil }
                    let declaredElement: TypeID
                    switch declaredArgument {
                    case let .invariant(type), let .in(type), let .out(type): declaredElement = type
                    case .star: return false
                    }
                    guard case let .typeParam(template) = sema.types.kind(of: declaredElement) else { return false }
                    return template.capture == nil && template.symbol == parameter.symbol && template.nullability == .nullable
                } == true
                receiverElementType = nullableTemplate ? sema.types.makeNullable(capture.lower) : capture.lower
            } else {
                receiverElementType = elementType
            }
        } else {
            receiverElementType = collectionFallbackElementType(
                receiverID: receiverID,
                sema: sema,
                interner: interner
            )
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        let substitutions = Dictionary(uniqueKeysWithValues: typeVarBySymbol.values.map {
            ($0, receiverElementType)
        })
        if isMutableSetReceiver || sema.requiresResolvedLibraryCalls {
            let expectedArgumentType = sema.types.substituteTypeParameters(
                in: signature.parameterTypes[0],
                substitution: substitutions,
                typeVarBySymbol: typeVarBySymbol
            )
            guard sema.types.isSubtype(argumentConstraintType, expectedArgumentType) else {
                sema.diagnostics.error(
                    "KSWIFTK-TYPE-0001",
                    sema.requiresResolvedLibraryCalls ? "Type mismatch for mutable collection bulk elements." : "Type mismatch for MutableSet.addAll elements.",
                    range: ctx.ast.arena.exprRange(argument)
                )
                sema.bindings.bindExprType(exprID, type: sema.types.errorType)
                return sema.types.errorType
            }
        }
        let returnType = driver.callChecker.bindCallAndResolveReturnType(
            exprID,
            chosen: candidate,
            resolved: ResolvedCall(
                chosenCallee: candidate,
                substitutedTypeArguments: substitutions,
                parameterMapping: [0: 0],
                diagnostic: nil
            ),
            sema: sema
        )
        let finalType = safeCall ? sema.types.makeNullable(returnType) : returnType
        sema.bindings.bindExprType(exprID, type: finalType)
        return finalType
    }

    private func bindMutableSetPredicateSourceExtension(
        exprID: ExprID,
        memberName: InternedString,
        receiverID: ExprID,
        args: [CallArgument],
        safeCall: Bool,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        guard args.count == 1, args[0].label == nil else { return nil }

        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard memberName == knownNames.removeAll || memberName == knownNames.retainAll,
              let predicateExpr = ctx.ast.arena.expr(args[0].expr),
              predicateExpr.isLambdaOrCallableRef
        else {
            return nil
        }

        let receiverClassifier = ReceiverClassifier(sema: sema, interner: interner)
        guard receiverClassifier.classify(receiverID: receiverID).isMutableSetReceiver else {
            return nil
        }

        let sourceFQName = knownNames.kotlinCollectionsPackage + [memberName]
        let chosenCallee = sema.symbols.lookupAll(fqName: sourceFQName).first { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  sema.symbols.isSourceBackedSymbol(candidate),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == 1,
                  let signatureReceiver = signature.receiverType,
                  let (_, receiverSymbol) = resolveClassTypeSymbol(
                      sema.types.makeNonNullable(signatureReceiver),
                      sema: sema
                  ),
                  receiverSymbol.fqName == knownNames.kotlinCollectionsMutableIterableFQName,
                  case let .functionType(predicateType) = sema.types.kind(of:
                      sema.types.makeNonNullable(signature.parameterTypes[0])
                  )
            else {
                return false
            }
            return predicateType.params.count == 1
        }
        guard let chosenCallee else { return nil }

        let receiverElementType = collectionFallbackElementType(
            receiverID: receiverID,
            sema: sema,
            interner: interner
        )
        let predicateType = sema.types.make(.functionType(FunctionType(
            params: [receiverElementType],
            returnType: sema.types.booleanType
        )))

        // Pair properties on a collection HOF lambda use the collection element
        // binding path. The selected MutableIterable extension is source-backed,
        // so remove the marker again after inference to keep its ordinary
        // function-value ABI at the call site.
        sema.bindings.markCollectionHOFLambdaExpr(args[0].expr)
        _ = driver.inferExpr(
            args[0].expr,
            ctx: ctx,
            locals: &locals,
            expectedType: predicateType
        )
        sema.bindings.bindCall(
            exprID,
            binding: CallBinding(
                chosenCallee: chosenCallee,
                substitutedTypeArguments: [receiverElementType],
                parameterMapping: [0: 0]
            )
        )
        sema.bindings.bindCallableTarget(exprID, target: .symbol(chosenCallee))
        sema.bindings.unmarkCollectionHOFLambdaExpr(args[0].expr)

        let resultType = sema.types.booleanType
        let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
        sema.bindings.bindExprType(exprID, type: finalType)
        return finalType
    }

    private func validateCollectionFallbackCallee(
        _ fallbackCallee: SymbolID,
        exprID: ExprID,
        calleeName: InternedString,
        safeCall: Bool,
        receiverID: ExprID,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        let diagnosticRange = ctx.ast.arena.exprRange(exprID) ?? ctx.ast.arena.exprRange(receiverID)

        if let diagnosticRange,
           let projectionDiagnostic = makeProjectionViolationDiagnostic(
            candidates: [fallbackCallee],
            receiverType: receiverType,
            calleeName: calleeName,
            range: diagnosticRange,
            sema: sema,
            interner: interner
        ) {
            ctx.sema.diagnostics.emit(projectionDiagnostic)
            let invalidType = safeCall ? sema.types.makeNullable(sema.types.errorType) : sema.types.errorType
            sema.bindings.bindExprType(exprID, type: invalidType)
            return invalidType
        }

        guard let signature = sema.symbols.functionSignature(for: fallbackCallee),
              signature.classTypeParameterCount > 0,
              let receiverClassType = resolveClassType(receiverType, sema: sema)
        else {
            return nil
        }

        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        var substitution: [TypeVarID: TypeID] = [:]
        let receiverTypeParamCount = min(
            signature.classTypeParameterCount,
            receiverClassType.args.count,
            signature.typeParameterSymbols.count
        )

        for index in 0 ..< receiverTypeParamCount {
            let concreteType: TypeID = switch receiverClassType.args[index] {
            case let .invariant(type), let .out(type), let .in(type):
                type
            case .star:
                sema.types.anyType
            }
            let typeParamSymbol = signature.typeParameterSymbols[index]
            if let typeVar = typeVarBySymbol[typeParamSymbol] {
                substitution[typeVar] = concreteType
            }
        }

        for index in 0 ..< receiverTypeParamCount {
            let typeParamSymbol = signature.typeParameterSymbols[index]
            guard let typeVar = typeVarBySymbol[typeParamSymbol],
                  let substitutedType = substitution[typeVar]
            else {
                continue
            }

            let signatureUpperBounds: [TypeID] = if index < signature.typeParameterUpperBoundsList.count {
                signature.typeParameterUpperBoundsList[index]
            } else {
                []
            }
            let symbolUpperBounds = sema.symbols.typeParameterUpperBounds(for: typeParamSymbol)
            let upperBounds = signatureUpperBounds + symbolUpperBounds.filter { bound in
                !signatureUpperBounds.contains(bound)
            }

            for bound in upperBounds {
                let substitutedBound = sema.types.substituteTypeParameters(
                    in: bound,
                    substitution: substitution,
                    typeVarBySymbol: typeVarBySymbol
                )
                if !sema.types.isSubtype(substitutedType, substitutedBound) {
                    if let diagnosticRange {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-BOUND",
                            "Type argument does not satisfy upper bound constraint.",
                            range: diagnosticRange
                        )
                    }
                    let invalidType = safeCall ? sema.types.makeNullable(sema.types.anyType) : sema.types.anyType
                    sema.bindings.bindExprType(exprID, type: invalidType)
                    return invalidType
                }
            }
        }

        return nil
    }

    private func buildCollectionFallbackParameterMapping(
        args: [CallArgument],
        fallbackCallee: SymbolID,
        sema: SemaModule
    ) -> [Int: Int] {
        // Build a parameter mapping so that user-provided arguments are correctly
        // assigned to the right parameter slots. Without this, normalizedCallArguments
        // treats all parameters with hasDefault=true as using their default values,
        // ignoring user-provided args entirely.
        guard !args.isEmpty else {
            return [:]
        }
        guard let signature = sema.symbols.functionSignature(for: fallbackCallee) else {
            return [:]
        }
        let paramCount = signature.parameterTypes.count
        var paramNameToIndex: [InternedString: Int] = [:]
        for (paramIndex, paramSymbol) in signature.valueParameterSymbols.enumerated() {
            if let paramSymbolInfo = sema.symbols.symbol(paramSymbol) {
                let paramName = paramSymbolInfo.name
                if paramName != .invalid {
                    paramNameToIndex[paramName] = paramIndex
                }
            }
        }
        var mapping: [Int: Int] = [:]
        var positionalParamIndex = 0
        for (argIndex, arg) in args.enumerated() {
            if let label = arg.label, let paramIndex = paramNameToIndex[label] {
                mapping[argIndex] = paramIndex
            } else {
                while positionalParamIndex < paramCount
                    && mapping.values.contains(positionalParamIndex)
                {
                    positionalParamIndex += 1
                }
                if positionalParamIndex < paramCount {
                    mapping[argIndex] = positionalParamIndex
                    positionalParamIndex += 1
                }
            }
        }
        // A trailing lambda (e.g. `windowed(3) { ... }`) always binds to the
        // callee's LAST parameter, skipping over any defaulted parameters in
        // between (`step`/`partialWindows`) -- it does not advance only one
        // slot past the last explicit positional argument. Without this fix,
        // the last arg lands on the next positional slot (`step`) instead of
        // `transform`, and the lambda silently vanishes: normalizedCallArguments
        // sees no argument mapped to the real last parameter and fills it from
        // its (nonexistent) default, while the lambda's value is discarded.
        if let lastArgIndex = args.indices.last,
           args[lastArgIndex].label == nil,
           paramCount > args.count,
           let lastParamType = signature.parameterTypes.last,
           case .functionType = sema.types.kind(of: sema.types.makeNonNullable(lastParamType))
        {
            mapping[lastArgIndex] = paramCount - 1
        }
        return mapping
    }

    func hasApplicableScopedZeroParameterExtension(
        callID: ExprID,
        named name: InternedString,
        receiverType: TypeID,
        safeCall: Bool,
        ctx: TypeInferenceContext
    ) -> Bool {
        let range: SourceRange
        switch ctx.ast.arena.expr(callID) {
        case let .memberCall(receiver, _, typeArgs, _, site),
             let .safeMemberCall(receiver, _, typeArgs, _, site):
            guard typeArgs.isEmpty, !ctx.ast.arena.isInfixCall(callID) else { return false }
            if case .superRef = ctx.ast.arena.expr(receiver) { return false }
            range = site
        default:
            return false
        }
        let sema = ctx.sema
        let candidates = ctx.filterByVisibility(ctx.scope.lookupMergingChain(name)).visible.filter { candidate in
            sema.symbols.isSourceBackedSymbol(candidate)
                && !sema.symbols.isSyntheticStubSymbol(candidate)
                && !ctx.isCandidateBlockedByDslMarker(candidate)
                && !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
                && isScopeExtensionCandidate(candidate, ctx: ctx)
        }
        func isOrdinaryZeroParameter(_ candidate: SymbolID) -> Bool {
            guard let symbol = ctx.cachedSymbol(candidate),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.isEmpty
            else { return false }
            if let source = symbol.declSite, driver.sourceManager?.origin(of: source.start.file) == .user {
                return true
            }
            return symbol.flags.contains(.importedLibrary)
                && !sema.symbols.isImportedStdlibSymbol(candidate)
                && sema.symbols.externalLinkName(for: candidate)?.isEmpty == false
        }
        guard candidates.contains(where: isOrdinaryZeroParameter) else { return false }
        let call = CallExpr(range: range, calleeName: name, args: [], explicitTypeArgs: [])
        let viable = Set(ctx.resolver.probeCall(
            candidates: candidates, call: call, expectedType: nil,
            implicitReceiverType: safeCall ? sema.types.makeNonNullable(receiverType) : receiverType, ctx: sema
        ).viableCandidates.map(\.symbol))
        let nearest = ctx.valueScopeLookup(name, matching: viable.contains).matches
        return !nearest.isEmpty && nearest.allSatisfy(isOrdinaryZeroParameter)
    }

    private func resolveCollectionFallbackCallee(
        memberName: InternedString,
        receiverID: ExprID,
        argExprs: [ExprID] = [],
        argLabels: [InternedString?] = [],
        argCount: Int,
        ctx: TypeInferenceContext,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        let knownNames = KnownCompilerNames(interner: interner)
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        let receiverClassifier = ReceiverClassifier(sema: sema, interner: interner)
        // MutableMap contributes both the delegated `getValue` accessor and
        // the read-only Map `getValue(key)` extension. Resolve the latter
        // before the collection fallback's owner walk can select the delegate
        // accessor by short name.
        if memberName == knownNames.getValue,
           argCount == 1,
           receiverClassifier.isMutableMapType(receiverType)
        {
            let mapGetValueFQName = knownNames.kotlinCollectionsPackage + [memberName]
            if let chosen = sema.symbols.lookupAll(fqName: mapGetValueFQName).first(where: { candidate in
                guard let symbol = sema.symbols.symbol(candidate),
                      symbol.kind == .function,
                      (!symbol.flags.contains(.synthetic) || sema.symbols.isSourceBackedSymbol(candidate)),
                      let signature = sema.symbols.functionSignature(for: candidate),
                      signature.parameterTypes.count == 1,
                      let receiver = signature.receiverType,
                      let receiverSymbol = driver.helpers.nominalSymbol(of: receiver, types: sema.types),
                      let receiverInfo = sema.symbols.symbol(receiverSymbol)
                else {
                    return false
                }
                return receiverInfo.fqName == knownNames.kotlinCollectionsMapFQName
            }) {
                return chosen
            }
        }
        if memberName == knownNames.putAll,
           argCount == 1,
           receiverClassifier.isMutableMapType(receiverType),
           let firstArgExpr = argExprs.first,
           let firstArgType = sema.bindings.exprTypes[firstArgExpr],
           !receiverClassifier.isMapLikeCollectionType(firstArgType)
        {
            let isArrayArgument = receiverClassifier.isArrayLikeReceiver(receiverID: firstArgExpr)
            let isSequenceArgument = receiverClassifier.isSequenceLikeType(firstArgType)
            if let chosen = sema.symbols.lookupAll(fqName: knownNames.kotlinCollectionsPackage + [memberName]).first(where: { candidate in
                   guard let symbol = sema.symbols.symbol(candidate),
                         symbol.kind == .function,
                         (!symbol.flags.contains(.synthetic) || sema.symbols.isSourceBackedSymbol(candidate)),
                         let signature = sema.symbols.functionSignature(for: candidate),
                         signature.parameterTypes.count == 1,
                         let receiver = signature.receiverType,
                         let receiverSymbol = driver.helpers.nominalSymbol(of: receiver, types: sema.types),
                         let receiverInfo = sema.symbols.symbol(receiverSymbol),
                         let parameterSymbol = driver.helpers.nominalSymbol(
                             of: signature.parameterTypes[0], types: sema.types
                         ),
                         let parameterInfo = sema.symbols.symbol(parameterSymbol)
                   else {
                       return false
                   }
                   guard receiverInfo.fqName == knownNames.kotlinCollectionsMutableMapFQName else {
                       return false
                   }
                   if isArrayArgument {
                       return parameterInfo.fqName == knownNames.kotlinArrayFQName
                   }
                   if isSequenceArgument {
                       return parameterInfo.fqName == knownNames.kotlinSequenceFQName
                   }
                   return parameterInfo.fqName == knownNames.kotlinCollectionsIterableFQName
               })
            {
                return chosen
            }
        }
        let roots = driver.helpers.allNominalSymbols(
            of: sema.types.makeNonNullable(receiverType),
            types: sema.types,
            symbols: sema.symbols
        )
        guard !roots.isEmpty else {
            return nil
        }
        var queue: [SymbolID] = roots
        var queueHead = 0
        var visited: Set<SymbolID> = []
        while queueHead < queue.count {
            let owner = queue[queueHead]
            queueHead += 1
            guard visited.insert(owner).inserted,
                  let ownerSymbol = sema.symbols.symbol(owner)
            else {
                continue
            }
            let memberFQName = ownerSymbol.fqName + [memberName]
            var allCandidates = sema.symbols.lookupAll(fqName: memberFQName).filter { candidate in
                guard let symbol = sema.symbols.symbol(candidate),
                      symbol.kind == .function,
                      sema.symbols.parentSymbol(for: candidate) == owner,
                      sema.symbols.functionSignature(for: candidate) != nil
                else {
                    return false
                }
                return true
            }
            for candidate in sema.symbols.lookupByShortName(memberName) {
                guard !allCandidates.contains(candidate),
                      let symbol = sema.symbols.symbol(candidate),
                      symbol.kind == .function,
                      sema.symbols.parentSymbol(for: candidate) == owner,
                      sema.symbols.functionSignature(for: candidate) != nil
                else {
                    continue
                }
                allCandidates.append(candidate)
            }
            // Named arguments can only bind to parameters a candidate actually
            // declares. Without this filter the arity-based matching below can
            // pick an overload that has none of the labels — e.g.
            // `joinToString(prefix = "<", postfix = ">")` matched the 2-param
            // `joinToString(separator, prefix)` source overload and bound the
            // `postfix` value to `separator`.
            let usedLabels = argLabels.compactMap { $0 }
            if !usedLabels.isEmpty {
                let labelMatches = allCandidates.filter { candidate in
                    guard let signature = sema.symbols.functionSignature(for: candidate) else {
                        return false
                    }
                    let parameterNames = Set(signature.valueParameterSymbols.compactMap { parameterSymbol in
                        sema.symbols.symbol(parameterSymbol)?.name
                    })
                    return usedLabels.allSatisfy { parameterNames.contains($0) }
                }
                if !labelMatches.isEmpty {
                    allCandidates = labelMatches
                }
            }
            // KSP-1001: List.slice has both IntRange and Iterable<Int>
            // overloads. The collection fallback is intentionally arity-based
            // for most legacy members, but selecting the first slice overload
            // would route a List<Int> argument to the IntRange declaration.
            if memberName == knownNames.slice,
               argCount == 1,
               let firstArgExpr = argExprs.first
            {
                let isIntRangeArgument: Bool = if let firstArgType = sema.bindings.exprTypes[firstArgExpr] {
                    if let (_, argumentSymbol) = resolveClassTypeSymbol(
                        sema.types.makeNonNullable(firstArgType), sema: sema
                    ) {
                        argumentSymbol.name == knownNames.intRange
                    } else {
                        sema.bindings.isRangeExpr(firstArgExpr) && firstArgType == sema.types.intType
                    }
                } else {
                    sema.bindings.isRangeExpr(firstArgExpr)
                }
                let targetParameterID = isIntRangeArgument ? knownNames.intRange : knownNames.iterable
                if let sliceMatch = allCandidates.first(where: { candidate in
                    guard let signature = sema.symbols.functionSignature(for: candidate),
                          signature.parameterTypes.count == 1,
                          let (_, parameterSymbol) = resolveClassTypeSymbol(
                              sema.types.makeNonNullable(signature.parameterTypes[0]), sema: sema
                          )
                    else {
                        return false
                    }
                    return parameterSymbol.name == targetParameterID
                }) {
                    return sliceMatch
                }
            }
            if memberName == knownNames.addAll,
               argCount == 1,
               let firstArgExpr = argExprs.first,
               receiverClassifier.isArrayLikeReceiver(receiverID: firstArgExpr),
               let arrayMatch = allCandidates.first(where: { candidate in
                   guard let signature = sema.symbols.functionSignature(for: candidate),
                         let parameterType = signature.parameterTypes.first
                   else {
                       return false
                   }
                   return receiverClassifier.isArrayLikeType(parameterType)
               })
            {
                return arrayMatch
            }
            if memberName == knownNames.addAll,
               argCount == 1,
               let firstArgExpr = argExprs.first,
               let firstArgType = sema.bindings.exprTypes[firstArgExpr],
               receiverClassifier.isSequenceLikeType(firstArgType),
               let sequenceMatch = allCandidates.first(where: { candidate in
                   guard let sig = sema.symbols.functionSignature(for: candidate),
                         sig.parameterTypes.count == 1,
                         let firstParamType = sig.parameterTypes.first
                   else {
                       return false
                   }
                   return receiverClassifier.isSequenceLikeType(firstParamType)
               })
            {
                return sequenceMatch
            }
            if memberName == knownNames.addAll,
               argCount == 1,
               let firstArgExpr = argExprs.first,
               receiverClassifier.isIterableLikeReceiver(receiverID: firstArgExpr),
               !receiverClassifier.isCollectionLikeType(sema.bindings.exprTypes[firstArgExpr] ?? sema.types.anyType),
               let iterableMatch = allCandidates.first(where: { candidate in
                   guard let signature = sema.symbols.functionSignature(for: candidate),
                         let parameterType = signature.parameterTypes.first
                   else {
                       return false
                   }
                   return receiverClassifier.isExactIterableType(parameterType)
               })
            {
                return iterableMatch
            }

        let lastArgIsFunctionLike: Bool = if let lastExpr = argExprs.last,
                                             let lastExprNode = ctx.ast.arena.expr(lastExpr) {
            lastExprNode.isLambdaOrCallableRef
        } else {
            false
        }
        func hasFunctionTypedLastParam(_ candidate: SymbolID) -> Bool {
            guard let sig = sema.symbols.functionSignature(for: candidate),
                  let lastParamType = sig.parameterTypes.last
            else {
                return false
            }
            switch sema.types.kind(of: sema.types.makeNonNullable(lastParamType)) {
            case .functionType:
                return true
            default:
                return false
            }
        }
        // A trailing lambda binds to the callee's LAST parameter regardless of how
        // many parameters before it are defaulted (Kotlin's trailing-lambda syntax
        // skips over defaulted middle parameters). Requiring an exact arg-count
        // match here made `windowed(3) { ... }` (2 provided args: size, transform)
        // fail to match the real 4-param `windowed(size, step = 1,
        // partialWindows = false, transform)` overload, falling through to the
        // "first candidate" arity fallback below -- which silently picked the
        // unrelated 3-param no-transform overload (declared first in
        // SequenceWindowChunk.kt) and dropped the transform lambda entirely.
        func canMatchViaTrailingLambda(_ candidate: SymbolID) -> Bool {
            guard let sig = sema.symbols.functionSignature(for: candidate),
                  argCount >= 1,
                  sig.parameterTypes.count >= argCount,
                  hasFunctionTypedLastParam(candidate)
            else {
                return false
            }
            let skippedIndices = (argCount - 1) ..< (sig.parameterTypes.count - 1)
            return skippedIndices.allSatisfy { index in
                sig.valueParameterHasDefaultValues.indices.contains(index)
                    && sig.valueParameterHasDefaultValues[index]
            }
        }
        // KUU-3862: the extrema selector family (maxOf/minOf/maxOfOrNull/
        // minOfOrNull) declares same-arity overloads that differ only in
        // the selector's return type — `(T) -> Double`, `(T) -> Float`,
        // and the generic `(T) -> R`. `Iterable.maxOfOrNull` registers the
        // Double overload first, so `xs.maxOfOrNull { it }` on an
        // `Iterable<Int>` bound it and the Int selector results were
        // unboxed as Double bits (`3.0E-323`). Rank the trailing-lambda
        // candidates by the selector's inferred return type before
        // falling back to registration order.
        if (memberName == knownNames.maxOfOrNull
            || memberName == knownNames.minOfOrNull
            || memberName == knownNames.maxOf
            || memberName == knownNames.minOf),
           argCount == 1,
           let selectorExpr = argExprs.last,
           isCollectionFallbackSelectorArgFunctionTyped(selectorExpr, ctx: ctx, sema: sema),
           let selectorMatch = preferCollectionFallbackSelectorReturnMatch(
               allCandidates,
               selectorExpr: selectorExpr,
               ctx: ctx,
               sema: sema
           )
        {
            return selectorMatch
        }
        if lastArgIsFunctionLike,
           let lambdaMatch = allCandidates.first(where: canMatchViaTrailingLambda) {
            return lambdaMatch
        }
        // When the call site has no trailing lambda, an overload whose last parameter
        // is a function type (e.g. a `joinToString(..., transform)` HOF overload) can
        // never be the intended target. Excluding those candidates here prevents the
        // arity-only matching below from misrouting a plain call — e.g.
        // `joinToString(prefix = "<", postfix = ">")` (2 args, no lambda) must resolve
        // to the 3-param `(separator, prefix, postfix)` overload, not to a same-arity
        // `(separator, transform)` HOF overload registered for a different call shape.
        let arityCandidates = lastArgIsFunctionLike
            ? allCandidates
            : allCandidates.filter { !hasFunctionTypedLastParam($0) }
        let arityMatched = arityCandidates.filter { candidate in
            sema.symbols.functionSignature(for: candidate)?.parameterTypes.count == argCount
        }
        let conformingArityMatched: [SymbolID] = if arityMatched.count > 1, !argExprs.isEmpty {
            arityMatched.filter { candidate in
                collectionFallbackCandidateAcceptsKnownArguments(
                    candidate,
                    argExprs: argExprs,
                    argLabels: argLabels,
                    sema: sema
                )
            }
        } else {
            arityMatched
        }
        let effectiveArityMatched = conformingArityMatched.isEmpty ? arityMatched : conformingArityMatched
        let selectionPool = effectiveArityMatched.isEmpty ? arityCandidates : effectiveArityMatched
        // KUU-3819: several same-arity stdlib overloads share the nominal
        // receiver owner and differ only in the receiver's element-type
        // argument (e.g. the bundled `Iterable<Double>`/`Iterable<Float>`/
        // `Iterable<T : Comparable<T>>` extrema overloads). Arity-first
        // selection bound `MutableCollection<Int>.maxOrNull()` to
        // `Iterable<Double>.maxOrNull`, whose body unboxes the Int elements
        // as Double and throws ClassCastException at runtime. Prefer the
        // overload whose receiver element matches the call site's element
        // type before falling back to registration order.
        if selectionPool.count > 1,
           let elementMatched = preferCollectionFallbackReceiverElementMatch(
               selectionPool,
               owner: owner,
               receiverType: receiverType,
               sema: sema
           )
        {
            return elementMatched
        }
        if let first = selectionPool.first {
            return first
        }
        queue.append(contentsOf: sema.symbols.directSupertypes(for: owner))
        }
        return nil
    }

    private func collectionFallbackOwnerElementType(
        of type: TypeID,
        owner: SymbolID,
        sema: SemaModule
    ) -> TypeID? {
        guard let (classType, _) = resolveClassTypeSymbol(
            sema.types.makeNonNullable(type),
            sema: sema
        ),
        let liftedArgs = sema.types.liftedNominalSupertypeArgs(
            from: classType.classSymbol,
            childArgs: classType.args,
            to: owner
        ),
        let firstArg = liftedArgs.first
        else {
            return nil
        }
        return switch firstArg {
        case let .invariant(inner), let .out(inner), let .in(inner): inner
        case .star: nil
        }
    }

    private func preferCollectionFallbackReceiverElementMatch(
        _ candidates: [SymbolID],
        owner: SymbolID,
        receiverType: TypeID,
        sema: SemaModule
    ) -> SymbolID? {
        guard let callSiteElement = collectionFallbackOwnerElementType(
            of: receiverType, owner: owner, sema: sema
        ) else {
            return nil
        }
        var genericMatch: SymbolID?
        for candidate in candidates {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType,
                  let element = collectionFallbackOwnerElementType(
                      of: declaredReceiver, owner: owner, sema: sema
                  )
            else {
                continue
            }
            if case .typeParam = sema.types.kind(of: sema.types.makeNonNullable(element)) {
                if genericMatch == nil {
                    genericMatch = candidate
                }
            } else if sema.types.makeNonNullable(element) == sema.types.makeNonNullable(callSiteElement) {
                return candidate
            }
        }
        return genericMatch
    }

    private func hasDeclaredExactMutableListElementAdd(
        receiverType: TypeID,
        sema: SemaModule,
        knownNames: KnownCompilerNames
    ) -> Bool {
        let ownerFQName = knownNames.kotlinCollectionsMutableListFQName
        guard let (_, owner) = resolveClassTypeSymbol(sema.types.makeNonNullable(receiverType), sema: sema),
              owner.fqName == ownerFQName
        else { return false }
        return sema.symbols.lookupAll(fqName: ownerFQName + [knownNames.add]).contains { candidate in
            sema.symbols.isSourceBackedSymbol(candidate)
                && sema.symbols.parentSymbol(for: candidate) == owner.id
                && sema.symbols.functionSignature(for: candidate)?.parameterTypes.count == 1
        }
    }

    private func isCollectionFallbackSelectorArgFunctionTyped(
        _ expr: ExprID,
        ctx: TypeInferenceContext,
        sema: SemaModule
    ) -> Bool {
        if let node = ctx.ast.arena.expr(expr), node.isLambdaOrCallableRef {
            return true
        }
        guard let argType = sema.bindings.exprTypes[expr] else {
            return false
        }
        if case .functionType = sema.types.kind(of: sema.types.makeNonNullable(argType)) {
            return true
        }
        return false
    }

    private func preferCollectionFallbackSelectorReturnMatch(
        _ candidates: [SymbolID],
        selectorExpr: ExprID,
        ctx: TypeInferenceContext,
        sema: SemaModule
    ) -> SymbolID? {
        let selectorReturnType = sema.types.makeNonNullable(
            inferredLambdaReturnType(argExpr: selectorExpr, ast: ctx.ast, sema: sema)
        )
        var genericMatch: SymbolID?
        for candidate in candidates {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let lastParamType = signature.parameterTypes.last,
                  case let .functionType(fnType) = sema.types.kind(
                      of: sema.types.makeNonNullable(lastParamType)
                  )
            else {
                continue
            }
            let candidateReturn = sema.types.makeNonNullable(fnType.returnType)
            if case .typeParam = sema.types.kind(of: candidateReturn) {
                if genericMatch == nil {
                    genericMatch = candidate
                }
                continue
            }
            if candidateReturn == selectorReturnType {
                return candidate
            }
        }
        return genericMatch
    }

    private func collectionFallbackCandidateAcceptsKnownArguments(
        _ candidate: SymbolID,
        argExprs: [ExprID],
        argLabels: [InternedString?],
        sema: SemaModule
    ) -> Bool {
        guard let signature = sema.symbols.functionSignature(for: candidate),
              signature.parameterTypes.count == argExprs.count
        else {
            return true
        }
        func typeContainsTypeParam(_ typeID: TypeID) -> Bool {
            switch sema.types.kind(of: typeID) {
            case .typeParam:
                return true
            case let .classType(classType):
                return classType.args.contains { arg in
                    switch arg {
                    case let .invariant(inner), let .out(inner), let .in(inner):
                        typeContainsTypeParam(inner)
                    case .star:
                        false
                    }
                }
            case let .functionType(fnType):
                return (fnType.receiver.map(typeContainsTypeParam) ?? false)
                    || fnType.params.contains(where: typeContainsTypeParam)
                    || typeContainsTypeParam(fnType.returnType)
                    || fnType.contextReceivers.contains(where: typeContainsTypeParam)
            case let .kClassType(kClass):
                return typeContainsTypeParam(kClass.argument)
            case let .intersection(parts):
                return parts.contains(where: typeContainsTypeParam)
            default:
                return false
            }
        }
        for (index, argExpr) in argExprs.enumerated() {
            guard let argType = sema.bindings.exprTypes[argExpr],
                  !typeContainsErrorType(argType, sema: sema)
            else {
                continue
            }
            let paramIndex: Int? = if index < argLabels.count, let label = argLabels[index] {
                signature.valueParameterSymbols.firstIndex { paramSym in
                    sema.symbols.symbol(paramSym)?.name == label
                }
            } else {
                index
            }
            guard let resolvedParamIndex = paramIndex,
                  resolvedParamIndex < signature.parameterTypes.count
            else {
                return false
            }
            let paramType = signature.parameterTypes[resolvedParamIndex]
            guard !typeContainsTypeParam(paramType) else {
                continue
            }
            if !sema.types.isSubtype(argType, paramType) {
                return false
            }
        }
        return true
    }
}
