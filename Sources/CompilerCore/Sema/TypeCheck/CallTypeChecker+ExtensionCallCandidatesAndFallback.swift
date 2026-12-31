import Foundation

// swiftlint:disable function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func tryBindShadowedExtensionCallFallback(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        argTypes: [TypeID],
        isClassNameReceiver: Bool,
        isSuperCall: Bool,
        locals: inout LocalBindings
    ) -> TypeID? {

        guard !isClassNameReceiver, !isSuperCall else {
            return nil
        }
        let scopedExtensionCandidates = Set(request.ctx.scope.lookupMergingChain(request.calleeName))
        let dispatchExtensionCandidates = Set(collectDispatchReceiverMemberExtensionCandidates(
            named: request.calleeName,
            extensionReceiverType: memberLookupType,
            ctx: request.ctx
        ))
        let allowsImportlessAtomicExtensions = isAtomicMigrationReceiver(memberLookupType, sema: request.sema, interner: request.interner)
        var allCandidates = collectExtensionCallCandidates(
            named: request.calleeName,
            memberLookupType: memberLookupType,
            isSuperCall: false,
            supertypeSymbols: [],
            ctx: request.ctx,
            locals: locals,
            sema: request.sema,
            interner: request.interner,
            callShapeMatches: {
                self.extensionCandidateMatchesCallShape(
                    $0, request: request, argumentTypes: argTypes, receiverType: memberLookupType
                )
            },
            requiresInfix: request.ast.arena.isInfixCall(request.id)
        ).filter { candidate in
            !request.sema.symbols.isSourceBackedSymbol(candidate)
                || scopedExtensionCandidates.contains(candidate)
                || dispatchExtensionCandidates.contains(candidate)
                || locals[request.calleeName]?.symbol == candidate
                || allowsImportlessAtomicExtensions
        }
        preferMutableMapCandidates(
            in: &allCandidates, request: request, memberLookupType: memberLookupType,
            requiresInlineOnlyRemove: true
        )
        guard !allCandidates.isEmpty else {
            return nil
        }

        let isNullLiteralReceiver = if case .nullLiteral = request.ast.arena.expr(request.receiverID) {
            true
        } else {
            false
        }

        let candidateSet = Set(allCandidates)
        let visibleLocalFunctionCandidates = request.ctx.scope.lookup(request.calleeName, matching: { candidate in
            request.ctx.cachedSymbol(candidate)?.flags.contains(.localFunction) == true
        })
        let resolvedCandidates = allCandidates.filter { candidate in
            if request.ctx.cachedSymbol(candidate)?.flags.contains(.localFunction) == true,
               !visibleLocalFunctionCandidates.contains(candidate)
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
        let (visible, _) = request.ctx.filterByVisibility(resolvedCandidates)
        let memberName = request.interner.resolve(request.calleeName)
        var candidates = preferMostSpecificMemberReceiverCandidates(
            visible,
            receiverType: lookupReceiverType,
            argumentTypes: argTypes,
            sema: request.sema,
            interner: request.interner,
            call: request
        )
        if request.calleeName == request.knownNames.forEach {
            filterIterableForEachCandidates(&candidates, request: request, lookupReceiverType: lookupReceiverType)
        }
        adjustWithDefaultAndCoerceInCandidates(&candidates, request: request, lookupReceiverType: lookupReceiverType)
        if request.calleeName == request.knownNames.toList {
            candidates = preferCollectionToListCandidates(
                candidates,
                receiverType: lookupReceiverType,
                argumentCount: request.args.count,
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
            return request.sema.types.errorType
        }
        guard !candidates.isEmpty else {
            return nil
        }

        let hasSourceBackedCandidate = collectionDeclarationPrecedesFallback(
            candidates: candidates, request: request, lookupReceiverType: lookupReceiverType,
            memberLookupType: memberLookupType
        )
        if !hasSourceBackedCandidate, let fallbackType = tryCollectionMemberFallback(
            request.id,
            calleeName: request.calleeName,
            isClassNameReceiver: isClassNameReceiver,
            safeCall: request.safeCall,
            receiverID: request.receiverID,
            args: request.args,
            explicitTypeArgs: request.explicitTypeArgs,
            ctx: request.ctx,
            expectedType: request.expectedType,
            locals: &locals
        ) {
            return fallbackType
        }

        var cachedNonLambdaArgTypes: [Int: TypeID] = [:]
        for (index, argument) in request.args.enumerated() {
            guard let argumentExpr = request.ast.arena.expr(argument.expr) else {
                continue
            }
            switch argumentExpr {
            case .lambdaLiteral, .callableRef:
                continue
            default:
                cachedNonLambdaArgTypes[index] = argTypes[index]
            }
        }
        // The losing member attempt may have inferred these arguments
        // against its own parameter list and left error diagnostics inside
        // their ranges. The extension retry re-infers them, so stale
        // argument errors must not leak past a winning candidate (KUU-3145).
        var removedArgumentDiagnostics: [(ExprID, Diagnostic)] = []
        for argument in request.args {
            guard let argumentRange = request.ast.arena.exprRange(argument.expr) else { continue }
            for removed in request.sema.diagnostics.removeErrorDiagnostics(containedIn: argumentRange) {
                removedArgumentDiagnostics.append((argument.expr, removed))
            }
        }
        defer {
            // A concrete-looking recovered type does not prove a nested
            // call's own arguments were valid. Only a selected contextual
            // recheck below may discard its original diagnostics.
            for (argumentExpr, diagnostic) in removedArgumentDiagnostics
            where request.sema.bindings.exprType(for: argumentExpr) == request.sema.types.errorType
                || isInferableNestedCallExpr(argumentExpr, ast: request.ast) {
                request.sema.diagnostics.emit(diagnostic)
            }
        }
        let preparedArgs = prepareCallArguments(
            args: request.args,
            callRange: request.range,
            candidates: candidates,
            preInferredNonLambdaArgTypes: cachedNonLambdaArgTypes,
            expectedTypeOverrides: {
                let isLongRangeLiteralContainsCall = request.calleeName == request.knownNames.contains
                    && request.args.count == 1
                    && MemberRuntimeDispatch.rangeReceiverKind(
                        receiverExpr: request.receiverID,
                        receiverType: receiverType,
                        sema: request.sema,
                        interner: request.interner
                    ) == .longRange
                    && driver.callChecker.isContextualizableIntegerLiteral(request.args[0].expr, ast: request.ast)
                if isLongRangeLiteralContainsCall {
                    return [0: request.sema.types.longType]
                }
                let isULongRangeLiteralContainsCall = request.calleeName == request.knownNames.contains
                    && request.args.count == 1
                    && MemberRuntimeDispatch.rangeReceiverKind(
                        receiverExpr: request.receiverID,
                        receiverType: receiverType,
                        sema: request.sema,
                        interner: request.interner
                    ) == .ulongRange
                    && driver.callChecker.isContextualizableUnsignedIntegerLiteral(request.args[0].expr, ast: request.ast)
                if isULongRangeLiteralContainsCall {
                    return [0: request.sema.types.ulongType]
                }
                return [:]
            }(),
            contextualCallResultType: request.ctx.isCallResultDiscarded && request.ctx.isUnitCoercionContext
                ? request.sema.types.unitType : request.expectedType,
            explicitTypeArgs: request.explicitTypeArgs,
            receiverType: memberLookupType,
            ctx: request.ctx,
            locals: &locals
        )
        candidates = preferLegacyRegexStringBridge(
            candidates, request: request, argTypes: argTypes, preparedArgs: preparedArgs
        )
        var resolved = resolveCallRespectingLambdaReturnType(
            candidates: candidates,
            args: request.args,
            argTypes: preparedArgs.argTypes,
            range: request.range,
            calleeName: request.calleeName,
            explicitTypeArgs: request.explicitTypeArgs,
            expectedType: request.expectedType,
            implicitReceiverType: memberLookupType,
            lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
            inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
            blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
            hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
            ctx: request.ctx
        )
        if resolved.diagnostic != nil {
            if let retried = retryResolutionReinferringNestedCallArguments(
                candidates: candidates,
                args: request.args,
                argTypes: preparedArgs.argTypes,
                range: request.range,
                calleeName: request.calleeName,
                explicitTypeArgs: request.explicitTypeArgs,
                expectedType: request.expectedType,
                implicitReceiverType: memberLookupType,
                lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
                inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
                blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
                hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
                ctx: request.ctx,
                locals: &locals
            ) {
                resolved = retried
            }
        }
        guard resolved.diagnostic == nil, let chosen = resolved.chosenCallee else {
            return nil
        }
        if let signature = request.sema.symbols.functionSignature(for: chosen) {
            let sema = request.sema
            let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            for (index, argument) in request.args.enumerated() {
                guard isInferableNestedCallExpr(argument.expr, ast: request.ast),
                      let parameterIndex = resolved.parameterMapping[index],
                      let rawParameterType = contextualCallArgumentType(
                          argument, parameterIndex: parameterIndex, in: signature, ctx: request.ctx
                      )
                else { continue }
                let originalDiagnostics = removedArgumentDiagnostics.filter { $0.0 == argument.expr }
                guard !originalDiagnostics.isEmpty else { continue }
                let expectedType = sema.types.substituteTypeParameters(
                    in: rawParameterType, substitution: resolved.substitutedTypeArguments,
                    typeVarBySymbol: typeVarBySymbol
                )
                guard !request.ctx.resolver.containsTypeVariable(
                    expectedType, typeVarBySymbol: typeVarBySymbol, typeSystem: sema.types
                ) else { continue }
                // Give the selected candidate ownership of the diagnostics,
                // rather than relying on the provisional argument type alone.
                originalDiagnostics.forEach { sema.diagnostics.emit($0.1) }
                removedArgumentDiagnostics.removeAll { $0.0 == argument.expr }
                var argumentContext = request.ctx
                argumentContext.callArgumentExprBeingInferred = argument.expr
                recheckSelectedNestedArgumentDiagnostics(
                    in: request.ast.arena.exprRange(argument.expr), sema: sema
                ) {
                    let type = driver.inferExpr(
                        argument.expr, ctx: argumentContext, locals: &locals,
                        expectedType: expectedType
                    )
                    return sema.types.isSubtype(type, expectedType) ? type : sema.types.errorType
                }
            }
        }
        if request.sema.symbols.symbol(chosen)?.flags.contains(.localFunction) == true {
            request.sema.bindings.bindIdentifier(request.id, symbol: chosen)
        }

        markRegexReplaceLambdaIfNeeded(chosenCallee: chosen, args: request.args, ctx: request.ctx)
        driver.helpers.checkDeprecation(
            for: chosen,
            sema: request.sema,
            interner: request.interner,
            range: request.range,
            diagnostics: request.ctx.sema.diagnostics
        )
        driver.helpers.checkOptIn(
            for: chosen,
            ctx: request.ctx,
            range: request.range,
            diagnostics: request.ctx.sema.diagnostics
        )

        if let signature = request.sema.symbols.functionSignature(for: chosen),
           let varianceResult = request.sema.types.buildVarianceProjectionSubstitutions(
               receiverType: lookupReceiverType,
               signature: signature,
               symbols: request.sema.symbols
           )
        {
            if !allowsProjectedReceiverUnsafeVariance(chosen, sema: request.sema, interner: request.interner),
               let violatingParamIndex = request.sema.types.checkVarianceViolationInParameters(
                   signature: signature,
                   writeForbiddenSymbols: varianceResult.writeForbiddenSymbols,
                   nullableWriteSymbols: varianceResult.nullableWriteSymbols,
                   argumentTypes: argTypes,
                   parameterMapping: resolved.parameterMapping
               )
            {
                let paramType = request.sema.types.displayName(
                    of: signature.parameterTypes[violatingParamIndex],
                    symbols: request.sema.symbols,
                    interner: request.interner
                )
                request.ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-VAR-OUT",
                    "A type projection on the receiver prevents calling '\(request.interner.resolve(request.calleeName))' because the type parameter appears in an 'in' position (parameter type '\(paramType)').",
                    range: request.range
                )
                return request.sema.types.errorType
            }

            let typeVarBySymbol = request.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            let mergedSubstitution = resolved.substitutedTypeArguments.merging(
                varianceResult.covariantSubstitution,
                uniquingKeysWith: { _, projected in projected }
            )
            if !validateReifiedTypeArguments(
                for: chosen,
                substitutedTypeArguments: mergedSubstitution,
                range: request.range,
                sema: request.sema
            ) {
                return request.sema.types.errorType
            }
            request.sema.bindings.bindCall(
                request.id,
                binding: CallBinding(
                    chosenCallee: chosen,
                    substitutedTypeArguments: mergedSubstitution
                        .sorted(by: { $0.key.rawValue < $1.key.rawValue })
                        .map(\.value),
                    parameterMapping: resolved.parameterMapping
                )
            )
            request.sema.bindings.bindCallableTarget(request.id, target: .symbol(chosen))
            let projectedReturnType = request.sema.types.substituteTypeParameters(
                in: signature.returnType,
                substitution: mergedSubstitution,
                typeVarBySymbol: typeVarBySymbol
            )
            let finalType = request.safeCall ? request.sema.types.makeNullable(projectedReturnType) : projectedReturnType
            request.sema.bindings.bindExprType(request.id, type: finalType)
            return finalType
        }

        contextualizeResolvedIntegerArguments(args: request.args, resolved: resolved, ctx: request.ctx, locals: &locals)
        let returnType = bindCallAndResolveReturnType(request.id, chosen: chosen, resolved: resolved, sema: request.sema)
        applyContractEffects(
            id: request.id,
            chosen: chosen,
            args: request.args,
            ctx: request.ctx,
            locals: &locals
        )
        let adjustedReturnType: TypeID = if request.sema.symbols.externalLinkName(for: chosen) == "kk_kxmini_async_await" {
            deferredAwaitResultType(
                receiverID: request.receiverID, chosen: chosen, resolved: resolved,
                fallback: returnType, ast: request.ast, sema: request.sema
            )
        } else {
            returnType
        }
        let finalType = request.safeCall ? request.sema.types.makeNullable(adjustedReturnType) : adjustedReturnType
        request.sema.bindings.bindExprType(request.id, type: finalType)
        return finalType
    }

}
// swiftlint:enable cyclomatic_complexity function_body_length
