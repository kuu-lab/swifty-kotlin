// swiftlint:disable function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func bindChosenRegularMemberCall(
        _ request: MemberCallInferenceRequest,
        candidates: [SymbolID],
        resolved: ResolvedCall,
        argTypes: [TypeID],
        receiverType: TypeID,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        isClassNameReceiver: Bool,
        classNameReceiverNominalSymbol: SymbolID?,
        isSuperCall: Bool,
        typeAliasConstructor: TypeAliasConstructorContext? = nil,
        locals: inout LocalBindings
    ) -> TypeID {

        guard let chosen = resolved.chosenCallee else {
            return inferUnresolvedRegularMemberCallFallback(
                request,
                candidates: candidates,
                argTypes: argTypes,
                receiverType: receiverType,
                lookupReceiverType: lookupReceiverType,
                memberLookupType: memberLookupType,
                isClassNameReceiver: isClassNameReceiver,
                classNameReceiverNominalSymbol: classNameReceiverNominalSymbol,
                isSuperCall: isSuperCall,
                locals: &locals
            )
        }
        if request.sema.symbols.symbol(chosen)?.flags.contains(.localFunction) == true {
            request.sema.bindings.bindIdentifier(request.id, symbol: chosen)
        }
        markRegexReplaceLambdaIfNeeded(chosenCallee: chosen, args: request.args, ctx: request.ctx)
        markResultObserverCallback(chosen, resolved: resolved, request: request)
        driver.helpers.checkDeprecation(
            for: chosen,
            sema: request.sema,
            interner: request.interner,
            range: request.range,
            diagnostics: request.ctx.sema.diagnostics
        )
        driver.helpers.checkOptIn(
            for: chosen,
            constructorTypeAlias: typeAliasConstructor?.typeAliasSymbol,
            ctx: request.ctx,
            range: request.range,
            diagnostics: request.ctx.sema.diagnostics
        )
        if isSuperCall,
           let chosenSym = request.sema.symbols.symbol(chosen),
           chosenSym.flags.contains(SymbolFlags.abstractType),
           chosenSym.kind == SymbolKind.function || chosenSym.kind == SymbolKind.property
        {
            let memberName = request.interner.resolve(request.calleeName)
            request.ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-ABSTRACT",
                "Cannot call abstract member '\(memberName)' via super.",
                range: request.range
            )
            return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
        }

        // kotlinc prohibits a super-call from omitting an argument that carries
        // a default value ("super-calls with default arguments are prohibited.
        // Specify all arguments of 'super.<name>' explicitly.") -- resolving the
        // default and dispatching statically to the base implementation can
        // never re-evaluate an override's own default expression. The call is
        // otherwise fully well-typed, so diagnose without erroring the
        // expression's type -- an error type here would risk cascading into a
        // second, spurious kswiftc-only diagnostic on an unrelated line.
        if isSuperCall,
           let signature = request.sema.symbols.functionSignature(for: chosen)
        {
            let defaultSignature = resolved.defaultArgumentOwner.flatMap {
                request.sema.symbols.functionSignature(for: $0)
            } ?? signature
            let suppliedParameterIndices = Set(resolved.parameterMapping.values)
            let hasOmittedDefaultArgument = defaultSignature.valueParameterHasDefaultValues.indices.contains { index in
                defaultSignature.valueParameterHasDefaultValues[index] && !suppliedParameterIndices.contains(index)
            }
            if hasOmittedDefaultArgument {
                let memberName = request.interner.resolve(request.calleeName)
                request.ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0306",
                    "Super-calls with default arguments are prohibited. Specify all arguments of 'super.\(memberName)' explicitly.",
                    range: request.range
                )
            }
        }

        let selectedContextReceiverSymbols = contextParameterReceiverSymbols(
            for: chosen,
            substitution: resolved.substitutedTypeArguments,
            ctx: request.ctx
        )
        let selectedDispatchReceiverSymbol = request.sema.symbols.memberExtensionOwnerSymbol(for: chosen).flatMap { owner in
            request.ctx.implicitReceiverMemberLookupEntries().first { entry in
                driver.helpers.allNominalSymbols(
                    of: entry.type,
                    types: request.sema.types,
                    symbols: request.sema.symbols,
                    interner: request.interner
                ).contains { receiverSymbol in
                    receiverSymbol == owner || request.sema.types.isNominalSubtypeSymbol(receiverSymbol, of: owner)
                }
            }?.symbol
        }
        let projectionReceiverType: TypeID = if request.calleeName == request.knownNames.receive,
                                                let channelBoundReceiverType = ReceiverClassifier(
                                                    sema: request.sema,
                                                    interner: request.interner
                                                ).channelUpperBoundType(of: lookupReceiverType) {
            channelBoundReceiverType
        } else {
            lookupReceiverType
        }
        if let signature = request.sema.symbols.functionSignature(for: chosen),
           let varianceResult = request.sema.types.buildVarianceProjectionSubstitutions(
               receiverType: projectionReceiverType,
               signature: signature,
               symbols: request.sema.symbols
           )
        {
            // The initial argument list still contains placeholders for
            // deferred lambda literals. Use their inferred function types
            // when proving that the selected callback returns its capture.
            var suppliedTypes = argTypes
            for (index, argument) in request.args.enumerated() {
                guard case .lambdaLiteral = request.ast.arena.expr(argument.expr),
                      let slot = resolved.parameterMapping[index],
                      signature.parameterTypes.indices.contains(slot),
                      let parameter = request.types.projectedCallbackParameter(in: signature.parameterTypes[slot]),
                      varianceResult.writeForbiddenSymbols.contains(parameter),
                      let type = request.bindings.exprType(for: argument.expr),
                      case .functionType = request.types.kind(of: type),
                      suppliedTypes.indices.contains(index)
                else { continue }
                suppliedTypes[index] = type
            }
            if !allowsProjectedReceiverUnsafeVariance(chosen, sema: request.sema, interner: request.interner),
               let violatingParamIndex = request.sema.types.checkVarianceViolationInParameters(
                   signature: signature,
                   writeForbiddenSymbols: varianceResult.writeForbiddenSymbols,
                   nullableWriteSymbols: varianceResult.nullableWriteSymbols,
                   argumentTypes: suppliedTypes,
                   parameterMapping: resolved.parameterMapping,
                   substitution: resolved.substitutedTypeArguments
               )
            {
                // Projection made the selected nominal member inapplicable.
                // Continue with the ordinary extension tier before diagnosing it.
                if let fallbackType = tryBindShadowedExtensionCallFallback(
                       request,
                       receiverType: receiverType,
                       lookupReceiverType: lookupReceiverType,
                       memberLookupType: memberLookupType,
                       argTypes: argTypes,
                       isClassNameReceiver: isClassNameReceiver,
                       isSuperCall: isSuperCall,
                       locals: &locals
                   )
                {
                    return fallbackType
                }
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
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            }

            let typeVarBySymbol = request.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            // An inner constructor captures the projected outer argument in
            // its result type. Replacing that capture with the readable upper
            // bound here would let later calls write through an out projection.
            let mergedSubstitution: [TypeVarID: TypeID] = if request.sema.symbols.symbol(chosen)?.kind == .constructor {
                resolved.substitutedTypeArguments
            } else {
                resolved.substitutedTypeArguments.merging(
                    varianceResult.covariantSubstitution,
                    uniquingKeysWith: { _, projected in projected }
                )
            }
            if !validateReifiedTypeArguments(
                for: chosen,
                substitutedTypeArguments: mergedSubstitution,
                range: request.range,
                sema: request.sema
            ) {
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            }
            let projectedContextReceiverSymbols = contextParameterReceiverSymbols(
                for: chosen,
                substitution: mergedSubstitution,
                ctx: request.ctx
            )
            request.sema.bindings.bindCall(
                request.id,
                binding: CallBinding(
                    chosenCallee: chosen,
                    substitutedTypeArguments: mergedSubstitution
                        .sorted(by: { $0.key.rawValue < $1.key.rawValue })
                        .map(\.value),
                    parameterMapping: resolved.parameterMapping,
                    defaultArgumentOwner: resolved.defaultArgumentOwner,
                    dispatchReceiverSymbol: selectedDispatchReceiverSymbol,
                    contextParameterReceiverSymbols: projectedContextReceiverSymbols
                )
            )
            request.sema.bindings.bindCallableTarget(request.id, target: .symbol(chosen))
            if request.sema.symbols.symbol(chosen)?.fqName == ["kotlin", "reflect", "full", "findAnnotation"].map(request.interner.intern),
               let searchType = request.sema.bindings.callBindings[request.id]?.substitutedTypeArguments.first {
                request.sema.bindings.bindFindAnnotationSearchType(request.id, type: searchType)
            }
            let projectedReturnType = request.sema.types.substituteTypeParameters(
                in: signature.returnType,
                substitution: mergedSubstitution,
                typeVarBySymbol: typeVarBySymbol
            )
            if isSuperCall { request.sema.bindings.markSuperCall(request.id) }
            return bindMemberCallType(projectedReturnType, for: request)
        }

        contextualizeResolvedIntegerArguments(args: request.args, resolved: resolved, ctx: request.ctx, locals: &locals)
        let returnType = bindCallAndResolveReturnType(
            request.id,
            chosen: chosen,
            resolved: resolved,
            sema: request.sema,
            dispatchReceiverSymbol: selectedDispatchReceiverSymbol,
            contextParameterReceiverSymbols: selectedContextReceiverSymbols
        )
        applyContractEffects(
            id: request.id,
            chosen: chosen,
            args: request.args,
            ctx: request.ctx,
            locals: &locals
        )
        let adjustedReturnType: TypeID = if request.sema.symbols.externalLinkName(for: chosen) == "kk_coroutine_scope_async",
                                          let block = request.args.first(where: { $0.label == request.interner.intern("block") }) ?? request.args.last
        {
            coroutineBuilderNarrowedReturnType(
                id: request.id, launcherName: "async", lambdaArgExpr: block.expr,
                fallback: returnType, ast: request.ast, sema: request.sema
            )
        } else if request.sema.symbols.externalLinkName(for: chosen) == "kk_kxmini_async_await" {
            deferredAwaitResultType(
                receiverID: request.receiverID, chosen: chosen, resolved: resolved,
                fallback: returnType, ast: request.ast, sema: request.sema
            )
        } else {
            returnType
        }
        if isSuperCall { request.sema.bindings.markSuperCall(request.id) }
        return bindMemberCallType(adjustedReturnType, for: request)
    }
    /// Result's inline observers return the unchanged receiver and take one
    /// inline Unit callback. The selected declaration, rather than the source
    /// spelling of the call or lambda, determines the closure-bearing argument.
    private func markResultObserverCallback(
        _ chosen: SymbolID,
        resolved: ResolvedCall,
        request: MemberCallInferenceRequest
    ) {
        let sema = request.sema
        guard let declaration = sema.symbols.symbol(chosen),
              declaration.flags.contains(.inlineFunction),
              declaration.fqName.dropLast().elementsEqual(request.knownNames.kotlinResultFQName),
              sema.symbols.isSourceBackedSymbol(chosen),
              let signature = sema.symbols.functionSignature(for: chosen),
              signature.receiverType == signature.returnType,
              signature.parameterTypes.count == 1,
              signature.valueParameterAllowsNonLocalReturn.first == true,
              case let .functionType(callback) = sema.types.kind(of: signature.parameterTypes[0]),
              callback.params.count == 1,
              callback.returnType == sema.types.unitType,
              let argumentIndex = resolved.parameterMapping.first(where: { $0.value == 0 })?.key,
              request.args.indices.contains(argumentIndex)
        else { return }
        let file = sema.symbols.sourceFileID(for: chosen) ?? declaration.declSite?.start.file
        let bundledSource = file.flatMap {
            request.ctx.visibilityChecker.sourceManager?.origin(of: $0)?.isBundledStdlib
        } == true
        guard bundledSource || sema.symbols.isImportedStdlibSymbol(chosen) else { return }
        sema.bindings.markCollectionHOFLambdaExpr(request.args[argumentIndex].expr)
    }

}
// swiftlint:enable cyclomatic_complexity function_body_length
