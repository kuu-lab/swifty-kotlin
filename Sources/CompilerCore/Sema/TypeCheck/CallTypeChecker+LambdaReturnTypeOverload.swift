extension CallTypeChecker {
    func importedObjectDispatchReceiverCandidates(
        named name: InternedString?,
        candidates: [SymbolID],
        ctx: TypeInferenceContext
    ) -> Set<SymbolID> {
        let owners = importedObjectDispatchReceiverOwners(named: name, candidates: candidates, ctx: ctx)
        return Set(owners.keys.filter {
            ctx.sema.symbols.memberExtensionOwnerSymbol(for: $0) == nil
        })
    }

    func importedObjectDispatchReceiverOwners(
        named name: InternedString?,
        candidates: [SymbolID],
        ctx: TypeInferenceContext
    ) -> [SymbolID: SymbolID] {
        guard let name, let file = ctx.currentASTFile else { return [:] }
        return LeanParser.importedObjectDispatchReceivers(
            named: name,
            imports: file.imports,
            candidates: candidates,
            symbols: ctx.sema.symbols,
            types: ctx.sema.types
        )
    }

    func importedObjectDispatchReceiverTypes(
        named name: InternedString?,
        candidates: [SymbolID],
        ctx: TypeInferenceContext
    ) -> [TypeID] {
        let owners = Set(importedObjectDispatchReceiverOwners(named: name, candidates: candidates, ctx: ctx).values)
        return owners.sorted { $0.rawValue < $1.rawValue }.map { owner in
            ctx.sema.types.make(.classType(ClassType(
                classSymbol: owner,
                args: [],
                nullability: .nonNull
            )))
        }
    }

    struct PreparedCallArguments {
        let argTypes: [TypeID]
        let fixedFunctionArguments: [Int: FixedFunctionArgument]
        let lambdaLiteralIndices: Set<Int>
        let inputOnlyLambdaIndices: Set<Int>
        let blockedLambdaRefinement: Bool
        let hasUnresolvableImplicitLambdaParameter: Bool
    }

    private func contextualCallableReferenceArgumentType(
        at index: Int,
        argumentLabel: InternedString?,
        args: [CallArgument],
        callRange: SourceRange,
        expectedCandidates: [SymbolID],
        callCandidates: [SymbolID],
        explicitTypeArgs: [TypeID],
        receiverType: TypeID?,
        inferredNonLambdaArgTypes: [Int: TypeID],
        callResultType: TypeID?,
        resolver: OverloadResolver?,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        // The generated trailing callable reference is not the source of
        // an annotated anonymous function's input types. Contextualizing it
        // from a sibling literal first can erase a rigid caller type parameter.
        let annotatedAnonymousExpectation: TypeID? =
            annotatedAnonymousFunctionParameterTypeRefs(args[index].expr, ctx: ctx) == nil ? nil :
            lambdaLiteralExpectedType(
                at: index,
                args: args,
                callRange: callRange,
                candidates: expectedCandidates,
                explicitTypeArgs: explicitTypeArgs,
                receiverType: receiverType,
                contextualCallResultType: callResultType,
                inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                resolver: resolver,
                sema: sema,
                ctx: ctx
            ).type
        let expectation = annotatedAnonymousExpectation ?? callableReferenceExpectedType(
            at: index,
            argumentLabel: argumentLabel,
            args: args,
            callRange: callRange,
            candidates: expectedCandidates,
            explicitTypeArgs: explicitTypeArgs,
            receiverType: receiverType,
            inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
            resolver: resolver,
            ctx: ctx
        ) ?? lambdaLiteralExpectedType(
            at: index,
            args: args,
            callRange: callRange,
            candidates: expectedCandidates,
            explicitTypeArgs: explicitTypeArgs,
            receiverType: receiverType,
            inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
            resolver: resolver,
            sema: sema,
            ctx: ctx
        ).type
        guard let contextualType = expectation else {
            return nil
        }
        let resolvedContextualType = contextualCallableReferenceInputType(
            contextualType,
            callResultType: callResultType,
            candidates: callCandidates,
            argumentIndex: index,
            argumentLabel: argumentLabel,
            args: args,
            inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
            sema: sema
        ) ?? contextualType
        guard expectedCandidates.count == 1,
              let candidate = expectedCandidates.first,
              let signature = sema.symbols.functionSignature(for: candidate)
        else {
            return resolvedContextualType
        }
        return applyDispatchReceiverClassTypeArgs(
            to: resolvedContextualType,
            signature: signature,
            candidate: candidate,
            ctx: ctx
        )
    }

    private func contextualCallableReferenceInputType(
        _ expectation: TypeID,
        callResultType: TypeID?,
        candidates: [SymbolID],
        argumentIndex: Int,
        argumentLabel: InternedString?,
        args: [CallArgument],
        inferredNonLambdaArgTypes: [Int: TypeID],
        sema: SemaModule
    ) -> TypeID? {
        guard let callResultType,
              callResultType != sema.types.unitType,
              candidates.count == 1,
              let candidate = candidates.first,
              let signature = sema.symbols.functionSignature(for: candidate),
              case let .functionType(function) = sema.types.kind(of: expectation)
        else { return nil }

        let inputs = (function.receiver.map { [$0] } ?? []) + function.params + function.contextReceivers
        let resultParameters: [(symbol: SymbolID, index: Int)] = signature.typeParameterSymbols
            .enumerated()
            .compactMap { index, symbol in
                guard index >= signature.classTypeParameterCount,
                      sema.types.typeContainsTypeParam(signature.returnType, symbol: symbol),
                      inputs.contains(where: { sema.types.typeContainsTypeParam($0, symbol: symbol) }),
                      !sema.types.typeContainsTypeParam(function.returnType, symbol: symbol)
                else { return nil }
                return (symbol: symbol, index: index)
            }
        guard !resultParameters.isEmpty else { return nil }

        if let parameterIndex = parameterIndexForCallArgument(
            at: argumentIndex,
            label: argumentLabel,
            in: signature,
            sema: sema
        ) {
            for (otherIndex, inferredType) in inferredNonLambdaArgTypes
            where otherIndex != argumentIndex && inferredType != sema.types.errorType {
                guard args.indices.contains(otherIndex),
                      let otherParameterIndex = parameterIndexForCallArgument(
                          at: otherIndex,
                          label: args[otherIndex].label,
                          in: signature,
                          sema: sema
                      ),
                      otherParameterIndex != parameterIndex,
                      signature.parameterTypes.indices.contains(otherParameterIndex)
                else { continue }
                if resultParameters.contains(where: {
                    sema.types.typeContainsTypeParam(
                        signature.parameterTypes[otherParameterIndex],
                        symbol: $0.symbol
                    )
                }) {
                    return nil
                }
            }
        }

        let resolver = OverloadResolver()
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        var constraints = resolver.decomposeSubtypeConstraint(
            subtype: signature.returnType,
            supertype: callResultType,
            typeVarBySymbol: typeVarBySymbol,
            typeSystem: sema.types,
            blameRange: nil
        )
        var boundsByParameter: [SymbolID: [TypeID]] = [:]
        for (resultParameter, resultParameterIndex) in resultParameters {
            let declaredBounds = resultParameterIndex < signature.typeParameterUpperBoundsList.count
                ? signature.typeParameterUpperBoundsList[resultParameterIndex] : []
            let bounds = declaredBounds + sema.symbols.typeParameterUpperBounds(for: resultParameter)
                .filter { !declaredBounds.contains($0) }
            boundsByParameter[resultParameter] = bounds
            guard let variable = typeVarBySymbol[resultParameter] else { continue }
            for bound in bounds
                where !resolver.containsTypeVariable(bound, typeVarBySymbol: typeVarBySymbol, typeSystem: sema.types)
            {
                constraints.append(VariableConstraint(
                    kind: .subtype,
                    left: .variable(variable),
                    right: .type(bound)
                ))
            }
        }
        let solution = ConstraintSolver().solve(
            vars: resolver.usedTypeVariables(from: constraints),
            constraints: constraints,
            typeSystem: sema.types
        )
        guard solution.isSuccess else { return nil }

        for (resultParameter, _) in resultParameters {
            guard let variable = typeVarBySymbol[resultParameter],
                  let resultType = solution.substitution[variable],
                  resultType != sema.types.errorType,
                  !sema.types.typeContainsAnyTypeParam(resultType)
            else { return nil }
            for bound in boundsByParameter[resultParameter] ?? [] {
                let substitutedBound = sema.types.substituteTypeParameters(
                    in: bound,
                    substitution: solution.substitution,
                    typeVarBySymbol: typeVarBySymbol
                )
                guard !sema.types.typeContainsAnyTypeParam(substitutedBound) else { continue }
                guard sema.types.isSubtype(resultType, substitutedBound) else { return nil }
            }
        }

        func substitute(_ type: TypeID) -> TypeID {
            sema.types.substituteTypeParameters(
                in: type,
                substitution: solution.substitution,
                typeVarBySymbol: typeVarBySymbol
            )
        }
        return sema.types.make(.functionType(FunctionType(
            contextReceivers: function.contextReceivers.map(substitute),
            receiver: function.receiver.map(substitute),
            params: function.params.map(substitute),
            returnType: function.returnType,
            isSuspend: function.isSuspend,
            isCallableReference: function.isCallableReference,
            nullability: function.nullability,
            throws: function.throws, receiverDslMarkers: function.receiverDslMarkers
        )))
    }

    func prepareCallArguments(
        args: [CallArgument],
        callRange: SourceRange,
        candidates: [SymbolID],
        preInferredNonLambdaArgTypes: [Int: TypeID] = [:],
        reusePreInferredNumericArguments: Bool = false,
        expectedTypeOverrides: [Int: TypeID] = [:],
        expectedTypeHintIndices: Set<Int> = [],
        contextualCallResultType: TypeID? = nil,
        explicitTypeArgs: [TypeID] = [],
        receiverType: TypeID? = nil,
        boundObjectDispatchReceiverCandidates: Set<SymbolID> = [],
        lambdaContextOverrides: [Int: TypeInferenceContext] = [:],
        isSafeMemberCall: Bool = false,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> PreparedCallArguments {
        let ast = ctx.ast
        let sema = ctx.sema
        var expectedTypeOverrides = expectedTypeOverrides
        if ctx.builderInference != nil,
           candidates.count == 1, let candidate = candidates.first,
           sema.symbols.symbol(candidate)?.kind != .constructor,
           let signature = sema.symbols.functionSignature(for: candidate),
           signature.classTypeParameterCount > 0,
           signature.typeParameterSymbols.count == signature.classTypeParameterCount,
           sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
           let receiver = receiverType ?? ctx.implicitReceiverType,
           let mapping = parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx)
        {
            for (argument, parameter) in mapping where expectedTypeOverrides[argument] == nil {
                guard let sourceType = contextualCallArgumentType(
                    args[argument], parameterIndex: parameter, in: signature, ctx: ctx
                ) else { continue }
                let specializedType = applyReceiverClassTypeArgs(
                    to: sourceType, signature: signature, candidate: candidate,
                    receiverType: receiver, sema: sema
                )
                guard ctx.builderInference?.mentionsVariable(specializedType, types: sema.types) != true else { continue }
                switch ast.arena.expr(args[argument].expr) {
                case .intLiteral, .uintLiteral:
                    expectedTypeOverrides[argument] = specializedType
                case let .unaryExpr(op, operand, _) where op == .unaryPlus || op == .unaryMinus:
                    if case .intLiteral = ast.arena.expr(operand) {
                        expectedTypeOverrides[argument] = specializedType
                    }
                default: break
                }
            }
        }

        var inferredNonLambdaArgTypes = preInferredNonLambdaArgTypes
        var fixedFunctionArguments: [Int: FixedFunctionArgument] = [:]
        let needsFixedArguments = candidates.count > 1 && receiverType == nil
            && ctx.implicitReceiverType == nil && ctx.builderInference == nil && explicitTypeArgs.isEmpty
            && args.contains {
                if case .ifExpr = ast.arena.expr($0.expr) { return true }
                return false
            }
        var lambdaLiteralIndices: Set<Int> = []
        var inputOnlyLambdaIndices: Set<Int> = []
        var blockedLambdaRefinement = false
        var hasUnresolvableImplicitLambdaParameter = false
        var discardedExpectedTypeHintIndices: Set<Int> = []
        var argumentCtx = ctx

        func inferNumericArgument(_ argument: CallArgument, at index: Int, expectedType: TypeID?) -> TypeID {
            if reusePreInferredNumericArguments,
               let cachedType = preInferredNonLambdaArgTypes[index],
               expectedType == nil || expectedType == cachedType
            {
                return cachedType
            }
            return driver.inferExpr(
                argument.expr, ctx: argumentCtx, locals: &locals, expectedType: expectedType
            )
        }

        for (index, argument) in args.enumerated() {
            guard let argumentExpr = ast.arena.expr(argument.expr) else {
                continue
            }
            argumentCtx.callArgumentExprBeingInferred = argument.expr
            if ast.arena.isAnonymousFunction(argument.expr) {
                continue
            }
            switch argumentExpr {
            case .lambdaLiteral:
                lambdaLiteralIndices.insert(index)
            case .callableRef:
                break
            case .intLiteral:
                let literalExpectedType = uniformNumericLiteralParameterType(
                    at: index,
                    argumentLabel: argument.label,
                    candidates: candidates,
                    sema: sema
                )
                inferredNonLambdaArgTypes[index] = inferNumericArgument(
                    argument, at: index, expectedType: literalExpectedType
                )
            case .uintLiteral:
                let literalExpectedType = uniformUnsignedLiteralParameterType(
                    at: index,
                    argumentLabel: argument.label,
                    candidates: candidates,
                    sema: sema
                )
                inferredNonLambdaArgTypes[index] = inferNumericArgument(
                    argument, at: index, expectedType: literalExpectedType
                )
            case .unaryExpr(let op, let operandID, _):
                guard (op == .unaryPlus || op == .unaryMinus),
                      case .intLiteral = ast.arena.expr(operandID)
                else {
                    if inferredNonLambdaArgTypes[index] == nil {
                        inferredNonLambdaArgTypes[index] = driver.inferExpr(argument.expr, ctx: argumentCtx, locals: &locals)
                    }
                    continue
                }
                let literalExpectedType = uniformNumericLiteralParameterType(
                    at: index,
                    argumentLabel: argument.label,
                    candidates: candidates,
                    sema: sema
                )
                inferredNonLambdaArgTypes[index] = inferNumericArgument(
                    argument, at: index, expectedType: literalExpectedType
                )
            default:
                if let expectedType = expectedTypeOverrides[index],
                   isInferableNestedCallExpr(argument.expr, ast: ast)
                {
                    var contextualLocals = locals
                    var contextualContext = argumentCtx
                    if expectedTypeHintIndices.contains(index) {
                        contextualContext.validatesLiftedHintCollectionArguments = true
                    }
                    // The engine dedups identical diagnostics, so an error
                    // already live inside the argument range makes a re-emitted
                    // identical one invisible to `emittedError` — the
                    // contextual inference would look clean while a genuine
                    // failure is silently dropped below. Clear the range
                    // first and restore the removed diagnostics unless the
                    // inference actually succeeded (KUU-4002).
                    let argumentRange = ast.arena.exprRange(argument.expr)
                    let removedDiagnostics = argumentRange.map {
                        sema.diagnostics.removeErrorDiagnostics(containedIn: $0)
                    } ?? []
                    // Checkpoint after the range removal: the removed
                    // diagnostics shift later entries down, so a checkpoint
                    // taken beforehand would misalign `emittedError` and
                    // `rollback` with the diagnostics this pass appends.
                    let diagnosticsCheckpoint = sema.diagnostics.checkpoint()
                    let contextualType = driver.inferExpr(
                        argument.expr,
                        ctx: contextualContext,
                        locals: &contextualLocals,
                        expectedType: expectedType
                    )
                    let emittedError = sema.diagnostics.diagnostics.dropFirst(diagnosticsCheckpoint).contains {
                        $0.severity == .error
                    }
                    // A lifted covariant result supplies a hint, not an exact
                    // argument requirement. A fixed Box<Int> factory can fail
                    // against Box<Any> while still satisfying the outer Base<Any>.
                    if contextualType == sema.types.errorType || emittedError {
                        // The override is only a contextual hint: an argument
                        // that cannot be inferred under it may still resolve
                        // plainly, letting an inapplicable member fall through
                        // to an extension overload (KUU-4188). Roll back the
                        // failed pass's diagnostics and re-infer without the hint.
                        sema.diagnostics.rollback(to: diagnosticsCheckpoint)
                        removedDiagnostics.forEach { sema.diagnostics.emit($0) }
                        discardedExpectedTypeHintIndices.insert(index)
                        inferredNonLambdaArgTypes[index] = driver.inferExpr(
                            argument.expr, ctx: argumentCtx, locals: &locals
                        )
                        continue
                    }
                    locals = contextualLocals
                    inferredNonLambdaArgTypes[index] = contextualType
                    continue
                }
                if inferredNonLambdaArgTypes[index] != nil {
                    continue
                }
                let inferred = driver.inferExpr(
                    argument.expr, ctx: argumentCtx, locals: &locals,
                    expectedType: expectedTypeOverrides[index]
                )
                inferredNonLambdaArgTypes[index] = inferred
                if needsFixedArguments, case .nameRef = argumentExpr {
                    fixedFunctionArguments[index] = fixedFunctionArgument(
                        at: index, args: args, inferredType: inferred, locals: locals, ctx: ctx
                    )
                }
            }
        }

        for (index, argument) in args.enumerated() {
            if let type = inferredNonLambdaArgTypes[index],
               let companionType = driver.helpers.retypeClassNameAsCompanionValue(
                   argument.expr, currentType: type, ast: ast, sema: sema
               )
            {
                inferredNonLambdaArgTypes[index] = companionType
            }
        }

        for (index, argument) in args.enumerated() {
            if let type = inferredNonLambdaArgTypes[index] {
                inferredNonLambdaArgTypes[index] = sourceLevelRangeArgumentType(
                    argument.expr, inferredType: type, ctx: ctx
                )
            }
        }

        if lambdaLiteralIndices.count > 1 {
            blockedLambdaRefinement = true
        }

        // Resolve source function returns only after header-based argument
        // pruning, so an inapplicable same-named overload cannot look recursive.
        if candidates.contains(where: {
            driver.inferredReturnFunctions[$0] != nil
                && !driver.checkedInferredReturnFunctions.contains($0)
        }) {
            let narrowed = narrowedCallCandidates(
                candidates: candidates,
                args: args,
                callRange: callRange,
                inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                receiverType: receiverType,
                boundObjectDispatchReceiverCandidates: boundObjectDispatchReceiverCandidates,
                ctx: ctx
            )
            if narrowed.count == 1 {
                driver.inferFunctionReturnTypesIfNeeded(for: narrowed)
            }
        }

        // Each argument's expected type is computed and applied before moving to
        // the next one, so an already-inferred lambda constrains the arguments
        // that follow it: in `fold({ k, e -> ... }, { k, acc, e -> ... })` the
        // accumulator type is only pinned down by the first lambda's return type.
        var argTypes = [TypeID](repeating: sema.types.errorType, count: args.count)
        for (index, argument) in args.enumerated() {
            defer { ctx.dataFlow.localStability.inPlaceLambdaScopes.remove(argument.expr) }
            argumentCtx.callArgumentExprBeingInferred = argument.expr
            let override: TypeID? = if let override = expectedTypeOverrides[index],
                                        !discardedExpectedTypeHintIndices.contains(index) {
                override
            } else {
                nil
            }
            var contextualExpectedType = override
            var isSamConversionArgument = false
            var perCandidateExpectedTypes: [TypeID] = []
            var isSafeCallReturnUpperBound = false
            let hasExpectedTypeOverride = override != nil
            if let argumentExpr = ast.arena.expr(argument.expr) {
                let narrowedCandidates = narrowedCallCandidates(
                    candidates: candidates,
                    args: args,
                    callRange: callRange,
                    inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                    receiverType: receiverType,
                    boundObjectDispatchReceiverCandidates: boundObjectDispatchReceiverCandidates,
                    recoverIfEmpty: receiverType == nil,
                    ctx: ctx
                )
                let expectedTypeCandidates = narrowedCandidates.isEmpty ? candidates : narrowedCandidates

                if hasExpectedTypeOverride {
                    if case .lambdaLiteral = argumentExpr {
                        markInPlaceLambdaScopeIfApplicable(
                            argument.expr,
                            at: index,
                            label: argument.label,
                            args: args,
                            candidates: expectedTypeCandidates,
                            ctx: ctx
                        )
                        let expectation = lambdaLiteralExpectedType(
                            at: index,
                            args: args,
                            callRange: callRange,
                            candidates: expectedTypeCandidates,
                            explicitTypeArgs: explicitTypeArgs,
                            receiverType: receiverType,
                            inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                            resolver: ctx.resolver,
                            sema: sema,
                            ctx: ctx
                        )
                        recordLambdaDeclaredReturnExpectationIfErased(
                            argument.expr,
                            expectationType: expectation.type,
                            sema: sema
                        )
                    }
                } else {
                    switch argumentExpr {
                case .intLiteral:
                    contextualExpectedType = uniformNumericLiteralParameterType(
                        at: index,
                        argumentLabel: argument.label,
                        candidates: expectedTypeCandidates,
                        sema: sema
                    )
                case .uintLiteral:
                    contextualExpectedType = uniformUnsignedLiteralParameterType(
                        at: index,
                        argumentLabel: argument.label,
                        candidates: expectedTypeCandidates,
                        sema: sema
                    )
                case .unaryExpr(let op, let operandID, _):
                    if (op == .unaryPlus || op == .unaryMinus),
                       case .intLiteral = ast.arena.expr(operandID)
                    {
                        contextualExpectedType = uniformNumericLiteralParameterType(
                            at: index,
                            argumentLabel: argument.label,
                            candidates: expectedTypeCandidates,
                            sema: sema
                        )
                    }
                case .callableRef, .blockExpr:
                    if case .blockExpr = argumentExpr,
                       !ast.arena.isAnonymousFunction(argument.expr)
                    {
                        break
                    }
                    contextualExpectedType = contextualCallableReferenceArgumentType(
                        at: index,
                        argumentLabel: argument.label,
                        args: args,
                        callRange: callRange,
                        expectedCandidates: expectedTypeCandidates,
                        callCandidates: candidates,
                        explicitTypeArgs: explicitTypeArgs,
                        receiverType: receiverType,
                        inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                        callResultType: contextualCallResultType,
                        resolver: ctx.resolver,
                        ctx: ctx
                    )
                    if case .callableRef = argumentExpr, let receiverType,
                       !expectedTypeHintIndices.contains(index), narrowedCandidates.count == 1,
                       let signature = sema.symbols.functionSignature(for: narrowedCandidates[0]),
                       let parameter = lambdaParameterTypeForArgument(
                           at: index, args: args, callRange: callRange, in: signature, ctx: ctx
                       ),
                       let contextualExpectedType,
                       case let .classType(declared) = sema.types.kind(of: parameter),
                       case let .classType(resolved) = sema.types.kind(of: contextualExpectedType),
                       declared.classSymbol == resolved.classSymbol,
                       !sema.types.typeContainsAnyTypeParam(contextualExpectedType),
                       driver.helpers.samFunctionType(for: contextualExpectedType, sema: sema) != nil,
                       receiverConstraintIsFeasible(signature: signature, receiverType: receiverType, callRange: callRange, ctx: ctx)
                    {
                        isSamConversionArgument = true
                    }
                case .ifExpr, .binary(.elvis, _, _, _):
                    contextualExpectedType = uniformContextualParameterType(
                        for: argument,
                        at: index,
                        candidates: expectedTypeCandidates,
                        receiverType: receiverType ?? ctx.implicitReceiverType,
                        ctx: ctx
                    )
                    if contextualExpectedType == nil, receiverType == nil, ctx.implicitReceiverType == nil,
                       lambdaLiteralIndices.isEmpty, inferredNonLambdaArgTypes[index] == sema.types.intType
                    {
                        contextualExpectedType = uniformNumericConditionalParameterType(
                            at: index, args: args, candidates: candidates,
                            explicitTypeArgs: explicitTypeArgs,
                            inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                            fixedFunctionArguments: fixedFunctionArguments, callRange: callRange, ctx: ctx
                        )
                    }
                case let .lambdaLiteral(lambdaParams, _, _, _):
                    markInPlaceLambdaScopeIfApplicable(
                        argument.expr,
                        at: index,
                        label: argument.label,
                        args: args,
                        candidates: expectedTypeCandidates,
                        ctx: ctx
                    )
                    let expectation = lambdaLiteralExpectedType(
                        at: index,
                        args: args,
                        callRange: callRange,
                        candidates: expectedTypeCandidates,
                        explicitTypeArgs: explicitTypeArgs,
                        receiverType: receiverType,
                        contextualCallResultType: ctx.isElvisBranchExpectedTypeHint ? nil : contextualCallResultType,
                        inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                        resolver: ctx.resolver,
                        sema: sema,
                        ctx: ctx
                    )
                    // For a generic scope function such as `T.let(block: (T) -> R): R`,
                    // the expected call result fixes R before the lambda body is
                    // inferred. Keep the receiver-derived T in the expected lambda
                    // while replacing only its matching return type parameter.
                    // Use the same narrowed candidates that supplied the lambda shape:
                    // an inapplicable unqualified extension must not hide this context.
                    // An Elvis LHS result may stay nullable (`x?.let { ... } ?: fb`),
                    // so its expected type only bounds R from above; forcing the
                    // non-null form would reject a legitimately nullable body
                    // before overload resolution can pick `R = T?` (KUU-4279).
                    let contextualLambdaType = contextualCallableArgumentType(
                        expectation.type,
                        callResultType: ctx.isElvisBranchExpectedTypeHint
                            ? contextualCallResultType.map { sema.types.makeNullable($0) }
                            : contextualCallResultType,
                        candidates: expectedTypeCandidates,
                        argumentIndex: index,
                        argumentLabel: argument.label,
                        args: args,
                        inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                        allowsUnconstrainedLambdaInput: candidates.count == 1 && args.count == 1
                            && explicitTypeArgs.isEmpty
                            && !ctx.isElvisBranchExpectedTypeHint
                            && ast.arena.lambdaParamTypeRefs(for: argument.expr)?.contains(where: { $0 != nil }) != true,
                        sema: sema
                    )
                    contextualExpectedType = contextualLambdaType
                    // A nullable expectation for the safe-call expression is an
                    // upper bound, not the inferred return of a generic callback.
                    // Its body still needs this expectation (e.g. for nested calls).
                    if isSafeMemberCall,
                       let expected = expectation.type,
                       case let .functionType(template) = sema.types.kind(of: expected),
                       case .typeParam = sema.types.kind(of: template.returnType),
                       let contextualLambdaType,
                       case let .functionType(contextual) = sema.types.kind(of: contextualLambdaType),
                       sema.types.nullability(of: contextual.returnType) == .nullable
                    {
                        isSafeCallReturnUpperBound = true
                    }
                    if let contextualLambdaType, expectedTypeCandidates.count == 1,
                       let candidate = expectedTypeCandidates.first,
                       let signature = sema.symbols.functionSignature(for: candidate)
                    {
                        contextualExpectedType = applyDispatchReceiverClassTypeArgs(
                            to: contextualLambdaType, signature: signature, candidate: candidate, ctx: ctx
                        )
                    }
                    recordLambdaDeclaredReturnExpectationIfErased(
                        argument.expr,
                        expectationType: expectation.type,
                        sema: sema
                    )
                    let perCandidateResultType = ctx.isElvisBranchExpectedTypeHint
                        ? contextualCallResultType.map { sema.types.makeNullable($0) }
                        : contextualCallResultType
                    // A unique ordinary generic call can still need a
                    // concrete result context to fix its callback input.
                    // Reuse the same mapped sibling/result constraints used
                    // by the multi-candidate specialization; never pin the
                    // callback's return-only variable to the result hint.
                    if expectedTypeCandidates.count == 1,
                       let candidate = expectedTypeCandidates.first,
                       explicitTypeArgs.isEmpty, lambdaParams.isEmpty,
                       !expectation.isInputOnly, !expectation.blocksRefinement,
                       !ctx.isElvisBranchExpectedTypeHint, ctx.builderInference == nil,
                       receiverType == nil, ctx.implicitReceiverType == nil,
                       let resultContext = perCandidateResultType,
                       case let .classType(resultNominal) = sema.types.kind(of: resultContext),
                       resultNominal.nullability == .nonNull,
                       !typeContainsErrorType(resultContext, sema: sema),
                       !sema.types.typeContainsAnyTypeParam(resultContext),
                       resultNominal.args.allSatisfy({ if case .invariant = $0 { return true }; return false }),
                       let signature = sema.symbols.functionSignature(for: candidate),
                       signature.receiverType == nil, signature.classTypeParameterCount == 0,
                       !args.contains(where: \.isSpread),
                       case let .classType(declaredResult) = sema.types.kind(of: signature.returnType),
                       declaredResult.classSymbol == resultNominal.classSymbol,
                       declaredResult.args.count == resultNominal.args.count,
                       let mapping = parameterMappingForCallArguments(
                           args, in: signature, callRange: callRange, ctx: ctx
                       ),
                       mapping.count == args.count,
                       mapping.values.allSatisfy({ position in
                           !signature.valueParameterIsVararg.indices.contains(position)
                               || !signature.valueParameterIsVararg[position]
                       }),
                       inferredNonLambdaArgTypes.keys.contains(where: { sibling in
                           sibling != index
                               && mapping[sibling] != nil
                               && inferredNonLambdaArgTypes[sibling].map {
                                   !typeContainsErrorType($0, sema: sema)
                                       && !sema.types.typeContainsAnyTypeParam($0)
                               } == true
                       }),
                       let ordinaryType = contextualExpectedType,
                       case let .functionType(ordinary) = sema.types.kind(of: ordinaryType),
                       ordinary.receiver == nil, ordinary.contextReceivers.isEmpty,
                       ordinary.params.count == 1,
                       case let .typeParam(input) = sema.types.kind(of: ordinary.params[0]),
                       signature.typeParameterSymbols.contains(input.symbol),
                       let resultPosition = declaredResult.args.firstIndex(where: {
                           $0.projectionComponents.type == ordinary.params[0]
                       }),
                       let expectedInput = resultNominal.args[resultPosition].projectionComponents.type,
                       declaredResult.args.indices.allSatisfy({ position in
                           declaredResult.args[position].projectionComponents.type != ordinary.params[0]
                               || resultNominal.args[position].projectionComponents.type == expectedInput
                       }),
                       let specializedType = contextualLambdaExpectedTypeForCandidate(
                           signature: signature, argumentIndex: index, argumentLabel: argument.label,
                           args: args, inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                           callResultType: resultContext, receiverType: nil, ctx: ctx
                       ),
                       case let .functionType(specialized) = sema.types.kind(of: specializedType),
                       specialized.receiver == nil, specialized.contextReceivers.isEmpty,
                       specialized.params.count == 1, specialized.params[0] == expectedInput,
                       !typeContainsErrorType(specialized.params[0], sema: sema),
                       !sema.types.typeContainsAnyTypeParam(specialized.params[0])
                    {
                        contextualExpectedType = sema.types.make(.functionType(FunctionType(
                            contextReceivers: ordinary.contextReceivers, receiver: ordinary.receiver,
                            params: specialized.params, returnType: ordinary.returnType,
                            isSuspend: ordinary.isSuspend, isCallableReference: ordinary.isCallableReference,
                            nullability: ordinary.nullability, throws: ordinary.throws
                        )))
                    }
                    if expectedTypeCandidates.count > 1,
                       let perCandidateResultType
                    {
                        var candidateExpectedTypes: [TypeID] = []
                        for candidate in expectedTypeCandidates {
                            guard let signature = sema.symbols.functionSignature(for: candidate),
                                  let specialized = contextualLambdaExpectedTypeForCandidate(
                                      signature: signature,
                                      argumentIndex: index,
                                      argumentLabel: argument.label,
                                      args: args,
                                      inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                                      callResultType: perCandidateResultType,
                                      receiverType: receiverType ?? ctx.implicitReceiverType,
                                      ctx: ctx
                                  ),
                                  !candidateExpectedTypes.contains(specialized)
                            else {
                                continue
                            }
                            // Result context can specialize a generic callback, but
                            // must not replace the concrete receiverless lambda shape
                            // already selected by ordinary contextual inference.
                            if explicitTypeArgs.isEmpty, lambdaParams.isEmpty,
                               !expectation.isInputOnly, !expectation.blocksRefinement,
                               let ordinaryType = expectation.type,
                               case let .functionType(ordinary) = sema.types.kind(of: ordinaryType),
                               ordinary.receiver == nil, ordinary.params.isEmpty,
                               ordinary.contextReceivers.isEmpty,
                               ordinary.returnType == sema.types.unitType,
                               !ordinary.isSuspend, ordinary.nullability == .nonNull,
                               case let .functionType(specializedFunction) = sema.types.kind(of: specialized),
                               specializedFunction.receiver != nil,
                               !expectedTypeCandidates.contains(where: {
                                   hasOverloadResolutionByLambdaReturnTypeAnnotation(symbol: $0, sema: sema)
                               })
                            {
                                continue
                            }
                            candidateExpectedTypes.append(specialized)
                        }
                        if !candidateExpectedTypes.isEmpty {
                            perCandidateExpectedTypes = candidateExpectedTypes
                        }
                    }
                    if declaresConcreteLambdaParameterTypes(
                        at: index,
                        args: args,
                        callRange: callRange,
                        candidates: expectedTypeCandidates,
                        sema: sema,
                        ctx: ctx
                    ) {
                        sema.bindings.markSourceDeclaredExpectedType(argument.expr)
                    }
                    if expectation.isInputOnly {
                        inputOnlyLambdaIndices.insert(index)
                    }
                    if expectation.blocksRefinement {
                        blockedLambdaRefinement = true
                        if lambdaParams.isEmpty,
                           expectation.hasAmbiguousImplicitParameterShape,
                           lambdaBodyUsesImplicitIt(argument.expr, ctx: ctx)
                        {
                            hasUnresolvableImplicitLambdaParameter = true
                        }
                    }
                default:
                    break
                }
                }
            }

            if !perCandidateExpectedTypes.isEmpty {
                var perCandidateContext = lambdaContextOverrides[index] ?? ctx
                perCandidateContext.callArgumentExprBeingInferred = argument.expr
                if isSafeCallReturnUpperBound {
                    perCandidateContext.safeCallLambdaReturnUpperBoundExpr = argument.expr
                }
                if expectedTypeHintIndices.contains(index) {
                    perCandidateContext.validatesLiftedHintCollectionArguments = true
                }
                var committedType: TypeID?
                var committedExpectedType: TypeID?
                var committedLocals: LocalBindings?
                for candidateExpectedType in perCandidateExpectedTypes {
                    let checkpoint = sema.diagnostics.checkpoint()
                    var candidateLocals = locals
                    let candidateType = driver.inferExpr(
                        argument.expr,
                        ctx: perCandidateContext,
                        locals: &candidateLocals,
                        expectedType: candidateExpectedType
                    )
                    let emittedError = sema.diagnostics.diagnostics
                        .dropFirst(checkpoint)
                        .contains { $0.severity == .error }
                    if candidateType != sema.types.errorType, !emittedError {
                        committedType = candidateType
                        committedExpectedType = candidateExpectedType
                        committedLocals = candidateLocals
                        break
                    }
                    sema.diagnostics.rollback(to: checkpoint)
                }
                if let committedType, let committedExpectedType, let committedLocals {
                    locals = committedLocals
                    argTypes[index] = inputOnlyLambdaIndices.contains(index)
                        ? rebuildLambdaLiteralType(
                            exprID: argument.expr,
                            inferredType: committedType,
                            contextualExpectedType: committedExpectedType,
                            sema: sema
                        )
                        : committedType
                } else {
                    argTypes[index] = driver.inferExpr(
                        argument.expr,
                        ctx: argumentCtx,
                        locals: &locals,
                        expectedType: contextualExpectedType
                    )
                }
            } else if let contextualExpectedType = contextualExpectedType {
                var inferenceContext = lambdaContextOverrides[index] ?? ctx
                inferenceContext.callArgumentExprBeingInferred = argument.expr
                if isSafeCallReturnUpperBound {
                    inferenceContext.safeCallLambdaReturnUpperBoundExpr = argument.expr
                }
                let isCallableReferenceArgument: Bool = {
                    if case .callableRef = ast.arena.expr(argument.expr) { return true }
                    return ast.arena.isAnonymousFunction(argument.expr)
                }()
                if isCallableReferenceArgument {
                    inferenceContext.isCallableReferenceArgument = true
                }
                if isCallableReferenceArgument, !isSamConversionArgument {
                    let parameters = candidates.flatMap { candidate -> [SymbolID] in
                        guard let signature = sema.symbols.functionSignature(for: candidate) else { return [] }
                        // A constructor infers its own class arguments from the callback.
                        // Captured enclosing parameters and explicit arguments are already fixed.
                        if case .callableRef = ast.arena.expr(argument.expr),
                           sema.symbols.symbol(candidate)?.kind == .constructor,
                           let owner = sema.symbols.parentSymbol(for: candidate)
                        {
                            let captured = sema.types.enclosingTypeParameterSymbols(for: owner).count
                            return signature.typeParameterSymbols.dropFirst(captured).enumerated().compactMap { index, parameter in
                                resolvedExplicitTypeArgument(at: index, in: explicitTypeArgs) == nil ? parameter : nil
                            }
                        }
                        return Array(signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount))
                    }
                    inferenceContext.callableReferenceInferenceParameters.formUnion(parameters)
                    inferenceContext.callableReferenceInferenceParameters.subtract(
                        driver.helpers.lexicalTypeParameterSymbols(in: ctx)
                    )
                }
                if expectedTypeHintIndices.contains(index) {
                    inferenceContext.validatesLiftedHintCollectionArguments = true
                }
                let checkpoint = sema.diagnostics.checkpoint()
                var contextualLocals = locals
                var inferredType = driver.inferExpr(
                    argument.expr,
                    ctx: inferenceContext,
                    locals: &contextualLocals,
                    expectedType: contextualExpectedType,
                    isSamConversionArgument: isSamConversionArgument
                )
                let emittedError = sema.diagnostics.diagnostics.dropFirst(checkpoint).contains {
                    $0.severity == .error
                }
                if expectedTypeHintIndices.contains(index),
                   inferredType == sema.types.errorType || emittedError {
                    sema.diagnostics.rollback(to: checkpoint)
                    inferredType = driver.inferExpr(argument.expr, ctx: inferenceContext, locals: &locals)
                    inputOnlyLambdaIndices.remove(index)
                } else {
                    locals = contextualLocals
                }
                if inputOnlyLambdaIndices.contains(index) {
                    argTypes[index] = rebuildLambdaLiteralType(
                        exprID: argument.expr,
                        inferredType: inferredType,
                        contextualExpectedType: contextualExpectedType,
                        sema: sema
                    )
                } else {
                    argTypes[index] = inferredType
                }
            } else if let cached = inferredNonLambdaArgTypes[index] {
                argTypes[index] = cached
            } else {
                argTypes[index] = driver.inferExpr(argument.expr, ctx: argumentCtx, locals: &locals)
            }
            argTypes[index] = sourceLevelRangeArgumentType(
                argument.expr, inferredType: argTypes[index], ctx: ctx
            )
            inferredNonLambdaArgTypes[index] = argTypes[index]
        }

        let refinedArgTypes = args.enumerated().map { index, argument -> TypeID in
            if lambdaLiteralIndices.contains(index),
               case .classType = sema.types.kind(of: argTypes[index]),
               sema.bindings.isSamConversion(argument.expr),
               let functionType = sema.bindings.samUnderlyingFunctionType(for: argument.expr) {
                return functionType
            }
            if let samLambda = samConstructorLambdaArgument(argument.expr, ctx: ctx),
               let functionType = sema.bindings.samUnderlyingFunctionType(for: samLambda),
               samConstructorArgumentNeedsFunctionTypeWitness(
                   for: samLambda, candidates: candidates, ctx: ctx
               ) {
                return functionType
            }
            let type = argTypes[index]
            if !lambdaLiteralIndices.contains(index),
               let companionType = driver.helpers.retypeClassNameAsCompanionValue(
                   argument.expr, currentType: type, ast: ast, sema: sema
               )
            {
                return companionType
            }
            return type
        }

        return PreparedCallArguments(
            argTypes: collectPostponedArgumentConstraints(
                args: args, range: callRange, argTypes: refinedArgTypes, candidates: candidates,
                receiverType: receiverType, ctx: ctx
            ),
            fixedFunctionArguments: fixedFunctionArguments,
            lambdaLiteralIndices: lambdaLiteralIndices,
            inputOnlyLambdaIndices: inputOnlyLambdaIndices,
            blockedLambdaRefinement: blockedLambdaRefinement,
            hasUnresolvableImplicitLambdaParameter: hasUnresolvableImplicitLambdaParameter
        )
    }

    private func samConstructorArgumentNeedsFunctionTypeWitness(
        for samLambda: ExprID,
        candidates: [SymbolID],
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        guard let interfaceType = sema.bindings.samInterfaceType(for: samLambda),
              case .classType = sema.types.kind(of: interfaceType)
        else {
            return true
        }
        if ctx.resolver.containsStarProjection(interfaceType, typeSystem: sema.types) {
            return true
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(
            candidates.flatMap {
                sema.symbols.functionSignature(for: $0)?.typeParameterSymbols ?? []
            }
        )
        return ctx.resolver.containsTypeVariable(
            interfaceType,
            typeVarBySymbol: typeVarBySymbol,
            typeSystem: sema.types
        )
    }

    func resolveCallRespectingLambdaReturnType(
        candidates: [SymbolID],
        args: [CallArgument],
        argTypes: [TypeID],
        range: SourceRange,
        calleeName: InternedString,
        explicitTypeArgs: [TypeID],
        typeAliasConstructor: TypeAliasConstructorContext? = nil,
        expectedType: TypeID?,
        implicitReceiverType: TypeID?,
        bindsObjectDispatchReceiver: Bool = false,
        additionalDispatchReceiverTypes: [TypeID] = [],
        additionalBoundObjectDispatchReceiverCandidates: Set<SymbolID> = [],
        candidateArgumentTypes: [SymbolID: [Int: TypeID]] = [:],
        lambdaLiteralIndices: Set<Int>,
        inputOnlyLambdaIndices: Set<Int>,
        blockedLambdaRefinement: Bool,
        hasUnresolvableImplicitLambdaParameter: Bool,
        respectCallableScopeTiers: Bool = false,
        primitiveDispatchReceiverAnchor: SymbolID? = nil,
        ctx: TypeInferenceContext
    ) -> ResolvedCall {
        let resolved = resolveCallRespectingLambdaReturnTypeImpl(
            candidates: candidates,
            args: args,
            argTypes: argTypes,
            range: range,
            calleeName: calleeName,
            explicitTypeArgs: explicitTypeArgs,
            typeAliasConstructor: typeAliasConstructor,
            expectedType: expectedType,
            implicitReceiverType: implicitReceiverType,
            bindsObjectDispatchReceiver: bindsObjectDispatchReceiver,
            additionalDispatchReceiverTypes: additionalDispatchReceiverTypes,
            additionalBoundObjectDispatchReceiverCandidates: additionalBoundObjectDispatchReceiverCandidates,
            candidateArgumentTypes: candidateArgumentTypes,
            lambdaLiteralIndices: lambdaLiteralIndices,
            inputOnlyLambdaIndices: inputOnlyLambdaIndices,
            blockedLambdaRefinement: blockedLambdaRefinement,
            hasUnresolvableImplicitLambdaParameter: hasUnresolvableImplicitLambdaParameter,
            respectCallableScopeTiers: respectCallableScopeTiers,
            primitiveDispatchReceiverAnchor: primitiveDispatchReceiverAnchor,
            ctx: ctx
        )
        discardRescuedNestedCallArgumentDiagnostics(resolved: resolved, args: args, ctx: ctx)
        reportUnpinnedBareFactoryArgumentDiagnostics(
            resolved: resolved,
            args: args,
            argTypes: argTypes,
            ctx: ctx
        )
        return resolved
    }

    /// Build identical dispatch/context evidence for applicability probes and final binding.
    func preparedResolverCall(
        candidates: [SymbolID],
        args: [CallArgument],
        argTypes: [TypeID],
        range: SourceRange,
        calleeName: InternedString,
        explicitTypeArgs: [TypeID],
        typeAliasConstructor: TypeAliasConstructorContext? = nil,
        bindsObjectDispatchReceiver: Bool = false,
        additionalDispatchReceiverTypes: [TypeID] = [],
        additionalBoundObjectDispatchReceiverCandidates: Set<SymbolID> = [],
        preparedArgs: [CallArg]? = nil,
        primitiveDispatchReceiverAnchor: SymbolID? = nil,
        ctx: TypeInferenceContext
    ) -> CallExpr {
        let resolvedArgs = preparedArgs ?? zip(args, argTypes).map { argument, type in
            let literal = integerArgumentValues(argument.expr, ctx: ctx)
            return CallArg.source(
                argument, type: type, callRange: range, ast: ctx.ast,
                signedIntegerLiteral: literal.signed,
                unsignedIntegerLiteral: literal.unsigned
            )
        }
        return CallExpr(
            range: range,
            calleeName: calleeName,
            args: resolvedArgs,
            explicitTypeArgs: explicitTypeArgs,
            dispatchReceiverTypes: additionalDispatchReceiverTypes
                + importedObjectDispatchReceiverTypes(named: calleeName, candidates: candidates, ctx: ctx)
                + ctx.implicitReceiverMemberLookupEntries().map {
                    resolvedBuilderInferenceType($0.type, ctx: ctx)
                },
            boundObjectDispatchReceiverCandidates: additionalBoundObjectDispatchReceiverCandidates.union(
                bindsObjectDispatchReceiver
                ? importedObjectDispatchReceiverCandidates(named: calleeName, candidates: candidates, ctx: ctx)
                : []
            ),
            typeAliasConstructor: typeAliasConstructor,
            elvisLhsExpectedTypeHint: ctx.isElvisBranchExpectedTypeHint,
            elvisRhsCallResultTypeHint: ctx.elvisRhsCallResultTypeHint,
            primitiveDispatchReceiverAnchor: primitiveDispatchReceiverAnchor
        )
    }

    func resolveCallRespectingLambdaReturnTypeImpl(
        candidates originalCandidates: [SymbolID],
        args: [CallArgument],
        argTypes: [TypeID],
        range: SourceRange,
        calleeName: InternedString,
        explicitTypeArgs: [TypeID],
        typeAliasConstructor: TypeAliasConstructorContext? = nil,
        expectedType: TypeID?,
        implicitReceiverType: TypeID?,
        bindsObjectDispatchReceiver: Bool = false,
        additionalDispatchReceiverTypes: [TypeID] = [],
        additionalBoundObjectDispatchReceiverCandidates: Set<SymbolID> = [],
        candidateArgumentTypes: [SymbolID: [Int: TypeID]] = [:],
        lambdaLiteralIndices: Set<Int>,
        inputOnlyLambdaIndices originalInputOnlyLambdaIndices: Set<Int>,
        blockedLambdaRefinement: Bool,
        hasUnresolvableImplicitLambdaParameter: Bool,
        respectCallableScopeTiers: Bool = false,
        primitiveDispatchReceiverAnchor: SymbolID? = nil,
        ctx: TypeInferenceContext
    ) -> ResolvedCall {
        let resolvedArgs = zip(args, argTypes).map { argument, type in
            let literal = integerArgumentValues(argument.expr, ctx: ctx)
            return CallArg.source(
                argument, type: type, callRange: range, ast: ctx.ast,
                signedIntegerLiteral: literal.signed,
                unsignedIntegerLiteral: literal.unsigned
            )
        }
        func makeCall(for candidates: [SymbolID]) -> CallExpr {
            preparedResolverCall(
                candidates: candidates, args: args, argTypes: argTypes, range: range,
                calleeName: calleeName, explicitTypeArgs: explicitTypeArgs,
                typeAliasConstructor: typeAliasConstructor,
                bindsObjectDispatchReceiver: bindsObjectDispatchReceiver,
                additionalDispatchReceiverTypes: additionalDispatchReceiverTypes,
                additionalBoundObjectDispatchReceiverCandidates: additionalBoundObjectDispatchReceiverCandidates,
                preparedArgs: resolvedArgs,
                primitiveDispatchReceiverAnchor: primitiveDispatchReceiverAnchor,
                ctx: ctx
            )
        }

        var candidates = originalCandidates
        if respectCallableScopeTiers, originalCandidates.count > 1 {
            let byTier = Dictionary(grouping: originalCandidates) {
                callableInvocationScopePriority($0, named: calleeName, ctx: ctx)
            }
            if byTier.count > 1 {
                let contextType = overloadResolutionExpectedType(from: expectedType, sema: ctx.sema)
                for tier in byTier.keys.sorted() {
                    guard let group = byTier[tier] else { continue }
                    // Probe applicability, not the full lambda-return resolver:
                    // only the chosen tier may trigger inferred-return checking
                    // or report diagnostics. The standard probe treats the
                    // expected result as a generic inference hint, not a veto.
                    let probe = ctx.resolver.probeCall(
                        candidates: group,
                        call: makeCall(for: group),
                        expectedType: contextType,
                        implicitReceiverType: implicitReceiverType,
                        candidateArgumentTypes: candidateArgumentTypes,
                        ignoringLambdaReturnTypeArgumentIndices: originalInputOnlyLambdaIndices,
                        resultIsDiscarded: ctx.isCallResultDiscarded,
                        ctx: ctx.sema
                    )
                    if !probe.viableCandidates.isEmpty {
                        // Keep the entire selected tier for ordinary specificity
                        // and annotation-based lambda return refinement.
                        candidates = group
                        break
                    }
                }
            }
        }
        let call = makeCall(for: candidates)
        // Cross-tier context can leave the lambda marked input-only even when
        // the selected tier has a single overload. Its result still needs the
        // caller's expected-type constraint in this case.
        let inputOnlyLambdaIndices = candidates.count == 1 && candidates != originalCandidates
            ? [] : originalInputOnlyLambdaIndices

        if candidates.contains(where: {
            driver.inferredReturnFunctions[$0] != nil
                && !driver.checkedInferredReturnFunctions.contains($0)
        }) {
            // Select by receiver and arguments before inferring a return. An
            // unselected overload must not introduce a false dependency cycle.
            let selection = ctx.resolver.resolveCall(
                candidates: candidates,
                call: call,
                expectedType: nil,
                implicitReceiverType: implicitReceiverType,
                candidateArgumentTypes: candidateArgumentTypes,
                resultIsDiscarded: ctx.isCallResultDiscarded,
                ctx: ctx.sema
            )
            if selection.diagnostic == nil, let chosen = selection.chosenCallee {
                driver.inferFunctionReturnTypesIfNeeded(for: [chosen])
            }
        }

        func resolve(_ symbols: [SymbolID], expectedType: TypeID?) -> ResolvedCall {
            ctx.resolver.resolveCall(
                candidates: symbols,
                call: call,
                expectedType: expectedType,
                implicitReceiverType: implicitReceiverType,
                candidateArgumentTypes: candidateArgumentTypes,
                resultIsDiscarded: ctx.isCallResultDiscarded,
                ctx: ctx.sema
            )
        }

        let hasInputOnlyLambda = !inputOnlyLambdaIndices.isEmpty
        let hasRefinementAnnotation = (blockedLambdaRefinement || hasInputOnlyLambda) && candidates.contains {
            hasOverloadResolutionByLambdaReturnTypeAnnotation(symbol: $0, sema: ctx.sema)
        }
        let contextualExpectedType = overloadResolutionExpectedType(from: expectedType, sema: ctx.sema)
        // The post-probe plan counts lambda literals only; already-typed
        // function arguments must not cause the legacy early rejection.
        switch LeanParser.lambdaReturnTypeStart(
            blocked: blockedLambdaRefinement,
            annotated: hasRefinementAnnotation,
            unresolvedImplicitParameter: hasUnresolvableImplicitLambdaParameter,
            inputOnly: hasInputOnlyLambda,
            functionParameterCount: 0,
            functionArgumentCount: 0
        ) {
        case .resolveContextually:
            return validateConstructorTypeInference(
                resolve(candidates, expectedType: contextualExpectedType),
                args: args, argTypes: argTypes, explicitTypeArgs: explicitTypeArgs,
                expectedType: contextualExpectedType, range: range, ctx: ctx
            )
        case .ambiguous:
            return ambiguousCallResult(range: range, candidateSymbols: candidates, sema: ctx.sema)
        case .probe:
            break
        }

        let probe = ctx.resolver.probeCall(
            candidates: candidates,
            call: call,
            expectedType: nil,
            implicitReceiverType: implicitReceiverType,
            candidateArgumentTypes: candidateArgumentTypes,
            ignoringLambdaReturnTypeArgumentIndices: inputOnlyLambdaIndices,
            compareSpecificityBeforeLambdaRefinement: hasRefinementAnnotation,
            resultIsDiscarded: ctx.isCallResultDiscarded,
            ctx: ctx.sema
        )
        if let winner = probe.mostSpecificCandidate {
            return resolve([winner], expectedType: nil)
        }
        let viableSymbols = probe.viableCandidates.map(\.symbol)
        let lambdaIndex = lambdaLiteralIndices.first
        let viableCount = viableSymbols.count
        let literalCount = lambdaLiteralIndices.count
        let literalIsInputOnly = lambdaIndex.map { inputOnlyLambdaIndices.contains($0) } ?? false
        // The retired empty link set matched no candidate. Preserve the
        // original first lookup's lazy metadata demand before annotation reads.
        if let first = viableSymbols.first {
            _ = ctx.sema.symbols.externalLinkName(for: first)
        }
        switch LeanParser.lambdaReturnTypeAfterProbe(
            viableCount: viableCount,
            literalCount: literalCount,
            literalIsInputOnly: literalIsInputOnly,
            allExternal: viableSymbols.isEmpty,
            annotated: viableSymbols.contains {
                hasOverloadResolutionByLambdaReturnTypeAnnotation(symbol: $0, sema: ctx.sema)
            }
        ) {
        case .resolveOriginal:
            return resolve(candidates, expectedType: nil)
        case .resolveViableContextually:
            return resolve(viableSymbols, expectedType: contextualExpectedType)
        case .ambiguous:
            // A low-priority overload must not make a usable regular overload
            // ambiguous before the constraint solver can check applicability.
            // Keep the legacy ambiguity if no regular overload actually wins.
            let regularSymbols = viableSymbols.filter {
                !isLowPriorityInOverloadResolution($0, symbols: ctx.sema.symbols)
            }
            if regularSymbols.count == 1, viableSymbols.count > 1 {
                let ordinary = resolve(regularSymbols, expectedType: contextualExpectedType)
                if ordinary.diagnostic == nil, ordinary.chosenCallee != nil {
                    return ordinary
                }
            }
            // Identical unconstrained () -> T parameters contribute no relative
            // specificity. Distinguish the candidates by the ordinary argument
            // shape without selecting a different lambda return contract.
            if !hasRefinementAnnotation, !blockedLambdaRefinement,
               lambdaLiteralIndices.count == 1,
               let lambdaIndex, inputOnlyLambdaIndices.contains(lambdaIndex),
               let winner = ctx.resolver.mostSpecificCandidateWithEquivalentRefinedLambdaResults(
                   candidates: viableSymbols,
                   call: call,
                   lambdaArgumentIndex: lambdaIndex,
                   implicitReceiverType: implicitReceiverType,
                   candidateArgumentTypes: candidateArgumentTypes,
                   resultIsDiscarded: ctx.isCallResultDiscarded,
                   requiresUnconstrainedNullaryGenericLambda: true,
                   ctx: ctx.sema
               )
            {
                return resolve([winner], expectedType: nil)
            }
            return ambiguousCallResult(range: range, candidateSymbols: viableSymbols, sema: ctx.sema)
        case .refine:
            guard let lambdaIndex else {
                preconditionFailure("Lean lambda return refinement requires a lambda literal")
            }
            switch refineCandidatesByLambdaReturnType(
                candidateSymbols: viableSymbols,
                lambdaArgumentIndex: lambdaIndex,
                argType: argTypes[lambdaIndex],
                args: args,
                callRange: range,
                ctx: ctx,
                genericCandidateMatches: { candidate in
                    // Include the lambda result in the same constraint problem as
                    // the non-lambda arguments, receiver and declared bounds.
                    !ctx.resolver.probeCall(
                        candidates: [candidate],
                        call: call,
                        expectedType: nil,
                        implicitReceiverType: implicitReceiverType,
                        candidateArgumentTypes: candidateArgumentTypes,
                        resultIsDiscarded: ctx.isCallResultDiscarded,
                        ctx: ctx.sema
                    ).viableCandidates.isEmpty
                }
            ) {
            case .resolveOriginal:
                return resolve(candidates, expectedType: nil)
            case let .resolveCandidate(index):
                return resolve([viableSymbols[index]], expectedType: nil)
            case let .ambiguous(indices):
                let refinedCandidates = indices.map { viableSymbols[$0] }
                let unannotatedCandidates = refinedCandidates.filter {
                    !hasOverloadResolutionByLambdaReturnTypeAnnotation(symbol: $0, sema: ctx.sema)
                }
                guard !unannotatedCandidates.isEmpty else {
                    // Both a concrete selector and an inferred generic selector
                    // may end up with the same result type. They are applicable,
                    // but still have to be compared by ordinary specificity.
                    if let winner = ctx.resolver.mostSpecificCandidateWithEquivalentRefinedLambdaResults(
                        candidates: refinedCandidates,
                        call: call,
                        lambdaArgumentIndex: lambdaIndex,
                        implicitReceiverType: implicitReceiverType,
                        candidateArgumentTypes: candidateArgumentTypes,
                        resultIsDiscarded: ctx.isCallResultDiscarded,
                        ctx: ctx.sema
                    ) {
                        return resolve([winner], expectedType: nil)
                    }
                    return ambiguousCallResult(range: range, candidateSymbols: refinedCandidates, sema: ctx.sema)
                }
                let ordinarySelection = resolve(refinedCandidates, expectedType: nil)
                if ordinarySelection.diagnostic?.code != "KSWIFTK-SEMA-0003" {
                    return ordinarySelection
                }
                return resolve(unannotatedCandidates, expectedType: nil)
            }
        }
    }

    func overloadResolutionExpectedType(from expectedType: TypeID?, sema: SemaModule) -> TypeID? {
        guard expectedType != sema.types.unitType else {
            return nil
        }
        return expectedType
    }

    func narrowedCallCandidates(
        candidates: [SymbolID],
        args: [CallArgument],
        callRange: SourceRange,
        inferredNonLambdaArgTypes: [Int: TypeID],
        receiverType: TypeID?,
        boundObjectDispatchReceiverCandidates: Set<SymbolID> = [],
        forImplicitMemberApplicability: Bool = false,
        recoverIfEmpty: Bool = true,
        projectedNestedExpectedTypes: [Int: TypeID] = [:],
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let sema = ctx.sema

        func boundObjectReceiverType(for candidate: SymbolID) -> TypeID? {
            guard boundObjectDispatchReceiverCandidates.contains(candidate),
                  sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
                  let owner = sema.symbols.parentSymbol(for: candidate),
                  let ownerKind = sema.symbols.symbol(owner)?.kind,
                  ownerKind == .class || ownerKind == .interface || ownerKind == .object
            else { return nil }
            if let receiver = sema.symbols.functionSignature(for: candidate)?.receiverType,
               case let .classType(receiverClass) = sema.types.kind(of: receiver),
               receiverClass.classSymbol == owner
            {
                return receiver
            }
            guard ownerKind == .object else { return nil }
            return sema.types.make(.classType(ClassType(
                classSymbol: owner,
                args: [],
                nullability: .nonNull
            )))
        }

        // Except for bound object members, a candidate that declares an
        // extension/member receiver cannot be chosen without an explicit or
        // implicit receiver -- buildReceiverConstraints rejects it
        // outright in that case. Without pruning it here too, an unqualified
        // call such as `measureTimedValue { ... }` still sees an unrelated
        // same-named extension (e.g. `TimeSource.measureTimedValue`) as a live
        // candidate for the lambda's expected type, corrupting it even though
        // that extension can never actually be selected. A present-but-
        // mismatched receiver is left to final resolution, unchanged.
        let effectiveReceiverType = receiverType ?? ctx.implicitReceiverType
        let candidates = effectiveReceiverType != nil
            ? candidates
            : candidates.filter {
                sema.symbols.symbol($0)?.kind == .constructor
                    || sema.symbols.functionSignature(for: $0)?.receiverType == nil
                    || boundObjectReceiverType(for: $0) != nil
            }

        var narrowed = candidates.filter { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  isCallableArityCompatible(signature: signature, argCount: args.count),
                  let parameterMapping = parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx)
            else {
                return false
            }
            if forImplicitMemberApplicability,
               let effectiveReceiverType,
               inferredNonLambdaArgTypes.count == args.count {
                let actualTypes = args.indices.compactMap { inferredNonLambdaArgTypes[$0] }
                if implicitProjectedMemberWriteDiagnostic(
                    candidate: candidate, receiverType: effectiveReceiverType,
                    args: args, argumentTypes: actualTypes, parameterMapping: parameterMapping,
                    range: callRange, projectedNestedExpectedTypes: projectedNestedExpectedTypes, ctx: ctx
                ) != nil {
                    return false
                }
            }
            for (otherIndex, inferredType) in inferredNonLambdaArgTypes {
                guard args.indices.contains(otherIndex),
                      let parameterIndex = parameterMapping[otherIndex],
                      let parameterType = contextualCallArgumentType(
                          args[otherIndex],
                          parameterIndex: parameterIndex,
                          in: signature,
                          ctx: ctx
                      )
                else {
                    return false
                }
                let isNamedVarargArray = args[otherIndex].label != nil
                    && signature.valueParameterIsVararg.indices.contains(parameterIndex)
                    && signature.valueParameterIsVararg[parameterIndex]
                if args[otherIndex].isSpread || isNamedVarargArray {
                    // The final resolver checks the array shape and, for
                    // generic arrays, constrains the vararg element type.
                    // Comparing this array with the element parameter here
                    // prematurely prunes every viable candidate.
                    continue
                }
                if sema.types.isSubtype(inferredType, parameterType) {
                    continue
                }
                if integerLiteralFitsParameter(args[otherIndex].expr, parameterType: parameterType, ctx: ctx) {
                    continue
                }
                if forImplicitMemberApplicability,
                   isFunctionTypeLike(inferredType, sema: sema),
                   driver.helpers.samFunctionType(for: parameterType, sema: sema) != nil
                {
                    continue
                }
                guard typeMentionsTypeParameter(parameterType, sema: sema) else {
                    return false
                }
                if nominalFunctionArgumentShapeIsImpossible(
                    inferredType, for: parameterType, sema: sema
                ) {
                    return false
                }
                if case .functionType = sema.types.kind(of: sema.types.makeNonNullable(parameterType)),
                   !isFunctionTypeLike(inferredType, sema: sema)
                {
                    return false
                }
                if case let .classType(parameterClass) = sema.types.kind(of: parameterType),
                   case let .classType(argumentClass) = sema.types.kind(of: inferredType),
                   !sema.types.isNominalSubtypeSymbol(argumentClass.classSymbol, of: parameterClass.classSymbol)
                {
                    return false
                }
            }
            // Overloads that differ only in the arity of a function-typed
            // parameter (Grouping.fold's initialValue vs. initialValueSelector
            // forms) can be told apart before inference when the lambda spells
            // out its parameters: a `{ a, b -> ... }` argument can only match a
            // two-parameter function type. Without this the surviving
            // candidates disagree on the lambda's shape and no expected type is
            // pushed into the body, leaving its parameters untyped.
            for (argIndex, argument) in args.enumerated() where !forImplicitMemberApplicability {
                guard case let .lambdaLiteral(lambdaParams, _, _, _) = ctx.ast.arena.expr(argument.expr)
                else {
                    continue
                }
                guard let parameterType = lambdaParameterTypeForArgument(
                        at: argIndex,
                        args: args,
                        callRange: callRange,
                        in: signature,
                        ctx: ctx
                    ),
                      case let .functionType(functionType) = sema.types.kind(
                          of: sema.types.makeNonNullable(parameterType)
                      )
                else {
                    if !lambdaParams.isEmpty {
                        return false
                    }
                    continue
                }
                if lambdaParams.isEmpty {
                    if functionType.params.count > 1 {
                        return false
                    }
                } else if functionType.params.count != lambdaParams.count {
                    return false
                }
            }
            return true
        }

        // Prune candidates whose declared receiver the call-site receiver can
        // never satisfy: `onEach` is declared on `Sequence`, `Iterable`,
        // `Map`, and `CharSequence`, but a `String` receiver can only ever
        // select the `CharSequence` overload. Infeasible siblings still go
        // through final resolution unchanged — leaving them in this set only
        // corrupts the lambda's expected type with irreconcilable parameter
        // shapes and leaves implicit `it` untyped.
        if narrowed.count > 1 {
            let receiverFeasible = narrowed.filter { candidate in
                if sema.symbols.symbol(candidate)?.kind == .constructor {
                    return true
                }
                guard let signature = sema.symbols.functionSignature(for: candidate) else {
                    return false
                }
                return receiverConstraintIsFeasible(
                    signature: signature,
                    receiverType: boundObjectReceiverType(for: candidate) ?? effectiveReceiverType,
                    callRange: callRange,
                    ctx: ctx
                )
            }
            narrowed = receiverFeasible.isEmpty ? narrowed : receiverFeasible
        }

        if forImplicitMemberApplicability {
            return narrowed
        }

        // A bare lambda literal is itself a function value. When overloads
        // differ between a function-typed parameter and an unconstrained type
        // parameter at the same position, prefer the function-typed candidates
        // so the lambda receives a single contextual type. Otherwise a generic
        // overload can also bind its type parameter to the lambda's function
        // type, leaving equivalent candidates and untyped `it` parameters in
        // later lambdas. This is a general shape rule, not a stdlib-name rule.
        let emptyLambdaIndices = args.indices.filter { argIndex in
            guard case let .lambdaLiteral(lambdaParams, _, _, _) = ctx.ast.arena.expr(args[argIndex].expr),
                  lambdaParams.isEmpty
            else {
                return false
            }
            return true
        }
        func lambdaParameterType(of candidate: SymbolID, at argIndex: Int) -> TypeID? {
            guard let signature = sema.symbols.functionSignature(for: candidate) else {
                return nil
            }
            return lambdaParameterTypeForArgument(
                at: argIndex,
                args: args,
                callRange: callRange,
                in: signature,
                ctx: ctx
            )
        }
        func takesFunction(_ candidate: SymbolID, at argIndex: Int) -> Bool? {
            lambdaParameterType(of: candidate, at: argIndex).map {
                isFunctionTypeLike($0, sema: sema)
            }
        }

        let lambdaShapeIndices = emptyLambdaIndices.filter { argIndex in
            let hasFunctionCandidate = narrowed.contains { candidate in
                takesFunction(candidate, at: argIndex) == true
            }
            let hasNonFunctionCandidate = narrowed.contains { candidate in
                takesFunction(candidate, at: argIndex) == false
            }
            return hasFunctionCandidate && hasNonFunctionCandidate
        }
        let lambdaShapeNarrowed = narrowed.filter { candidate in
            lambdaShapeIndices.allSatisfy { argIndex in
                takesFunction(candidate, at: argIndex) == true
            }
        }
        if !lambdaShapeNarrowed.isEmpty,
           lambdaShapeNarrowed.count < narrowed.count
        {
            return lambdaShapeNarrowed
        }

        let nullOnlyLambdaIndices = emptyLambdaIndices.filter { argIndex in
            lambdaBodyIsNullLiteral(args[argIndex].expr, ctx: ctx)
        }
        let nullProducerNarrowed = narrowed.filter { candidate in
            nullOnlyLambdaIndices.allSatisfy { argIndex in
                guard let parameterType = lambdaParameterType(of: candidate, at: argIndex),
                      case let .functionType(functionType) = sema.types.kind(
                          of: sema.types.makeNonNullable(parameterType)
                      )
                else {
                    return false
                }
                return functionType.returnType == sema.types.nullableNothingType
            }
        }
        if !nullOnlyLambdaIndices.isEmpty,
           !nullProducerNarrowed.isEmpty,
           nullProducerNarrowed.count < narrowed.count
        {
            return nullProducerNarrowed
        }

        return narrowed.isEmpty && recoverIfEmpty ? candidates : narrowed
    }

    private func receiverConstraintIsFeasible(
        signature: FunctionSignature,
        receiverType: TypeID?,
        callRange: SourceRange,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        guard let receiverType,
              let declaredReceiver = signature.receiverType
        else {
            return true
        }
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        let nonNullDeclared = sema.types.makeNonNullable(declaredReceiver)
        let actualHead = resolveClassType(nonNullReceiver, sema: sema)?.classSymbol

        func matches(_ targetType: TypeID, unresolvedBound: Bool) -> Bool {
            let targetHead = resolveClassType(targetType, sema: sema)?.classSymbol
            switch LeanParser.receiverComparison(
                unresolvedBound: unresolvedBound,
                actualHead: actualHead,
                targetHead: targetHead
            ) {
            case .accept:
                return true
            case .nominal:
                return sema.types.isNominalSubtypeSymbol(
                    requireLeanResult(actualHead),
                    of: requireLeanResult(targetHead)
                )
            case .structural:
                return sema.types.isSubtype(nonNullReceiver, targetType)
            }
        }

        guard case let .typeParam(receiverTypeParam) = sema.types.kind(of: nonNullDeclared) else {
            guard matches(nonNullDeclared, unresolvedBound: false) else { return false }
            guard let nominal = resolveClassType(nonNullDeclared, sema: sema),
                  !sema.types.allTypeArguments(for: nominal).isEmpty else { return true }
            return ctx.resolver.canSolveReceiverConstraint(
                signature: signature, actualReceiver: nonNullReceiver, range: callRange, typeSystem: sema.types
            )
        }
        let signatureBounds: [TypeID]
        if let index = signature.typeParameterSymbols.firstIndex(of: receiverTypeParam.symbol),
           signature.typeParameterUpperBoundsList.indices.contains(index) {
            signatureBounds = signature.typeParameterUpperBoundsList[index]
        } else {
            signatureBounds = []
        }
        let symbolBounds = sema.symbols.typeParameterUpperBounds(for: receiverTypeParam.symbol)
        let bounds = LeanParser.mergeReceiverBounds(signature: signatureBounds, symbol: symbolBounds)
        guard !bounds.isEmpty else {
            return true
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        guard let typeVar = typeVarBySymbol[receiverTypeParam.symbol] else {
            return true
        }
        let substitution: [TypeVarID: TypeID] = [typeVar: nonNullReceiver]
        return bounds.allSatisfy { bound in
            let substitutedBound = sema.types.substituteTypeParameters(
                in: bound,
                substitution: substitution,
                typeVarBySymbol: typeVarBySymbol
            )
            let nonNullBound = sema.types.makeNonNullable(substitutedBound)
            let unresolvedBound: Bool
            if case .typeParam = sema.types.kind(of: nonNullBound) {
                unresolvedBound = true
            } else {
                unresolvedBound = false
            }
            return matches(nonNullBound, unresolvedBound: unresolvedBound)
        }
    }

    private func declaresConcreteLambdaParameterTypes(
        at index: Int,
        args: [CallArgument],
        callRange: SourceRange,
        candidates: [SymbolID],
        sema: SemaModule,
        ctx: TypeInferenceContext
    ) -> Bool {
        guard candidates.count == 1,
              let candidate = candidates.first,
              sema.symbols.isSourceBackedSymbol(candidate),
              let signature = sema.symbols.functionSignature(for: candidate),
              let parameterType = lambdaParameterTypeForArgument(
                      at: index,
                      args: args,
                      callRange: callRange,
                      in: signature,
                      ctx: ctx
                  ),
              case let .functionType(declared) = sema.types.kind(of: parameterType)
        else {
            return false
        }
        // The return type must be concrete too: a substituted `() -> Any?`
        // derived from the call's own expected result is not source
        // authority, and binding the lambda to it verbatim would erase the
        // body's inferred return (`Int? <: T`) before overload resolution
        // can solve the type variable (KUU-4496).
        return !declared.params.contains { typeMentionsTypeParameter($0, sema: sema) }
            && !declared.contextReceivers.contains { typeMentionsTypeParameter($0, sema: sema) }
            && !(declared.receiver.map { typeMentionsTypeParameter($0, sema: sema) } ?? false)
            && !typeMentionsTypeParameter(declared.returnType, sema: sema)
    }

    private func markInPlaceLambdaScopeIfApplicable(
        _ exprID: ExprID,
        at index: Int,
        label: InternedString?,
        args: [CallArgument],
        candidates: [SymbolID],
        ctx: TypeInferenceContext
    ) {
        let sema = ctx.sema
        guard !candidates.isEmpty,
              candidates.allSatisfy({ candidate in
                  guard let signature = sema.symbols.functionSignature(for: candidate),
                        label != nil || signature.parameterTypes.count == args.count,
                        let parameterIndex = parameterIndexForCallArgument(
                            at: index, label: label, in: signature, sema: sema
                        )
                  else {
                      return false
                  }
                  return ctx.dataFlow.localStability.isInPlaceParameter(
                      parameterIndex, function: candidate, sema: sema
                  )
              })
        else {
            return
        }
        ctx.dataFlow.localStability.inPlaceLambdaScopes.insert(exprID)
    }

    private func recordLambdaDeclaredReturnExpectationIfErased(
        _ exprID: ExprID,
        expectationType: TypeID?,
        sema: SemaModule
    ) {
        guard let expectationType,
              case let .functionType(declaredFunction) = sema.types.kind(of: expectationType),
              case .typeParam = sema.types.kind(of: declaredFunction.returnType)
        else {
            return
        }
        sema.bindings.bindLambdaDeclaredExpectedReturnType(
            exprID, type: declaredFunction.returnType
        )
    }

    /// Only a known concrete nominal argument can disprove the shape of
    /// a function parameter before its generic types are solved. Keep
    /// nullable, projected, unknown, and structurally open values deferred.
    func nominalFunctionArgumentShapeIsImpossible(
        _ argument: TypeID, for parameter: TypeID, sema: SemaModule
    ) -> Bool {
        guard !typeContainsErrorType(argument, sema: sema),
              case let .classType(nominal) = sema.types.kind(of: argument),
              nominal.nullability == .nonNull,
              nominal.args.allSatisfy({ if case .invariant = $0 { return true }; return false }),
              !sema.types.typeContainsAnyTypeParam(argument),
              sema.symbols.isSourceBackedSymbol(nominal.classSymbol),
              !sema.symbols.isSyntheticStubSymbol(nominal.classSymbol),
              case let .functionType(expected) = sema.types.kind(of: sema.types.makeNonNullable(parameter))
        else { return false }

        // Receiver/context and suspend conversions can alter the function
        // form, but never its total number of inputs. Keep every same-arity
        // structural or SAM witness; the ordinary resolver owns its types.
        let arity = expected.inputCount
        if sema.types.nominalFunctionType(for: argument)?.inputCount == arity
            || sema.types.inheritedFunctionInterfaceClassType(
                of: nominal, arity: arity, isSuspend: false
            ) != nil
            || sema.types.inheritedFunctionInterfaceClassType(
                of: nominal, arity: arity, isSuspend: true
            ) != nil
            || driver.helpers.samFunctionType(for: argument, sema: sema)?.inputCount == arity
        {
            return false
        }
        return true
    }

    private func isFunctionTypeLike(_ type: TypeID, sema: SemaModule) -> Bool {
        if case .functionType = sema.types.kind(of: sema.types.makeNonNullable(type)) {
            return true
        }
        return driver.helpers.samFunctionType(for: type, sema: sema) != nil
    }

    private func rebuildLambdaLiteralType(
        exprID: ExprID,
        inferredType: TypeID,
        contextualExpectedType: TypeID,
        sema: SemaModule
    ) -> TypeID {
        guard case let .lambdaLiteral(_, bodyExpr, _, _) = driver.ast.arena.expr(exprID),
              case let .functionType(functionType) = sema.types.kind(of: contextualExpectedType),
              let bodyType = sema.bindings.exprType(for: bodyExpr)
        else {
            return inferredType
        }

        return sema.types.make(.functionType(FunctionType(
            receiver: functionType.receiver,
            params: functionType.params,
            returnType: bodyType,
            isSuspend: functionType.isSuspend,
            nullability: functionType.nullability, receiverDslMarkers: functionType.receiverDslMarkers
        )))
    }

    private func refineCandidatesByLambdaReturnType(
        candidateSymbols: [SymbolID],
        lambdaArgumentIndex: Int,
        argType: TypeID,
        args: [CallArgument],
        callRange: SourceRange,
        ctx: TypeInferenceContext,
        genericCandidateMatches: (SymbolID) -> Bool
    ) -> LeanParser.LambdaReturnTypeRefinementAction {
        let sema = ctx.sema
        guard case let .functionType(argumentFunctionType) = sema.types.kind(of: argType) else {
            return LeanParser.lambdaReturnTypeRefinement(
                hasFunctionArgument: false,
                mappedReturns: Array(repeating: .missingFunctionParameter, count: candidateSymbols.count)
            )
        }

        let mappedReturns = candidateSymbols.map { candidate -> LeanParser.MappedLambdaReturn in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let parameterType = lambdaParameterTypeForArgument(
                      at: lambdaArgumentIndex,
                      args: args,
                      callRange: callRange,
                      in: signature,
                      ctx: ctx
                  ),
                  case let .functionType(parameterFunctionType) = sema.types.kind(of: parameterType)
            else {
                return .missingFunctionParameter
            }
            if signature.typeParameterSymbols.contains(where: {
                sema.types.typeContainsTypeParam(parameterFunctionType.returnType, symbol: $0)
            }) {
                return genericCandidateMatches(candidate) ? .compatible : .incompatible
            }
            return sema.types.isSubtype(argumentFunctionType.returnType, parameterFunctionType.returnType)
                ? .compatible : .incompatible
        }
        return LeanParser.lambdaReturnTypeRefinement(hasFunctionArgument: true, mappedReturns: mappedReturns)
    }

    func hasOverloadResolutionByLambdaReturnTypeAnnotation(
        symbol: SymbolID,
        sema: SemaModule
    ) -> Bool {
        sema.symbols.annotations(for: symbol).contains { annotation in
            KnownCompilerAnnotation.overloadResolutionByLambdaReturnType.matches(annotation.annotationFQName)
        }
    }

    private func ambiguousCallResult(
        range: SourceRange,
        candidateSymbols: [SymbolID],
        sema: SemaModule
    ) -> ResolvedCall {
        ResolvedCall(
            chosenCallee: nil,
            substitutedTypeArguments: [:],
            parameterMapping: [:],
            diagnostic: Diagnostic(
                severity: .error,
                code: "KSWIFTK-SEMA-0003",
                message: "Ambiguous overload resolution.",
                primaryRange: range,
                secondaryRanges: sema.symbols.sortedDeclSites(of: candidateSymbols)
            )
        )
    }

    private func contextualCallableArgumentType(
        _ expectation: TypeID?,
        callResultType: TypeID?,
        candidates: [SymbolID],
        argumentIndex: Int,
        argumentLabel: InternedString?,
        args: [CallArgument],
        inferredNonLambdaArgTypes: [Int: TypeID],
        allowsUnconstrainedLambdaInput: Bool,
        sema: SemaModule
    ) -> TypeID? {
        func fallback() -> TypeID? {
            contextualNestedResultLambdaType(
                expectation, callResultType: callResultType, candidates: candidates, sema: sema
            ) ?? expectation
        }
        guard let callResultType,
              candidates.count == 1,
              let signature = sema.symbols.functionSignature(for: candidates[0]),
              sema.types.makeNonNullable(signature.returnType) == signature.returnType,
              case let .typeParam(resultParameter) = sema.types.kind(of: signature.returnType),
              let expectation, case let .functionType(function) = sema.types.kind(of: expectation),
              case let .typeParam(returnParameter) = sema.types.kind(of: function.returnType),
              returnParameter.symbol == resultParameter.symbol
        else {
            return fallback()
        }
        let types = sema.types
        let inputs = function.params + function.contextReceivers + (function.receiver.map { [$0] } ?? [])
        let bindsInput = inputs.contains {
            types.typeContainsTypeParam($0, symbol: resultParameter.symbol)
        }
        if bindsInput {
            // A lone, unannotated lambda cannot infer `T` from its own
            // input in `fun <T> transform(f: (T) -> T): T`. A concrete
            // contextual result provides the missing upper bound. Do not
            // override receiver evidence, a discarded/nullable result hint,
            // or an explicit lambda input constraint.
            let receiverHasEvidence = signature.receiverType.map {
                types.typeContainsTypeParam($0, symbol: resultParameter.symbol)
            } ?? false
            guard allowsUnconstrainedLambdaInput,
                  !receiverHasEvidence,
                  !(signature.contextReceiverTypes + signature.contextParameterTypes).contains(where: {
                      types.typeContainsTypeParam($0, symbol: resultParameter.symbol)
                  }),
                  callResultType != types.unitType,
                  callResultType != types.errorType,
                  callResultType != types.nothingType,
                  types.makeNonNullable(callResultType) == callResultType,
                  !types.typeContainsAnyTypeParam(callResultType)
            else {
                return fallback()
            }
        }
        // The discarded call result can guide a generic lambda result only
        // when the type parameter is not already constrained by another
        // argument. For example, `minOfWith(Comparator<Int>()) { ... }` must
        // keep the selector result as Int even when the whole call is coerced
        // to Unit by an enclosing lambda.
        if let lambdaParameterIndex = parameterIndexForCallArgument(
            at: argumentIndex, label: argumentLabel, in: signature, sema: sema
        )
        {
            for (otherIndex, inferredType) in inferredNonLambdaArgTypes
            where otherIndex != argumentIndex && inferredType != sema.types.errorType
            {
                guard args.indices.contains(otherIndex),
                      let otherParameterIndex = parameterIndexForCallArgument(
                          at: otherIndex,
                          label: args[otherIndex].label,
                          in: signature,
                          sema: sema
                      ),
                      otherParameterIndex != lambdaParameterIndex,
                      signature.parameterTypes.indices.contains(otherParameterIndex)
                else { continue }
                if sema.types.typeContainsTypeParam(
                    signature.parameterTypes[otherParameterIndex], symbol: resultParameter.symbol
                ) {
                    return bindsInput ? fallback() : expectation
                }
            }
        }
        var contextualResult = callResultType
        let parameterIndex = signature.typeParameterSymbols.firstIndex(of: resultParameter.symbol)
        let declaredBounds = parameterIndex.flatMap {
            $0 < signature.typeParameterUpperBoundsList.count ? signature.typeParameterUpperBoundsList[$0] : nil
        } ?? []
        let bounds = declaredBounds + sema.symbols.typeParameterUpperBounds(for: resultParameter.symbol)
            .filter { !declaredBounds.contains($0) }
        for bound in bounds where !sema.types.isSubtype(contextualResult, bound) {
            guard !sema.types.typeContainsAnyTypeParam(bound),
                  sema.types.isSubtype(bound, contextualResult) else { return bindsInput ? fallback() : expectation }
            contextualResult = bound
        }
        if bindsInput {
            let variables = types.makeTypeVarBySymbol([resultParameter.symbol])
            if let variable = variables[resultParameter.symbol] {
                return types.substituteTypeParameters(
                    in: expectation, substitution: [variable: contextualResult], typeVarBySymbol: variables
                )
            }
            return fallback()
        }
        return sema.types.make(.functionType(FunctionType(
            contextReceivers: function.contextReceivers, receiver: function.receiver, params: function.params,
            returnType: returnParameter.nullability == .nullable ? sema.types.makeNullable(contextualResult) : contextualResult,
            isSuspend: function.isSuspend, nullability: function.nullability,
            throws: function.throws, receiverDslMarkers: function.receiverDslMarkers
        )))
    }

    private func contextualNestedResultLambdaType(
        _ expectation: TypeID?,
        callResultType: TypeID?,
        candidates: [SymbolID],
        sema: SemaModule
    ) -> TypeID? {
        guard let callResultType,
              sema.types.makeNonNullable(callResultType) == callResultType,
              candidates.count == 1,
              let signature = sema.symbols.functionSignature(for: candidates[0]),
              sema.types.makeNonNullable(signature.returnType) == signature.returnType,
              let expectation,
              case let .functionType(function) = sema.types.kind(of: expectation),
              case let .classType(resultClass) = sema.types.kind(of: sema.types.makeNonNullable(signature.returnType)),
              case let .classType(expectedClass) = sema.types.kind(of: callResultType)
        else { return nil }

        let projectedArgs: [TypeArg]
        if resultClass.classSymbol == expectedClass.classSymbol {
            projectedArgs = resultClass.args
        } else {
            guard let liftedArgs = sema.types.liftedNominalSupertypeArgs(
                from: resultClass, to: expectedClass.classSymbol
            ), liftedArgs.count == expectedClass.args.count else {
                return nil
            }
            projectedArgs = liftedArgs
        }

        let inputTypes = function.contextReceivers + function.params
            + (function.receiver.map { [$0] } ?? [])
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        var substitution: [TypeVarID: TypeID] = [:]
        for (resultArg, expectedArg) in zip(projectedArgs, expectedClass.args) {
            let resultInner: TypeID
            switch resultArg {
            case let .invariant(inner), let .out(inner):
                resultInner = inner
            case .in, .star:
                continue
            }
            guard case let .typeParam(resultParam) = sema.types.kind(
                of: sema.types.makeNonNullable(resultInner)
            ), resultParam.capture == nil,
                signature.typeParameterSymbols.contains(resultParam.symbol),
                sema.types.typeContainsTypeParam(function.returnType, symbol: resultParam.symbol),
                !inputTypes.contains(where: {
                    sema.types.typeContainsTypeParam($0, symbol: resultParam.symbol)
                }),
                let variable = typeVarBySymbol[resultParam.symbol]
            else { continue }
            let expectedInner: TypeID
            switch expectedArg {
            case let .invariant(inner), let .out(inner), let .in(inner):
                expectedInner = inner
            case .star:
                continue
            }
            substitution[variable] = expectedInner
        }
        guard !substitution.isEmpty else { return nil }
        let newReturnType = sema.types.substituteTypeParameters(
            in: function.returnType,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
        guard newReturnType != function.returnType else { return nil }
        return sema.types.make(.functionType(FunctionType(
            contextReceivers: function.contextReceivers,
            receiver: function.receiver,
            params: function.params,
            returnType: newReturnType,
            isSuspend: function.isSuspend,
            isCallableReference: function.isCallableReference,
            nullability: function.nullability,
            throws: function.throws, receiverDslMarkers: function.receiverDslMarkers
        )))
    }

    private func contextualLambdaExpectedTypeForCandidate(
        signature: FunctionSignature,
        argumentIndex: Int,
        argumentLabel: InternedString?,
        args: [CallArgument],
        inferredNonLambdaArgTypes: [Int: TypeID],
        callResultType: TypeID,
        receiverType: TypeID?,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        guard sema.types.makeNonNullable(callResultType) == callResultType,
              sema.types.makeNonNullable(signature.returnType) == signature.returnType,
              let parameterIndex = parameterIndexForCallArgument(
                  at: argumentIndex, label: argumentLabel, in: signature, sema: sema
              ),
              signature.parameterTypes.indices.contains(parameterIndex),
              case .functionType = sema.types.kind(of: signature.parameterTypes[parameterIndex])
        else {
            return nil
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        var knownArgumentTypes: [Int: TypeID] = [:]
        for (otherIndex, inferredType) in inferredNonLambdaArgTypes
        where otherIndex != argumentIndex && inferredType != sema.types.errorType {
            guard args.indices.contains(otherIndex),
                  let otherParameterIndex = parameterIndexForCallArgument(
                      at: otherIndex, label: args[otherIndex].label, in: signature, sema: sema
                  )
            else {
                continue
            }
            knownArgumentTypes[otherParameterIndex] = inferredType
        }
        var substitution = ctx.resolver.probeArgumentTypeSubstitution(
            signature: signature,
            typeVarBySymbol: typeVarBySymbol,
            knownArgumentTypes: knownArgumentTypes,
            typeSystem: sema.types,
            implicitReceiverType: receiverType
        )
        let resultConstraints = ctx.resolver.decomposeSubtypeConstraint(
            subtype: signature.returnType,
            supertype: callResultType,
            typeVarBySymbol: typeVarBySymbol,
            typeSystem: sema.types,
            blameRange: nil
        )
        if !resultConstraints.isEmpty {
            let resultSolution = ConstraintSolver().solve(
                vars: ctx.resolver.usedTypeVariables(from: resultConstraints),
                constraints: resultConstraints,
                typeSystem: sema.types
            )
            if resultSolution.isSuccess {
                for (variable, type) in resultSolution.substitution where substitution[variable] == nil {
                    substitution[variable] = type
                }
            }
        }
        guard !substitution.isEmpty else { return nil }
        let specialized = sema.types.substituteTypeParameters(
            in: signature.parameterTypes[parameterIndex],
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
        guard specialized != signature.parameterTypes[parameterIndex],
              case .functionType = sema.types.kind(of: specialized)
        else {
            return nil
        }
        return specialized
    }

}
