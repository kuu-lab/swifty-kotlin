// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func filterIterableForEachCandidates(
        _ candidates: inout [SymbolID],
        request: MemberCallInferenceRequest,
        lookupReceiverType: TypeID
    ) {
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
        if request.calleeName == request.knownNames.withDefault,
           ReceiverClassifier(sema: request.sema, interner: request.interner).isMutableMapType(lookupReceiverType)
        {
            let mutableMapCandidates = candidates.filter { candidate in
                guard request.sema.symbols.isSourceBackedSymbol(candidate),
                      let signature = request.sema.symbols.functionSignature(for: candidate),
                      let receiver = signature.receiverType,
                      let receiverSymbol = driver.helpers.nominalSymbol(of: receiver, types: request.sema.types),
                      let symbol = request.sema.symbols.symbol(receiverSymbol)
                else {
                    return false
                }
                return symbol.fqName == request.knownNames.kotlinCollectionsMutableMapFQName
            }
            if !mutableMapCandidates.isEmpty {
                candidates = mutableMapCandidates
            }
        }
        if request.calleeName == request.knownNames.coerceIn,
           !request.args.contains(where: { request.sema.bindings.isFloatingPointRangeExpr($0.expr) })
        {
            candidates.removeAll { candidate in
                guard let signature = request.sema.symbols.functionSignature(for: candidate),
                      signature.typeParameterSymbols.count == 1,
                      signature.parameterTypes.count == 1,
                      let (_, parameterSymbol) = resolveClassTypeSymbol(
                          signature.parameterTypes[0], sema: request.sema
                      )
                else {
                    return false
                }
                return parameterSymbol.name == request.knownNames.closedFloatingPointRange
            }
        }
        if request.calleeName == request.knownNames.coerceIn,
           request.args.contains(where: { request.sema.bindings.isFloatingPointRangeExpr($0.expr) })
        {
            let genericRangeCandidates = request.sema.symbols.lookupByShortName(request.calleeName).filter { candidate in
                guard let symbol = request.sema.symbols.symbol(candidate),
                      symbol.kind == .function,
                      request.sema.symbols.isSourceBackedSymbol(candidate),
                      let signature = request.sema.symbols.functionSignature(for: candidate),
                      signature.typeParameterSymbols.count == 1,
                      signature.parameterTypes.count == 1,
                      let (_, parameterSymbol) = resolveClassTypeSymbol(
                          signature.parameterTypes[0], sema: request.sema
                      )
                else {
                    return false
                }
                return parameterSymbol.name == request.knownNames.closedFloatingPointRange
            }
            candidates.append(contentsOf: genericRangeCandidates.filter { !candidates.contains($0) })
        }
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
        hasLeadingLocaleArgument: Bool,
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
            // The Array bulk mutation is a Kotlin extension on JVM. The native
            // MutableSet shortcut would otherwise shadow user extensions.
            if request.sema.requiresResolvedLibraryCalls,
               let symbol = request.ctx.cachedSymbol(candidate), symbol.flags.contains(.synthetic),
               symbol.fqName == request.knownNames.kotlinCollectionsMutableSetFQName + [request.knownNames.addAll],
               let parameter = request.sema.symbols.functionSignature(for: candidate)?.parameterTypes.first,
               let (_, parameterSymbol) = resolveClassTypeSymbol(parameter, sema: request.sema),
               parameterSymbol.fqName == request.knownNames.kotlinArrayFQName
            { return false }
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
        let memberName = request.interner.resolve(request.calleeName)
        let nullableAnyFallbackShape = !isClassNameReceiver
            && !request.safeCall
            && request.args.isEmpty
            && request.explicitTypeArgs.isEmpty
            && request.ast.arena.isExplicitCall(request.id)
            && request.sema.types.nullability(of: receiverType) == .nullable
            && (memberName == "toString" || memberName == "hashCode")
        let applicableNullableExtensionCandidates: [SymbolID] = nullableAnyFallbackShape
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
            ).filter { candidate in
                guard let signature = request.sema.symbols.functionSignature(for: candidate),
                      signature.parameterTypes.isEmpty,
                      let declaredReceiver = signature.receiverType,
                      request.sema.types.nullability(of: declaredReceiver) == .nullable
                else {
                    return false
                }
                return request.sema.types.isSubtype(receiverType, declaredReceiver)
            }
            : []
        let hasApplicableNullableExtension = nullableAnyFallbackShape
            && (!applicableNullableExtensionCandidates.isEmpty
                || visible.contains(where: { candidate in
                    guard let signature = request.sema.symbols.functionSignature(for: candidate),
                          signature.parameterTypes.isEmpty,
                          let declaredReceiver = signature.receiverType,
                          request.sema.types.nullability(of: declaredReceiver) == .nullable
                    else {
                        return false
                    }
                    return request.sema.types.isSubtype(receiverType, declaredReceiver)
                }))
        if let resultType = NullableAnyExtensionFallbackPolicy.resultType(
            isClassNameReceiver: isClassNameReceiver,
            safeCall: request.safeCall,
            hasArguments: !request.args.isEmpty,
            hasExplicitTypeArguments: !request.explicitTypeArgs.isEmpty,
            isExplicitCall: request.ast.arena.isExplicitCall(request.id),
            hasInvisibleCandidates: !invisible.isEmpty,
            receiverNullable: request.sema.types.nullability(of: receiverType) == .nullable,
            memberName: memberName,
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
        if request.calleeName == request.knownNames.take {
            candidates = preferListTakeCandidates(
                candidates,
                receiverType: lookupReceiverType,
                sema: request.sema,
                interner: request.interner
            )
        }
        if request.calleeName == request.knownNames.unzip {
            candidates = preferListUnzipCandidates(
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
        if hasLeadingLocaleArgument {
            candidates.removeAll { candidate in
                isSyntheticStringFormatCandidate(candidate, sema: request.sema, interner: request.interner)
            }
        }
        if request.calleeName == request.knownNames.trimMargin {
            let receiverTypeForCheck = request.safeCall
                ? request.sema.types.makeNonNullable(lookupReceiverType)
                : lookupReceiverType
            if request.sema.types.isSubtype(receiverTypeForCheck, request.sema.types.stringType) {
                if !request.explicitTypeArgs.isEmpty {
                    request.ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0002",
                        "No viable overload found for call.",
                        range: request.range
                    )
                    request.sema.bindings.bindExprType(request.id, type: request.sema.types.errorType)
                    return (candidates, request.sema.types.errorType)
                }
                let trimMarginFQName = request.knownNames.kotlinTextPackage + [request.calleeName]
                let chosen = request.sema.symbols.lookupAll(fqName: trimMarginFQName).first(where: { symbolID in
                    guard let signature = request.sema.symbols.functionSignature(for: symbolID),
                          signature.receiverType == request.sema.types.stringType
                    else {
                        return false
                    }
                    switch request.args.count {
                    case 0:
                        return signature.parameterTypes.isEmpty
                    case 1:
                        return signature.parameterTypes.count == 1
                            && request.sema.types.isSubtype(request.sema.types.makeNonNullable(argTypes[0]), signature.parameterTypes[0])
                    default:
                        return false
                    }
                })
                if let chosen {
                    let returnType = bindCallAndResolveReturnType(
                        request.id,
                        chosen: chosen,
                        resolved: ResolvedCall(
                            chosenCallee: chosen,
                            substitutedTypeArguments: [:],
                            parameterMapping: request.args.isEmpty ? [:] : [0: 0],
                            diagnostic: nil
                        ),
                        sema: request.sema
                    )
                    let finalType = request.safeCall ? request.sema.types.makeNullable(returnType) : returnType
                    request.sema.bindings.bindExprType(request.id, type: finalType)
                    return (candidates, finalType)
                }
            }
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
                isNullLiteralReceiver: isNullLiteralReceiver,
                isFlowReceiver: isFlowReceiver,
                flowElementType: flowElementType,
                hasLeadingLocaleArgument: hasLeadingLocaleArgument,
                invisibleCandidates: invisible,
                isSuperCall: isSuperCall,
                locals: &locals
            ))
        }

        return (candidates, nil)
    }
}
// swiftlint:enable cyclomatic_complexity file_length function_body_length
