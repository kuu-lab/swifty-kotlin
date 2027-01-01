// swiftlint:disable file_length function_body_length cyclomatic_complexity

func resolvedExplicitTypeArgument(at index: Int, in explicitTypeArgs: [TypeID]) -> TypeID? {
    guard explicitTypeArgs.indices.contains(index) else { return nil }
    let type = explicitTypeArgs[index]
    return type == TypeID.invalid ? nil : type
}

extension CallTypeChecker {
    func prepareUnambiguousNestedCallExpectedTypes(
        args: [CallArgument],
        callRange: SourceRange,
        candidates: [SymbolID],
        preInferredArgumentTypes: [Int: TypeID] = [:],
        ctx: TypeInferenceContext,
        locals: LocalBindings,
        receiverType: TypeID? = nil,
        expectedType: TypeID? = nil,
        expectedTypeOverrides: inout [Int: TypeID],
        expectedTypeHintIndices: inout Set<Int>
    ) {
        if candidates.count == 1,
           let candidate = candidates.first,
           let signature = ctx.sema.symbols.functionSignature(for: candidate),
           let parameterMapping = parameterMappingForCallArguments(
               args, in: signature, callRange: callRange, ctx: ctx
           )
        {
            let typeVarBySymbol = ctx.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            var knownArgumentTypes: [Int: TypeID] = [:]
            for (argumentIndex, type) in preInferredArgumentTypes {
                guard let parameterIndex = parameterMapping[argumentIndex] else { continue }
                knownArgumentTypes[parameterIndex] = type
            }
            let substitution = ctx.resolver.probeArgumentTypeSubstitution(
                signature: signature,
                typeVarBySymbol: typeVarBySymbol,
                knownArgumentTypes: knownArgumentTypes,
                typeSystem: ctx.sema.types,
                implicitReceiverType: receiverType
            )
            if !substitution.isEmpty {
                for index in args.indices {
                    guard samConstructorLambdaArgument(args[index].expr, ctx: ctx) != nil,
                          let samSymbol = inferableSamConstructorSymbol(args[index].expr, ctx: ctx),
                          let parameterIndex = parameterMapping[index],
                          signature.parameterTypes.indices.contains(parameterIndex),
                          let rawParameterType = contextualCallArgumentType(
                              args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx
                          )
                    else {
                        continue
                    }
                    let parameterType = ctx.sema.types.substituteTypeParameters(
                        in: rawParameterType,
                        substitution: substitution,
                        typeVarBySymbol: typeVarBySymbol
                    )
                    guard parameterType != rawParameterType,
                          resolveClassType(parameterType, sema: ctx.sema)?.classSymbol == samSymbol,
                          let function = driver.helpers.samFunctionType(for: parameterType, sema: ctx.sema)
                    else {
                        continue
                    }
                    let inputTypes = function.contextReceivers + function.params + (function.receiver.map { [$0] } ?? [])
                    guard inputTypes.allSatisfy({
                        !ctx.resolver.containsTypeVariable(
                            $0,
                            typeVarBySymbol: typeVarBySymbol,
                            typeSystem: ctx.sema.types
                        )
                    })
                    else {
                        continue
                    }
                    let expectedType = functionValueSamArgumentExpectedType(
                        args[index].expr,
                        parameterType: parameterType,
                        ctx: ctx
                    )
                    if let existing = expectedTypeOverrides[index], existing != expectedType {
                        continue
                    }
                    expectedTypeOverrides[index] = expectedType
                }
            }
        }

        let mappedCandidates = candidates.compactMap { candidate -> (SymbolID, FunctionSignature, [Int: Int])? in
            guard let signature = ctx.sema.symbols.functionSignature(for: candidate),
                  let mapping = parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx)
            else { return nil }
            return (candidate, signature, mapping)
        }
        guard !mappedCandidates.isEmpty else { return }
        for index in args.indices {
            guard isInferableNestedCallExpr(args[index].expr, ast: ctx.ast) else { continue }
            var sawCandidateTypeVariable = false
            let contextualTypes = mappedCandidates.compactMap { candidate, signature, parameterMapping -> TypeID? in
                guard let parameterIndex = parameterMapping[index],
                      parameterIndex < signature.parameterTypes.count,
                      let declaredParameterType = contextualCallArgumentType(
                          args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx
                      )
                else {
                    return nil
                }
                let parameterType = applyContextualReceiverTypeArgs(
                    to: declaredParameterType,
                    signature: signature,
                    candidate: candidate,
                    receiverType: receiverType,
                    sema: ctx.sema
                )
                let allTypeVarBySymbol = ctx.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
                let functionTypeVarBySymbol = ctx.sema.types.makeTypeVarBySymbol(
                    Array(signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount))
                )
                if ctx.resolver.containsTypeVariable(
                    parameterType,
                    typeVarBySymbol: functionTypeVarBySymbol,
                    typeSystem: ctx.sema.types
                ) {
                    // A residual *function* type parameter is the callee's own
                    // uninferred variable: handed to the nested call plainly it
                    // could only self-bind the outer variable. When the callee's
                    // return type mentions it and the call itself has a usable
                    // expected type, that expected type pins the variable
                    // through the return type — `f<T>(e): T = takesResult(
                    // Result.failure(e))` — so the parameter type is still
                    // valid contextual evidence, offered as a retryable hint.
                    // Otherwise keep dropping it (kotlinc reports such calls as
                    // underdetermined too).
                    let unreturnedFunctionTypeVarBySymbol = ctx.sema.types.makeTypeVarBySymbol(
                        signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount).filter { symbol in
                            guard let variable = functionTypeVarBySymbol[symbol] else { return false }
                            return !ctx.resolver.containsTypeVariable(
                                signature.returnType,
                                typeVarBySymbol: [symbol: variable],
                                typeSystem: ctx.sema.types
                            )
                        }
                    )
                    guard ctx.allowsLiftedCallExpectedTypeHints,
                          let expectedType,
                          expectedType != ctx.sema.types.unitType,
                          expectedType != ctx.sema.types.errorType,
                          !ctx.resolver.containsTypeVariable(
                              parameterType,
                              typeVarBySymbol: unreturnedFunctionTypeVarBySymbol,
                              typeSystem: ctx.sema.types
                          )
                    else {
                        return nil
                    }
                    sawCandidateTypeVariable = true
                    return parameterType
                }
                // A residual *class* type parameter is rigid in the caller's
                // context and binds a nested call's return-only variable such
                // as `Result.failure`'s `T`; a contextual pass can still fail
                // where inference without the expected type succeeds, so it is
                // offered only as a retryable hint below.
                if ctx.resolver.containsTypeVariable(
                    parameterType,
                    typeVarBySymbol: allTypeVarBySymbol,
                    typeSystem: ctx.sema.types
                ) {
                    sawCandidateTypeVariable = true
                }
                return parameterType
            }
            guard contextualTypes.count == mappedCandidates.count,
                  let parameterType = contextualTypes.first,
                  contextualTypes.allSatisfy({ $0 == parameterType })
            else {
                continue
            }
            if preInferredArgumentTypes[index] == nil,
               case let .functionType(expectedFunction) = ctx.sema.types.kind(of: parameterType),
               expectedFunction.isSuspend,
               case let .call(nestedCalleeID, _, _, _) = ctx.ast.arena.expr(args[index].expr),
               case let .nameRef(nestedCalleeName, _) = ctx.ast.arena.expr(nestedCalleeID),
               ctx.scope.lookup(nestedCalleeName).contains(where: {
                   ctx.cachedSymbol($0)?.kind == .class
               })
            {
                let checkpoint = ctx.sema.diagnostics.checkpoint()
                var probeLocals = locals
                let argumentType = driver.inferExpr(
                    args[index].expr,
                    ctx: ctx,
                    locals: &probeLocals
                )
                let emittedError = ctx.sema.diagnostics.diagnostics.dropFirst(checkpoint).contains {
                    $0.severity == .error
                }
                ctx.sema.diagnostics.rollback(to: checkpoint)
                if !emittedError,
                   case .classType = ctx.sema.types.kind(of: argumentType),
                   ctx.sema.types.suspendConversionType(from: argumentType, to: parameterType) != nil,
                   let nestedCallee = ctx.sema.bindings.callBinding(for: args[index].expr)?.chosenCallee,
                   ctx.sema.symbols.symbol(nestedCallee)?.kind == .constructor,
                   let nestedSignature = ctx.sema.symbols.functionSignature(for: nestedCallee),
                   nestedSignature.classTypeParameterCount == 0
                {
                    continue
                }
            }
            // Constructors and non-generic factories have fixed result types.
            // Keep an incompatible result already inferred without context so
            // an inapplicable member can fall through to an extension overload.
            if let argumentType = preInferredArgumentTypes[index],
               argumentType != ctx.sema.types.errorType,
               let nestedCallee = ctx.sema.bindings.callBinding(for: args[index].expr)?.chosenCallee,
               let nestedSymbol = ctx.sema.symbols.symbol(nestedCallee),
               let nestedSignature = ctx.sema.symbols.functionSignature(for: nestedCallee),
               (nestedSymbol.kind == .constructor && nestedSignature.classTypeParameterCount == 0
                || nestedSymbol.kind == .function && nestedSignature.typeParameterSymbols.isEmpty),
               !ctx.sema.types.isSubtype(argumentType, parameterType)
            {
                continue
            }
            if sawCandidateTypeVariable {
                guard ctx.allowsLiftedCallExpectedTypeHints else { continue }
            }
            if let existing = expectedTypeOverrides[index], existing != parameterType {
                continue
            }
            expectedTypeOverrides[index] = functionValueSamArgumentExpectedType(
                args[index].expr, parameterType: parameterType, ctx: ctx
            )
            if sawCandidateTypeVariable {
                expectedTypeHintIndices.insert(index)
            }
        }
    }

    @discardableResult
    func prepareCallExprArgumentContexts(
        args: [CallArgument],
        callRange: SourceRange,
        ctx: TypeInferenceContext,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        calleeName: InternedString?,
        candidates: [SymbolID],
        locals: LocalBindings,
        preInferredArgumentTypes: [Int: TypeID] = [:],
        withContextExpectedLambdaType: TypeID?,
        receiverType: TypeID? = nil,
        isSafeMemberCall: Bool = false,
        expectedTypeOverrides: inout [Int: TypeID],
        lambdaContextOverrides: inout [Int: TypeInferenceContext]
    ) -> Set<Int> {
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        var expectedTypeHintIndices: Set<Int> = []


        // Coroutine-specific contextual types and closure ABI marks apply only
        // to coroutine API candidates. Same-named user functions must infer
        // their lambda arguments from their declared parameter types.
        let hasCoroutineLauncherCandidates = !candidates.isEmpty && candidates.allSatisfy { candidate in
            guard let symbol = ctx.cachedSymbol(candidate) else { return false }
            return symbol.fqName.starts(with: [interner.intern("kotlinx"), interner.intern("coroutines")])
        }
        let isCanonicalRunBlocking = calleeName == knownNames.runBlocking
            && candidates.contains { candidate in
                guard let symbol = ctx.cachedSymbol(candidate),
                      symbol.fqName == knownNames.kotlinxCoroutinesRunBlockingFQName
                else { return false }
                return sema.symbols.isSourceBackedSymbol(candidate)
                    || symbol.flags.contains(.importedLibrary)
            }
        let isCoroutineLauncher = hasCoroutineLauncherCandidates && !isCanonicalRunBlocking && (
            calleeName == knownNames.runBlocking
                || calleeName == knownNames.launch
                || calleeName == knownNames.async
                || calleeName == knownNames.coroutineScope
                || calleeName == knownNames.supervisorScope
        )
        let coroutineLauncherExpectedLambdaType: TypeID?
        let coroutineLauncherLambdaArgIndex: Int? = {
            guard isCoroutineLauncher
            else { return nil }
            if let firstArgExpr = args.first.flatMap({ ast.arena.expr($0.expr) }),
               case .lambdaLiteral = firstArgExpr {
                return 0
            }
            if args.count >= 2,
               let secondArgExpr = ast.arena.expr(args[1].expr),
               case .lambdaLiteral = secondArgExpr {
                return 1
            }
            return nil
        }()
        let coroutineLauncherReceiverType: TypeID? = {
            guard let lambdaIndex = coroutineLauncherLambdaArgIndex else {
                return nil
            }
            // Prefer the candidate's receiver identity. Imported CoroutineScope
            // declarations can coexist with a synthetic nominal at the same
            // FQName, and contextualizing against the synthetic twin makes the
            // lambda argument incompatible with the imported signature.
            for candidate in candidates {
                guard let signature = sema.symbols.functionSignature(for: candidate),
                      let parameterType = lambdaParameterTypeForArgument(
                          at: lambdaIndex,
                          args: args,
                          callRange: callRange,
                          in: signature,
                          ctx: ctx
                      ),
                      case let .functionType(functionType) = sema.types.kind(of: parameterType),
                      let receiver = functionType.receiver
                else {
                    continue
                }
                return receiver
            }
            return coroutineScopeType(sema: sema, interner: interner)
        }()
        if coroutineLauncherLambdaArgIndex != nil {
            let lambdaReturnType: TypeID
            if calleeName == knownNames.launch {
                lambdaReturnType = sema.types.unitType
            } else if calleeName == knownNames.async {
                lambdaReturnType = deferredExpectedElementType(expectedType, sema: sema, interner: interner)
                    ?? sema.types.nullableAnyType
            } else {
                lambdaReturnType = expectedType ?? sema.types.nullableAnyType
            }
            coroutineLauncherExpectedLambdaType = sema.types.make(.functionType(FunctionType(
                receiver: coroutineLauncherReceiverType,
                params: [],
                returnType: lambdaReturnType,
                isSuspend: true,
                nullability: .nonNull
            )))
        } else {
            coroutineLauncherExpectedLambdaType = nil
        }
        // Mark lambda arguments passed to KIR-level coroutine launchers so
        // LambdaLowerer skips the generic escaping-callable-value
        // materialization path for them: CoroutineLoweringPass+
        // LauncherSupport.swift's rewriteLauncherCall expects their captures
        // forwarded via its own launcher-continuation convention (BUG-049),
        // not bundled into a kk_function_create_N closure object. `produce`
        // has its own dedicated builder branch above (CORO-075) with an early
        // return, so it never reaches this general path and is marked there
        // instead.
        if let lambdaIndex = coroutineLauncherLambdaArgIndex,
           calleeName == knownNames.runBlocking
               || calleeName == knownNames.launch
               || calleeName == knownNames.async
        {
            sema.bindings.markCoroutineLauncherLambdaExpr(args[lambdaIndex].expr)
        }

        if let expectedType,
           expectedType != sema.types.errorType,
           candidates.count == 1,
           let candidate = candidates.first,
           let signature = sema.symbols.functionSignature(for: candidate),
           case let .typeParam(returnTypeParam) = sema.types.kind(of: signature.returnType)
        {
            let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            if let returnTypeVariable = typeVarBySymbol[returnTypeParam.symbol],
               let returnParameterIndex = signature.typeParameterSymbols.firstIndex(of: returnTypeParam.symbol),
               let parameterMapping = parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx)
            {
                let hasExplicitReturnTypeArgument = returnParameterIndex >= signature.classTypeParameterCount
                    && resolvedExplicitTypeArgument(
                        at: returnParameterIndex - signature.classTypeParameterCount, in: explicitTypeArgs
                    ) != nil
                let declaredBounds = signature.typeParameterUpperBoundsList.indices.contains(returnParameterIndex)
                    ? signature.typeParameterUpperBoundsList[returnParameterIndex] : []
                let symbolBounds = sema.symbols.typeParameterUpperBounds(for: returnTypeParam.symbol)
                let bounds = declaredBounds + symbolBounds.filter { !declaredBounds.contains($0) }
                let hasNonNullBound = bounds.contains { bound in
                    sema.types.isDefinitelyNonNull(bound) && !sema.types.canHoldNull(bound)
                }
                let seed = hasNonNullBound ? sema.types.makeNonNullable(expectedType) : expectedType
                for (argumentIndex, parameterIndex) in parameterMapping {
                    guard signature.parameterTypes.indices.contains(parameterIndex),
                          let declaredParameterType = contextualCallArgumentType(
                              args[argumentIndex], parameterIndex: parameterIndex, in: signature, ctx: ctx
                          )
                    else {
                        continue
                    }
                    let parameterType = applyContextualReceiverTypeArgs(
                        to: declaredParameterType,
                        signature: signature,
                        candidate: candidate,
                        receiverType: receiverType,
                        sema: ctx.sema
                    )
                    if case let .typeParam(parameterTypeParam) = sema.types.kind(of: parameterType),
                       parameterTypeParam.symbol == returnTypeParam.symbol
                    {
                        expectedTypeOverrides[argumentIndex] = sema.types.substituteTypeParameters(
                            in: parameterType,
                            substitution: [returnTypeVariable: seed],
                            typeVarBySymbol: typeVarBySymbol
                        )
                    } else if !hasExplicitReturnTypeArgument,
                              expectedTypeOverrides[argumentIndex] == nil,
                              case let .functionType(functionType) = sema.types.kind(of: parameterType),
                              case let .typeParam(callbackResultParam) = sema.types.kind(of: functionType.returnType),
                              callbackResultParam.symbol == returnTypeParam.symbol,
                              !(
                                  functionType.contextReceivers + functionType.params
                                      + (functionType.receiver.map { [$0] } ?? [])
                              ).contains(where: { inputType in
                                  signature.typeParameterSymbols
                                      .dropFirst(signature.classTypeParameterCount)
                                      .contains(where: {
                                          sema.types.typeContainsTypeParam(inputType, symbol: $0)
                                      })
                              })
                    {
                        // A safe-call Elvis branch only constrains the non-null
                        // result. A legitimately nullable callback may still
                        // produce null before the outer Elvis selects its RHS.
                        let callbackSeed = isSafeMemberCall && ctx.isElvisBranchExpectedTypeHint && !hasNonNullBound
                            ? sema.types.makeNullable(seed) : seed
                        let substitution = [returnTypeVariable: callbackSeed]
                        guard bounds.allSatisfy({ bound in
                            let substitutedBound = sema.types.substituteTypeParameters(
                                in: bound, substitution: substitution, typeVarBySymbol: typeVarBySymbol
                            )
                            return ctx.resolver.containsTypeVariable(
                                substitutedBound, typeVarBySymbol: typeVarBySymbol, typeSystem: sema.types
                            ) || sema.types.isSubtype(callbackSeed, substitutedBound)
                        }) else { continue }
                        let callbackExpectedReturn = sema.types.substituteTypeParameters(
                            in: functionType.returnType, substitution: substitution, typeVarBySymbol: typeVarBySymbol
                        )
                        if isSafeMemberCall,
                           sema.types.nullability(of: callbackExpectedReturn) == .nullable,
                           case .lambdaLiteral = ast.arena.expr(args[argumentIndex].expr)
                        {
                            var lambdaContext = lambdaContextOverrides[argumentIndex] ?? ctx
                            lambdaContext.safeCallLambdaReturnUpperBoundExpr = args[argumentIndex].expr
                            lambdaContextOverrides[argumentIndex] = lambdaContext
                        }
                        expectedTypeOverrides[argumentIndex] = sema.types.make(.functionType(FunctionType(
                            contextReceivers: functionType.contextReceivers,
                            receiver: functionType.receiver,
                            params: functionType.params,
                            returnType: callbackExpectedReturn,
                            isSuspend: functionType.isSuspend,
                            isCallableReference: functionType.isCallableReference,
                            nullability: functionType.nullability,
                            throws: functionType.throws,
                            receiverDslMarkers: functionType.receiverDslMarkers
                        )))
                    }
                }
            }
        }
        // A generic factory whose return type is a class parameterized by its
        // own type parameters (`listOf<T>(vararg values: T): List<T>`) can seed
        // those parameters from the call's expected result type before a
        // lambda argument is inferred. Without this, `val xs: List<(Int) ->
        // Int> = listOf({ it + 1 }, ...)` leaves every vararg slot's expected
        // type as the bare, unsubstituted `T`, so a lambda argument's implicit
        // `it` never resolves. Nested generic calls need the same context before
        // checking their own lambdas, e.g. `nullsFirst(compareBy { it.k })`.
        // Lift a subclass return type to the expected nominal owner first:
        // `ParsedValue<X> : ParseResult<X>` must seed X from ParseResult<X>
        // before checking an invariant nested constructor such as Separated.
        // An explicit call-site type argument (`Array<Int>(3) { it }`) always
        // wins over the expected type (`Array<out Any>` here), matching
        // Kotlin's own precedence -- skip this substitution when one is given.
        if explicitTypeArgs.isEmpty,
           let expectedType,
           expectedType != sema.types.errorType,
           case let .classType(expectedClassType) = sema.types.kind(of: expectedType)
        {
            let expectedVariances = sema.types.normalizedNominalVariances(
                for: expectedClassType.classSymbol, arity: expectedClassType.args.count
            )
            var substitutedTypesByIndex: [Int: Set<TypeID>] = [:]
            var liftedArgumentIndices: Set<Int> = []
            for candidate in candidates {
                guard let signature = sema.symbols.functionSignature(for: candidate)
                else { continue }
                if sema.symbols.isJVMJavaMethod(candidate),
                   let mapping = parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx) {
                    for index in args.indices where isBareCollectionFactoryCallExpr(args[index].expr, ctx: ctx) {
                        guard let parameterIndex = mapping[index],
                              let type = contextualCallArgumentType(args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx)
                        else { continue }
                        if case let .typeParam(result) = sema.types.kind(of: signature.returnType),
                           case let .typeParam(parameter) = sema.types.kind(of: type),
                           signature.typeParameterSymbols.contains(result.symbol),
                           parameter.symbol == result.symbol {
                            substitutedTypesByIndex[index, default: []].insert(expectedType)
                            liftedArgumentIndices.insert(index)
                        } else if !sema.types.typeContainsAnyTypeParam(type) {
                            // A concrete parameter on a sibling overload —
                            // e.g. choose(List<Int>) beside <T> T choose(T) —
                            // is competing evidence: the expected type must
                            // not steer the argument on its own, or the
                            // specific overload would be disqualified.
                            substitutedTypesByIndex[index, default: []].insert(type)
                        }
                    }
                }
                guard !signature.typeParameterSymbols.isEmpty else { continue }
                guard case let .classType(returnClassType) = sema.types.kind(of: signature.returnType)
                else { continue }
                let isListOfFactory = ctx.cachedSymbol(candidate)?.fqName == [
                    knownNames.kotlin, knownNames.collections, interner.intern("listOf"),
                ]
                let isLiftedReturn = returnClassType.classSymbol != expectedClassType.classSymbol
                guard !isLiftedReturn || ctx.allowsLiftedCallExpectedTypeHints || isListOfFactory else { continue }
                guard let returnArgs = (returnClassType.classSymbol == expectedClassType.classSymbol
                    ? returnClassType.args
                    : sema.types.liftedNominalSupertypeArgs(
                        from: returnClassType.classSymbol,
                        childArgs: returnClassType.args,
                        to: expectedClassType.classSymbol
                    )),
                    returnArgs.count == expectedClassType.args.count
                else {
                    continue
                }
                let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
                var substitution: [TypeVarID: TypeID] = [:]
                var conflictingTypeVariables: Set<TypeVarID> = []
                var covariantResultVariables: Set<SymbolID> = []
                func recordExpectedTypeSeed(_ typeParam: TypeParamType, expectedType: TypeID) {
                    guard let typeVar = typeVarBySymbol[typeParam.symbol] else { return }
                    let contextualType = typeParam.nullability == .nonNull
                        ? expectedType : sema.types.makeNonNullable(expectedType)
                    // A parameter can appear in several supertype positions,
                    // e.g. Child<T> : Base<T, T>. Different expected arguments
                    // are constraints for the solver, not a last-wins seed.
                    if let existing = substitution[typeVar], existing != contextualType {
                        substitution.removeValue(forKey: typeVar)
                        conflictingTypeVariables.insert(typeVar)
                    } else if !conflictingTypeVariables.contains(typeVar) {
                        substitution[typeVar] = contextualType
                    }
                }
                func collectNestedExpectedTypeSeeds(from returnedType: TypeID, expected expectedType: TypeID) {
                    guard case let .classType(returnedClassType) = sema.types.kind(of: returnedType),
                          case let .classType(expectedClassType) = sema.types.kind(of: expectedType),
                          returnedClassType.classSymbol == expectedClassType.classSymbol,
                          returnedClassType.args.count == expectedClassType.args.count
                    else {
                        return
                    }
                    let nestedVariances = sema.types.normalizedNominalVariances(
                        for: expectedClassType.classSymbol, arity: expectedClassType.args.count
                    )
                    for index in returnedClassType.args.indices {
                        let returnedArg = returnedClassType.args[index]
                        let expectedArg = expectedClassType.args[index]
                        // Only use an expected output type as a seed when its
                        // projection carries information covariantly (or is
                        // invariant). A contravariant position supplies a lower
                        // bound and must stay in the ordinary call constraints.
                        switch sema.types.composedProjection(
                            declarationVariance: nestedVariances[index], useSite: expectedArg
                        ) {
                        case .invariant, .out: break
                        case .in, .star, .invalid: continue
                        }
                        guard let returnedArgType = returnedArg.projectionComponents.type,
                              let expectedArgType = expectedArg.projectionComponents.type
                        else {
                            continue
                        }
                        if case let .typeParam(typeParam) = sema.types.kind(of: returnedArgType),
                           typeVarBySymbol[typeParam.symbol] != nil
                        {
                            recordExpectedTypeSeed(typeParam, expectedType: expectedArgType)
                        } else {
                            collectNestedExpectedTypeSeeds(
                                from: returnedArgType,
                                expected: expectedArgType
                            )
                        }
                    }
                }
                for (index, (returnArg, expectedArg)) in zip(returnArgs, expectedClassType.args).enumerated() {
                    if isLiftedReturn {
                        // An `in` expectation is a lower bound, so forcing its
                        // exact type into an invariant nested argument can
                        // reject a valid, naturally inferred wider type.
                        switch sema.types.composedProjection(
                            declarationVariance: expectedVariances[index], useSite: expectedArg
                        ) {
                        case .invariant, .out: break
                        case .in, .star, .invalid: continue
                        }
                    }
                    guard let returnArgType = returnArg.projectionComponents.type,
                          let expectedArgType = expectedArg.projectionComponents.type
                    else {
                        continue
                    }
                    if case let .typeParam(returnTypeParam) = sema.types.kind(of: returnArgType),
                       typeVarBySymbol[returnTypeParam.symbol] != nil
                    {
                        recordExpectedTypeSeed(returnTypeParam, expectedType: expectedArgType)
                        if !isLiftedReturn,
                           case .out = sema.types.composedProjection(
                               declarationVariance: expectedVariances[index], useSite: expectedArg
                           ) {
                            covariantResultVariables.insert(returnTypeParam.symbol)
                        }
                    } else {
                        switch sema.types.composedProjection(
                            declarationVariance: expectedVariances[index], useSite: expectedArg
                        ) {
                        case .invariant, .out:
                            collectNestedExpectedTypeSeeds(
                                from: returnArgType,
                                expected: expectedArgType
                            )
                        case .in, .star, .invalid:
                            continue
                        }
                    }
                }
                while isLiftedReturn, !substitution.isEmpty {
                    var unusableSeeds: Set<TypeVarID> = []
                    for (index, symbol) in signature.typeParameterSymbols.enumerated() {
                        guard let variable = typeVarBySymbol[symbol],
                              let seed = substitution[variable] else { continue }
                        let bounds = (signature.typeParameterUpperBoundsList.indices.contains(index)
                            ? signature.typeParameterUpperBoundsList[index] : [])
                            + sema.symbols.typeParameterUpperBounds(for: symbol)
                        for bound in bounds {
                            let substitutedBound = sema.types.substituteTypeParameters(
                                in: bound, substitution: substitution, typeVarBySymbol: typeVarBySymbol
                            )
                            if ctx.resolver.containsTypeVariable(
                                substitutedBound, typeVarBySymbol: typeVarBySymbol, typeSystem: sema.types
                            ) || !sema.types.isSubtype(seed, substitutedBound) {
                                unusableSeeds.insert(variable)
                            }
                        }
                    }
                    guard !unusableSeeds.isEmpty else { break }
                    for variable in unusableSeeds { substitution.removeValue(forKey: variable) }
                }
                guard !substitution.isEmpty else { continue }
                guard let parameterMapping = parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx) else {
                    continue
                }
                // The contextual argument of a covariant result is an upper
                // bound, not the callback's input when a direct sibling already
                // supplies a narrower type: Sequence<Any> from (1) { it + 1 }.
                func knownSiblingArgumentType(at index: Int) -> TypeID? {
                    if let inferred = preInferredArgumentTypes[index] { return inferred }
                    switch ast.arena.expr(args[index].expr) {
                    case let .intLiteral(value, _) where Int32(exactly: value) != nil:
                        return sema.types.intType
                    case .longLiteral:
                        return sema.types.longType
                    case let .nameRef(name, _):
                        return locals[name]?.type
                    default:
                        return nil
                    }
                }
                // A known value cannot satisfy a function parameter. Such
                // overloads do not get to widen a different callback's input
                // via the covariant expected return. Leave unknown/deferred
                // arguments and candidate selection to ordinary resolution.
                if !covariantResultVariables.isEmpty,
                   args.indices.contains(where: { index in
                       guard !args[index].isSpread,
                             let parameterIndex = parameterMapping[index],
                             !signature.valueParameterIsVararg.indices.contains(parameterIndex)
                                || !signature.valueParameterIsVararg[parameterIndex],
                             let parameter = contextualCallArgumentType(
                                 args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx
                             ),
                             case .functionType = sema.types.kind(of: sema.types.makeNonNullable(parameter)),
                             let sibling = knownSiblingArgumentType(at: index)
                       else { return false }
                       // A non-null scalar cannot smart-cast to a callable.
                       // Keep nullable or structurally open argument types.
                       switch sema.types.kind(of: sibling) {
                       case .primitive(_, .nonNull), .stringStruct(.nonNull):
                           return true
                       default:
                           return false
                       }
                   }) {
                    continue
                }

                var narrowerSiblingVariables: Set<SymbolID> = []
                if !covariantResultVariables.isEmpty {
                    for index in args.indices where !args[index].isSpread {
                        guard let parameterIndex = parameterMapping[index],
                              let parameter = contextualCallArgumentType(
                                  args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx
                              ),
                              case let .typeParam(typeParam) = sema.types.kind(of: parameter),
                              covariantResultVariables.contains(typeParam.symbol),
                              let variable = typeVarBySymbol[typeParam.symbol],
                              let contextualType = substitution[variable]
                        else { continue }

                        guard let siblingType = knownSiblingArgumentType(at: index),
                              siblingType != sema.types.errorType,
                              sema.types.isSubtype(siblingType, contextualType),
                              !sema.types.isSubtype(contextualType, siblingType)
                        else { continue }
                        narrowerSiblingVariables.insert(typeParam.symbol)
                    }
                }
                // Contextual result hints must not specialize a callback
                // from a sibling overload whose known nominal argument
                // cannot have the required function shape.
                func knownNominalSibling(at index: Int) -> TypeID? {
                    if let inferred = preInferredArgumentTypes[index] { return inferred }
                    guard case let .nameRef(name, _) = ast.arena.expr(args[index].expr),
                          name != knownNames.thisName,
                          let local = locals[name], local.isInitialized, !local.isMutable,
                          !locals.delegatedLocalSymbols.contains(local.symbol),
                          let symbol = ctx.cachedSymbol(local.symbol),
                          symbol.kind == .local || symbol.kind == .valueParameter
                    else { return nil }
                    return local.type
                }
                for index in args.indices {
                    let isLambda: Bool = if case .lambdaLiteral = ast.arena.expr(args[index].expr) {
                        true
                    } else {
                        false
                    }
                    let isContextualizableLiteral = isContextualizableIntegerLiteral(args[index].expr, ast: ast)
                        || isContextualizableUnsignedIntegerLiteral(args[index].expr, ast: ast)
                    guard isLambda || isInferableNestedCallExpr(args[index].expr, ast: ast)
                        || isContextualizableLiteral,
                          let parameterIndex = parameterMapping[index],
                          let parameterType = contextualCallArgumentType(
                              args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx
                          )
                    else {
                        continue
                    }
                    if isLambda, ctx.builderInference == nil,
                       args.indices.contains(where: { siblingIndex in
                           guard siblingIndex != index, !args[siblingIndex].isSpread,
                                 let position = parameterMapping[siblingIndex],
                                 !(args[siblingIndex].label != nil
                                     && signature.valueParameterIsVararg.indices.contains(position)
                                     && signature.valueParameterIsVararg[position]),
                                 let sibling = knownNominalSibling(at: siblingIndex),
                                 let siblingParameter = contextualCallArgumentType(
                                     args[siblingIndex], parameterIndex: position, in: signature, ctx: ctx
                                 )
                           else { return false }
                           return nominalFunctionArgumentShapeIsImpossible(
                               sibling, for: siblingParameter, sema: sema
                           )
                       })
                    {
                        continue
                    }
                    if isLambda,
                       case let .functionType(function) = sema.types.kind(of: parameterType) {
                        let inputs = function.params + function.contextReceivers
                            + (function.receiver.map { [$0] } ?? [])
                        if narrowerSiblingVariables.contains(where: { symbol in
                            inputs.contains(where: { sema.types.typeContainsTypeParam($0, symbol: symbol) })
                        }) {
                            // Ordinary argument probing can now seed the callback
                            // from the sibling rather than the wider result hint.
                            continue
                        }
                    }
                    let substitutedType = sema.types.substituteTypeParameters(
                        in: parameterType,
                        substitution: substitution,
                        typeVarBySymbol: typeVarBySymbol
                    )
                    guard substitutedType != parameterType,
                          !ctx.resolver.containsTypeVariable(
                              substitutedType,
                              typeVarBySymbol: typeVarBySymbol,
                              typeSystem: sema.types
                          )
                    else {
                        continue
                    }
                    substitutedTypesByIndex[index, default: []].insert(substitutedType)
                    if isLiftedReturn { liftedArgumentIndices.insert(index) }
                }
            }
            // Conflicting contexts from overloads must not depend on candidate
            // order. Only candidates providing usable evidence participate.
            for (index, types) in substitutedTypesByIndex {
                guard types.count == 1, let substitutedType = types.first else { continue }
                if let existing = expectedTypeOverrides[index], existing != substitutedType {
                    continue
                }
                expectedTypeOverrides[index] = substitutedType
                if liftedArgumentIndices.contains(index) { expectedTypeHintIndices.insert(index) }
            }
        }
        // Explicit call-site type arguments carry the same contextual
        // information as an expected return type: `W2<T, Unit>(D(t, 1))`
        // must check the nested `D(t, 1)` against the substituted parameter
        // type `D<T, Unit>`. The block above skips expected-type seeding
        // when explicit args are present because they take precedence, so
        // derive the substitution from the explicit arguments themselves.
        // An override is only applied when every candidate that supplies
        // contextual evidence agrees on the substituted parameter type —
        // otherwise a context derived for one overload would poison the
        // argument for another (e.g. the `Map` overload's expected type
        // breaking `Int`-typed arguments for the `Int` overload).
        if !explicitTypeArgs.isEmpty {
            var substitutedTypesByIndex: [Int: Set<TypeID>] = [:]
            for candidate in candidates {
                guard let signature = sema.symbols.functionSignature(for: candidate)
                else {
                    continue
                }
                guard let parameterMapping = parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx) else {
                    continue
                }
                let isConstructor = sema.symbols.symbol(candidate)?.kind == .constructor
                let typeArgOffset = isConstructor
                    ? sema.symbols.parentSymbol(for: candidate).map {
                        sema.types.enclosingTypeParameterSymbols(for: $0).count
                    } ?? 0
                    : signature.classTypeParameterCount
                guard signature.typeParameterSymbols.count >= typeArgOffset + explicitTypeArgs.count
                else {
                    continue
                }
                let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
                var substitution: [TypeVarID: TypeID] = [:]
                for (index, explicitTypeArg) in explicitTypeArgs.enumerated() {
                    guard explicitTypeArg != TypeID.invalid else { continue }
                    let symbol = signature.typeParameterSymbols[typeArgOffset + index]
                    guard let typeVar = typeVarBySymbol[symbol] else { continue }
                    substitution[typeVar] = explicitTypeArg
                }
                for index in args.indices {
                    guard isInferableNestedCallExpr(args[index].expr, ast: ast),
                          let parameterIndex = parameterMapping[index],
                          let parameterType = contextualCallArgumentType(
                              args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx
                          )
                    else {
                        continue
                    }
                    let substitutedType = sema.types.substituteTypeParameters(
                        in: parameterType,
                        substitution: substitution,
                        typeVarBySymbol: typeVarBySymbol
                    )
                    if let samSymbol = inferableSamConstructorSymbol(args[index].expr, ctx: ctx) {
                        guard let contextualClass = resolveClassType(substitutedType, sema: sema),
                              contextualClass.classSymbol == samSymbol
                        else {
                            continue
                        }
                    }
                    guard !ctx.resolver.containsTypeVariable(
                        substitutedType,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: sema.types
                    )
                    else {
                        continue
                    }
                    substitutedTypesByIndex[index, default: []].insert(substitutedType)
                }
            }
            for (index, types) in substitutedTypesByIndex {
                guard types.count == 1, let substitutedType = types.first else {
                    continue
                }
                if let existing = expectedTypeOverrides[index], existing != substitutedType {
                    continue
                }
                expectedTypeOverrides[index] = substitutedType
            }
        }
        prepareCompareByExpectedTypeOverrides(
            args: args,
            callRange: callRange,
            candidates: candidates,
            explicitTypeArgs: explicitTypeArgs,
            locals: locals,
            ctx: ctx,
            expectedTypeOverrides: &expectedTypeOverrides
        )
        prepareUnambiguousNestedCallExpectedTypes(
            args: args,
            callRange: callRange,
            candidates: candidates,
            preInferredArgumentTypes: preInferredArgumentTypes,
            ctx: ctx,
            locals: locals,
            receiverType: receiverType,
            expectedType: expectedType,
            expectedTypeOverrides: &expectedTypeOverrides,
            expectedTypeHintIndices: &expectedTypeHintIndices
        )
        if let launcherIndex = coroutineLauncherLambdaArgIndex,
           let coroutineLauncherExpectedLambdaType
        {
            expectedTypeOverrides[launcherIndex] = coroutineLauncherExpectedLambdaType
            var builderContext = ctx
            builderContext.isCoroutineBuilderLambdaScope = true
            if let coroutineScopeType = coroutineLauncherReceiverType {
                builderContext = builderContext.with(implicitReceiverType: coroutineScopeType)
                if sema.bindings.isCoroutineLauncherLambdaExpr(args[launcherIndex].expr) {
                    sema.bindings.bindCoroutineScopeLambdaReceiverType(args[launcherIndex].expr, type: coroutineScopeType)
                }
            }
            lambdaContextOverrides[launcherIndex] = builderContext
        }
        if let withContextExpectedLambdaType, args.count > 1 {
            expectedTypeOverrides[1] = withContextExpectedLambdaType
        }
        return expectedTypeHintIndices
    }
}
