// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func filterIterableForEachCandidates(
        _ candidates: inout [SymbolID],
        request: MemberCallInferenceRequest,
        lookupReceiverType: TypeID
    ) {
        // These List and nominal Set calls deliberately use ordinary source applicability.
        // Retain Iterable.forEach so function-valued arguments can select it.
        if requiresDeclaredCollectionCallbackShape(
            named: request.calleeName, args: request.args,
            receiverType: lookupReceiverType, ctx: request.ctx
        ) {
            return
        }
        let receiverClassification = ReceiverClassifier(sema: request.sema, interner: request.interner).classify(
            receiverID: request.receiverID,
            receiverType: lookupReceiverType,
            ast: request.ast
        )
        let isEligibleIterableReceiver = receiverClassification.isIterableReceiver
            || (
                !receiverClassification.isCollectionReceiver
                    && !receiverClassification.isSequenceReceiver
                    && !receiverClassification.isArrayReceiver
                    && !receiverClassification.isMapReceiver
                    && !receiverClassification.isSetReceiver
            )
        if !isEligibleIterableReceiver {
            let iterableFQName = request.knownNames.kotlinCollectionsIterableFQName
            candidates.removeAll { candidate in
                guard request.sema.symbols.isSourceBackedSymbol(candidate),
                      let signatureReceiver = request.sema.symbols.functionSignature(for: candidate)?.receiverType,
                      let (_, receiverSymbol) = resolveClassTypeSymbol(signatureReceiver, sema: request.sema)
                else {
                    return false
                }
                return receiverSymbol.fqName == iterableFQName
            }
        }
    }

    func adjustWithDefaultAndCoerceInCandidates(
        _ candidates: inout [SymbolID],
        request: MemberCallInferenceRequest,
        lookupReceiverType: TypeID
    ) {
        candidates = planDefaultAndCoerceInCandidates(
            candidates,
            request: request,
            lookupReceiverType: lookupReceiverType
        )
    }

    func filterRegularMemberCallCandidates(
        _ request: MemberCallInferenceRequest,
        allCandidates: [SymbolID],
        argTypes: [TypeID],
        receiverType: TypeID,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        isClassNameReceiver: Bool,
        classNameReceiverNominalSymbol: SymbolID?,
        isNullLiteralReceiver: Bool,
        isFlowReceiver: Bool,
        flowElementType: TypeID,
        isSuperCall: Bool,
        supertypeSymbols: Set<SymbolID>,
        locals: inout LocalBindings
    ) -> (candidates: [SymbolID], earlyReturnType: TypeID?) {

        // Direct member lookup and short-name extension recovery can bypass
        // cachedScopeLookup, which normally removes an expect declaration once
        // its matching actual is linked. Apply the same rule before resolving
        // member-style calls, or the identical expect/actual signatures become
        // two viable overloads and produce a false ambiguity.
        let candidateSet = Set(allCandidates)
        let resolvedCandidates = allCandidates.filter { candidate in
            if request.ctx.cachedSymbol(candidate)?.flags.contains(.localFunction) == true,
               locals[request.calleeName]?.symbol != candidate
            {
                return false
            }
            guard let symbol = request.ctx.cachedSymbol(candidate),
                  symbol.flags.contains(.expectDeclaration)
            else {
                return true
            }
            guard let actual = request.sema.symbols.actualSymbol(for: candidate) else {
                return true
            }
            return !candidateSet.contains(actual)
        }
        let (visible, invisible) = request.ctx.filterByVisibility(
            resolvedCandidates,
            protectedAccessReceiverType: memberLookupType
        )
        let nullableAnyMember: LeanBindings.NullableAnyExtensionFallback.MemberName = switch request.calleeName {
        case request.knownNames.toString: .toString
        case request.knownNames.hashCode: .hashCode
        default: .other
        }
        // A bare type parameter with nullable bounds can use the same
        // nullable extension as an explicitly nullable receiver.
        let receiverMayBeNull = request.sema.types.canHoldNull(receiverType)
        let nullableAnyFallbackShape = !isClassNameReceiver
            && !request.safeCall
            && request.args.isEmpty
            && request.explicitTypeArgs.isEmpty
            && request.ast.arena.isExplicitCall(request.id)
            && receiverMayBeNull
            && nullableAnyMember != .other
        // The real nullable extension participates in ordinary scope lookup.
        // The unbound compatibility result is only for builds without that
        // declaration (including the stdlib-free bootstrap).
        let hasDeclaredNullableAnyExtension = nullableAnyFallbackShape
            && request.sema.symbols.lookupAll(fqName: [request.knownNames.kotlin, request.calleeName]).contains { candidate in
                guard request.sema.symbols.isSourceBackedSymbol(candidate),
                      !request.sema.symbols.isSyntheticStubSymbol(candidate),
                      let symbol = request.sema.symbols.symbol(candidate),
                      let signature = request.sema.symbols.functionSignature(for: candidate),
                      signature.receiverType == request.sema.types.nullableAnyType,
                      signature.parameterTypes.isEmpty, signature.typeParameterSymbols.isEmpty,
                      signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty,
                      !signature.isSuspend
                else { return false }
                return request.sema.symbols.isImportedStdlibSymbol(candidate)
                    || symbol.declSite.map { driver.sourceManager?.origin(of: $0.start.file)?.isBundledStdlib == true } == true
            }
        // A zero-argument call can bind a declaration with omitted defaults
        // or an empty vararg. Use the ordinary argument mapper instead of
        // treating only zero-parameter declarations as applicable.
        func nullableExtensionAcceptsCall(_ candidate: SymbolID) -> Bool {
            guard let signature = request.sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType
            else {
                return false
            }
            let explicitlyNullable = request.sema.types.nullability(of: declaredReceiver) == .nullable
            // A bare T may also infer a nullable argument when its bounds
            // allow it. Do not relax nullability for nonnullable nominal types.
            let isTypeParameter = if case .typeParam = request.sema.types.kind(of: declaredReceiver) {
                true
            } else {
                false
            }
            guard explicitlyNullable || isTypeParameter,
                  extensionCandidateMatchesCallShape(
                      candidate, request: request, argumentTypes: argTypes, receiverType: lookupReceiverType
                  )
            else { return false }
            if explicitlyNullable, request.sema.types.isSubtype(receiverType, declaredReceiver) {
                return true
            }
            // A generic receiver such as T? or List<T>? needs a substitution
            // before subtype comparison. Probe the ordinary overload solver
            // without binding the call or emitting speculative diagnostics.
            guard request.sema.types.typeContainsAnyTypeParam(declaredReceiver) else { return false }
            return !request.ctx.resolver.probeCall(
                candidates: [candidate],
                call: CallExpr(
                    range: request.range, calleeName: request.calleeName, args: [],
                    dispatchReceiverTypes: request.ctx.implicitReceiverMemberLookupEntries().map(\.type)
                ),
                expectedType: nil, implicitReceiverType: receiverType,
                ctx: request.sema
            ).viableCandidates.isEmpty
        }
        let applicableNullableExtensionCandidates: [SymbolID] = nullableAnyFallbackShape && !hasDeclaredNullableAnyExtension
            ? collectExtensionCallCandidates(
                named: request.calleeName,
                memberLookupType: memberLookupType,
                isSuperCall: isSuperCall,
                supertypeSymbols: supertypeSymbols,
                ctx: request.ctx,
                locals: locals,
                sema: request.sema,
                interner: request.interner,
                callShapeMatches: {
                    self.extensionCandidateMatchesCallShape(
                        $0, request: request, argumentTypes: argTypes, receiverType: lookupReceiverType
                    )
                }
            ).filter(nullableExtensionAcceptsCall)
            : []
        let hasApplicableNullableExtension = nullableAnyFallbackShape && !hasDeclaredNullableAnyExtension
            && (!applicableNullableExtensionCandidates.isEmpty
                || visible.contains(where: nullableExtensionAcceptsCall))
        if !hasDeclaredNullableAnyExtension, let resultType = NullableAnyExtensionFallbackPolicy.resultType(
            isClassNameReceiver: isClassNameReceiver,
            safeCall: request.safeCall,
            hasArguments: !request.args.isEmpty,
            hasExplicitTypeArguments: !request.explicitTypeArgs.isEmpty,
            isExplicitCall: request.ast.arena.isExplicitCall(request.id),
            hasInvisibleCandidates: !invisible.isEmpty,
            receiverNullable: receiverMayBeNull,
            member: nullableAnyMember,
            hasApplicableNullableExtension: hasApplicableNullableExtension,
            types: request.sema.types
        ) {
            request.sema.bindings.bindExprType(request.id, type: resultType)
            return ([], resultType)
        }
        // Provisional lambda arguments are Any until preparation. A nearer
        // receiver must not erase an overload before its callable shape and
        // explicit type-argument count have been checked.
        let visibleCandidates = applicableNullableExtensionCandidates.isEmpty
            ? visible
            : applicableNullableExtensionCandidates
        let shapeCompatible = visibleCandidates.filter {
            extensionCandidateMatchesCallShape(
                $0, request: request, argumentTypes: argTypes, receiverType: lookupReceiverType
            )
        }
        var candidates = preferMostSpecificMemberReceiverCandidates(
            shapeCompatible.isEmpty ? visibleCandidates : shapeCompatible,
            receiverType: lookupReceiverType,
            argumentTypes: argTypes,
            sema: request.sema,
            interner: request.interner,
            call: request
        )
        if request.calleeName == request.knownNames.forEach, !request.sema.requiresResolvedLibraryCalls {
            filterIterableForEachCandidates(&candidates, request: request, lookupReceiverType: lookupReceiverType)
        }
        adjustWithDefaultAndCoerceInCandidates(&candidates, request: request, lookupReceiverType: lookupReceiverType)
        if request.calleeName == request.knownNames.coerceAtLeast
            || request.calleeName == request.knownNames.coerceAtMost
            || request.calleeName == request.knownNames.coerceIn
        {
            // A concrete `Int.coerceIn`/`UByte.coerceAtLeast`-style overload is
            // strictly more specific than the generic `T.coerceX` extensions
            // (upstream's overload ranking). Keeping both in the candidate set
            // turns calls whose arguments need literal coercion (or whose
            // argument type makes the generic's bound fail) into a constraint
            // error instead of binding the concrete overload. Keep the generic
            // only when no concrete overload has the same arity — i.e.
            // user-defined `Comparable` receivers, or shapes no concrete
            // overload covers (e.g. `Double.coerceIn(ClosedFloatingPointRange)`).
            let concreteArities = Set(candidates.compactMap { candidate -> Int? in
                guard let signature = request.sema.symbols.functionSignature(for: candidate),
                      signature.typeParameterSymbols.isEmpty
                else {
                    return nil
                }
                return signature.parameterTypes.count
            })
            candidates.removeAll { candidate in
                guard let signature = request.sema.symbols.functionSignature(for: candidate),
                      signature.typeParameterSymbols.count == 1,
                      let receiver = signature.receiverType,
                      resolveClassTypeSymbol(receiver, sema: request.sema) == nil
                else {
                    return false
                }
                return concreteArities.contains(signature.parameterTypes.count)
            }
        }
        if request.calleeName == request.knownNames.toList {
            candidates = preferCollectionToListCandidates(
                candidates,
                receiverType: lookupReceiverType,
                sema: request.sema,
                interner: request.interner
            )
        }
        if isNullLiteralReceiver,
           request.args.isEmpty,
           request.calleeName == request.knownNames.isNullOrEmpty,
           let charSequenceType = syntheticCharSequenceType(sema: request.sema),
           candidates.contains(where: { candidate in
               request.sema.symbols.functionSignature(for: candidate)?.receiverType == request.sema.types.makeNullable(charSequenceType)
           })
        {
            request.ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0003",
                "Ambiguous overload resolution.",
                range: request.range
            )
            request.sema.bindings.bindExprType(request.id, type: request.sema.types.errorType)
            return (candidates, request.sema.types.errorType)
        }
        if candidates.isEmpty {
            return (candidates, inferRegularMemberCallWithoutCandidates(
                request,
                receiverType: receiverType,
                lookupReceiverType: lookupReceiverType,
                memberLookupType: memberLookupType,
                argTypes: argTypes,
                isClassNameReceiver: isClassNameReceiver,
                classNameReceiverNominalSymbol: classNameReceiverNominalSymbol,
                isFlowReceiver: isFlowReceiver,
                flowElementType: flowElementType,
                invisibleCandidates: invisible,
                isSuperCall: isSuperCall,
                locals: &locals
            ))
        }

        return (candidates, nil)
    }
}
// swiftlint:enable cyclomatic_complexity file_length function_body_length
