// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    private func isExplicitlyImportedCompanionMember(
        candidateFQName: [InternedString],
        candidateName: InternedString,
        containingFQName: [InternedString],
        ctx: TypeInferenceContext
    ) -> Bool {
        guard let file = ctx.currentASTFile else {
            return false
        }
        let elidedCompanionPath = containingFQName + [candidateName]
        return file.imports.contains { importDecl in
            if importDecl.isWildcard {
                return importDecl.path + [candidateName] == candidateFQName
            }
            return importDecl.path == candidateFQName
                || importDecl.path == elidedCompanionPath
        }
    }

    private func availableImplicitContextTypes(in ctx: TypeInferenceContext) -> [TypeID] {
        ctx.contextReceiverTypes
            + ctx.implicitReceiverStack.map(\.type)
            + ctx.outerReceiverTypes.map(\.type)
            + (ctx.implicitReceiverType.map { [$0] } ?? [])
            + ctx.implicitReceiverMemberLookupEntries().map(\.type)
    }

    private func isContextParameterAvailable(
        _ requiredType: TypeID,
        index: Int,
        explicitlyProvided: [Int: Int],
        availableTypes: [TypeID],
        sema: SemaModule
    ) -> Bool {
        if explicitlyProvided.values.contains(index) {
            return true
        }
        if sema.types.typeContainsAnyTypeParam(requiredType) {
            return !availableTypes.isEmpty
        }
        return availableTypes.contains { availableType in
            sema.types.isSubtype(
                sema.types.makeNonNullable(availableType),
                sema.types.makeNonNullable(requiredType)
            )
        }
    }

    func contextApplicableCallCandidates(
        _ candidates: [SymbolID],
        ctx: TypeInferenceContext,
        argumentLabels: [InternedString?] = []
    ) -> [SymbolID] {
        let sema = ctx.sema
        let availableContextTypes = availableImplicitContextTypes(in: ctx)
        return candidates.filter { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate) else {
                return true
            }
            guard let explicitContextArguments = ctx.resolver.explicitContextParameterArgumentMapping(
                signature: signature,
                argumentLabels: argumentLabels,
                symbols: sema.symbols
            ) else {
                return false
            }
            return signature.contextParameterTypes.enumerated().allSatisfy { contextIndex, requiredType in
                isContextParameterAvailable(
                    requiredType, index: contextIndex, explicitlyProvided: explicitContextArguments,
                    availableTypes: availableContextTypes, sema: sema
                )
            }
        }
    }

    func firstContextParameterType(
        in candidates: [SymbolID],
        ctx: TypeInferenceContext,
        argumentLabels: [InternedString?] = []
    ) -> TypeID? {
        let sema = ctx.sema
        let availableContextTypes = availableImplicitContextTypes(in: ctx)
        return candidates.compactMap { candidate -> TypeID? in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let explicitlyProvided = ctx.resolver.explicitContextParameterArgumentMapping(
                      signature: signature,
                      argumentLabels: argumentLabels,
                      symbols: sema.symbols
                  )
            else {
                return nil
            }
            return signature.contextParameterTypes.enumerated().first { index, requiredType in
                !isContextParameterAvailable(
                    requiredType, index: index, explicitlyProvided: explicitlyProvided,
                    availableTypes: availableContextTypes, sema: sema
                )
            }?.element
        }.first
    }

    func resolveCallExprCandidates(
        _ id: ExprID,
        calleeID: ExprID,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        calleeName: InternedString?,
        candidates: [SymbolID],
        constructorTypeAlias: SymbolID?,
        typeAliasConstructor: TypeAliasConstructorContext?,
        typeNameCompanionInvokeCandidates: Set<SymbolID>,
        typeNameCompanionInvokeReceiverType: TypeID?,
        callImplicitReceiverType: TypeID?,
        memberExtensionReceiverMarks: [SymbolID: SymbolID],
        mergedImplicitReceiverMembers: [SymbolID],
        knownApplicableImplicitMembers: Set<SymbolID>,
        preferredInheritedNestedConstructors: Set<SymbolID>,
        outerNestedConstructorFallbacks: Set<SymbolID>,
        expectedTypeOverrides: [Int: TypeID],
        projectedNestedExpectedTypes: [Int: TypeID],
        preparedArgs: PreparedCallArguments,
        argTypes: [TypeID]
    ) -> TypeID? {
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        if ctx.annotationConstructionTarget?.call == id {
            let invalidClassLiterals = zip(args, argTypes).compactMap { argument, type -> ExprID? in
                guard type == sema.types.errorType,
                      case let .callableRef(_, member, _) = ast.arena.expr(argument.expr),
                      member == knownNames.className
                else { return nil }
                return argument.expr
            }
            if !invalidClassLiterals.isEmpty {
                for argument in invalidClassLiterals {
                    sema.diagnostics.error(
                        "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST",
                        "Annotation arguments must be compile-time constants.",
                        range: ast.arena.exprRange(argument)
                    )
                }
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
        }

        let argumentLabels = args.map(\.label)
        let contextApplicableCandidates = contextApplicableCallCandidates(
            candidates, ctx: ctx, argumentLabels: argumentLabels
        )
        var resolvedCandidates: [SymbolID]
        if !contextApplicableCandidates.isEmpty {
            resolvedCandidates = contextApplicableCandidates
        } else if let missingType = firstContextParameterType(
            in: candidates, ctx: ctx, argumentLabels: argumentLabels
        ) {
            sema.diagnostics.error(
                "KSWIFTK-SEMA-CTX-002",
                "No context value is available for parameter type '\(sema.types.renderType(missingType))'.",
                range: range
            )
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        } else {
            resolvedCandidates = candidates
        }

        if !resolvedCandidates.isEmpty {
            let isCoroutineBuilderCandidate: (SymbolID) -> Bool = { candidate in
                guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                let externalLinkName = sema.symbols.externalLinkName(for: candidate)
                return externalLinkName == "kk_coroutine_scope_async"
                    || externalLinkName == "kk_with_timeout"
                    || externalLinkName == "kk_with_timeout_or_null_throwing"
                    || sema.symbols.isSourceBackedSymbol(candidate)
                    && (symbol.name == knownNames.coroutineScope || symbol.name == knownNames.supervisorScope)
                    && symbol.fqName.dropLast() == [interner.intern("kotlinx"), interner.intern("coroutines")][...]
                    || symbol.flags.contains(.synthetic)
                    && symbol.fqName.dropLast() == [interner.intern("kotlinx"), interner.intern("coroutines")][...]
                    && knownNames.coroutineBuilderNames.contains(symbol.name)
            }
            // Nested class member scopes are chained lexically, so a bare
            // member call can arrive here with a candidate owned by an outer
            // class. Resolve it against that enclosing receiver's type rather
            // than the inner class's implicit receiver.
            // Object-literal outer receivers carry a capture symbol; leave
            // those to the later implicit-receiver tower so KIR can load
            // `this@Outer` from the captured field (kuu_544).
            var callImplicitReceiverType = ctx.outerReceiverTypes.reversed().first { outerReceiver in
                guard outerReceiver.symbol == nil,
                      let outerClass = resolveClassType(outerReceiver.type, sema: sema)?.classSymbol
                else {
                    return false
                }
                return resolvedCandidates.contains { candidate in
                    sema.symbols.parentSymbol(for: candidate) == outerClass
                }
            }?.type ?? resolvedCandidates.lazy.compactMap { candidate -> TypeID? in
                guard let owner = sema.symbols.parentSymbol(for: candidate),
                      let containingClass = sema.symbols.parentSymbol(for: owner),
                      sema.symbols.companionObjectSymbol(for: containingClass) == owner,
                      let receiverType = sema.symbols.functionSignature(for: candidate)?.receiverType,
                      resolveClassType(receiverType, sema: sema)?.classSymbol == owner,
                      let candidateSymbol = sema.symbols.symbol(candidate),
                      let containingSymbol = sema.symbols.symbol(containingClass)
                else {
                    return nil
                }
                // Companion members are implicitly receivable only from
                // inside the companion's owner class or — for members
                // declared inside the class — through an explicit import
                // such as `import Foo.answer`. A top-level `X.Companion`
                // extension must not fabricate that receiver in unrelated
                // scopes, or `Long.Companion.min` would resolve a bare
                // `min(1, 2)` with no import (KUU-3977); importing the
                // extension cannot substitute for the missing receiver.
                if candidateSymbol.fqName.starts(with: containingSymbol.fqName),
                   self.isExplicitlyImportedCompanionMember(
                       candidateFQName: candidateSymbol.fqName,
                       candidateName: candidateSymbol.name,
                       containingFQName: containingSymbol.fqName,
                       ctx: ctx
                   )
                {
                    return receiverType
                }
                var ancestor = ctx.enclosingClassSymbol
                var seenAncestors: Set<SymbolID> = []
                while let current = ancestor, seenAncestors.insert(current).inserted {
                    if sema.types.isNominalSubtypeSymbol(current, of: containingClass) {
                        return receiverType
                    }
                    ancestor = sema.symbols.parentSymbol(for: current)
                }
                return nil
            }.first ?? callImplicitReceiverType
            if ctx.builderInference?.isFinalized == false,
               let calleeName,
               resolvedCandidates.allSatisfy({ sema.symbols.functionSignature(for: $0)?.receiverType != nil }) {
                // Dispatch and extension receivers may come from different
                // tower entries, e.g. an object in a nested scope lambda and
                // an outer builder receiver.
                let hidden = ctx.dslHiddenImplicitReceiverTypes()
                let receivers = (callImplicitReceiverType.map { [$0] } ?? [])
                    + ctx.implicitReceiverMemberLookupEntries().map(\.type)
                var seen: Set<TypeID> = []
                for receiver in receivers where !hidden.contains(receiver) && seen.insert(receiver).inserted {
                    let receiverCandidates = resolvedCandidates.filter { candidate in
                        callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: receiver, ctx: ctx)
                            && !isUnsafeNullableImplicitReceiverCall(
                                candidate, supplyingReceiverType: receiver, argCount: args.count,
                                sema: sema, interner: interner
                            )
                    }
                    guard !receiverCandidates.isEmpty else { continue }
                    if let result = inferPostponedImplicitReceiverExtension(
                        id, candidates: receiverCandidates, implicitReceiver: receiver,
                        args: args, argumentTypes: argTypes, range: range, calleeName: calleeName,
                        explicitTypeArgs: explicitTypeArgs, expectedType: expectedType, ctx: ctx
                    ) {
                        return result
                    }
                    // An already suitable nearer receiver must not leak type
                    // evidence from an unrelated outer builder receiver.
                    break
                }
            }
            // The earlier scope probe has no type for a nested call.
            // Retry ordinary scope preference with already prepared fixed
            // results or an actual lower-context witness. Other contextual
            // inputs retain candidate-specific reinference below.
            var candidateExpectedTypeOverrides = expectedTypeOverrides
            if let receiver = callImplicitReceiverType,
               implicitReceiverMayForbidProjectedWrite(receiver, sema: sema),
               ctx.builderInference == nil, args.count == argTypes.count,
               (!projectedNestedExpectedTypes.isEmpty || args.indices.contains(where: {
                   isBoundFixedReturnWriteInput(args[$0].expr, type: argTypes[$0], ctx: ctx)
               })) {
                let applicable = resolvedCandidates.filter { candidate in
                    guard let signature = sema.symbols.functionSignature(for: candidate),
                          let mapping = parameterMappingForCallArguments(
                              args, in: signature, callRange: range, ctx: ctx
                          )
                    else { return true }
                    return implicitProjectedMemberWriteDiagnostic(
                        candidate: candidate, receiverType: receiver,
                        args: args, argumentTypes: argTypes, parameterMapping: mapping,
                        range: range, projectedNestedExpectedTypes: projectedNestedExpectedTypes, ctx: ctx
                    ) == nil
                }
                if applicable.isEmpty {
                    let memberCandidates = resolvedCandidates
                    preferScopeCandidatesForInapplicableImplicitMembers(
                        args: args, callRange: range, calleeName: calleeName,
                        scopeCandidates: [], candidates: &resolvedCandidates,
                        receiverType: &callImplicitReceiverType, ctx: ctx, locals: locals,
                        pretypedArgumentTypes: Dictionary(
                            uniqueKeysWithValues: argTypes.enumerated().map { ($0.offset, $0.element) }
                        ),
                        projectedNestedExpectedTypes: projectedNestedExpectedTypes
                    )
                    if resolvedCandidates != memberCandidates {
                        for index in projectedNestedExpectedTypes.keys {
                            candidateExpectedTypeOverrides[index] = nil
                        }
                    }
                } else {
                    resolvedCandidates = applicable
                }
            }
            let candidateSpecificNestedCallTypes = candidateSpecificNestedCallArgumentTypes(
                candidates: resolvedCandidates,
                args: args,
                originalArgumentTypes: argTypes,
                fixedFunctionArguments: preparedArgs.fixedFunctionArguments,
                originalExpectedTypeOverrides: candidateExpectedTypeOverrides,
                explicitTypeArgs: explicitTypeArgs,
                implicitReceiverType: callImplicitReceiverType,
                callRange: range,
                lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
                ctx: ctx,
                locals: locals
            )
            if let candidateSpecificNestedCallTypes {
                resolvedCandidates.removeAll {
                    candidateSpecificNestedCallTypes.inapplicableCandidates.contains($0)
                }
            }
            let inheritedNestedConstructors = resolvedCandidates.filter {
                preferredInheritedNestedConstructors.contains($0)
            }
            let outerConstructorFallbacks = resolvedCandidates.filter {
                outerNestedConstructorFallbacks.contains($0)
            }
            func makeConstructorProbeCall() -> CallExpr {
                CallExpr(
                    range: range,
                    calleeName: calleeName ?? InternedString(),
                    args: zip(args, preparedArgs.argTypes).map { argument, type in
                        CallArg.source(argument, type: type, callRange: range, ast: ast)
                    },
                    explicitTypeArgs: explicitTypeArgs
                )
            }
            if !inheritedNestedConstructors.isEmpty, !outerConstructorFallbacks.isEmpty {
                let constructorCall = makeConstructorProbeCall()
                let inheritedProbe = ctx.resolver.probeCall(
                    candidates: inheritedNestedConstructors,
                    call: constructorCall,
                    expectedType: expectedType,
                    implicitReceiverType: callImplicitReceiverType,
                    candidateArgumentTypes: candidateSpecificNestedCallTypes?.argumentTypesByCandidate ?? [:],
                    ctx: sema
                )
                let retained = requireLeanResult(LeanParser.selectAfterInheritedConstructorProbe(
                    outerFallbackMembership: resolvedCandidates.map { outerNestedConstructorFallbacks.contains($0) },
                    hasViableInherited: !inheritedProbe.viableCandidates.isEmpty
                ))
                resolvedCandidates = retained.map { resolvedCandidates[$0] }
            }
            var resolvedTypeNameInvokeCandidates = typeNameCompanionInvokeCandidates.intersection(
                resolvedCandidates
            )
            let constructors = resolvedCandidates.filter {
                sema.symbols.symbol($0)?.kind == .constructor
            }
            if !constructors.isEmpty, !resolvedTypeNameInvokeCandidates.isEmpty {
                let constructorCall = makeConstructorProbeCall()
                let constructorProbe = ctx.resolver.probeCall(
                    candidates: constructors,
                    call: constructorCall,
                    expectedType: nil,
                    candidateArgumentTypes: candidateSpecificNestedCallTypes?.argumentTypesByCandidate ?? [:],
                    ctx: sema
                )
                if !constructorProbe.viableCandidates.isEmpty {
                    resolvedCandidates.removeAll { resolvedTypeNameInvokeCandidates.contains($0) }
                    resolvedTypeNameInvokeCandidates.removeAll()
                }
            }
            resolvedCandidates = preferApplicableExplicitTopLevelImportTier(
                candidates: resolvedCandidates,
                args: args,
                argTypes: argTypes,
                range: range,
                calleeName: calleeName,
                explicitTypeArgs: explicitTypeArgs,
                expectedType: expectedType,
                implicitReceiverType: callImplicitReceiverType,
                candidateArgumentTypes: candidateSpecificNestedCallTypes?.argumentTypesByCandidate ?? [:],
                hasApplicableImplicitMembers: !knownApplicableImplicitMembers.isEmpty,
                ctx: ctx
            )
            resolvedTypeNameInvokeCandidates.formIntersection(resolvedCandidates)
            let isCoroutineBuilderWithHardcodedAnyReturn = resolvedCandidates.contains { candidate in
                isCoroutineBuilderCandidate(candidate)
                    && sema.symbols.externalLinkName(for: candidate) != "kk_with_timeout"
                    && sema.symbols.externalLinkName(for: candidate) != "kk_with_timeout_or_null_throwing"
            }
            let resolverExpectedType = isCoroutineBuilderWithHardcodedAnyReturn ? nil : expectedType
            var resolvedImplicitReceiverType = callImplicitReceiverType
            let resolutionDiagnosticsCheckpoint = ctx.sema.diagnostics.checkpoint()
            var resolved = resolveCallRespectingLambdaReturnType(
                candidates: resolvedCandidates,
                args: args,
                argTypes: argTypes,
                range: range,
                calleeName: calleeName ?? InternedString(),
                explicitTypeArgs: explicitTypeArgs,
                typeAliasConstructor: typeAliasConstructor,
                expectedType: resolverExpectedType,
                implicitReceiverType: callImplicitReceiverType,
                bindsObjectDispatchReceiver: true,
                additionalDispatchReceiverTypes: typeNameCompanionInvokeReceiverType.map { [$0] } ?? [],
                additionalBoundObjectDispatchReceiverCandidates: resolvedTypeNameInvokeCandidates,
                candidateArgumentTypes: candidateSpecificNestedCallTypes?.argumentTypesByCandidate ?? [:],
                lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
                inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
                blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
                hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
                ctx: ctx
            )
            let hasUninferredLinkedHashMapArgument = args.indices.contains { index in
                !preparedArgs.lambdaLiteralIndices.contains(index)
                    && index < argTypes.count
                    && isReinferableLinkedHashMapConstructor(args[index].expr, ctx: ctx)
            }
            if hasUninferredLinkedHashMapArgument,
               let retried = retryResolutionReinferringNestedCallArguments(
                   candidates: resolvedCandidates,
                   args: args,
                   argTypes: argTypes,
                   range: range,
                   calleeName: calleeName ?? InternedString(),
                   explicitTypeArgs: explicitTypeArgs,
                   expectedType: resolverExpectedType,
                   implicitReceiverType: callImplicitReceiverType,
                   bindsObjectDispatchReceiver: true,
                   additionalDispatchReceiverTypes: typeNameCompanionInvokeReceiverType.map { [$0] } ?? [],
                   additionalBoundObjectDispatchReceiverCandidates: resolvedTypeNameInvokeCandidates,
                   lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
                   inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
                   blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
                   hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
                   ctx: ctx,
                   locals: &locals
               )
            {
                ctx.sema.diagnostics.rollback(to: resolutionDiagnosticsCheckpoint)
                resolved = retried
                resolvedImplicitReceiverType = callImplicitReceiverType
            }
            if resolved.diagnostic?.code == "KSWIFTK-SEMA-0003",
               containsUnresolvedMemberDiagnostic(in: args.map(\.expr), ast: ast, sema: sema)
            {
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
            if let diagnostic = resolved.diagnostic,
               !knownApplicableImplicitMembers.isEmpty,
               resolvedCandidates.allSatisfy({ knownApplicableImplicitMembers.contains($0) })
            {
                ctx.sema.diagnostics.emit(diagnostic)
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
            if resolved.diagnostic != nil, typeAliasConstructor == nil {
                if let calleeName,
                   let recovered = tryBindImplicitReceiverMemberCallForInapplicableScopeCandidates(
                       id,
                       calleeName: calleeName,
                       args: args,
                       argTypes: argTypes,
                       range: range,
                       explicitTypeArgs: explicitTypeArgs,
                       expectedType: expectedType,
                       scopeCandidates: resolvedCandidates,
                       ctx: ctx
                   )
                {
                    return recovered
                }
                if mergedImplicitReceiverMembers.count == 1,
                   let bestCandidate = mergedImplicitReceiverMembers.first,
                   let signature = sema.symbols.functionSignature(for: bestCandidate),
                   callImplicitReceiverType.map({
                       !isUnsafeNullableImplicitReceiverCall(
                           bestCandidate, supplyingReceiverType: $0,
                           argCount: args.count, sema: sema, interner: interner
                       )
                   }) ?? true,
                   !narrowedCallCandidates(
                       candidates: [bestCandidate], args: args, callRange: range,
                       inferredNonLambdaArgTypes: Dictionary(uniqueKeysWithValues: argTypes.enumerated().map {
                           ($0.offset, $0.element)
                       }),
                       receiverType: callImplicitReceiverType, forImplicitMemberApplicability: true, ctx: ctx
                   ).isEmpty,
                   let calleeName
                {
                    if signature.classTypeParameterCount > 0 {
                        if let receiver = callImplicitReceiverType,
                           let result = bindClassOnlyImplicitReceiverMemberFallback(
                               id, chosen: bestCandidate, calleeName: calleeName,
                               args: args, argTypes: argTypes, range: range,
                               receiverType: receiver, explicitTypeArgs: explicitTypeArgs, ctx: ctx
                           ) {
                            return result
                        }
                    } else {
                        // The merged implicit-receiver member failed constraint
                        // solving — e.g. `FlowCollector<R>.emit` inside
                        // `transform`, where `R` is an outer call's type parameter
                        // opaque to this resolver. The general member path below
                        // would still bind such a lone member leniently; mirror
                        // that fallback here so the call is not hard-errored.
                        // Concrete argument mismatches must still be rejected.
                        var mapping: [Int: Int] = [:]
                        for i in args.indices { mapping[i] = i }
                        sema.bindings.bindCall(
                            id,
                            binding: CallBinding(
                                chosenCallee: bestCandidate,
                                substitutedTypeArguments: [],
                                parameterMapping: mapping
                            )
                        )
                        sema.bindings.bindCallableTarget(id, target: .symbol(bestCandidate))
                        sema.bindings.markImplicitReceiverMember(id, name: calleeName)
                        let resultType = signature.returnType
                        sema.bindings.bindExprType(id, type: resultType)
                        return resultType
                    }
                }
                let callablePropertyEntryIndex = calleeName.flatMap { name in
                    applicableImplicitReceiverCallablePropertyEntryIndex(
                        named: name,
                        argCount: args.count,
                        arityPolicy: ast.arena.isReceiverExpressionArgsCall(id)
                            ? .receiverMustBePresent : .receiverOptionallyExplicit,
                        locals: locals,
                        ctx: ctx
                    )
                }
                let firstSymbolReceiverEntryIndex = ctx.implicitReceiverMemberLookupEntries()
                    .firstIndex { $0.symbol != nil }
                let outerExtensionBlockedByCallableProperty = callablePropertyEntryIndex.map { propertyIndex in
                    firstSymbolReceiverEntryIndex.map { propertyIndex <= $0 } ?? true
                } ?? false
                if resolved.diagnostic?.code == "KSWIFTK-SEMA-0002"
                       || resolved.diagnostic?.code == "KSWIFTK-SEMA-0473"
                       || resolved.diagnostic?.code == "KSWIFTK-SEMA-0480",
                   let calleeName,
                   !outerExtensionBlockedByCallableProperty,
                   let recovered = resolveOuterImplicitReceiverExtensionCall(
                       candidates: resolvedCandidates,
                       args: args,
                       preparedArgs: preparedArgs,
                       range: range,
                       calleeName: calleeName,
                       explicitTypeArgs: explicitTypeArgs,
                       expectedType: resolverExpectedType,
                       ctx: ctx
                   )
                {
                    resolved = recovered.resolved
                    if resolved.chosenCallee != nil {
                        sema.bindings.markImplicitReceiverMember(id, name: calleeName)
                        sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: recovered.receiverSymbol)
                    } else if let diagnostic = resolved.diagnostic {
                        ctx.sema.diagnostics.emit(diagnostic)
                        sema.bindings.bindExprType(id, type: sema.types.errorType)
                        return sema.types.errorType
                    }
                }
                if resolved.diagnostic != nil,
                   let calleeName,
                   let receiverType = ctx.implicitReceiverType,
                   callablePropertyEntryIndex != 0,
                   let recovered = tryBindImplicitReceiverSyntheticExtensionCall(
                       id,
                       calleeName: calleeName,
                       receiverType: receiverType,
                       args: args,
                       range: range,
                       ctx: ctx,
                       locals: &locals,
                       expectedType: expectedType,
                       explicitTypeArgs: explicitTypeArgs
                   )
                {
                    return recovered
                }
                if resolved.diagnostic != nil,
                   let retried = retryResolutionReinferringNestedCallArguments(
                       candidates: resolvedCandidates,
                       args: args,
                       argTypes: argTypes,
                       range: range,
                       calleeName: calleeName ?? InternedString(),
                       explicitTypeArgs: explicitTypeArgs,
                       expectedType: resolverExpectedType,
                       implicitReceiverType: ctx.implicitReceiverType,
                       bindsObjectDispatchReceiver: true,
                       lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
                       inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
                       blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
                       hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
                       ctx: ctx,
                       locals: &locals
                   ) {
                    resolved = retried
                    resolvedImplicitReceiverType = ctx.implicitReceiverType
                }
                // The innermost scope tier produced no viable — or only
                // inaccessible — candidates. Kotlin's call tower continues to
                // outer tiers in that case: a package-level `minOf(Long, Int)`
                // must not hide the default-imported `kotlin.math.minOf` for
                // `(Long, Long)` arguments, and a bundled-internal overload a
                // module cannot call must not report 'cannot access' when a
                // visible outer overload applies. Lambda arguments carry
                // per-candidate expected types, so only retry plain calls.
                if let calleeName,
                   resolved.diagnostic?.code == "KSWIFTK-SEMA-0002"
                       || resolved.diagnostic?.code == "KSWIFTK-SEMA-0044"
                       || resolved.diagnostic?.code == "KSWIFTK-SEMA-0473"
                       || resolved.diagnostic?.code == "KSWIFTK-SEMA-0480",
                   !args.contains(where: { isLambdaOrCallableRefArg($0.expr, ast: ast) })
                {
                    let mergedCandidates = ctx.scope.lookupMergingChain(calleeName).filter { candidate in
                        !resolvedCandidates.contains(candidate)
                            && !ctx.isCandidateBlockedByDslMarker(candidate)
                            && [.function, .constructor].contains(ctx.cachedSymbol(candidate)?.kind)
                    }
                    let visibleOuterCandidates = ctx.filterByVisibility(mergedCandidates).visible
                    let preferredOuterTier: [SymbolID]
                    // Reuse the prepared types only when no recorded or
                    // syntactically deferred input needs a new expected type.
                    if candidateSpecificNestedCallTypes == nil, expectedTypeOverrides.isEmpty,
                       preparedArgs.lambdaLiteralIndices.isEmpty, preparedArgs.inputOnlyLambdaIndices.isEmpty,
                       !preparedArgs.blockedLambdaRefinement,
                       !preparedArgs.hasUnresolvableImplicitLambdaParameter,
                       !args.contains(where: { argument in
                           argument.isSpread || argument.isTrailingLambda
                               || ast.arena.isAnonymousFunction(argument.expr)
                               || isInferableNestedCallExpr(argument.expr, ast: ast)
                       }),
                       argTypes.count == args.count, !argTypes.contains(sema.types.errorType),
                       !visibleOuterCandidates.isEmpty {
                        let call = preparedResolverCall(
                            candidates: visibleOuterCandidates,
                            args: args, argTypes: argTypes, range: range,
                            calleeName: calleeName, explicitTypeArgs: explicitTypeArgs,
                            bindsObjectDispatchReceiver: true, ctx: ctx
                        )
                        let viable = Set(ctx.resolver.probeCall(
                            candidates: visibleOuterCandidates, call: call, expectedType: nil,
                            implicitReceiverType: callImplicitReceiverType, ctx: sema
                        ).viableCandidates.map(\.symbol))
                        preferredOuterTier = ctx.valueScopeLookup(calleeName, matching: viable.contains).matches
                    } else {
                        preferredOuterTier = []
                    }
                    let outerTierCandidates = preferredOuterTier.isEmpty ? visibleOuterCandidates : preferredOuterTier
                    if !outerTierCandidates.isEmpty {
                        let retried = resolveCallRespectingLambdaReturnType(
                            candidates: outerTierCandidates,
                            args: args,
                            argTypes: argTypes,
                            range: range,
                            calleeName: calleeName,
                            explicitTypeArgs: explicitTypeArgs,
                            expectedType: expectedType,
                            implicitReceiverType: callImplicitReceiverType,
                            bindsObjectDispatchReceiver: true,
                            lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
                            inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
                            blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
                            hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
                            ctx: ctx
                        )
                        if (retried.chosenCallee != nil && retried.diagnostic == nil)
                            || (!preferredOuterTier.isEmpty && retried.diagnostic?.code == "KSWIFTK-SEMA-0003") {
                            resolved = retried
                        }
                    }
                }
            }
            if resolved.diagnostic == nil, resolved.chosenCallee != nil {
                let expectedTypes = selectedNestedCallExpectedTypes(
                    candidateSpecificNestedCallTypes, resolved: resolved, args: args, ctx: ctx
                )
                for (index, expectedArgumentType) in expectedTypes.sorted(by: { $0.key < $1.key }) {
                    var probeContext = ctx
                    if case .callableRef = ast.arena.expr(args[index].expr) {
                        probeContext.isCallableReferenceArgument = true
                    }
                    recheckSelectedNestedArgumentDiagnostics(
                        in: ast.arena.exprRange(args[index].expr), sema: sema
                    ) {
                        driver.inferExpr(
                            args[index].expr, ctx: probeContext, locals: &locals,
                            expectedType: expectedArgumentType
                        )
                    }
                }
            }
            if resolved.diagnostic == nil,
               let chosen = resolved.chosenCallee,
               let chosenSignature = sema.symbols.functionSignature(for: chosen)
            {
                let typeVarBySymbol = sema.types.makeTypeVarBySymbol(
                    chosenSignature.typeParameterSymbols
                )
                for index in preparedArgs.lambdaLiteralIndices {
                    guard let parameterIndex = resolved.parameterMapping[index],
                          chosenSignature.parameterTypes.indices.contains(parameterIndex),
                          argTypes.indices.contains(index),
                          case let .functionType(expectedFunction) = sema.types.kind(
                              of: chosenSignature.parameterTypes[parameterIndex]
                          ),
                          expectedFunction.receiver != nil,
                          case let .functionType(argumentFunction) = sema.types.kind(
                              of: argTypes[index]
                          ),
                          argumentFunction.receiver == nil
                    else {
                        continue
                    }
                    let expectedArgumentType = sema.types.substituteTypeParameters(
                        in: chosenSignature.parameterTypes[parameterIndex],
                        substitution: resolved.substitutedTypeArguments,
                        typeVarBySymbol: typeVarBySymbol
                    )
                    let diagnosticsCheckpoint = sema.diagnostics.checkpoint()
                    let argumentRange = ast.arena.exprRange(args[index].expr)
                    let removedDiagnostics = argumentRange.map {
                        sema.diagnostics.removeErrorDiagnostics(containedIn: $0)
                    } ?? []
                    let argumentType = driver.inferExpr(
                        args[index].expr,
                        ctx: ctx,
                        locals: &locals,
                        expectedType: expectedArgumentType
                    )
                    let emittedError = sema.diagnostics.diagnostics
                        .dropFirst(diagnosticsCheckpoint)
                        .contains { $0.severity == .error }
                    if argumentType == sema.types.errorType
                        || typeContainsErrorType(argumentType, sema: sema)
                        || emittedError
                    {
                        removedDiagnostics.forEach { sema.diagnostics.emit($0) }
                    }
                }
            }
            if let diagnostic = resolved.diagnostic {
                if let calleeName,
                   diagnostic.severity == .error,
                   callableValueCalleeInScope(named: calleeName, ctx: ctx, locals: locals)
                {
                    return nil
                }
                // KUU-4271: scope `invoke` candidates that all fail overload
                // resolution must not hide the implicit receiver's own
                // `invoke` on a function-typed `this` — e.g. the unqualified
                // `invoke(element)` inside kotlinx-coroutines'
                // `OnUndeliveredElement<E>.callUndeliveredElement...`, where
                // `this` is `(E) -> Unit` and a `CoroutineDispatcher.invoke`
                // extension shares the name. Function types expose no nominal
                // members for the recovery paths above, so bind `this.invoke`
                // directly the way the implicit-receiver fallback does.
                if let calleeName,
                   diagnostic.severity == .error,
                   let recovered = inferImplicitReceiverFunctionTypeInvokeCall(
                       id,
                       calleeName: calleeName,
                       args: args,
                       range: range,
                       ctx: ctx,
                       locals: &locals,
                       expectedType: expectedType,
                       explicitTypeArgs: explicitTypeArgs
                   )
                {
                    return recovered
                }
                if let implicitReceiver = resolvedImplicitReceiverType ?? callImplicitReceiverType,
                   sema.types.nullability(of: implicitReceiver) == .nullable
                {
                    let probeArgs = zip(args, argTypes).map { argument, type in
                        CallArg.source(argument, type: type, callRange: range, ast: ast)
                    }
                    let probe = ctx.resolver.resolveCall(
                        candidates: resolvedCandidates,
                        call: CallExpr(
                            range: range,
                            calleeName: calleeName ?? InternedString(),
                            args: probeArgs,
                            explicitTypeArgs: explicitTypeArgs,
                            dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
                        ),
                        expectedType: resolverExpectedType,
                        implicitReceiverType: sema.types.makeNonNullable(implicitReceiver),
                        ctx: ctx.sema
                    )
                    if probe.diagnostic == nil, probe.chosenCallee != nil {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-0026",
                            "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                            range: range
                        )
                        sema.bindings.bindExprType(id, type: sema.types.errorType)
                        return sema.types.errorType
                    }
                }
                ctx.sema.diagnostics.emit(diagnostic)
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
            guard let chosen = resolved.chosenCallee else {
                if let calleeName,
                   let privateMember = driver.helpers.inaccessiblePrivateImplicitReceiverMember(
                       named: calleeName, ctx: ctx
                   )
                {
                    driver.helpers.emitVisibilityError(
                        for: privateMember,
                        name: interner.resolve(calleeName),
                        range: range,
                        diagnostics: ctx.sema.diagnostics
                    )
                } else {
                    let nameStr = calleeName.map { interner.resolve($0) } ?? "<unknown>"
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0023",
                        "Unresolved function '\(nameStr)'.",
                        range: range
                    )
                }
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
            if let receiver = resolvedImplicitReceiverType {
                // The selected candidate's existing nested recheck may have
                // rebound these expressions. Only lower-context witness
                // slots consume the actual committed expression types here.
                var projectionArgTypes = argTypes
                for index in projectedNestedExpectedTypes.keys where projectionArgTypes.indices.contains(index) {
                    projectionArgTypes[index] = sema.bindings.exprType(for: args[index].expr) ?? sema.types.errorType
                }
                if let violation = implicitProjectedMemberWriteDiagnostic(
                    candidate: chosen, receiverType: receiver, args: args,
                    argumentTypes: projectionArgTypes, parameterMapping: resolved.parameterMapping,
                    range: range, projectedNestedExpectedTypes: projectedNestedExpectedTypes, ctx: ctx
                ) {
                    sema.diagnostics.emit(violation)
                    sema.bindings.bindExprType(id, type: sema.types.errorType)
                    return sema.types.errorType
                }
            }
            if let calleeName,
               implicitNominalCallUsesHiddenDslReceiver(
                   chosen, suppliedReceiver: resolvedImplicitReceiverType ?? callImplicitReceiverType, ctx: ctx
               )
            {
                return reportHiddenImplicitDslCall(id, name: calleeName, range: range, ctx: ctx)
            }
            if sema.symbols.externalLinkName(for: chosen) == "__kk_deep_recursive_function_new" {
                for argument in args {
                    if case .lambdaLiteral = ast.arena.expr(argument.expr) {
                        sema.bindings.markRawSuspendEntryLambdaExpr(argument.expr)
                    }
                }
            }
            if let externalLinkName = sema.symbols.externalLinkName(for: chosen),
               externalLinkName == "kk_with_timeout" || externalLinkName == "kk_with_timeout_or_null_throwing",
               let coroutineScopeType = coroutineScopeType(sema: sema, interner: interner)
            {
                for argument in args {
                    if case .lambdaLiteral = ast.arena.expr(argument.expr) {
                        sema.bindings.markCoroutineLauncherLambdaExpr(argument.expr)
                        sema.bindings.bindCoroutineScopeLambdaReceiverType(argument.expr, type: coroutineScopeType)
                    }
                }
            }
            contextualizeResolvedIntegerArguments(args: args, resolved: resolved, ctx: ctx, locals: &locals)
            if resolvedTypeNameInvokeCandidates.contains(chosen),
               let typeNameCompanionInvokeReceiverType
            {
                _ = driver.inferExpr(
                    calleeID,
                    ctx: ctx,
                    locals: &locals,
                    expectedType: typeNameCompanionInvokeReceiverType
                )
                sema.bindings.markInvokeOperatorCall(id)
            }
            // KSP-1543: source-backed channelFlow/callbackFlow still use the
            // launcher continuation ABI for their suspend ProducerScope receiver.
            // KSP-1583: the bundled kotlinx.coroutines.test.runTest extern uses
            // the same convention for its suspend TestScope receiver. Mark the
            // lambda only after overload resolution selects the bundled
            // declaration, so a same-named user function keeps the regular ABI.
            markSourceBackedCoroutineLauncherArguments(chosen, args: args, ctx: ctx)
            driver.helpers.checkDeprecation(
                for: chosen,
                sema: sema,
                interner: interner,
                range: range,
                diagnostics: ctx.sema.diagnostics
            )
            driver.helpers.checkOptIn(
                for: chosen,
                constructorTypeAlias: constructorTypeAlias,
                ctx: ctx,
                range: range,
                diagnostics: ctx.sema.diagnostics
            )
            let importedDispatchReceiver = importedObjectDispatchReceiverOwners(
                named: calleeName,
                candidates: [chosen],
                ctx: ctx
            )[chosen]
            let companionDispatchReceiver = ctx.inheritedCompanionReceiver(for: chosen).flatMap { companion -> SymbolID? in
                guard let resolvedImplicitReceiverType,
                      case let .classType(receiverClass) = sema.types.kind(
                          of: sema.types.makeNonNullable(resolvedImplicitReceiverType)
                      ),
                      sema.types.isNominalSubtypeSymbol(receiverClass.classSymbol, of: companion)
                else {
                    return nil
                }
                return companion
            }
            let contextParameterReceiverSymbols = contextParameterReceiverSymbols(
                for: chosen,
                substitution: resolved.substitutedTypeArguments,
                ctx: ctx
            )
            let returnType = bindCallAndResolveReturnType(
                id,
                chosen: chosen,
                resolved: resolved,
                sema: sema,
                dispatchReceiverSymbol: importedDispatchReceiver ?? companionDispatchReceiver,
                contextParameterReceiverSymbols: contextParameterReceiverSymbols
            )
            if sema.wellKnownSymbols.isContractIntrinsic(for: chosen) {
                sema.bindings.markStdlibSpecialCallExpr(id, kind: .contract)
            }
            if let extensionReceiverSymbol = memberExtensionReceiverMarks[chosen] {
                sema.bindings.markImplicitExtensionReceiver(id, symbol: extensionReceiverSymbol)
            } else if sema.bindings.implicitExtensionReceiver(for: id) == nil,
                      sema.symbols.memberExtensionOwnerSymbol(for: chosen) != nil,
                      let signature = sema.symbols.functionSignature(for: chosen),
                      let declaredReceiver = signature.receiverType,
                      let receiver = ctx.implicitReceiverMemberLookupEntries().first(where: {
                          let substituted = sema.types.substituteTypeParameters(
                              in: declaredReceiver,
                              substitution: resolved.substitutedTypeArguments,
                              typeVarBySymbol: sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
                          )
                          return sema.types.isSubtype(sema.types.makeNonNullable($0.type), sema.types.makeNonNullable(substituted))
                      }), let symbol = receiver.symbol {
                sema.bindings.markImplicitExtensionReceiver(id, symbol: symbol)
            }
            if sema.bindings.implicitReceiverOuterReceiver(for: id) == nil,
               let owner = sema.symbols.memberExtensionOwnerSymbol(for: chosen),
               let outerEntry = ctx.implicitReceiverMemberLookupEntries().first(where: { entry in
                   driver.helpers.allNominalSymbols(
                       of: entry.type,
                       types: sema.types,
                       symbols: sema.symbols,
                       interner: interner
                   ).contains { root in
                       root == owner || sema.types.isNominalSubtypeSymbol(root, of: owner)
                   }
               }),
               let receiverSymbol = outerEntry.symbol
            {
                sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: receiverSymbol)
            }
            if let calleeName, let receiverType = callImplicitReceiverType,
               let owner = sema.symbols.parentSymbol(for: chosen),
               let receiverClass = resolveClassType(receiverType, sema: sema),
               sema.types.isNominalSubtypeSymbol(receiverClass.classSymbol, of: owner)
            {
                sema.bindings.markImplicitReceiverMember(id, name: calleeName)
            }
            // Kotlin member scope: a `private` member is not inherited, so a
            // bare call reaching it from a subtype body (e.g. `object : X()`
            // nested in `X`) dispatches on the enclosing instance that
            // declares it — `this@X` — never the subtype's `this`. The scope
            // chain still surfaces the callee; pin that outer receiver so KIR
            // lowering reads the captured `this@X` instead of the active
            // receiver, whose inherited same-named slot would shadow the
            // enclosing value (KUU-3212).
            if let chosenInfo = sema.symbols.symbol(chosen),
               chosenInfo.kind == .function,
               chosenInfo.visibility == .private,
               sema.symbols.memberExtensionOwnerSymbol(for: chosen) == nil,
               sema.bindings.implicitReceiverOuterReceiver(for: id) == nil,
               let owner = sema.symbols.parentSymbol(for: chosen),
               let outerEntry = ctx.implicitReceiverMemberLookupEntries().first(where: { entry in
                   driver.helpers.nominalSymbol(
                       of: sema.types.makeNonNullable(entry.type),
                       types: sema.types
                   ) == owner
               }),
               let receiverSymbol = outerEntry.symbol
            {
                sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: receiverSymbol)
            }
            if sema.symbols.memberExtensionOwnerSymbol(for: chosen) == nil,
               sema.bindings.implicitReceiverOuterReceiver(for: id) == nil,
               sema.symbols.functionSignature(for: chosen)?.receiverType != nil,
               let resolvedImplicitReceiverType,
               let outerReceiver = ctx.implicitReceiverMemberLookupEntries().first(where: { receiver in
                   receiver.type == resolvedImplicitReceiverType
               }),
               let receiverSymbol = outerReceiver.symbol
            {
                sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: receiverSymbol)
            }
            let adjustedReturnType: TypeID = if let calleeName,
                let blockArgument = args.first(where: { $0.label == interner.intern("block") }) ?? args.last,
                isCoroutineBuilderCandidate(chosen)
                    || ((calleeName == knownNames.coroutineScope || calleeName == knownNames.supervisorScope)
                        && ctx.cachedSymbol(chosen)?.fqName == [
                            interner.intern("kotlinx"), interner.intern("coroutines"), calleeName,
                        ])
            {
                coroutineBuilderNarrowedReturnType(
                    id: id,
                    launcherName: interner.resolve(calleeName),
                    lambdaArgExpr: blockArgument.expr,
                    fallback: returnType,
                    ast: ast,
                    sema: sema
                )
            } else {
                returnType
            }
            if let implicitReceiverType = ctx.implicitReceiverType {
                markCoroutineScopeImplicitReceiverCallIfNeeded(
                    id,
                    chosenCallee: chosen,
                    receiverType: implicitReceiverType,
                    ctx: ctx
                )
            }
            applyContractEffects(
                id: id,
                chosen: chosen,
                args: args,
                ctx: ctx,
                locals: &locals
            )
            if let calleeName {
                if knownNames.stdlibCollectionFactoryNames.contains(calleeName),
                   !knownNames.arrayFactoryFunctionNames.contains(calleeName),
                   let symbol = sema.symbols.symbol(chosen),
                   (symbol.fqName.starts(with: [knownNames.kotlin, knownNames.collections])
                       || symbol.fqName.starts(with: [knownNames.kotlin, knownNames.sequences]))
                {
                    sema.bindings.markCollectionExpr(id)
                }
            }
            let isRangeCallBinding = if let externalLinkName = sema.symbols.externalLinkName(for: chosen) {
                [
                    "__kk_op_rangeTo",
                    "__kk_op_rangeUntil",
                    "__kk_uint_rangeTo",
                    "__kk_ulong_rangeTo",
                    "__kk_char_rangeTo",
                    "__kk_int_progression_fromClosedRange",
                    "__kk_long_progression_fromClosedRange",
                    "__kk_uint_progression_fromClosedRange",
                    "__kk_ulong_progression_fromClosedRange",
                    "__kk_op_ulong_rangeUntil",
                ].contains(externalLinkName)
            } else if let symbol = sema.symbols.symbol(chosen) {
                ["rangeTo", "until", "rangeUntil", "downTo", "step", "fromClosedRange"].contains(
                    interner.resolve(symbol.name)
                ) && driver.helpers.isRangeLikeType(adjustedReturnType, sema: sema, interner: interner)
            } else {
                false
            }
            if isRangeCallBinding {
                markRangeCallBindings(id, chosen: chosen, returnType: adjustedReturnType, sema: sema)
            }
            sema.bindings.bindExprType(id, type: adjustedReturnType)
            return adjustedReturnType
        }
        return nil
    }

    /// A `context(...) val p` member read lowers through its getter accessor
    /// call, whose ABI needs the context receivers overload resolution
    /// selected here — the property read itself binds only the identifier.
    /// Record the getter binding so `propertyAccessorArguments` passes those
    /// receivers instead of probing only the innermost implicit receiver.
    func bindMemberContextPropertyGetterCall(
        _ id: ExprID,
        propertySymbol: SymbolID,
        memberLookupType: TypeID,
        ctx: TypeInferenceContext
    ) {
        let sema = ctx.sema
        let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
        guard let getterSignature = sema.symbols.functionSignature(for: getterSymbol),
              !getterSignature.contextParameterTypes.isEmpty
        else { return }
        var substitution: [TypeVarID: TypeID] = [:]
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(getterSignature.typeParameterSymbols)
        if getterSignature.classTypeParameterCount > 0,
           let propertyOwner = sema.symbols.parentSymbol(for: propertySymbol),
           case let .classType(receiverClass) = sema.types.kind(
               of: sema.types.makeNonNullable(memberLookupType)
           ),
           let ownerArgs = sema.types.liftedNominalSupertypeArgs(
               from: receiverClass, to: propertyOwner
           )
        {
            for (index, paramSymbol) in getterSignature.typeParameterSymbols
                .prefix(getterSignature.classTypeParameterCount).enumerated()
            {
                guard index < ownerArgs.count,
                      let variable = typeVarBySymbol[paramSymbol]
                else { continue }
                switch ownerArgs[index] {
                case let .invariant(type), let .in(type), let .out(type):
                    substitution[variable] = type
                case .star:
                    break
                }
            }
        }
        sema.bindings.bindExtensionPropertyGetterCall(
            id,
            binding: CallBinding(
                chosenCallee: getterSymbol,
                substitutedTypeArguments: substitution
                    .sorted(by: { $0.key.rawValue < $1.key.rawValue })
                    .map(\.value),
                parameterMapping: [:],
                contextParameterReceiverSymbols: contextParameterReceiverSymbols(
                    for: getterSymbol,
                    substitution: substitution,
                    ctx: ctx
                )
            )
        )
    }

    func contextParameterReceiverSymbols(
        for callee: SymbolID,
        substitution: [TypeVarID: TypeID],
        ctx: TypeInferenceContext
    ) -> [SymbolID?] {
        guard let signature = ctx.sema.symbols.functionSignature(for: callee),
              !signature.contextParameterTypes.isEmpty
        else {
            return []
        }
        return contextParameterReceiverSymbols(
            contextParameterTypes: signature.contextParameterTypes,
            typeParameterSymbols: signature.typeParameterSymbols,
            substitution: substitution,
            ctx: ctx
        )
    }

    func contextParameterReceiverSymbols(
        contextParameterTypes: [TypeID],
        typeParameterSymbols: [SymbolID],
        substitution: [TypeVarID: TypeID],
        ctx: TypeInferenceContext
    ) -> [SymbolID?] {
        guard !contextParameterTypes.isEmpty else {
            return []
        }

        let deeperReceiverSymbols = Set(ctx.enclosingLambdaExprIDs.map {
            SyntheticSymbolScheme.lambdaReceiverSymbol(for: $0)
        })
        var farCandidates: [(type: TypeID, symbol: SymbolID)] = ctx.implicitReceiverStack
            .reversed()
            .filter { !deeperReceiverSymbols.contains($0.symbol) }
        let enclosingContextParameters: [(type: TypeID, symbol: SymbolID)] =
            if let enclosingFunction = ctx.enclosingFunctionSymbol ?? ctx.currentDeclSymbol,
               let enclosingSignature = ctx.sema.symbols.functionSignature(for: enclosingFunction)
            {
                zip(
                    enclosingSignature.contextParameterTypes,
                    enclosingSignature.contextParameterSymbols
                ).map { (type: $0.0, symbol: $0.1) }
            } else {
                []
            }
        farCandidates.append(contentsOf: ctx.outerReceiverTypes.reversed().compactMap { receiver in
            receiver.symbol.map { (type: receiver.type, symbol: $0) }
        })
        farCandidates.append(contentsOf: ctx.implicitReceiverMemberLookupEntries().compactMap { receiver in
            receiver.symbol.map { (type: receiver.type, symbol: $0) }
        })

        let contextReceiverTypes = ctx.contextReceiverTypes.map {
            ctx.sema.types.makeNonNullable($0)
        }
        let typeVariables = ctx.sema.types.makeTypeVarBySymbol(typeParameterSymbols)
        return contextParameterTypes.map { requestedType in
            let resolvedType = ctx.sema.types.substituteTypeParameters(
                in: requestedType,
                substitution: substitution,
                typeVarBySymbol: typeVariables
            )
            let targetType = ctx.sema.types.makeNonNullable(resolvedType)
            func matches(_ candidate: (type: TypeID, symbol: SymbolID)) -> Bool {
                ctx.sema.types.isSubtype(
                    ctx.sema.types.makeNonNullable(candidate.type),
                    targetType
                )
            }
            for lambdaExprID in ctx.enclosingLambdaExprIDs.reversed() {
                let receiverSymbol = SyntheticSymbolScheme.lambdaReceiverSymbol(for: lambdaExprID)
                if let receiver = ctx.implicitReceiverStack.last(where: {
                    $0.symbol == receiverSymbol
                }), matches(receiver) {
                    return receiver.symbol
                }
                if ctx.lambdaContextReceiverTypes[lambdaExprID]?.contains(where: { receiverType in
                    ctx.sema.types.isSubtype(
                        ctx.sema.types.makeNonNullable(receiverType),
                        targetType
                    )
                }) == true {
                    return nil
                }
            }
            if let enclosing = enclosingContextParameters.first(where: matches) {
                return enclosing.symbol
            }
            if contextReceiverTypes.contains(where: { contextType in
                ctx.sema.types.isSubtype(contextType, targetType)
            }) {
                return nil
            }
            return farCandidates.first(where: matches)?.symbol
        }
    }
}
