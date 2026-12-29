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
        if prefersDeclaredSort(
            named: request.calleeName, receiverID: request.receiverID, receiverType: receiverType,
            ctx: request.ctx, locals: locals
        ) {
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
        if requiresDeclaredSequenceIndexedFoldValue(
            named: request.calleeName, args: request.args, receiverType: receiverType, ctx: request.ctx
        ) {
            return nil
        }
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
            guard request.knownNames.collectionHOFNames.contains(request.calleeName) else { return false }
            // Cataloged bootstrap operations do not establish overloads at
            // other arities; let ordinary candidate lookup handle those calls.
            if isSequenceReceiver,
               sequenceCatalogAcceptsFallbackArity(
                   memberName: request.calleeName,
                   argCount: request.args.count,
                   interner: request.interner
               ) == false
            {
                return false
            }
            if !isMutableListReceiver, request.knownNames.mutableListOnlyCollectionHOFNames.contains(request.calleeName) {
                return false
            }
            if !isSequenceReceiver {
                if request.knownNames.collectionSpecificMembers.contains(request.calleeName) {
                    return false
                }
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
            // Map HOFs are owned by ordinary declarations.
            if isMapReceiver {
                return false
            }
            // sortedArrayWith is declared only for arrays. Other receivers
            // must resolve their own declaration rather than a collection HOF.
            if request.calleeName == request.knownNames.sortedArrayWith, !isArrayReceiver {
                return false
            }
            return true
        }()
        let calleeStr = request.interner.resolve(request.calleeName)
        let isPrimitiveOperatorReducerReference: Bool = {
            guard request.calleeName == request.knownNames.reduce,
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
                  (member == request.knownNames.plus || member == request.knownNames.times)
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
        if request.calleeName == request.knownNames.reduce,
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
            if hasUserDefinedCollectionExtensionCandidate(
                named: request.calleeName, receiverType: receiverType, args: request.args,
                range: request.range, ctx: request.ctx, locals: locals
            ) {
                return nil
            }
        }
        if isSequenceReceiver,
           request.calleeName == request.knownNames.flatMapTo || request.calleeName == request.knownNames.flatMapIndexedTo,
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
        if request.calleeName == request.knownNames.count
            || request.knownNames.iterableMaxFamilyNames.contains(request.calleeName),
           (isCollectionReceiver || isIterableReceiver),
           !isSequenceReceiver,
           !isSetReceiver,
           !isMapReceiver,
           !isArrayReceiver,
           !receiverClassifier.isConcreteListLikeType(receiverType)
        {
            return nil
        }
        let isIterableFilterFamilyHOF = (request.calleeName == request.knownNames.filterIndexedTo
            || request.calleeName == request.knownNames.filterNotTo
            || request.calleeName == request.knownNames.filterTo)
            && !isMapReceiver
        let isCollectionHOF = (isActiveCollectionHOFName || isIterableFilterFamilyHOF)
            && (isCollectionReceiver
                || isSequenceReceiver
                || (isIterableFilterFamilyHOF && isIterableReceiver)
                || (request.calleeName == request.knownNames.reduce && isIterableReceiver && isPrimitiveOperatorReducerReference))
            && progressionExtremumSourceLookupType(request, receiverType: receiverType) == nil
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
        // Aggregate selector/predicate inference cannot select a default
        // library overload once a nearer declaration owns the call shape.
        // Use ordinary applicability to contextualize the callback and
        // decide whether the user extension or the stdlib overload wins.
        if isCollectionHOF,
           hasLexicalAggregateCallbackCandidate(
               named: request.calleeName, knownNames: request.knownNames, receiverType: receiverType, args: request.args,
               range: request.range, ctx: request.ctx, locals: locals
           )
        {
            return nil
        }
        if isCollectionHOF, hasApplicableScopedCollectionExtension(
            callID: request.id, named: request.calleeName, args: request.args, receiverType: receiverType,
            safeCall: request.safeCall, ctx: request.ctx, locals: locals
        ) {
            return nil
        }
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
            isSourceBackedGenericOnEach: isSourceBackedGenericOnEach
        )

        if let inferredType = flow.inferMutableListMemberSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferZipMemberSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferToCollectionSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferGenericOnEachSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }
        if let inferredType = flow.inferCollectionHOFSpecial(locals: &locals) { return inferredType }
        if flow.didReturnNil { return nil }

        // KSP-499 Stage 3: a real bundled/user Kotlin declaration for this
        // exact (Flow owner, member name, arity) takes priority over the
        // former hard-coded Flow dispatch. All Flow calls now proceed to
        // ordinary resolution. Preserve these declaration probes because
        // lookup and signature reads can materialize lazy imported metadata.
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
        return nil
    }

    func hasLexicalAggregateCallbackCandidate(
        named calleeName: InternedString, knownNames: KnownCompilerNames,
        receiverType: TypeID, args: [CallArgument], range: SourceRange,
        ctx: TypeInferenceContext, locals: LocalBindings
    ) -> Bool {
        guard args.count == 1,
              calleeName == knownNames.count || calleeName == knownNames.sumOf
        else { return false }
        return hasUserDefinedCollectionExtensionCandidate(
            named: calleeName, receiverType: receiverType, args: args,
            range: range, ctx: ctx, locals: locals, requiresCallbackParameter: true
        )
    }

    private func hasUserDefinedCollectionExtensionCandidate(
        named calleeName: InternedString,
        receiverType: TypeID,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: LocalBindings,
        requiresCallbackParameter: Bool = false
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
                  let mapping = parameterMappingForCallArguments(args, in: signature, callRange: range, ctx: ctx)
            else {
                return false
            }
            if requiresCallbackParameter {
                // A scalar-only local overload with the same arity must not
                // disable legacy inference for a real selector/predicate.
                guard let parameterIndex = mapping[0],
                      signature.parameterTypes.indices.contains(parameterIndex)
                else { return false }
                let parameterType = sema.types.makeNonNullable(signature.parameterTypes[parameterIndex])
                guard case let .functionType(function) = sema.types.kind(of: parameterType)
                else { return false }
                let argument = args[0].expr
                switch ctx.ast.arena.expr(argument) {
                case let .lambdaLiteral(parameters, _, _, _):
                    guard parameters.isEmpty ? function.params.count <= 1
                        : parameters.count == function.params.count
                    else { return false }
                    if ctx.ast.arena.lambdaParamTypeRefs(for: argument)?.contains(where: { $0 != nil }) == true,
                       let annotations = driver.exprChecker.resolveLambdaParamAnnotations(
                           argument, ctx: ctx, paramCount: parameters.count
                       ),
                       !zip(function.params, annotations).allSatisfy({ expected, annotation in
                           sema.types.typeContainsAnyTypeParam(expected)
                               || (annotation.map { sema.types.isSubtype(expected, $0) } ?? true)
                       }) {
                        return false
                    }
                default:
                    // Only known, function-typed arguments can prove an
                    // applicability candidate without speculative inference.
                    // Arbitrary expressions can still be visited by the
                    // ordinary resolver once their argument types are known.
                    let actual: TypeID?
                    if case let .nameRef(name, _) = ctx.ast.arena.expr(argument) {
                        actual = locals[name]?.type ?? sema.bindings.exprType(for: argument)
                    } else {
                        actual = sema.bindings.exprType(for: argument)
                    }
                    guard let actual,
                          actual != sema.types.errorType, actual != sema.types.anyType,
                          case .functionType = sema.types.kind(of: sema.types.makeNonNullable(actual))
                    else { return false }
                    if !sema.types.typeContainsAnyTypeParam(parameterType),
                       !sema.types.typeContainsAnyTypeParam(actual),
                       !sema.types.isSubtype(actual, signature.parameterTypes[parameterIndex]),
                       sema.types.functionArgumentConversionType(
                           from: actual, to: signature.parameterTypes[parameterIndex]
                       ) == nil {
                        return false
                    }
                }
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
