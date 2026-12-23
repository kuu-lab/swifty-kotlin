// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    /// A receiver marked as a collection can still have a type-parameter
    /// upper bound. Do not let legacy aggregate inference erase a closed
    /// extension receiver's type arguments before ordinary overload resolution.
    func boundedCollectionExtensionLookupType(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID
    ) -> TypeID? {
        guard request.args.isEmpty, request.explicitTypeArgs.isEmpty,
              request.ctx.builderInference == nil,
              request.knownNames.collectionHOFNames.contains(request.calleeName),
              case .typeParam = request.sema.types.kind(of: request.sema.types.makeNonNullable(receiverType))
        else { return nil }
        return request.safeCall ? request.sema.types.makeNonNullable(receiverType) : receiverType
    }

    func isClosedBoundedCollectionExtension(
        _ candidate: SymbolID,
        receiverType: TypeID,
        request: MemberCallInferenceRequest
    ) -> Bool {
        let sema = request.sema
        guard let symbol = sema.symbols.symbol(candidate),
              symbol.kind == .function,
              !symbol.flags.contains(.synthetic) || sema.symbols.isSourceBackedSymbol(candidate),
              !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
              request.ctx.visibilityChecker.isAccessible(
                  symbol, fromFile: request.ctx.currentFileID, enclosingClass: request.ctx.enclosingClassSymbol
              ),
              let signature = sema.symbols.functionSignature(for: candidate),
              signature.typeParameterSymbols.isEmpty,
              signature.parameterTypes.isEmpty,
              signature.contextReceiverTypes.isEmpty,
              let declaredReceiver = signature.receiverType
        else { return false }
        return sema.types.isSubtype(receiverType, declaredReceiver)
    }

    func tryInferMemberCallCollectionFlowSpecials(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: inout LocalBindings
    ) -> TypeID? {
        // `recv.name` without parentheses is property-access syntax: it can
        // only bind a property (or accessor), never one of the collection
        // functions this fast path models. A same-named extension property
        // must win over `first()`/`last()`/`count()` here, and when no
        // property applies regular resolution still binds the function so
        // enforceFunctionInvocationSyntax reports SEMA-0309 (KUU-4387).
        if request.args.isEmpty, !request.ast.arena.isExplicitCall(request.id) {
            return nil
        }
        // Primitive-array source members are bundled Kotlin extensions, not collection or
        // sequence operations. Unsigned arrays currently also classify as
        // synthetic sequences, so let exact primitive-array source lookup run
        // before the generic collection-flow fast path.
        if !collectPrimitiveArraySourceMembers(
            named: request.calleeName,
            receiverType: receiverType,
            sema: request.sema,
            interner: request.interner
        ).isEmpty {
            return nil
        }
        if !collectArraySourceBackedCandidates(
            named: request.calleeName,
            receiverType: receiverType,
            ctx: request.ctx,
            sema: request.sema,
            interner: request.interner
        ).isEmpty {
            return nil
        }
        let flowClassSymbol = request.sema.symbols.lookup(fqName: [
            request.interner.intern("kotlinx"), request.interner.intern("coroutines"),
            request.interner.intern("flow"), request.interner.intern("Flow"),
        ])
        let receiverFlowClassType: ClassType? = if let flowClassSymbol,
                                                    case let .classType(classType) = request.sema.types.kind(of: request.sema.types.makeNonNullable(receiverType)),
                                                    classType.classSymbol == flowClassSymbol
        {
            classType
        } else {
            nil
        }
        let isFlowReceiver = if request.sema.bindings.isFlowExpr(request.receiverID) {
            true
        } else if case .nameRef = request.ast.arena.expr(request.receiverID),
                  let receiverSymbol = request.sema.bindings.identifierSymbol(for: request.receiverID),
                  request.sema.bindings.isFlowSymbol(receiverSymbol)
        {
            true
        } else if receiverFlowClassType != nil {
            true
        } else {
            false
        }
        if isFlowReceiver, request.calleeName == request.interner.intern("collect") {
            let flowPackage = [request.interner.intern("kotlinx"), request.interner.intern("coroutines"), request.interner.intern("flow")]
            if request.sema.bundledIndex.contains(
                ownerFQName: flowPackage + [request.interner.intern("Flow")], name: request.calleeName, arity: request.args.count
            ) || request.sema.symbols.lookupAll(fqName: flowPackage + [request.calleeName]).contains(where: {
                request.sema.symbols.isSourceBackedSymbol($0)
            }) {
                return nil
            }
        }
        let flowElementType: TypeID = if let firstArg = receiverFlowClassType?.args.first {
            switch firstArg {
            case let .invariant(t), let .out(t), let .in(t):
                t
            case .star:
                request.sema.types.anyType
            }
        } else if let elementType = request.sema.bindings.flowElementType(forExpr: request.receiverID) {
            elementType
        } else if case .nameRef = request.ast.arena.expr(request.receiverID),
                  let receiverSymbol = request.sema.bindings.identifierSymbol(for: request.receiverID),
                  let elementType = request.sema.bindings.flowElementType(forSymbol: receiverSymbol)
        {
            elementType
        } else {
            request.sema.types.anyType
        }
        let isFlowHOF = isFlowReceiver && request.knownNames.flowHOFNames.contains(request.calleeName)
        let receiverClassifier = ReceiverClassifier(sema: request.sema, interner: request.interner)
        let receiverClassification = receiverClassifier.classify(
            receiverID: request.receiverID,
            receiverType: receiverType,
            ast: request.ast
        )
        let isCollectionReceiver = receiverClassification.isCollectionReceiver
        let isIterableReceiver = receiverClassification.isIterableReceiver
        let isArrayReceiver = receiverClassification.isArrayReceiver
        if isArrayReceiver, request.sema.requiresResolvedLibraryCalls, request.calleeName == request.knownNames.withIndex {
            return nil
        }
        let isMapReceiver = receiverClassification.isMapReceiver
        let isMutableListReceiver = receiverClassification.isMutableListReceiver
        let isListReceiver = receiverClassification.isListReceiver
        let isListFactoryReceiver = receiverClassification.isListFactoryReceiver
        let isSyntheticSequenceReceiver = receiverClassification.isSyntheticSequenceReceiver
        let isSequenceReceiver = receiverClassification.isSequenceReceiver
        let isSetReceiver = receiverClassification.isSetReceiver
        let isEnumEntriesReceiver: Bool = {
            guard let (_, symbol) = resolveClassTypeSymbol(
                request.sema.types.makeNonNullable(receiverType),
                sema: request.sema
            ) else {
                return false
            }
            return symbol.fqName == request.knownNames.kotlinEnumsEnumEntriesFQName
        }()
        let isStringReceiver = request.sema.types.isSubtype(
            request.sema.types.makeNonNullable(receiverType),
            request.sema.types.stringType
        ) || isSyntheticStringLikeType(
            request.sema.types.makeNonNullable(receiverType),
            sema: request.sema
        )
        let isRangeReceiver = MemberRuntimeDispatch.rangeReceiverKind(
            receiverExpr: request.receiverID,
            receiverType: receiverType,
            sema: request.sema,
            interner: request.interner
        ) != nil
        let isActiveCollectionHOFName: Bool = {
            guard request.knownNames.collectionHOFNames.contains(request.calleeName),
                  request.calleeName != request.knownNames.zip
            else { return false }
            if !isMutableListReceiver, request.knownNames.mutableListOnlyCollectionHOFNames.contains(request.calleeName) {
                return false
            }
            if !isSequenceReceiver {
                if request.calleeName == request.knownNames.flatMapIndexed,
                   (!isIterableReceiver
                       || receiverClassification.isListReceiver
                       || receiverClassification.isSetReceiver
                       || receiverClassification.isMapReceiver)
                {
                    return false
                }
            } else if request.knownNames.sequenceExcludedCollectionHOFNames.contains(request.calleeName) {
                return false
            }
            if isMapReceiver, !request.knownNames.mapCollectionHOFNames.contains(request.calleeName) {
                return false
            }
            return true
        }()
        let calleeStr = request.interner.resolve(request.calleeName)
        let isPrimitiveOperatorReducerReference: Bool = {
            guard calleeStr == "reduce",
                  request.explicitTypeArgs.isEmpty,
                  request.args.count == 1,
                  let argument = request.args.first,
                  !argument.isSpread,
                  argument.label == nil || argument.label == request.interner.intern("operation"),
                  case let .callableRef(receiver?, member, _) = request.ast.arena.expr(argument.expr),
                  request.ast.arena.callableRefReceiverTypeRef(for: argument.expr) == nil,
                  case let .nameRef(receiverName, _) = request.ast.arena.expr(receiver),
                  locals[receiverName] == nil,
                  let primitive = driver.builtinTypeNamesCache.primitiveType(for: receiverName),
                  ["plus", "times"].contains(request.interner.resolve(member))
            else {
                return false
            }
            switch primitive {
            case .int, .long, .uint, .ulong, .float, .double:
                return true
            case .boolean, .char, .ubyte, .ushort, .byte, .short:
                return false
            }
        }()
        if calleeStr == "reduce",
           let listOwner = request.sema.symbols.lookupNominal(fqName: request.knownNames.kotlinCollectionsListFQName),
           driver.helpers.allNominalSymbols(of: receiverType, types: request.sema.types, symbols: request.sema.symbols).contains(where: {
               request.sema.types.isNominalSubtypeSymbol($0, of: listOwner)
           })
        {
            guard request.explicitTypeArgs.isEmpty,
                  request.args.count == 1,
                  let argument = request.args.first,
                  !argument.isSpread,
                  argument.label == nil || argument.label == request.interner.intern("operation")
            else {
                return nil
            }
            let isUnannotatedBinaryLambda: Bool
            if case let .lambdaLiteral(parameters, _, _, _) = request.ast.arena.expr(argument.expr) {
                isUnannotatedBinaryLambda = parameters.count == 2
                    && request.ast.arena.lambdaParamTypeRefs(for: argument.expr)?.contains(where: { $0 != nil }) != true
            } else {
                isUnannotatedBinaryLambda = false
            }
            guard isUnannotatedBinaryLambda || isPrimitiveOperatorReducerReference else {
                return nil
            }
            var scopedCandidates = request.ctx.scope.lookupMergingChain(request.calleeName)
            if let local = locals[request.calleeName] {
                scopedCandidates.append(local.symbol)
            }
            let hasUserExtension = request.ctx.filterByVisibility(scopedCandidates).visible.contains { candidate in
                guard let symbol = request.sema.symbols.symbol(candidate),
                      let site = symbol.declSite,
                      driver.sourceManager?.origin(of: site.start.file) == .user,
                      !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: request.sema.symbols),
                      let signature = request.sema.symbols.functionSignature(for: candidate),
                      let receiver = signature.receiverType,
                      parameterMappingForCallArguments(request.args, in: signature, callRange: request.range, ctx: request.ctx) != nil
                else {
                    return false
                }
                return extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: request.sema.types.makeNonNullable(receiverType),
                    declaredReceiver: receiver,
                    sema: request.sema
                )
            }
            if hasUserExtension {
                return nil
            }
        }
        if isSequenceReceiver,
           calleeStr == "flatMapTo" || calleeStr == "flatMapIndexedTo",
           hasUserDefinedCollectionExtensionCandidate(
               named: request.calleeName,
               receiverType: receiverType,
               args: request.args,
               range: request.range,
               ctx: request.ctx,
               locals: locals
           )
        {
            return nil
        }
        if calleeStr == "count",
           (isCollectionReceiver || isIterableReceiver),
           !isSequenceReceiver,
           !isSetReceiver,
           !isMapReceiver,
           !isArrayReceiver,
           !receiverClassifier.isConcreteListLikeType(receiverType)
        {
            return nil
        }
        if calleeStr == "subList",
           let listOwner = request.sema.symbols.lookupNominal(fqName: request.knownNames.kotlinCollectionsListFQName),
           driver.helpers.allNominalSymbols(of: receiverType, types: request.sema.types, symbols: request.sema.symbols).contains(where: {
               request.sema.types.isNominalSubtypeSymbol($0, of: listOwner)
           })
        {
            return nil
        }
        if request.knownNames.iterableMaxFamilyNames.contains(request.calleeName),
           (isCollectionReceiver || isIterableReceiver),
           !isSequenceReceiver,
           !isSetReceiver,
           !isMapReceiver,
           !isArrayReceiver,
           !receiverClassifier.isConcreteListLikeType(receiverType)
        {
            return nil
        }
        let isIterableFilterFamilyHOF = [
            "filterIndexedTo", "filterIsInstanceTo",
            "filterNotNullTo", "filterNotTo", "filterTo",
        ].contains(calleeStr)
            && (!isMapReceiver || request.knownNames.mapFilterFamilyHOFNames.contains(request.calleeName))
        let isCollectionHOF = (isActiveCollectionHOFName || isIterableFilterFamilyHOF)
            && (isCollectionReceiver
                || isSequenceReceiver
                || (isIterableFilterFamilyHOF && isIterableReceiver)
                || (calleeStr == "reduce" && isIterableReceiver && isPrimitiveOperatorReducerReference)
                || (calleeStr == "asSequence" && isIterableReceiver)
                || ((calleeStr == "runningReduce" || calleeStr == "runningReduceIndexed") && isIterableReceiver))
            && !(isArrayReceiver && calleeStr == "map")
            && progressionExtremumSourceLookupType(request, receiverType: receiverType) == nil
            && !(calleeStr == "binarySearch"
                && isArrayReceiver)
            // KUU-1432: every destination HOF takes exactly two arguments
            // (destination + lambda). The destination arm below only handles
            // the arity-2 shape, so a call at any other arity fell through to
            // `default:` with a result type but no callee and lowered to a
            // phantom `_filterTo`-style symbol (LINK-0001). Skip the fast path
            // so regular overload resolution reports the missing argument
            // (SEMA-0002/SEMA-0024), matching kotlinc's "no value passed for
            // parameter" rejection.
            && !(request.knownNames.destinationCollectionHOFs.contains(request.calleeName) && request.args.count != 2)

        if isCollectionHOF,
           let lookupType = boundedCollectionExtensionLookupType(request, receiverType: receiverType)
        {
            let candidates = collectExtensionCallCandidates(
                named: request.calleeName,
                memberLookupType: lookupType,
                isSuperCall: false,
                supertypeSymbols: [],
                ctx: request.ctx,
                locals: locals,
                sema: request.sema,
                interner: request.interner,
                callShapeMatches: { candidate in
                    self.isClosedBoundedCollectionExtension(candidate, receiverType: lookupType, request: request)
                }
            )
            if candidates.contains(where: {
                isClosedBoundedCollectionExtension($0, receiverType: lookupType, request: request)
            }) {
                return nil
            }
        }

        let isSourceBackedGenericOnEach = !isSequenceReceiver
            && !isArrayReceiver
            && !isListReceiver
            && !isStringReceiver
            && (isCollectionReceiver || isIterableReceiver || isMapReceiver)
            && (calleeStr == "onEach" || calleeStr == "onEachIndexed")
        let isIterableDropFamily = !isSequenceReceiver
            && (calleeStr == "drop" || calleeStr == "dropWhile")
            && (isCollectionReceiver || isIterableReceiver)
        let flow = MemberCallCollectionFlowContext(
            checker: self,
            driver: driver,
            request: request,
            receiverType: receiverType,
            receiverClassifier: receiverClassifier,
            receiverClassification: receiverClassification,
            isCollectionReceiver: isCollectionReceiver,
            isIterableReceiver: isIterableReceiver,
            isArrayReceiver: isArrayReceiver,
            isMapReceiver: isMapReceiver,
            isMutableListReceiver: isMutableListReceiver,
            isListReceiver: isListReceiver,
            isListFactoryReceiver: isListFactoryReceiver,
            isSyntheticSequenceReceiver: isSyntheticSequenceReceiver,
            isSequenceReceiver: isSequenceReceiver,
            isSetReceiver: isSetReceiver,
            isEnumEntriesReceiver: isEnumEntriesReceiver,
            isRangeReceiver: isRangeReceiver,
            calleeStr: calleeStr,
            isIterableFilterFamilyHOF: isIterableFilterFamilyHOF,
            isCollectionHOF: isCollectionHOF,
            isSourceBackedGenericOnEach: isSourceBackedGenericOnEach,
            isIterableDropFamily: isIterableDropFamily
        )

        if let inferredType = flow.inferIterableDropFamilySpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferIterableElementFamilySpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }

        if let mapIteratorType = flow.bindBundledMapIteratorSourceFunction() {
            request.sema.bindings.bindExprType(request.id, type: mapIteratorType)
            return mapIteratorType
        }

        if let inferredType = flow.inferMutableListMemberSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferAsFlowMemberSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferZipMemberSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferToCollectionSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferFilterIsInstanceToSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferFilterNotNullToSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferBinarySearchLambdaSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferGenericOnEachSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferCollectionHOFSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }

        if flow.didReturnNil { return nil }

        if isFlowHOF,
           let lambdaArg = request.args.first?.expr,
           let lambdaExpr = request.ast.arena.expr(lambdaArg),
           lambdaExpr.isLambdaOrCallableRef
        {
            request.sema.bindings.markCollectionHOFLambdaExpr(lambdaArg)
        }

        // KSP-499 Stage 3: a real bundled/user Kotlin declaration for this
        // exact (Flow owner, member name, arity) takes priority over the
        // hard-coded Flow intrinsic dispatch below — mirrors the declaration
        // priority rule already established for synthetic stub registration
        // (BundledDeclarationIndex / KSP-001-003). Without this, migrating a
        // Flow operator to real Kotlin source would compile but never run:
        // this special-case would keep intercepting the call by name.
        let flowOwnerFQNameForPriorityCheck: [InternedString]? = {
            guard case let .classType(classType) = request.sema.types.kind(of: receiverType),
                  let ownerSymbol = request.sema.symbols.symbol(classType.classSymbol)
            else {
                return nil
            }
            return ownerSymbol.fqName
        }()
        let hasBundledFlowDeclaration = flowOwnerFQNameForPriorityCheck.map {
            request.sema.bundledIndex.contains(
                ownerFQName: $0,
                name: request.calleeName
            )
        } ?? false
        if isFlowReceiver, request.args.isEmpty, hasBundledFlowDeclaration,
           let ownerFQName = flowOwnerFQNameForPriorityCheck,
           hasSourceFlowElementTerminal(
               name: request.calleeName,
               ownerFQName: ownerFQName,
               sema: request.sema
           )
        {
            // A declared suspend terminal returning the receiver's element has
            // no callback inference to rescue. Keep ordinary visibility,
            // substitutions, nullability and suspend diagnostics.
            return nil
        }
        if isFlowReceiver, hasBundledFlowDeclaration,
           let ownerFQName = flowOwnerFQNameForPriorityCheck,
           hasSourceFlowTransformResult(
               name: request.calleeName,
               ownerFQName: ownerFQName,
               sema: request.sema
           )
        {
            // The source signature, not the lambda's syntax, determines the
            // result type. Let ordinary resolution infer it even for a
            // callable reference or an already-typed suspend function value.
            return nil
        }
        if isFlowReceiver,
           hasBundledFlowDeclaration,
           !["buffer", "transform", "takeWhile", "dropWhile", "catch", "retry", "retryWhen"].contains(request.interner.resolve(request.calleeName)),
           let bundledFlowType = tryBuiltinFlowMemberCall(
               request.id,
               calleeName: request.calleeName,
               receiverElementType: flowElementType,
               args: request.args,
               safeCall: request.safeCall,
               ast: request.ast,
               sema: request.sema,
               ctx: request.ctx,
               locals: &locals
           )
        {
            let flowPackageFQName = [
                request.interner.intern("kotlinx"),
                request.interner.intern("coroutines"),
                request.interner.intern("flow"),
                request.calleeName,
            ]
            if let bundledCallee = request.sema.symbols.lookupAll(fqName: flowPackageFQName).first(where: { candidate in
                guard let symbol = request.sema.symbols.symbol(candidate),
                      symbol.kind == .function,
                      request.sema.symbols.isSourceBackedSymbol(candidate),
                      let signature = request.sema.symbols.functionSignature(for: candidate),
                      let declaredReceiver = signature.receiverType,
                      let declaredReceiverOwner = driver.helpers.nominalSymbol(
                          of: declaredReceiver,
                          types: request.sema.types
                      ),
                      let declaredReceiverFQName = request.sema.symbols.symbol(declaredReceiverOwner)?.fqName
                else {
                    return false
                }
                return signature.parameterTypes.count == request.args.count
                    && declaredReceiverFQName == flowOwnerFQNameForPriorityCheck
            }),
               let signature = request.sema.symbols.functionSignature(for: bundledCallee)
            {
                func typeID(from argument: TypeArg) -> TypeID {
                    switch argument {
                    case let .invariant(type), let .out(type), let .in(type):
                        type
                    case .star:
                        request.sema.types.anyType
                    }
                }

                func inferTypeParameters(
                    declared: TypeID,
                    actual: TypeID,
                    substitutions: inout [SymbolID: TypeID]
                ) {
                    switch request.sema.types.kind(of: declared) {
                    case let .typeParam(typeParameter):
                        substitutions[typeParameter.symbol] = actual
                    case let .classType(declaredClass):
                        guard case let .classType(actualClass) = request.sema.types.kind(of: request.sema.types.makeNonNullable(actual)),
                              declaredClass.classSymbol == actualClass.classSymbol
                        else {
                            return
                        }
                        for (declaredArgument, actualArgument) in zip(declaredClass.args, actualClass.args) {
                            inferTypeParameters(
                                declared: typeID(from: declaredArgument),
                                actual: typeID(from: actualArgument),
                                substitutions: &substitutions
                            )
                        }
                    case let .functionType(declaredFunction):
                        guard case let .functionType(actualFunction) = request.sema.types.kind(of: actual) else {
                            return
                        }
                        if let declaredReceiver = declaredFunction.receiver,
                           let actualReceiver = actualFunction.receiver
                        {
                            inferTypeParameters(
                                declared: declaredReceiver,
                                actual: actualReceiver,
                                substitutions: &substitutions
                            )
                        }
                        for (declaredParameter, actualParameter) in zip(declaredFunction.params, actualFunction.params) {
                            inferTypeParameters(
                                declared: declaredParameter,
                                actual: actualParameter,
                                substitutions: &substitutions
                            )
                        }
                        inferTypeParameters(
                            declared: declaredFunction.returnType,
                            actual: actualFunction.returnType,
                            substitutions: &substitutions
                        )
                    default:
                        return
                    }
                }

                var substitutions: [SymbolID: TypeID] = [:]
                if let declaredReceiver = signature.receiverType {
                    inferTypeParameters(
                        declared: declaredReceiver,
                        actual: receiverType,
                        substitutions: &substitutions
                    )
                }
                for (index, parameterType) in signature.parameterTypes.enumerated()
                where index < request.args.count {
                    let actualType = request.sema.bindings.exprType(for: request.args[index].expr)
                        ?? driver.inferExpr(request.args[index].expr, ctx: request.ctx, locals: &locals)
                    inferTypeParameters(
                        declared: parameterType,
                        actual: actualType,
                        substitutions: &substitutions
                    )
                }
                let typeArguments = signature.typeParameterSymbols.map { substitutions[$0] ?? request.sema.types.anyType }
                request.sema.bindings.bindCall(request.id, binding: CallBinding(
                    chosenCallee: bundledCallee,
                    substitutedTypeArguments: typeArguments,
                    parameterMapping: Dictionary(uniqueKeysWithValues: request.args.indices.map { ($0, $0) })
                ))
                request.sema.bindings.bindCallableTarget(request.id, target: .symbol(bundledCallee))
                driver.helpers.checkOptIn(
                    for: bundledCallee,
                    ctx: request.ctx,
                    range: request.range,
                    diagnostics: request.ctx.sema.diagnostics
                )
            }
            return bundledFlowType
        }
        if isFlowReceiver,
           !hasBundledFlowDeclaration,
           let builtinFlowType = tryBuiltinFlowMemberCall(
               request.id,
               calleeName: request.calleeName,
               receiverElementType: flowElementType,
               args: request.args,
               safeCall: request.safeCall,
               ast: request.ast,
               sema: request.sema,
               ctx: request.ctx,
               locals: &locals
           )
        {
            return builtinFlowType
        }
        return nil
    }

    private func hasUserDefinedCollectionExtensionCandidate(
        named calleeName: InternedString,
        receiverType: TypeID,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> Bool {
        let sema = ctx.sema
        var scopedCandidates = ctx.scope.lookupMergingChain(calleeName)
        if let local = locals[calleeName] {
            scopedCandidates.append(local.symbol)
        }
        return ctx.filterByVisibility(scopedCandidates).visible.contains { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  let site = symbol.declSite,
                  driver.sourceManager?.origin(of: site.start.file) == .user,
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let receiver = signature.receiverType,
                  parameterMappingForCallArguments(args, in: signature, callRange: range, ctx: ctx) != nil
            else {
                return false
            }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: sema.types.makeNonNullable(receiverType),
                declaredReceiver: receiver,
                sema: sema
            )
        }
    }
}
// swiftlint:enable cyclomatic_complexity file_length function_body_length

extension CallTypeChecker {
    private func hasSourceFlowElementTerminal(
        name: InternedString,
        ownerFQName: [InternedString],
        sema: SemaModule
    ) -> Bool {
        let types = sema.types
        return sema.symbols.lookupAll(fqName: Array(ownerFQName.dropLast()) + [name]).contains { candidate in
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  signature.isSuspend,
                  signature.parameterTypes.isEmpty,
                  let receiver = signature.receiverType,
                  case let .classType(receiverClass) = types.kind(of: receiver),
                  case let .typeParam(result) = types.kind(of: signature.returnType),
                  sema.symbols.symbol(receiverClass.classSymbol)?.fqName == ownerFQName
            else { return false }
            return signature.typeParameterSymbols.contains(result.symbol)
                && types.typeContainsTypeParam(receiver, symbol: result.symbol)
        }
    }

    private func hasSourceFlowTransformResult(
        name: InternedString,
        ownerFQName: [InternedString],
        sema: SemaModule
    ) -> Bool {
        let types = sema.types
        return sema.symbols.lookupAll(fqName: Array(ownerFQName.dropLast()) + [name]).contains { candidate in
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let receiver = signature.receiverType,
                  case let .classType(receiverClass) = types.kind(of: receiver),
                  case let .classType(resultClass) = types.kind(of: signature.returnType),
                  sema.symbols.symbol(receiverClass.classSymbol)?.fqName == ownerFQName,
                  resultClass.classSymbol == receiverClass.classSymbol
            else { return false }
            return signature.typeParameterSymbols.contains { parameter in
                !types.typeContainsTypeParam(receiver, symbol: parameter)
                    && types.typeContainsTypeParam(signature.returnType, symbol: parameter)
                    && signature.parameterTypes.contains { type in
                        guard case let .functionType(callback) = types.kind(of: type) else { return false }
                        return types.typeContainsTypeParam(callback.returnType, symbol: parameter)
                    }
            }
        }
    }
}
