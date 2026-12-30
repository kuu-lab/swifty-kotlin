// swiftlint:disable file_length

extension CallTypeChecker {
    func tryCollectionMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        explicitTypeArgs: [TypeID],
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
        if !isSuperReceiver,
           let range = ctx.ast.arena.exprRange(id),
           hasLexicalAggregateCallbackCandidate(
               named: calleeName, knownNames: knownNames, receiverType: receiverType, args: args,
               range: range, ctx: ctx, locals: locals
           ) {
            return nil
        }
        // A nominal Sequence has an ordinary requireNoNulls declaration.
        // Do not synthesize a narrowed Sequence when that declaration is absent
        // or inapplicable. Keep the separate synthetic-marker and Iterable
        // compatibility paths until their receiver representation is migrated.
        if calleeName == knownNames.requireNoNulls, receiverClassifier.isSequenceLikeType(receiverType) {
            return nil
        }
        // A nominal member with a value parameter is not a callback target.
        // When the callable argument has an ordinary extension candidate, let
        // overload resolution handle its scope, labels and expected type before
        // the legacy collection fallback can reinterpret it as a value.
        if !sema.bindings.isSuperCallExpr(id),
           args.count == 1,
           let arg = args.first,
           ctx.ast.arena.expr(arg.expr)?.isLambdaOrCallableRef == true
        {
            if calleeName == knownNames.removeAll || calleeName == knownNames.retainAll,
               let callRange = ctx.ast.arena.exprRange(id)
            {
                let hasExplicitTypeArgs = switch ctx.ast.arena.expr(id) {
                case let .memberCall(_, _, typeArgs, _, _), let .safeMemberCall(_, _, typeArgs, _, _):
                    !typeArgs.isEmpty
                default: false
                }
                if !hasExplicitTypeArgs {
                    let request = MemberCallInferenceRequest(
                        id: id, receiverID: receiverID, calleeName: calleeName,
                        args: args, range: callRange, ctx: ctx, expectedType: expectedType,
                        explicitTypeArgs: [], safeCall: safeCall
                    )
                    if hasOrdinaryMutableListPredicateExtension(request, receiverType: receiverType, locals: locals) {
                        return nil
                    }
                }
            }
            func hasCallbackSlot(_ candidate: SymbolID) -> Bool {
                guard let signature = sema.symbols.functionSignature(for: candidate),
                      signature.parameterTypes.count == 1,
                      let parameter = signature.parameterTypes.first,
                      case .functionType = sema.types.kind(of: sema.types.makeNonNullable(parameter))
                else { return false }
                return true
            }

            let isNamedJVMCallback = sema.requiresResolvedLibraryCalls && arg.label != nil
            let shadowsValueMember = driver.helpers.collectMemberFunctionCandidates(
                named: calleeName,
                receiverType: sema.types.makeNonNullable(receiverType),
                sema: sema,
                interner: interner
            ).contains { candidate in
                guard let signature = sema.symbols.functionSignature(for: candidate),
                      signature.parameterTypes.count == 1,
                      signature.returnType == sema.types.booleanType
                else { return false }
                return !hasCallbackSlot(candidate)
            }

            if isNamedJVMCallback || shadowsValueMember {
                let hasExplicitTypeArgs = switch ctx.ast.arena.expr(id) {
                case let .memberCall(_, _, typeArgs, _, _), let .safeMemberCall(_, _, typeArgs, _, _):
                    !typeArgs.isEmpty
                default: false
                }
                let lookupReceiver = safeCall ? sema.types.makeNonNullable(receiverType) : receiverType
                let request = !hasExplicitTypeArgs ? ctx.ast.arena.exprRange(id).map { range in
                    MemberCallInferenceRequest(
                        id: id, receiverID: receiverID, calleeName: calleeName,
                        args: args, range: range, ctx: ctx, expectedType: expectedType,
                        explicitTypeArgs: [], safeCall: safeCall
                    )
                } : nil
                // The same ordinary shape predicate must participate in the
                // lexical tier walk. A nearer incompatible callback must not
                // hide a real outer predicate from this recovery gate.
                func matchesCallbackShape(_ candidate: SymbolID, probe: MemberCallInferenceRequest?) -> Bool {
                    guard hasCallbackSlot(candidate) else { return false }
                    guard let probe else { return true }
                    return extensionCandidateMatchesCallShape(
                        candidate, request: probe, argumentTypes: [sema.types.anyType],
                        receiverType: lookupReceiver
                    )
                }
                func visibleCallbacks(matching shape: @escaping (SymbolID) -> Bool) -> [SymbolID] {
                    let candidates = collectExtensionCallCandidates(
                        named: calleeName,
                        memberLookupType: lookupReceiver,
                        isSuperCall: false,
                        supertypeSymbols: [],
                        ctx: ctx,
                        locals: locals,
                        sema: sema,
                        interner: interner,
                        callShapeMatches: shape
                    )
                    return ctx.filterByVisibility(candidates).visible.filter(shape)
                }
                let visible = visibleCallbacks { matchesCallbackShape($0, probe: request) }
                if visible.contains(where: { candidate in
                    if isNamedJVMCallback { return true }
                    // The Boolean requirement below describes the retained
                    // collection predicate, not ordinary lexical extensions.
                    // A real applicable user/project callback must retain its
                    // own signature and result through the ordinary resolver.
                    if request != nil,
                       let symbol = ctx.cachedSymbol(candidate),
                       sema.symbols.isSourceBackedSymbol(candidate),
                       !sema.symbols.isSyntheticStubSymbol(candidate),
                       !ctx.isCandidateBlockedByDslMarker(candidate),
                       !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
                    {
                        if let site = symbol.declSite,
                           driver.sourceManager?.origin(of: site.start.file) == .user
                        {
                            return true
                        }
                        if symbol.flags.contains(.importedLibrary),
                           !sema.symbols.isImportedStdlibSymbol(candidate),
                           sema.symbols.externalLinkName(for: candidate)?.isEmpty == false
                        {
                            return true
                        }
                    }
                    guard let signature = sema.symbols.functionSignature(for: candidate),
                          signature.returnType == sema.types.booleanType,
                          let parameter = signature.parameterTypes.first,
                          case let .functionType(callback) = sema.types.kind(of: sema.types.makeNonNullable(parameter))
                    else { return false }
                    return callback.returnType == sema.types.booleanType
                }) {
                    return nil
                }
                // If no actual callback call shape exists, a positional probe
                // can establish that a real declaration owns the malformed
                // named call. The original arguments are never modified or
                // bound here: ordinary resolution must diagnose the label.
                if visible.isEmpty, let request, arg.label != nil, !arg.isSpread {
                    let positionalProbe = MemberCallInferenceRequest(
                        id: request.id, receiverID: request.receiverID, calleeName: request.calleeName,
                        args: [CallArgument(isTrailingLambda: arg.isTrailingLambda, expr: arg.expr)],
                        range: request.range, ctx: request.ctx, expectedType: request.expectedType,
                        explicitTypeArgs: request.explicitTypeArgs, safeCall: request.safeCall
                    )
                    let declarationOwners = visibleCallbacks { candidate in
                        sema.symbols.isSourceBackedSymbol(candidate)
                            && !sema.symbols.isSyntheticStubSymbol(candidate)
                            && !ctx.isCandidateBlockedByDslMarker(candidate)
                            && !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
                            && matchesCallbackShape(candidate, probe: positionalProbe)
                    }
                    if !declarationOwners.isEmpty { return nil }
                }
            }
        }
        // A genuine collection-valued member remains authoritative for
        // Collection arguments. If the expression instead has a different
        // nominal argument shape and a scoped extension accepts that shape,
        // do not let the arity-only member fallback reinterpret it as a
        // Collection. The normal resolver still checks labels, receiver and
        // element projections, nullability and member/extension priority.
        if !sema.bindings.isSuperCallExpr(id),
           args.count == 1,
           let arg = args.first,
           !arg.isSpread,
           let collection = sema.symbols.lookupNominal(fqName: knownNames.kotlinCollectionsCollectionFQName),
           driver.helpers.allNominalSymbols(
               of: sema.types.makeNonNullable(receiverType), types: sema.types, symbols: sema.symbols
           ).contains(where: { sema.types.isNominalSubtypeSymbol($0, of: collection) }),
           ctx.ast.arena.expr(arg.expr)?.isLambdaOrCallableRef != true,
           driver.helpers.collectMemberFunctionCandidates(
                    named: calleeName,
                    receiverType: sema.types.makeNonNullable(receiverType),
                    sema: sema,
                    interner: interner
                ).contains(where: { candidate in
                    guard let signature = sema.symbols.functionSignature(for: candidate),
                          signature.parameterTypes.count == 1,
                          signature.returnType == sema.types.booleanType,
                          let parameter = signature.parameterTypes.first,
                          let parameterSymbol = driver.helpers.nominalSymbol(of: parameter, types: sema.types)
                    else { return false }
                    return sema.types.isNominalSubtypeSymbol(parameterSymbol, of: collection)
                })
        {
            // Do not infer a context-dependent generic factory without its
            // destination parameter type just to classify a legacy argument.
            // When ordinary declarations are available, let the regular
            // candidate-specific nested argument inference own that call.
            if ctx.builderInference == nil,
               hasUncontextualizedGenericFactoryArgument(arg.expr, ctx: ctx),
               let callRange = ctx.ast.arena.exprRange(id)
            {
                func isDeclaredCallShape(_ candidate: SymbolID) -> Bool {
                    sema.symbols.isSourceBackedSymbol(candidate)
                        && !sema.symbols.isSyntheticStubSymbol(candidate)
                        && !ctx.isCandidateBlockedByDslMarker(candidate)
                        && !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
                        && sema.symbols.functionSignature(for: candidate).map {
                            parameterMappingForCallArguments(args, in: $0, callRange: callRange, ctx: ctx) != nil
                        } == true
                }
                let ordinaryMembers = driver.helpers.collectMemberFunctionCandidates(
                    named: calleeName, receiverType: sema.types.makeNonNullable(receiverType),
                    sema: sema, interner: interner
                )
                let ordinaryExtensions = collectExtensionCallCandidates(
                    named: calleeName, memberLookupType: receiverType,
                    isSuperCall: false, supertypeSymbols: [], ctx: ctx, locals: locals,
                    sema: sema, interner: interner, callShapeMatches: isDeclaredCallShape
                )
                if ctx.filterByVisibility(ordinaryMembers + ordinaryExtensions).visible.contains(where: isDeclaredCallShape) {
                    return nil
                }
            }
            let inferredType = sema.bindings.exprTypes[arg.expr] ?? {
                var argumentCtx = ctx
                argumentCtx.callArgumentExprBeingInferred = arg.expr
                return driver.inferExpr(arg.expr, ctx: argumentCtx, locals: &locals)
            }()
            let argumentType = sourceLevelRangeArgumentType(arg.expr, inferredType: inferredType, ctx: ctx)
            let argumentSymbols = driver.helpers.allNominalSymbols(
                of: sema.types.makeNonNullable(argumentType), types: sema.types, symbols: sema.symbols
            )
            let collidesWithCollectionMember = !argumentSymbols.isEmpty
                && !argumentSymbols.contains { sema.types.isNominalSubtypeSymbol($0, of: collection) }
            if collidesWithCollectionMember {
                func acceptsNominalArgument(_ candidate: SymbolID) -> Bool {
                    guard let signature = sema.symbols.functionSignature(for: candidate),
                          signature.parameterTypes.count == 1,
                          signature.returnType == sema.types.booleanType,
                          let parameter = signature.parameterTypes.first,
                          let parameterSymbol = driver.helpers.nominalSymbol(of: parameter, types: sema.types)
                    else { return false }
                    return argumentSymbols.contains { actual in
                        sema.types.isNominalSubtypeSymbol(actual, of: parameterSymbol)
                    }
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
                    callShapeMatches: acceptsNominalArgument
                )
                let (visible, _) = ctx.filterByVisibility(candidates)
                if visible.contains(where: acceptsNominalArgument) { return nil }
            }
        }
        // The ordinary shuffled declarations describe both the nominal
        // Random parameter and extension scope. Only keep the erased fallback
        // when no receiver-matching, visible declaration can model the call.
        if calleeName == knownNames.shuffled, !sema.bindings.isSuperCallExpr(id) {
            let candidates = collectExtensionCallCandidates(
                named: calleeName,
                memberLookupType: receiverType,
                isSuperCall: false,
                supertypeSymbols: [],
                ctx: ctx,
                locals: locals,
                sema: sema,
                interner: interner
            )
            if ctx.filterByVisibility(candidates).visible.contains(where: {
                sema.symbols.isSourceBackedSymbol($0)
                    && !isHiddenByDeprecationOrVersionAnnotation($0, symbols: sema.symbols)
            }) {
                return nil
            }
        }
        // Once a Sequence callback has entered ordinary overload resolution
        // (for example because of a visible same-name user extension), it
        // needs the declaration's S/T context before this late recovery can
        // synthesize an erased accumulator.
        if requiresDeclaredReductionValue(
            id, named: calleeName, args: args, receiverType: receiverType, ctx: ctx,
            allowsImplicitSequenceCallback: true
        ) {
            return nil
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
        if requiresDeclaredSequenceIndexedFoldValue(named: calleeName, args: args, receiverType: receiverType, ctx: ctx) {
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
        if requiresDeclaredCollectionCallbackShape(
            id,
            named: calleeName, args: args, receiverType: receiverType, ctx: ctx
        ) {
            return nil
        }
        let receiverClassification = receiverClassifier.classify(receiverID: receiverID)
        if prefersDeclaredSort(
            named: calleeName, receiverID: receiverID, receiverType: receiverType,
            ctx: ctx, locals: locals
        ) {
            return nil
        }
        let isArrayReceiver = receiverClassification.isArrayReceiver
        let isIterableTransformCall: Bool = {
            guard (memberName == "windowed" && (2...4).contains(args.count))
                    || (memberName == "chunked" && args.count == 2),
                  receiverClassification.isIterableReceiver,
                  let lastArgExpr = args.last?.expr,
                  let lastArgExprNode = ctx.ast.arena.expr(lastArgExpr)
            else {
                return false
            }
            return lastArgExprNode.isLambdaOrCallableRef
        }()
        let isReceiverOnlyNarrowingFallback = calleeName == knownNames.requireNoNulls && args.isEmpty
        let isCollectionReceiver = receiverClassification.isCollectionReceiver
        let isSequenceReceiver = receiverClassification.isSequenceReceiver
        if calleeName == knownNames.toCollection,
           hasBundledToCollectionDeclaration(isSequenceReceiver: isSequenceReceiver, ctx: ctx) {
            return nil
        }
        let admitIterableReceiver = admitNominalIterableReceiver
            && receiverClassification.isIterableReceiver
        guard !isClassNameReceiver,
              isCollectionReceiver
                || isSequenceReceiver
                // Array factories intentionally stay out of the generic
                // collection-expression marker so List-only extensions do not
                // receive an Array runtime representation. Keep the safe
                // conversion members available from their static Array type.
                || (isArrayReceiver && calleeName == knownNames.asSequence)
                || admitIterableReceiver
                || isIterableTransformCall
                || (isReceiverOnlyNarrowingFallback && receiverClassification.isIterableReceiver)
        else {
            return nil
        }

        let isIterableReceiver = receiverClassification.isIterableReceiver
        let isMapReceiver = receiverClassification.isMapReceiver
        let isSetReceiver = receiverClassification.isSetReceiver
        let isMutableCollectionReceiverFlag = receiverClassification.isMutableCollectionReceiver
        let isMutableListReceiver = receiverClassification.isMutableListReceiver
        let isMutableSetReceiver = receiverClassification.isMutableSetReceiver
        let isListReceiver = receiverClassification.isListReceiver
        // A zero-argument catalog entry describes the bootstrap lowering, not an
        // unconstrained overload. Leave declared overloads (including reports
        // of unsatisfied receiver bounds) to the ordinary resolver.
        if args.isEmpty,
           ctx.builderInference == nil,
           isSequenceReceiver,
           stdlibSurfaceSpecForCollectionFallback(
               memberName: calleeName, argCount: 0, ownerKinds: [.sequence], interner: interner
           ) != nil
        {
            let lookupReceiver = safeCall ? sema.types.makeNonNullable(receiverType) : receiverType
            let candidates = collectExtensionCallCandidates(
                named: calleeName,
                memberLookupType: lookupReceiver,
                isSuperCall: false,
                supertypeSymbols: [],
                ctx: ctx,
                locals: locals,
                sema: sema,
                interner: interner
            )
            let (visibleCandidates, _) = ctx.filterByVisibility(candidates)
            if visibleCandidates.contains(where: { candidate in
                guard !sema.symbols.isSyntheticStubSymbol(candidate),
                      sema.symbols.functionSignature(for: candidate)?.parameterTypes.isEmpty == true
                else { return false }
                if sema.symbols.isImportedStdlibSymbol(candidate) {
                    return true
                }
                guard let file = sema.symbols.symbol(candidate)?.declSite?.start.file else {
                    return false
                }
                return driver.sourceManager?.origin(of: file)?.isBundledStdlib == true
            }) {
                return nil
            }
        }
        // Only the List and Array bootstrap paths have callable runtime
        // implementations. Keep the separately migrated Map path intact.
        if calleeName == knownNames.asSequence, !isListReceiver, !isArrayReceiver, !isMapReceiver {
            return nil
        }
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
        // This remaining classification is a collection/array/sequence
        // value route. Contextual callables have no such carrier; ordinary
        // overload resolution owns their applicability (including a
        // declared extension's incompatible input annotation or arity).
        if let addAllFirstArgumentExpr,
           ctx.ast.arena.expr(addAllFirstArgumentExpr)?.isLambdaOrCallableRef == true
        {
            return nil
        }
        if let addAllFirstArgumentExpr,
           sema.bindings.exprTypes[addAllFirstArgumentExpr] == nil
        {
            var argumentCtx = ctx
            argumentCtx.callArgumentExprBeingInferred = addAllFirstArgumentExpr
            _ = driver.inferExpr(addAllFirstArgumentExpr, ctx: argumentCtx, locals: &locals)
        }
        // Use the argument's static type, not a synthetic Sequence expression marker.
        let isBridgeableAddAllArgument: Bool = if let argument = addAllFirstArgumentExpr,
                                                  let firstArgType = sema.bindings.exprTypes[argument] {
            receiverClassifier.isArrayLikeType(firstArgType)
                || receiverClassifier.isSequenceLikeType(firstArgType)
                || (receiverClassifier.isIterableLikeType(firstArgType)
                    && !receiverClassifier.isCollectionLikeType(firstArgType))
        } else {
            false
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
            isNominalIterableReceiver: receiverClassifier.isIterableLikeType(receiverType),
            isListReceiver: isListReceiver,
            isSequenceReceiver: isSequenceReceiver,
            isMapReceiver: isMapReceiver,
            isSetReceiver: isSetReceiver,
            isMutableCollectionReceiver: isMutableCollectionReceiverFlag,
            isMutableListReceiver: isMutableListReceiver,
            isMutableSetReceiver: isMutableSetReceiver,
            isBridgeableAddAllArgument: isBridgeableAddAllArgument,
            interner: interner
        ) && isValidCollectionFallbackArity(
            calleeName,
            argCount: args.count,
            isMapReceiver: isMapReceiver,
            isSetReceiver: isSetReceiver,
            isSequenceReceiver: isSequenceReceiver,
            isListReceiver: isListReceiver,
            isMutableCollectionReceiver: isMutableCollectionReceiverFlag,
            isMutableSetReceiver: isMutableSetReceiver,
            isMutableListReceiver: isMutableListReceiver,
            isBridgeableAddAllArgument: isBridgeableAddAllArgument,
            interner: interner
        )
        guard isSupportedLegacyCollectionFallback else {
            return nil
        }

        let bootstrapWindowChunkShape = BootstrapListWindowChunkArguments.Shape(name: calleeName, knownNames: knownNames)
        if hasApplicableScopedCollectionExtension(
            callID: id, named: calleeName, args: args, receiverType: receiverType,
            safeCall: safeCall, ctx: ctx, locals: locals,
            resolvedExplicitTypeArgs: explicitTypeArgs,
            includesBundledDeclarations: isReceiverOnlyNarrowingFallback
                || bootstrapWindowChunkShape != nil
                || calleeName == knownNames.addAll,
            allowsTypedFunctionArguments: bootstrapWindowChunkShape != nil,
            preinferredArgumentExpr: addAllFirstArgumentExpr
        ) {
            // The applicable declaration must go through ordinary resolution;
            // in particular, the declared addAll Array/Sequence/Iterable
            // overloads own their receiver and value parameter constraints.
            return nil
        }

        // The retained zero-argument Sequence extrema require T : Comparable<T>.
        // Use the actual nominal element argument, not the fallback's erased
        // element reconstruction. Applicable ordinary extensions have already
        // been given priority above.
        if args.isEmpty, isSequenceReceiver,
           memberName == "max" || calleeName == knownNames.min
               || calleeName == knownNames.maxOrNull || calleeName == knownNames.minOrNull,
           let (sequence, owner) = resolveClassTypeSymbol(receiverType, sema: sema),
           owner.fqName == knownNames.kotlinSequenceFQName,
           sequence.args.count == 1,
           let comparable = sema.types.comparableInterfaceSymbol
        {
            switch sequence.args[0] {
            case let .invariant(element), let .out(element):
                let bound = sema.types.make(.classType(ClassType(
                    classSymbol: comparable, args: [.invariant(element)], nullability: .nonNull
                )))
                if !typeContainsErrorType(element, sema: sema),
                   !sema.types.isSubtype(element, bound)
                {
                    return nil
                }
            case .in, .star:
                break
            }
        }

        // Retained Sequence.indexOf has a single ordinary element parameter.
        // Ignore its type here: OnlyInputTypes inference belongs to the real
        // declaration. Do not silently erase an unknown label or spread.
        if isSequenceReceiver, calleeName == knownNames.indexOf,
           args.count == 1, let argument = args.first,
           argument.label != nil || argument.isSpread
        {
            guard let callRange = ctx.ast.arena.exprRange(id),
                  case .success = OverloadResolver.mapArgumentShape(
                      names: [interner.intern("element")], hasDefaults: [false], isVararg: [false],
                      isCallableParameter: { _ in false },
                      callArgs: [CallArg.source(
                          argument, type: sema.bindings.exprType(for: argument.expr) ?? sema.types.anyType,
                          callRange: callRange, ast: ctx.ast
                      )],
                      isCallableArgument: { _ in false }
                  )
            else { return nil }
        }

        let receiverElementType = collectionFallbackElementType(receiverID: receiverID, sema: sema, interner: interner)

        if calleeName == knownNames.toCollection,
           retainedToCollectionDestinationType(
               callID: id, args: args, elementType: receiverElementType, expectedType: expectedType,
               preinferredDestination: args.first.flatMap { sema.bindings.exprType(for: $0.expr) },
               knownNames: knownNames, ctx: ctx, locals: &locals
           ) == nil
        {
            return nil
        }

        if let bootstrapWindowChunkShape, isListReceiver, !isSequenceReceiver,
           !isSuperReceiver,
           let options = driver.compilationContext?.options,
           !options.includeStdlib, options.stdlibLibraryPath == nil, !options.emit.isJVM
        {
            if ctx.builderInference == nil,
               args.contains(where: { ctx.ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true }),
               let range = ctx.ast.arena.exprRange(id)
            {
                let request = MemberCallInferenceRequest(
                    id: id, receiverID: receiverID, calleeName: calleeName,
                    args: args, range: range, ctx: ctx, expectedType: expectedType,
                    explicitTypeArgs: [], safeCall: safeCall
                )
                if hasOrdinaryContextualWindowChunkExtension(request, receiverType: receiverType, locals: locals) {
                    return nil
                }
            }
            return bindBootstrapListWindowChunk(
                id, shape: bootstrapWindowChunkShape, args: args, receiverElementType: receiverElementType, safeCall: safeCall,
                ctx: ctx, locals: &locals
            )
        }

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

        // KUU-4435: shuffled(random:) binds synthetically below without
        // consulting its real `Random` parameter signature; decline arguments
        // that provably cannot conform so regular overload resolution
        // reports the mismatch like kotlinc instead of letting an Int reach
        // the runtime bridge and crash on vtable dispatch.
        if calleeName == knownNames.shuffled,
           !collectionFallbackShuffledArgumentIsAdmissible(
               callID: id, args: args,
               ctx: ctx,
               locals: &locals
           ) {
            return nil
        }

        if isSequenceReceiver, calleeName == knownNames.elementAtOrElse,
           !collectionFallbackSequenceElementAtOrElseArgumentsAreAdmissible(
               callID: id, args: args, expectedType: expectedType, ctx: ctx, locals: &locals
           ) {
            return nil
        }

        if let expectation = collectionFallbackLambdaExpectation(
            memberName: calleeName,
            argCount: args.count,
            receiverElementType: receiverElementType,
            isMapReceiver: isMapReceiver,
            isSetReceiver: isSetReceiver,
            args: args,
            ctx: ctx,
            interner: interner,
            sema: sema
        ),
            args.indices.contains(expectation.argumentIndex)
        {
            // The remaining Sequence catalog predicate rows already state
            // their expected receiver-element -> Boolean contract. Use the
            // ordinary argument mapper for its single declared predicate slot
            // and the ordinary function witness for typed values.
            let isCatalogPredicate = isSequenceReceiver && args.count == 1
                && stdlibSurfaceSpecForCollectionFallback(
                    memberName: calleeName, argCount: args.count, ownerKinds: [.sequence], interner: interner
                )?.lambdaExpectation == .receiverElement(argumentIndex: 0, returnStrategy: .boolean)
            if isCatalogPredicate, let argument = args.first, argument.label != nil || argument.isSpread {
                guard let callRange = ctx.ast.arena.exprRange(id),
                      case .success = OverloadResolver.mapArgumentShape(
                          names: [interner.intern("predicate")], hasDefaults: [false], isVararg: [false],
                          isCallableParameter: { _ in true },
                          callArgs: [CallArg.source(
                              argument, type: sema.bindings.exprType(for: argument.expr) ?? sema.types.anyType,
                              callRange: callRange, ast: ctx.ast
                          )], isCallableArgument: { _ in false }
                      )
                else { return nil }
            }
            let lambdaArgExpr = args[expectation.argumentIndex].expr
            let isContextual = ctx.ast.arena.expr(lambdaArgExpr)?.isLambdaOrCallableRef == true
            if let lambdaExpr = ctx.ast.arena.expr(lambdaArgExpr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(lambdaArgExpr)
            }
            let inferredCallback = driver.inferExpr(
                lambdaArgExpr,
                ctx: ctx,
                locals: &locals,
                expectedType: expectation.expectedType
            )
            if isCatalogPredicate, !isContextual,
               inferredCallback != sema.types.nothingType, inferredCallback != sema.types.errorType,
               sema.types.functionTypeWitness(from: inferredCallback, compatibleWith: expectation.expectedType) == nil
            {
                return nil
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

        if isCollectionReturningMember(
            calleeName,
            interner: interner
        ) {
            sema.bindings.markCollectionExpr(id)
        }

        if let fallbackCallee = resolveCollectionFallbackCallee(
            memberName: calleeName,
            receiverID: receiverID,
            args: args,
            ctx: ctx,
            sema: sema,
            interner: interner
        ) {
            let declaredBulkMapping: [Int: Int]?
            // The value-collection bulk overloads share the declared
            // elements parameter contract. Predicate syntax has its own
            // existing contextual resolution path.
            let isValueRemoval = (calleeName == knownNames.removeAll || calleeName == knownNames.retainAll)
                && args.count == 1
                && ctx.ast.arena.expr(args[0].expr)?.isLambdaOrCallableRef != true
            if calleeName == knownNames.addAll || calleeName == knownNames.containsAll || isValueRemoval {
                guard let signature = sema.symbols.functionSignature(for: fallbackCallee),
                      let range = ctx.ast.arena.exprRange(id),
                      let mapping = parameterMappingForCallArguments(args, in: signature, callRange: range, ctx: ctx)
                else { return nil }
                declaredBulkMapping = mapping
            } else {
                declaredBulkMapping = nil
            }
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
            let parameterMapping = declaredBulkMapping ?? buildCollectionFallbackParameterMapping(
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
        } else if isListReceiver,
                  calleeName == knownNames.indexOf || calleeName == knownNames.lastIndexOf
        {
            // List search has ordinary member/extension declarations, not
            // an unbound bootstrap ABI. Iterable and Sequence still have
            // their distinct compatibility helpers.
            return nil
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
            // MutableList/MutableSet). This fallback binds ahead of the normal overload
            // resolver for these well-known members (see the `!hasSourceBackedCandidate`
            // short-circuit in CallTypeChecker+MemberCallInferenceRegularResolution.swift),
            // so it must report the mutable-aware type itself.
            isMutableReceiver: isMutableCollectionReceiverFlag || isMutableListReceiver || isMutableSetReceiver,
            args: args,
            ctx: ctx,
            sema: sema,
            interner: interner
        )
        if isSequenceReceiver,
           isCollectionReturningMember(calleeName, interner: interner),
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

    /// Contextual callback bodies belong to ordinary visible declarations.
    /// Only a receiver- and call-shape match can displace a bare bridge.
    private func hasOrdinaryContextualWindowChunkExtension(
        _ request: MemberCallInferenceRequest, receiverType: TypeID, locals: LocalBindings
    ) -> Bool {
        let lookupReceiver = request.safeCall ? request.types.makeNonNullable(receiverType) : receiverType
        let argumentTypes = request.args.map { argument -> TypeID in
            if let type = request.bindings.exprType(for: argument.expr) { return type }
            switch request.ast.arena.expr(argument.expr) {
            case .intLiteral: return request.types.intType
            case .longLiteral: return request.types.longType
            case .stringLiteral: return request.types.stringType
            case .boolLiteral: return request.types.booleanType
            case .charLiteral: return request.types.charType
            default: return request.types.anyType
            }
        }
        func matches(_ candidate: SymbolID) -> Bool {
            request.symbols.isSourceBackedSymbol(candidate)
                && !request.symbols.isSyntheticStubSymbol(candidate)
                && !request.ctx.isCandidateBlockedByDslMarker(candidate)
                && !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: request.symbols)
                && extensionCandidateMatchesCallShape(
                    candidate, request: request, argumentTypes: argumentTypes, receiverType: lookupReceiver
                )
        }
        let candidates = collectExtensionCallCandidates(
            named: request.calleeName, memberLookupType: lookupReceiver,
            isSuperCall: false, supertypeSymbols: [], ctx: request.ctx, locals: locals,
            sema: request.sema, interner: request.interner, callShapeMatches: matches
        )
        return request.ctx.filterByVisibility(candidates).visible.contains(where: matches)
    }

    private func bindBootstrapListWindowChunk(
        _ id: ExprID, shape: BootstrapListWindowChunkArguments.Shape, args: [CallArgument], receiverElementType: TypeID, safeCall: Bool,
        ctx: TypeInferenceContext, locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let names = KnownCompilerNames(interner: ctx.interner)
        let range: SourceRange
        switch ctx.ast.arena.expr(id) {
        case let .memberCall(_, _, explicitTypes, _, site),
             let .safeMemberCall(_, _, explicitTypes, _, site):
            guard explicitTypes.isEmpty else { return nil }
            range = site
        default:
            return nil
        }
        guard ctx.builderInference == nil,
              let plan = BootstrapListWindowChunkArguments.resolve(
                  shape: shape, args: args, callRange: range, ast: ctx.ast, sema: sema, interner: ctx.interner
              ),
              let list = sema.symbols.lookupNominal(fqName: names.kotlinCollectionsListFQName)
        else { return nil }
        let windowType = sema.types.make(.classType(ClassType(
            classSymbol: list, args: [.invariant(receiverElementType)], nullability: .nonNull
        )))
        let callbackType = sema.types.make(.functionType(FunctionType(
            params: [windowType], returnType: sema.types.nullableAnyType
        )))
        var element = windowType
        // Evaluate/infer each source operand once; the ordinary mapping says
        // which slot owns it, including reordered labels and omitted defaults.
        for (index, argument) in args.enumerated() {
            guard let parameter = plan.argumentByParameter.first(where: { $0.value == index })?.key
            else { return nil }
            let expected = parameter == shape.transformParameter ? callbackType
                : parameter == shape.booleanParameter ? sema.types.booleanType : sema.types.intType
            if parameter == shape.transformParameter, ctx.ast.arena.expr(argument.expr)?.isLambdaOrCallableRef == true {
                sema.bindings.markCollectionHOFLambdaExpr(argument.expr)
            }
            let inferred = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals, expectedType: expected)
            if parameter == shape.transformParameter {
                guard let witness = sema.types.functionTypeWitness(from: inferred, compatibleWith: expected),
                      case let .functionType(function) = sema.types.kind(of: witness)
                else { return nil }
                if case let .lambdaLiteral(_, body, _, _) = ctx.ast.arena.expr(argument.expr),
                   let bodyType = sema.bindings.exprType(for: body)
                {
                    element = bodyType
                } else {
                    element = function.returnType
                }
            } else {
                guard sema.types.isSubtype(inferred, expected)
                    || (parameter != shape.booleanParameter && integerLiteralFitsParameter(argument.expr, parameterType: expected, ctx: ctx))
                else { return nil }
            }
        }
        sema.bindings.markCollectionExpr(id)
        let result = makeSyntheticListType(
            symbols: sema.symbols, types: sema.types, interner: ctx.interner, elementType: element
        )
        let final = safeCall ? sema.types.makeNullable(result) : result
        sema.bindings.bindExprType(id, type: final)
        return final
    }

    /// Recognize an unresolved zero-argument generic call whose return
    /// depends on its own type parameter. It cannot supply a concrete argument
    /// type before the ordinary resolver provides context. This is an
    /// eligibility check, not a second inference or overload selection.
    private func hasUncontextualizedGenericFactoryArgument(
        _ expression: ExprID,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        guard case let .call(callee, typeArgs, args, range) = ctx.ast.arena.expr(expression),
              typeArgs.isEmpty, args.isEmpty,
              case let .nameRef(name, _) = ctx.ast.arena.expr(callee)
        else { return false }
        // Regular member inference may already have attempted a provisional
        // uncontextualized argument. Only retry that case when there is a
        // diagnostic within the nested call, the same evidence used by
        // candidateSpecificNestedCallArgumentTypes.
        if sema.bindings.exprTypes[expression] != nil,
           !sema.diagnostics.diagnostics.contains(where: { diagnostic in
               diagnostic.severity == .error
                   && diagnostic.primaryRange.map(range.contains) == true
           }) {
            return false
        }
        let candidates = ctx.filterByVisibility(ctx.cachedScopeLookup(name)).visible.filter { candidate in
            guard sema.symbols.symbol(candidate)?.kind == .function,
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                  let signature = sema.symbols.functionSignature(for: candidate)
            else { return false }
            return parameterMappingForCallArguments(args, in: signature, callRange: range, ctx: ctx) != nil
        }
        guard candidates.count == 1, let candidate = candidates.first,
              let signature = sema.symbols.functionSignature(for: candidate)
        else { return false }
        return ctx.resolver.containsTypeVariable(
            signature.returnType,
            typeVarBySymbol: sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols),
            typeSystem: sema.types
        )
    }

    func hasApplicableScopedCollectionExtension(
        callID: ExprID,
        named name: InternedString,
        args: [CallArgument],
        receiverType: TypeID,
        safeCall: Bool,
        ctx: TypeInferenceContext,
        locals: LocalBindings,
        resolvedExplicitTypeArgs: [TypeID] = [],
        requiresUpperBoundReceiver: Bool = false,
        includesBundledDeclarations: Bool = false,
        allowsTypedFunctionArguments: Bool = false,
        preinferredArgumentExpr: ExprID? = nil
    ) -> Bool {
        let range: SourceRange
        switch ctx.ast.arena.expr(callID) {
        case let .memberCall(receiver, _, typeArgs, _, site),
             let .safeMemberCall(receiver, _, typeArgs, _, site):
            guard !ctx.ast.arena.isInfixCall(callID) else { return false }
            if !typeArgs.isEmpty {
                // The request has already resolved these explicit arguments.
                // A receiver-only call needs no contextual argument inference;
                // the ordinary probe can validate its exact generic list.
                guard args.isEmpty, ctx.builderInference == nil,
                      resolvedExplicitTypeArgs.count == typeArgs.count,
                      resolvedExplicitTypeArgs.allSatisfy({
                          $0 != TypeID.invalid && !typeContainsErrorType($0, sema: ctx.sema)
                      })
                else { return false }
            } else if !resolvedExplicitTypeArgs.isEmpty {
                return false
            }
            if case .superRef = ctx.ast.arena.expr(receiver) { return false }
            range = site
        default:
            return false
        }
        let sema = ctx.sema
        // Let the resolver map named arguments, defaults and varargs, but
        // do not infer new argument types to decide whether to skip recovery.
        var inputs: [CallArg] = []
        if !args.isEmpty {
            guard ctx.builderInference == nil else { return false }
            let thisName = KnownCompilerNames(interner: ctx.interner).thisName
            for arg in args {
                guard !arg.isSpread, !arg.isTrailingLambda else { return false }
                let argumentType: TypeID
                switch ctx.ast.arena.expr(arg.expr) {
                case .stringLiteral:
                    argumentType = sema.types.stringType
                case .boolLiteral:
                    argumentType = sema.types.booleanType
                case .charLiteral:
                    argumentType = sema.types.charType
                case let .nameRef(argumentName, _):
                    guard argumentName != thisName,
                          let local = locals[argumentName], local.isInitialized, !local.isMutable,
                          !locals.delegatedLocalSymbols.contains(local.symbol),
                          let symbol = ctx.cachedSymbol(local.symbol),
                          symbol.kind == .local || symbol.kind == .valueParameter,
                          !typeContainsErrorType(local.type, sema: sema),
                          !ctx.resolver.containsTypeVariable(
                              local.type, typeVarBySymbol: [:], typeSystem: sema.types
                          )
                    else { return false }
                    if !allowsTypedFunctionArguments,
                       case .functionType = sema.types.kind(of: sema.types.makeNonNullable(local.type))
                    {
                        return false
                    }
                    argumentType = local.type
                default:
                    // Only the caller's already inferred concrete argument may
                    // enter this non-mutating applicability probe. Do not infer
                    // an arbitrary expression here or guess contextual types.
                    guard arg.expr == preinferredArgumentExpr,
                          let bound = sema.bindings.exprTypes[arg.expr],
                          bound != sema.types.anyType, bound != sema.types.nullableAnyType,
                          !typeContainsErrorType(bound, sema: sema),
                          !typeMentionsTypeParameter(bound, sema: sema)
                    else { return false }
                    if !allowsTypedFunctionArguments,
                       case .functionType = sema.types.kind(of: sema.types.makeNonNullable(bound))
                    {
                        return false
                    }
                    argumentType = bound
                }
                inputs.append(CallArg.source(arg, type: argumentType, callRange: range, ast: ctx.ast))
            }
        }
        let candidates = ctx.filterByVisibility(ctx.scope.lookupMergingChain(name)).visible.filter { candidate in
            sema.symbols.isSourceBackedSymbol(candidate)
                && !sema.symbols.isSyntheticStubSymbol(candidate)
                && !ctx.isCandidateBlockedByDslMarker(candidate)
                && !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
                && isScopeExtensionCandidate(candidate, ctx: ctx)
        }
        // The catalog can classify a bounded receiver from its upper bound,
        // but it cannot apply the chosen declaration's generic constraints.
        // Leave applicable receiver-only calls on such receivers to the resolver.
        let prefersDeclaredReceiverOnlyCall = if case .typeParam = sema.types.kind(of: receiverType) {
            args.isEmpty
        } else {
            false
        }
        let acceptsBundledDeclarations = includesBundledDeclarations || prefersDeclaredReceiverOnlyCall
        func isOrdinaryDeclaration(_ candidate: SymbolID) -> Bool {
            guard let symbol = ctx.cachedSymbol(candidate) else { return false }
            if let source = symbol.declSite {
                let origin = driver.sourceManager?.origin(of: source.start.file)
                if origin == .user || (acceptsBundledDeclarations && origin?.isBundledStdlib == true) {
                    return true
                }
            }
            return symbol.flags.contains(.importedLibrary)
                && (!sema.symbols.isImportedStdlibSymbol(candidate) || acceptsBundledDeclarations)
                && sema.symbols.externalLinkName(for: candidate)?.isEmpty == false
        }
        guard candidates.contains(where: isOrdinaryDeclaration) else { return false }
        let call = CallExpr(
            range: range, calleeName: name, args: inputs,
            explicitTypeArgs: resolvedExplicitTypeArgs
        )
        let probeReceiverBounds = safeCall && prefersDeclaredReceiverOnlyCall
            ? nonNullReceiverBoundsForCall(receiverType, sema: sema)
            : receiverType
        let probeReceiverType = safeCall ? sema.types.makeNonNullable(probeReceiverBounds) : probeReceiverBounds
        let viable = Set(ctx.resolver.probeCall(
            candidates: candidates, call: call, expectedType: nil,
            implicitReceiverType: probeReceiverType, ctx: sema
        ).viableCandidates.map(\.symbol))
        let nearest = ctx.valueScopeLookup(name, matching: viable.contains).matches
        if requiresUpperBoundReceiver,
           isSoleOwnGenericReceiverExtension(nearest, sema: sema) {
            // Preserve a selected extension's actual generic receiver; its
            // return can depend on T rather than the upper bound.
            return false
        }
        return !nearest.isEmpty && nearest.allSatisfy(isOrdinaryDeclaration)
    }

    private func resolveCollectionFallbackCallee(
        memberName: InternedString,
        receiverID: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        let argCount = args.count
        let knownNames = KnownCompilerNames(interner: interner)
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        let receiverClassifier = ReceiverClassifier(sema: sema, interner: interner)
        let roots = driver.helpers.allNominalSymbols(
            of: sema.types.makeNonNullable(receiverType),
            types: sema.types,
            symbols: sema.symbols
        )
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
            func isOwnedFunction(_ candidate: SymbolID) -> Bool {
                guard let symbol = sema.symbols.symbol(candidate),
                      symbol.kind == .function,
                      sema.symbols.parentSymbol(for: candidate) == owner,
                      sema.symbols.functionSignature(for: candidate) != nil
                else {
                    return false
                }
                return true
            }
            var allCandidates = sema.symbols.lookupAll(fqName: memberFQName).filter(isOwnedFunction)
            for candidate in sema.symbols.lookupByShortName(memberName) {
                guard !allCandidates.contains(candidate), isOwnedFunction(candidate) else {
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
            let usedLabels = args.compactMap(\.label)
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
            if memberName == knownNames.addAll,
               argCount == 1,
               let firstArgExpr = args.first?.expr,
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
               let firstArgExpr = args.first?.expr,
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
               let firstArgExpr = args.first?.expr,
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

        let lastArgIsFunctionLike: Bool = if let lastExpr = args.last?.expr,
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
        let conformingArityMatched: [SymbolID] = if arityMatched.count > 1, !args.isEmpty {
            arityMatched.filter { candidate in
                collectionFallbackCandidateAcceptsKnownArguments(
                    candidate,
                    args: args,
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

    private func collectionFallbackCandidateAcceptsKnownArguments(
        _ candidate: SymbolID,
        args: [CallArgument],
        sema: SemaModule
    ) -> Bool {
        guard let signature = sema.symbols.functionSignature(for: candidate),
              signature.parameterTypes.count == args.count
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
        for (index, argument) in args.enumerated() {
            let argExpr = argument.expr
            guard let argType = sema.bindings.exprTypes[argExpr],
                  !typeContainsErrorType(argType, sema: sema)
            else {
                continue
            }
            let paramIndex: Int? = if let label = argument.label {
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
