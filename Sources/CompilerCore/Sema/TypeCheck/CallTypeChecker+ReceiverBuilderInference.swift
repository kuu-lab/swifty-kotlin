final class BuilderInferenceSession {
    let typeVarBySymbol: [SymbolID: TypeVarID]
    var constraints: [VariableConstraint] = []
    var isFinalized = false

    init(typeVarBySymbol: [SymbolID: TypeVarID]) {
        self.typeVarBySymbol = typeVarBySymbol
    }

    func mentionsVariable(_ type: TypeID, types: TypeSystem) -> Bool {
        typeVarBySymbol.keys.contains { types.typeContainsTypeParam(type, symbol: $0) }
    }
}

extension CallTypeChecker {
    // Keep the constraint reads in the original solver argument order.
    // In particular, session.constraints may be read again after collecting
    // the variables, rather than taking a snapshot at helper entry.
    func solveUsedBuilderVariables(
        _ constraints: @autoclosure () -> [VariableConstraint], ctx: TypeInferenceContext
    ) -> Solution {
        ConstraintSolver().solve(
            vars: ctx.resolver.usedTypeVariables(from: constraints()),
            constraints: constraints(),
            typeSystem: ctx.sema.types
        )
    }

    func deferredBuilderReceiverConstraints(
        callSiteReceiver: TypeID,
        declaredReceiver: TypeID,
        ctx: TypeInferenceContext,
        blameRange: SourceRange? = nil
    ) -> [VariableConstraint]? {
        let sema = ctx.sema
        guard let session = ctx.builderInference,
              LeanParser.builderReceiverSessionIsOpen(finalized: session.isFinalized),
              LeanParser.builderReceiverReferencesSession(
                  callSiteReceiver, variables: session.typeVarBySymbol, types: sema.types
              )
        else {
            return nil
        }

        guard implicitReceiverEntryNullabilityCompatible(
            callSiteReceiver: callSiteReceiver, declaredReceiver: declaredReceiver, sema: sema
        ) else { return nil }
        let actual = sema.types.makeNonNullable(callSiteReceiver)
        let declared = sema.types.makeNonNullable(declaredReceiver)
        return solvableBuilderReceiverConstraints(
            actual: actual, declared: declared,
            variables: session.typeVarBySymbol,
            session: session, ctx: ctx, blameRange: blameRange
        )
    }

    func deferredMemberExtensionReceiverConstraints(
        callSiteReceiver: TypeID,
        declaredReceiver: TypeID,
        signature: FunctionSignature,
        candidate: SymbolID,
        ctx: TypeInferenceContext,
        blameRange: SourceRange? = nil
    ) -> [VariableConstraint]? {
        let sema = ctx.sema
        guard let session = ctx.builderInference,
              LeanParser.builderReceiverSessionIsOpen(
                  finalized: session.isFinalized, classTypeParameterCount: signature.classTypeParameterCount
              )
        else {
            return nil
        }
        let substituted = applyDispatchReceiverClassTypeArgs(
            to: declaredReceiver, signature: signature, candidate: candidate, ctx: ctx
        )
        guard substituted != declaredReceiver,
              LeanParser.builderReceiverReferencesSession(
                  substituted, variables: session.typeVarBySymbol, types: sema.types
              )
        else {
            return nil
        }
        let actual = sema.types.makeNonNullable(callSiteReceiver)
        let declared = sema.types.makeNonNullable(substituted)
        // Even when `actual` already reads as a subtype of `declared`, the
        // lenient check discards the evidence the session needs (`String` vs
        // `E` both satisfy the raw `R<V, E>` shape), so the receiver match is
        // always decomposed into constraints here.
        // The member's own type parameters are unknowns of this inner call,
        // not rigid types: map them to fresh variables so a declared receiver
        // such as `R<V, E>` accepts `R<Int, String>` as evidence for both.
        // `makeTypeVarBySymbol` numbers variables positionally, so reusing it
        // would alias `V` onto an existing session variable — mint the fresh
        // identifiers past every variable the session already uses instead.
        let freshBase = (Set(session.typeVarBySymbol.values)
            .union(ctx.resolver.usedTypeVariables(from: session.constraints))
            .map(\.rawValue).max() ?? -1) + 1
        var variables = session.typeVarBySymbol
        var freshIndex: Int32 = 0
        for symbol in signature.typeParameterSymbols where variables[symbol] == nil {
            variables[symbol] = TypeVarID(rawValue: freshBase + freshIndex)
            freshIndex += 1
        }
        return solvableBuilderReceiverConstraints(
            actual: actual, declared: declared,
            variables: variables,
            session: session, ctx: ctx, blameRange: blameRange
        )
    }

    private func solvableBuilderReceiverConstraints(
        actual: TypeID,
        declared: TypeID,
        variables: [SymbolID: TypeVarID],
        session: BuilderInferenceSession,
        ctx: TypeInferenceContext,
        blameRange: SourceRange?
    ) -> [VariableConstraint]? {
        let sema = ctx.sema
        let decomposed = ctx.resolver.decomposeSubtypeConstraint(
            subtype: actual,
            supertype: declared,
            typeVarBySymbol: variables,
            typeSystem: sema.types,
            blameRange: blameRange
        )
        guard let constraints = LeanParser.selectBuilderReceiverConstraints(
            decomposed, variables: session.typeVarBySymbol, types: sema.types
        ) else { return nil }

        let proposedConstraints = session.constraints + constraints
        let solution = solveUsedBuilderVariables(proposedConstraints, ctx: ctx)
        guard solution.isSuccess else { return nil }
        let resolvedActual = sema.types.substituteTypeParameters(
            in: actual,
            substitution: solution.substitution,
            typeVarBySymbol: variables
        )
        let resolvedDeclared = sema.types.substituteTypeParameters(
            in: declared,
            substitution: solution.substitution,
            typeVarBySymbol: variables
        )
        guard extensionSyntheticFallbackReceiverMatches(
            callSiteReceiver: resolvedActual,
            declaredReceiver: resolvedDeclared,
            sema: sema
        ) else {
            return nil
        }
        return constraints
    }

    private func constraintReferencesSessionVariable(
        _ constraint: VariableConstraint,
        session: BuilderInferenceSession,
        types: TypeSystem
    ) -> Bool {
        let sessionVariables = Set(session.typeVarBySymbol.values)
        return [constraint.left, constraint.right].contains { operand in
            switch operand {
            case let .variable(variable):
                return sessionVariables.contains(variable)
            case let .type(type):
                return session.mentionsVariable(type, types: types)
            }
        }
    }

    func extensionReceiverMatchesDuringBuilderInference(
        callSiteReceiver: TypeID,
        declaredReceiver: TypeID,
        ctx: TypeInferenceContext,
        blameRange: SourceRange? = nil
    ) -> Bool {
        extensionSyntheticFallbackReceiverMatches(
            callSiteReceiver: callSiteReceiver,
            declaredReceiver: declaredReceiver,
            sema: ctx.sema
        ) || deferredBuilderReceiverConstraints(
            callSiteReceiver: callSiteReceiver,
            declaredReceiver: declaredReceiver,
            ctx: ctx,
            blameRange: blameRange
        ) != nil
    }

    func inferPostponedImplicitReceiverExtension(
        _ id: ExprID, candidates: [SymbolID], implicitReceiver: TypeID,
        args: [CallArgument], argumentTypes: [TypeID], range: SourceRange,
        calleeName: InternedString, explicitTypeArgs: [TypeID], expectedType: TypeID?,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        guard let session = ctx.builderInference, !session.isFinalized,
              session.mentionsVariable(implicitReceiver, types: sema.types),
              !argumentTypes.contains(sema.types.errorType),
              candidates.allSatisfy({
                  isScopeExtensionCandidate($0, ctx: ctx)
                      || sema.symbols.memberExtensionOwnerSymbol(for: $0) != nil
              })
        else { return nil }
        // Overload probes use already-inferred ordinary arguments, rather
        // than re-typechecking a lambda against one speculative candidate.
        if candidates.count > 1,
           args.contains(where: { ctx.ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true }) {
            return nil
        }
        let arguments = zip(args, argumentTypes).map {
            CallArg.source($0.0, type: $0.1, callRange: range, ast: ctx.ast)
        }
        var viable: [(constraints: [VariableConstraint], result: TypeID)] = []
        for candidate in candidates {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType
            else { continue }
            let variables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            var specializedReceiver = declaredReceiver
            // The inner extension's generic parameters belong to this call,
            // not the enclosing builder session. Seed them from the actual
            // value arguments before decomposing the builder receiver.
            if !variables.isEmpty, signature.classTypeParameterCount == 0,
               signature.typeParameterSymbols.contains(where: {
                   sema.types.typeContainsTypeParam(declaredReceiver, symbol: $0)
               }) {
                guard !args.contains(where: {
                    $0.isSpread || ctx.ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true
                }), !signature.valueParameterIsVararg.contains(true),
                    let mapping = ctx.resolver.buildParameterMapping(
                        signature: signature, callArgs: arguments,
                        symbols: sema.symbols, typeSystem: sema.types
                    )
                else { return nil }
                var substitution: [TypeVarID: TypeID]
                if explicitTypeArgs.isEmpty {
                    var knownArguments: [Int: TypeID] = [:]
                    for (argumentIndex, parameterIndex) in mapping {
                        knownArguments[parameterIndex] = argumentTypes[argumentIndex]
                    }
                    substitution = ctx.resolver.probeArgumentTypeSubstitution(
                        signature: signature, typeVarBySymbol: variables,
                        knownArgumentTypes: knownArguments, typeSystem: sema.types,
                        blameRange: range
                    )
                } else {
                    guard explicitTypeArgs.count == signature.typeParameterSymbols.count else { continue }
                    substitution = [:]
                    for (symbol, type) in zip(signature.typeParameterSymbols, explicitTypeArgs) {
                        if let variable = variables[symbol] { substitution[variable] = type }
                    }
                }
                specializedReceiver = sema.types.substituteTypeParameters(
                    in: declaredReceiver, substitution: substitution,
                    typeVarBySymbol: variables
                )
                // An unconstrained inner receiver cannot be used as concrete
                // builder evidence, and must not be ignored in an overload set.
                guard !signature.typeParameterSymbols.contains(where: {
                    sema.types.typeContainsTypeParam(specializedReceiver, symbol: $0)
                }) else { return nil }
            }
            let constraints = deferredBuilderReceiverConstraints(
                callSiteReceiver: implicitReceiver, declaredReceiver: specializedReceiver,
                ctx: ctx, blameRange: range
            ) ?? []
            let combined = session.constraints + constraints
            let solution = solveUsedBuilderVariables(combined, ctx: ctx)
            guard solution.isSuccess else { continue }
            let resolvedReceiver = sema.types.substituteTypeParameters(
                in: implicitReceiver, substitution: solution.substitution,
                typeVarBySymbol: session.typeVarBySymbol
            )
            let resolved = ctx.resolver.resolveCall(
                candidates: [candidate],
                call: CallExpr(
                    range: range, calleeName: calleeName, args: arguments, explicitTypeArgs: explicitTypeArgs,
                    dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
                ),
                expectedType: expectedType, implicitReceiverType: resolvedReceiver, ctx: sema
            )
            guard resolved.chosenCallee == candidate, resolved.diagnostic == nil else { continue }
            let result = sema.types.substituteTypeParameters(
                in: signature.returnType, substitution: resolved.substitutedTypeArguments,
                typeVarBySymbol: variables
            )
            viable.append((constraints, result))
        }
        // A rejected/ambiguous candidate must never constrain the builder.
        // Leave final binding and overload ranking to the normal second pass.
        guard viable.count == 1, let chosen = viable.first, !chosen.constraints.isEmpty
        else { return nil }
        session.constraints.append(contentsOf: chosen.constraints)
        sema.bindings.bindExprType(id, type: chosen.result)
        return chosen.result
    }

    func resolvedBuilderInferenceType(_ type: TypeID, ctx: TypeInferenceContext) -> TypeID {
        guard let session = ctx.builderInference,
              !session.isFinalized,
              !session.constraints.isEmpty
        else {
            return type
        }
        let solution = solveUsedBuilderVariables(session.constraints, ctx: ctx)
        guard solution.isSuccess else { return type }
        return ctx.sema.types.substituteTypeParameters(
            in: type,
            substitution: solution.substitution,
            typeVarBySymbol: session.typeVarBySymbol
        )
    }

    func inferReceiverBuilderCall(
        _ id: ExprID,
        calleeName: InternedString?,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        receiverType: TypeID? = nil,
        candidateOverride: [SymbolID]? = nil
    ) -> TypeID? {
        guard let calleeName,
              (candidateOverride != nil || receiverType != nil || locals[calleeName] == nil)
        else { return nil }
        // Coroutine launchers (`produce { }`,
        // `runBlocking { }`, ...) have dedicated handling
        // below that derives their element/result type from `send`
        // calls inside the block and marks the lambda for the receiver-first
        // launcher ABI (launcher slot 0 carries the produced channel/scope).
        // Letting generic builder inference intercept them would lose both
        // specializations -- `produceIn` lowered with captures bound to the
        // wrong launcher slots, so `source.collect` crashed in
        // `__kk_flow_retain` (KUU-962 / flow_scope_launch_produce).
        let launcherNames = KnownCompilerNames(interner: ctx.interner)
        guard calleeName != launcherNames.produce,
              calleeName != launcherNames.runBlocking,
              calleeName != launcherNames.launch,
              calleeName != launcherNames.async,
              calleeName != launcherNames.coroutineScope,
              calleeName != launcherNames.supervisorScope,
              calleeName != launcherNames.suspendCoroutine
        else { return nil }
        let candidates = candidateOverride ?? ctx.filterByVisibility(ctx.cachedScopeLookup(calleeName)).visible
        if candidateOverride == nil {
            let importCandidates = explicitImportFunctionsWithoutReceiver(named: calleeName, ctx: ctx)
                .filter { ctx.cachedSymbol($0)?.flags.contains(.localFunction) == false }
            guard importCandidates.allSatisfy({ candidates.contains($0) }) else { return nil }
        }
        let placeholderArguments = args.map {
            CallArg.source($0, type: ctx.sema.types.anyType, callRange: range, ast: ctx.ast)
        }
        let applicableShapes = candidates.filter { candidate in
            guard let signature = ctx.sema.symbols.functionSignature(for: candidate) else { return false }
            return ctx.resolver.buildParameterMapping(
                signature: signature, callArgs: placeholderArguments, symbols: ctx.sema.symbols,
                typeSystem: ctx.sema.types,
                isCallableArgument: { ctx.ast.arena.expr(args[$0].expr)?.isLambdaOrCallableRef == true }
            ) != nil
        }
        guard applicableShapes.count == 1,
              let candidate = applicableShapes.first,
              let signature = ctx.sema.symbols.functionSignature(for: candidate),
              signature.classTypeParameterCount == 0,
              !signature.typeParameterSymbols.isEmpty,
              explicitTypeArgs.isEmpty || explicitTypeArgs.count == signature.typeParameterSymbols.count
        else { return nil }
        var implicitReceiverEntry: (type: TypeID, symbol: SymbolID?)?
        let resolvedReceiverType: TypeID?
        if let receiverType {
            resolvedReceiverType = receiverType
        } else if signature.receiverType != nil, isScopeExtensionCandidate(candidate, ctx: ctx) {
            implicitReceiverEntry = ctx.implicitReceiverMemberLookupEntries().first(where: { entry in
                callCandidateDeclaredReceiver(candidate, matchesTowerEntryType: entry.type, ctx: ctx)
            })
            resolvedReceiverType = implicitReceiverEntry?.type
        } else {
            resolvedReceiverType = nil
        }
        if resolvedReceiverType != nil {
            for entry in ctx.implicitReceiverMemberLookupEntries() {
                let shadowingMembers = driver.helpers.collectMemberFunctionCandidates(
                    named: calleeName, receiverType: entry.type,
                    sema: ctx.sema, interner: ctx.interner
                )
                if !shadowingMembers.isEmpty { return nil }
                if entry.type == resolvedReceiverType { break }
            }
        }
        guard (signature.receiverType == nil) == (resolvedReceiverType == nil),
              let mapping = ctx.resolver.buildParameterMapping(
                  signature: signature,
                  callArgs: placeholderArguments,
                  symbols: ctx.sema.symbols,
                  typeSystem: ctx.sema.types,
                  isCallableArgument: { ctx.ast.arena.expr(args[$0].expr)?.isLambdaOrCallableRef == true }
              )
        else { return nil }
        let sema = ctx.sema
        let variables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        let session = BuilderInferenceSession(typeVarBySymbol: variables)
        for (symbol, argument) in zip(signature.typeParameterSymbols, explicitTypeArgs) {
            guard argument != TypeID.invalid else { continue }
            guard let variable = variables[symbol] else { continue }
            session.constraints.append(VariableConstraint(
                kind: .equal, left: .variable(variable), right: .type(argument), blameRange: range
            ))
        }
        if let resolvedReceiverType, let declaredReceiver = signature.receiverType {
            session.constraints.append(contentsOf: ctx.resolver.decomposeSubtypeConstraint(
                subtype: resolvedReceiverType, supertype: declaredReceiver,
                typeVarBySymbol: variables, typeSystem: sema.types, blameRange: range
            ))
        }
        let lambdaIndices = args.indices.filter { index in
            guard case .lambdaLiteral = ctx.ast.arena.expr(args[index].expr),
                  let parameter = mapping[index],
                  case let .functionType(function) = sema.types.kind(of: signature.parameterTypes[parameter]),
                  function.returnType == sema.types.unitType || function.receiver != nil
            else { return false }
            return ((function.receiver.map { [$0] } ?? []) + function.params).contains { input in
                resolveClassType(input, sema: sema) != nil
                    && session.mentionsVariable(input, types: sema.types)
            }
        }
        guard lambdaIndices.count == 1, let lambdaIndex = lambdaIndices.first,
              let parameterIndex = mapping[lambdaIndex]
        else { return nil }

        if let expectedType, expectedType != sema.types.unitType {
            session.constraints.append(contentsOf: ctx.resolver.decomposeSubtypeConstraint(
                subtype: signature.returnType, supertype: expectedType,
                typeVarBySymbol: variables, typeSystem: sema.types, blameRange: range
            ))
        }
        let initialSolution = solveUsedBuilderVariables(session.constraints, ctx: ctx)
        var argumentTypes = [TypeID](repeating: sema.types.errorType, count: args.count)
        var knownArguments: [Int: TypeID] = [:]
        var postponedArguments: [Int: TypeID] = [:]
        for index in args.indices where index != lambdaIndex {
            // Variables pinned by arguments already checked in this loop are
            // just as fixed as the receiver/explicit-argument seed: leaving
            // them inside the contextual type would drop the expected type
            // entirely (`mentionsVariable` below), and a nested generic call
            // in a non-builder lambda — `combineInternal`'s
            // `{ arrayOfNulls(flows.size) }` — then has no expected type to
            // infer its own type argument from.
            var iterationSubstitution = initialSolution.substitution
            if !knownArguments.isEmpty {
                let argumentSubstitution = ctx.resolver.probeArgumentTypeSubstitution(
                    signature: signature,
                    typeVarBySymbol: variables,
                    knownArgumentTypes: knownArguments,
                    typeSystem: sema.types
                )
                iterationSubstitution.merge(argumentSubstitution) { current, _ in current }
            }
            let contextualType = mapping[index].flatMap {
                contextualCallArgumentType(args[index], parameterIndex: $0, in: signature, ctx: ctx)
            }.map {
                sema.types.substituteTypeParameters(
                    in: $0, substitution: iterationSubstitution, typeVarBySymbol: variables
                )
            }
            let dependsOnBuilder = contextualType.map { session.mentionsVariable($0, types: sema.types) } == true
            let checkpoint = sema.diagnostics.checkpoint()
            let type = driver.inferExpr(
                args[index].expr, ctx: ctx, locals: &locals,
                expectedType: dependsOnBuilder ? nil : contextualType
            )
            if dependsOnBuilder, let parameter = mapping[index], type == sema.types.errorType {
                sema.diagnostics.rollback(to: checkpoint)
                postponedArguments[index] = signature.parameterTypes[parameter]
                continue
            }
            argumentTypes[index] = type
            if let parameter = mapping[index] {
                knownArguments[parameter] = type
                session.constraints.append(contentsOf: ctx.resolver.decomposeSubtypeConstraint(
                    subtype: type, supertype: contextualCallArgumentType(
                        args[index], parameterIndex: parameter, in: signature, ctx: ctx
                    ) ?? signature.parameterTypes[parameter],
                    typeVarBySymbol: variables, typeSystem: sema.types, blameRange: range
                ))
            }
        }
        if case let .functionType(function) = sema.types.kind(of: signature.parameterTypes[parameterIndex]),
           let annotations = driver.exprChecker.resolveLambdaParamAnnotations(
               args[lambdaIndex].expr, ctx: ctx, paramCount: function.params.count
           )
        {
            for (parameter, annotation) in zip(function.params, annotations) {
                guard let annotation else { continue }
                session.constraints.append(contentsOf: ctx.resolver.decomposeSubtypeConstraint(
                    subtype: parameter, supertype: annotation,
                    typeVarBySymbol: variables, typeSystem: sema.types, blameRange: range
                ))
            }
        }
        var seed = ctx.resolver.probeArgumentTypeSubstitution(
            signature: signature, typeVarBySymbol: variables,
            knownArgumentTypes: knownArguments, typeSystem: sema.types
        )
        if resolvedReceiverType != nil || expectedType != nil || !explicitTypeArgs.isEmpty {
            let receiverSolution = solveUsedBuilderVariables(session.constraints, ctx: ctx)
            if receiverSolution.isSuccess {
                seed.merge(receiverSolution.substitution) { _, receiverValue in receiverValue }
            }
        }
        let provisionalLambdaType = sema.types.substituteTypeParameters(
            in: signature.parameterTypes[parameterIndex], substitution: seed, typeVarBySymbol: variables
        )
        var provisionalContext = ctx
        provisionalContext.builderInference = session
        var provisionalLocals = locals
        let checkpoint = ctx.sema.diagnostics.checkpoint()
        _ = driver.inferExpr(
            args[lambdaIndex].expr, ctx: provisionalContext,
            locals: &provisionalLocals, expectedType: provisionalLambdaType
        )
        let provisionalHadErrors = sema.diagnostics.diagnostics.dropFirst(checkpoint).contains { $0.severity == .error }
        ctx.sema.diagnostics.rollback(to: checkpoint)

        let solution = solveUsedBuilderVariables(session.constraints, ctx: ctx)
        guard solution.isSuccess else {
            if let failure = solution.failure { ctx.sema.diagnostics.emit(failure) }
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }
        if let diagnostic = ctx.resolver.checkForUninferredTypeVariables(
            signature: signature, substitution: solution.substitution,
            typeVarBySymbol: variables, range: range, typeSystem: sema.types
        ) {
            // A successful provisional lambda has already resolved its receiver
            // calls. Do not fabricate type evidence from unrelated mutation spellings.
            if provisionalHadErrors,
               hasGenericCollectionReceiverLambda(signature: signature, sema: sema, interner: ctx.interner)
            {
                return nil
            }
            ctx.sema.diagnostics.emit(diagnostic)
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }

        let lambdaType = sema.types.substituteTypeParameters(
            in: signature.parameterTypes[parameterIndex],
            substitution: solution.substitution, typeVarBySymbol: variables
        )
        session.isFinalized = true
        for index in postponedArguments.keys.sorted() {
            let expected = sema.types.substituteTypeParameters(
                in: postponedArguments[index]!, substitution: solution.substitution, typeVarBySymbol: variables
            )
            argumentTypes[index] = driver.inferExpr(args[index].expr, ctx: ctx, locals: &locals, expectedType: expected)
        }
        var finalContext = ctx
        finalContext.builderInference = session
        argumentTypes[lambdaIndex] = driver.inferExpr(
            args[lambdaIndex].expr, ctx: finalContext, locals: &locals, expectedType: lambdaType
        )
        let resolved = ctx.resolver.resolveCall(
            candidates: candidates,
            call: CallExpr(range: range, calleeName: calleeName, args: zip(args, argumentTypes).map {
                CallArg.source($0.0, type: $0.1, callRange: range, ast: ctx.ast)
            }, explicitTypeArgs: signature.typeParameterSymbols.compactMap { symbol in
                variables[symbol].flatMap { solution.substitution[$0] }
            }),
            expectedType: expectedType, implicitReceiverType: resolvedReceiverType ?? ctx.implicitReceiverType, ctx: sema
        )
        if let diagnostic = resolved.diagnostic {
            ctx.sema.diagnostics.emit(diagnostic)
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        guard let chosen = resolved.chosenCallee else { return nil }
        driver.helpers.checkDeprecation(
            for: chosen, sema: sema, interner: ctx.interner, range: range, diagnostics: ctx.sema.diagnostics
        )
        driver.helpers.checkOptIn(for: chosen, ctx: ctx, range: range, diagnostics: ctx.sema.diagnostics)
        // These native runtime entries consume a raw suspend callback and captures
        // rather than a boxed Kotlin function value. The resolved ABI, not the
        // Kotlin function name, determines this calling convention.
        if let link = sema.symbols.externalLinkName(for: chosen),
           link == "__kk_sequence_builder_build" || link == "__kk_iterator_builder_build" {
            sema.bindings.markCollectionHOFLambdaExpr(args[lambdaIndex].expr)
        }
        markSourceBackedCoroutineLauncherArguments(chosen, args: args, ctx: ctx)
        let resultType = bindCallAndResolveReturnType(id, chosen: chosen, resolved: resolved, sema: sema)
        if let implicitReceiverEntry {
            sema.bindings.markImplicitReceiverMember(id, name: calleeName, receiverType: implicitReceiverEntry.type)
            if let symbol = implicitReceiverEntry.symbol {
                sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: symbol)
            }
        }
        applyContractEffects(id: id, chosen: chosen, args: args, ctx: ctx, locals: &locals)
        sema.bindings.bindExprType(id, type: resultType)
        return resultType
    }

    func collectPostponedArgumentConstraints(
        args: [CallArgument],
        range: SourceRange,
        argTypes: [TypeID],
        candidates: [SymbolID],
        receiverType: TypeID?,
        ctx: TypeInferenceContext
    ) -> [TypeID] {
        guard let session = ctx.builderInference, !session.isFinalized else { return argTypes }
        if candidates.count > 1, let receiverType,
           let constraints = inferOverloadedBuilderMemberConstraints(
               args: args, argumentTypes: argTypes, range: range,
               candidates: candidates, receiverType: receiverType,
               ctx: ctx, session: session
           ) {
            session.constraints.append(contentsOf: constraints)
        }
        guard candidates.count == 1,
              let candidate = candidates.first,
              let signature = ctx.sema.symbols.functionSignature(for: candidate),
              signature.typeParameterSymbols.isEmpty
                || (ctx.sema.symbols.symbol(candidate)?.kind != .constructor
                    && signature.typeParameterSymbols.count == signature.classTypeParameterCount),
              let mapping = ctx.resolver.buildParameterMapping(
                  signature: signature,
                  callArgs: zip(args, argTypes).map {
                      CallArg.source($0.0, type: $0.1, callRange: range, ast: ctx.ast)
                  },
                  symbols: ctx.sema.symbols, typeSystem: ctx.sema.types
              )
        else { return argTypes }
        let sema = ctx.sema
        for index in args.indices {
            guard let parameter = mapping[index] else { continue }
            let sourceParameterType = contextualCallArgumentType(
                args[index], parameterIndex: parameter, in: signature, ctx: ctx
            ) ?? signature.parameterTypes[parameter]
            let parameterType: TypeID
            if let receiverType, sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil {
                parameterType = applyReceiverClassTypeArgs(
                    to: sourceParameterType, signature: signature,
                    candidate: candidate, receiverType: receiverType, sema: sema
                )
            } else {
                parameterType = applyDispatchReceiverClassTypeArgs(
                    to: sourceParameterType, signature: signature,
                    candidate: candidate, ctx: ctx
                )
            }
            guard session.mentionsVariable(parameterType, types: sema.types)
                || session.mentionsVariable(argTypes[index], types: sema.types)
                || signature.classTypeParameterCount > 0
            else { continue }
            let decomposed = ctx.resolver.decomposeSubtypeConstraint(
                subtype: argTypes[index], supertype: parameterType,
                typeVarBySymbol: session.typeVarBySymbol, typeSystem: sema.types,
                blameRange: ctx.ast.arena.exprRange(args[index].expr)
            )
            guard decomposed.contains(where: {
                constraintReferencesSessionVariable($0, session: session, types: sema.types)
            }) else { continue }
            session.constraints.append(contentsOf: decomposed)
        }
        let solution = solveUsedBuilderVariables(session.constraints, ctx: ctx)
        guard solution.isSuccess else { return argTypes }
        return argTypes.map {
            sema.types.substituteTypeParameters(
                in: $0, substitution: solution.substitution,
                typeVarBySymbol: session.typeVarBySymbol
            )
        }
    }

    func bindClassOnlyImplicitReceiverMemberFallback(
        _ id: ExprID, chosen: SymbolID, calleeName: InternedString,
        args: [CallArgument], argTypes: [TypeID], range: SourceRange,
        receiverType: TypeID, explicitTypeArgs: [TypeID], ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        guard explicitTypeArgs.isEmpty,
              let signature = sema.symbols.functionSignature(for: chosen),
              signature.classTypeParameterCount > 0,
              signature.typeParameterSymbols.count == signature.classTypeParameterCount,
              sema.symbols.memberExtensionOwnerSymbol(for: chosen) == nil,
              let mapping = ctx.resolver.buildParameterMapping(
                  signature: signature,
                  callArgs: zip(args, argTypes).map { CallArg.source($0.0, type: $0.1, callRange: range, ast: ctx.ast) },
                  symbols: sema.symbols, typeSystem: sema.types
              )
        else { return nil }
        func specialize(_ type: TypeID) -> TypeID {
            applyReceiverClassTypeArgs(to: type, signature: signature, candidate: chosen,
                                       receiverType: receiverType, sema: sema)
        }
        for (argumentIndex, parameterIndex) in mapping {
            let parameterType = contextualCallArgumentType(
                args[argumentIndex], parameterIndex: parameterIndex, in: signature, ctx: ctx
            ) ?? signature.parameterTypes[parameterIndex]
            driver.emitSubtypeConstraint(
                left: argTypes[argumentIndex], right: specialize(parameterType),
                range: ctx.ast.arena.exprRange(args[argumentIndex].expr) ?? range,
                solver: ConstraintSolver(), sema: sema, diagnostics: ctx.sema.diagnostics,
                diagnosticCode: "KSWIFTK-SEMA-0473",
                failureMessage: "Argument type mismatch."
            )
        }
        sema.bindings.bindCall(id, binding: CallBinding(
            chosenCallee: chosen,
            substitutedTypeArguments: signature.typeParameterSymbols.map {
                specialize(sema.types.make(.typeParam(TypeParamType(symbol: $0))))
            }, parameterMapping: mapping
        ))
        sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
        sema.bindings.markImplicitReceiverMember(id, name: calleeName)
        let result = specialize(signature.returnType)
        sema.bindings.bindExprType(id, type: result)
        return result
    }

    func inferPostponedImplicitReceiverMemberCall(
        _ id: ExprID, calleeName: InternedString?, args: [CallArgument],
        range: SourceRange, ctx: TypeInferenceContext, locals: inout LocalBindings,
        expectedType: TypeID?, explicitTypeArgs: [TypeID]
    ) -> TypeID? {
        guard let session = ctx.builderInference, !session.isFinalized,
              let calleeName, locals[calleeName] == nil, explicitTypeArgs.isEmpty
        else { return nil }
        let sema = ctx.sema
        for receiverEntry in ctx.implicitReceiverMemberLookupEntries() {
            let rawCandidates = driver.helpers.collectMemberFunctionCandidates(
                named: calleeName,
                receiverType: sema.types.makeNonNullable(receiverEntry.type),
                sema: sema,
                interner: ctx.interner
            )
            guard !rawCandidates.isEmpty else { continue }
            let candidates = ctx.filterByVisibility(rawCandidates).visible.filter {
                !ctx.isCandidateBlockedByDslMarker($0)
            }
            if candidates.count > 1,
               session.mentionsVariable(receiverEntry.type, types: sema.types),
               args.allSatisfy({ ctx.ast.arena.expr($0.expr)?.isLambdaOrCallableRef != true }) {
                let argumentTypes = args.map { arg in
                    sourceLevelRangeArgumentType(
                        arg.expr,
                        inferredType: driver.inferExpr(arg.expr, ctx: ctx, locals: &locals),
                        ctx: ctx
                    )
                }
                if let constraints = inferOverloadedBuilderMemberConstraints(
                    args: args, argumentTypes: argumentTypes, range: range,
                    candidates: candidates, receiverType: receiverEntry.type,
                    ctx: ctx, session: session
                ) {
                    session.constraints.append(contentsOf: constraints)
                    return sema.types.unitType
                }
            }
            guard candidates.count == 1, let chosen = candidates.first,
                  sema.symbols.memberExtensionOwnerSymbol(for: chosen) == nil,
                  let signature = sema.symbols.functionSignature(for: chosen),
                  signature.classTypeParameterCount > 0,
                  signature.typeParameterSymbols.count == signature.classTypeParameterCount,
                  !isUnsafeNullableImplicitReceiverCall(
                      chosen, supplyingReceiverType: receiverEntry.type,
                      argCount: args.count, sema: sema, interner: ctx.interner
                  )
            else { return nil }
            func specialize(_ type: TypeID) -> TypeID {
                applyReceiverClassTypeArgs(
                    to: type, signature: signature, candidate: chosen,
                    receiverType: receiverEntry.type, sema: sema
                )
            }
            let resultType = specialize(signature.returnType)
            let hasPostponedBuilderType = session.mentionsVariable(resultType, types: sema.types)
                || signature.parameterTypes.contains(where: {
                    session.mentionsVariable(specialize($0), types: sema.types)
                })
            let hasConcreteExpectedType = expectedType.map {
                $0 != sema.types.unitType && $0 != sema.types.errorType
            } ?? false
            guard hasPostponedBuilderType || hasConcreteExpectedType else { return nil }
            let prepared = prepareCallArguments(
                args: args, callRange: range, candidates: candidates,
                receiverType: receiverEntry.type, ctx: ctx, locals: &locals
            )
            guard let mapping = ctx.resolver.buildParameterMapping(
                signature: signature,
                callArgs: zip(args, prepared.argTypes).map {
                    CallArg.source($0.0, type: $0.1, callRange: range, ast: ctx.ast)
                },
                symbols: sema.symbols,
                typeSystem: sema.types
            ) else { return nil }
            if let expectedType,
               expectedType != sema.types.unitType,
               expectedType != sema.types.errorType
            {
                session.constraints.append(contentsOf: ctx.resolver.decomposeSubtypeConstraint(
                    subtype: resultType,
                    supertype: expectedType,
                    typeVarBySymbol: session.typeVarBySymbol,
                    typeSystem: sema.types,
                    blameRange: range
                ))
            }
            let arguments = signature.typeParameterSymbols.map {
                specialize(sema.types.make(.typeParam(TypeParamType(symbol: $0))))
            }
            sema.bindings.bindCall(id, binding: CallBinding(
                chosenCallee: chosen,
                substitutedTypeArguments: arguments,
                parameterMapping: mapping
            ))
            sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
            sema.bindings.markImplicitReceiverMember(id, name: calleeName)
            if let receiverSymbol = receiverEntry.symbol {
                sema.bindings.markImplicitReceiverOuterReceiver(id, symbol: receiverSymbol)
            }
            sema.bindings.bindExprType(id, type: resultType)
            driver.helpers.checkDeprecation(
                for: chosen, sema: sema, interner: ctx.interner,
                range: range, diagnostics: ctx.sema.diagnostics
            )
            driver.helpers.checkOptIn(for: chosen, ctx: ctx, range: range, diagnostics: ctx.sema.diagnostics)
            return resultType
        }
        return nil
    }

    /// A plain argument can identify a member overload before its enclosing
    /// builder's receiver type arguments have been solved. Probe candidates
    /// independently: a rejected candidate must not add constraints to the
    /// builder session. The final pass resolves the actual call normally.
    private func inferOverloadedBuilderMemberConstraints(
        args: [CallArgument], argumentTypes: [TypeID], range: SourceRange,
        candidates: [SymbolID], receiverType: TypeID, ctx: TypeInferenceContext,
        session: BuilderInferenceSession
    ) -> [VariableConstraint]? {
        let sema = ctx.sema
        guard !args.isEmpty, session.mentionsVariable(receiverType, types: sema.types),
              args.allSatisfy({ ctx.ast.arena.expr($0.expr)?.isLambdaOrCallableRef != true }),
              !argumentTypes.contains(sema.types.errorType),
              candidates.allSatisfy({ candidate in
                  guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
                  return signature.returnType == sema.types.unitType
                      && signature.classTypeParameterCount > 0
                      && signature.typeParameterSymbols.count == signature.classTypeParameterCount
                      && sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
              })
        else { return nil }
        let callArgs = zip(args, argumentTypes).map {
            CallArg.source($0.0, type: $0.1, callRange: range, ast: ctx.ast)
        }
        let viable = candidates.compactMap { candidate -> [VariableConstraint]? in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  signature.returnType == sema.types.unitType,
                  signature.classTypeParameterCount > 0,
                  signature.typeParameterSymbols.count == signature.classTypeParameterCount,
                  sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
                  let mapping = ctx.resolver.buildParameterMapping(
                      signature: signature, callArgs: callArgs,
                      symbols: sema.symbols, typeSystem: sema.types
                  )
            else { return nil }
            var constraints: [VariableConstraint] = []
            var parameterTypes: [TypeID] = []
            for index in args.indices {
                guard let parameter = mapping[index] else { return nil }
                let declared = contextualCallArgumentType(
                    args[index], parameterIndex: parameter, in: signature, ctx: ctx
                ) ?? signature.parameterTypes[parameter]
                let specialized = applyReceiverClassTypeArgs(
                    to: declared, signature: signature, candidate: candidate,
                    receiverType: receiverType, sema: sema
                )
                parameterTypes.append(specialized)
                constraints.append(contentsOf: ctx.resolver.decomposeSubtypeConstraint(
                    subtype: argumentTypes[index], supertype: specialized,
                    typeVarBySymbol: session.typeVarBySymbol, typeSystem: sema.types,
                    blameRange: ctx.ast.arena.exprRange(args[index].expr)
                ))
            }
            let combined = session.constraints + constraints
            let solution = solveUsedBuilderVariables(combined, ctx: ctx)
            guard solution.isSuccess else { return nil }
            for (arg, parameter) in zip(argumentTypes, parameterTypes) {
                let fixed = sema.types.substituteTypeParameters(
                    in: parameter, substitution: solution.substitution,
                    typeVarBySymbol: session.typeVarBySymbol
                )
                guard sema.types.isSubtype(arg, fixed) else { return nil }
            }
            return constraints
        }
        return viable.count == 1 ? viable.first : nil
    }
}
