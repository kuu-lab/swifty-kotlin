extension CallExpr {
    func replacingArgumentTypes(_ replacements: [Int: TypeID]) -> CallExpr {
        guard !replacements.isEmpty else {
            return self
        }
        let updatedArgs = args.enumerated().map { index, arg in
            CallArg(
                label: arg.label,
                isSpread: arg.isSpread,
                type: replacements[index] ?? arg.type,
                signedIntegerLiteral: arg.signedIntegerLiteral,
                unsignedIntegerLiteral: arg.unsignedIntegerLiteral,
                isTrailingLambda: arg.isTrailingLambda,
                isLambdaLiteral: arg.isLambdaLiteral,
                lambdaInputAnnotations: arg.lambdaInputAnnotations,
                isCallableReference: arg.isCallableReference,
                bindsToLastParameter: arg.bindsToLastParameter
            )
        }
        return CallExpr(
            range: range,
            calleeName: calleeName,
            args: updatedArgs,
            explicitTypeArgs: explicitTypeArgs,
            dispatchReceiverTypes: dispatchReceiverTypes,
            boundObjectDispatchReceiverCandidates: boundObjectDispatchReceiverCandidates,
            typeAliasConstructor: typeAliasConstructor,
            elvisLhsExpectedTypeHint: elvisLhsExpectedTypeHint,
            elvisRhsCallResultTypeHint: elvisRhsCallResultTypeHint,
            isOperatorCall: isOperatorCall,
            primitiveDispatchReceiverAnchor: primitiveDispatchReceiverAnchor
        )
    }
}

extension OverloadResolver {
    public func probeCall(
        candidates: [SymbolID],
        call: CallExpr,
        expectedType: TypeID?,
        implicitReceiverType: TypeID? = nil,
        candidateArgumentTypes: [SymbolID: [Int: TypeID]] = [:],
        ignoringLambdaReturnTypeArgumentIndices: Set<Int> = [],
        compareSpecificityBeforeLambdaRefinement: Bool = false,
        resultIsDiscarded: Bool = false,
        ctx: SemaModule
    ) -> ProbedCallResult {
        ctx.types.attribution?.increment(.probeCallAttempts)
        let evaluation = withAttributionTiming(.resolveCall, attribution: ctx.types.attribution) {
            evaluateCandidates(
                candidates,
                call: call,
                expectedType: expectedType,
                implicitReceiverType: implicitReceiverType,
                candidateArgumentTypes: candidateArgumentTypes,
                ignoredLambdaReturnTypeArgumentIndices: ignoringLambdaReturnTypeArgumentIndices,
                resultIsDiscarded: resultIsDiscarded,
                ctx: ctx
            )
        }
        let viable = evaluation.viable
        // A selector result that mentions a candidate type parameter must
        // not rank that candidate using the inferred call-site substitution.
        // The fixed-result case can use ordinary specificity directly; an
        // unresolved generic result instead stays open for refinement.
        let mostSpecificCandidate: SymbolID?
        if ignoringLambdaReturnTypeArgumentIndices.count == 1,
           viable.count > 1,
           let winner = viable.first(where: { lhs in
               isExtension(lhs, typeSystem: ctx.types) && viable.allSatisfy { rhs in
                   lhs.symbol == rhs.symbol || (
                       isExtension(rhs, typeSystem: ctx.types)
                           && lhs.parameterMapping == rhs.parameterMapping
                           && lhs.contextParameterArgumentMapping == rhs.contextParameterArgumentMapping
                           && lhs.effectiveDefaultValues == rhs.effectiveDefaultValues
                           && lhs.usesVararg == rhs.usesVararg
                           && lhs.isLowPriorityInOverloadResolution == rhs.isLowPriorityInOverloadResolution
                           && hasMoreSpecificTypeParameterBounds(lhs.signature, than: rhs.signature, typeSystem: ctx.types)
                   )
               }
           })
        {
            mostSpecificCandidate = winner.symbol
        } else if compareSpecificityBeforeLambdaRefinement,
           viable.count > 1,
           ignoringLambdaReturnTypeArgumentIndices.count == 1,
           let lambdaIndex = ignoringLambdaReturnTypeArgumentIndices.first,
           viable.allSatisfy({ candidate in
               guard let parameterIndex = candidate.parameterMapping[lambdaIndex],
                     candidate.signature.parameterTypes.indices.contains(parameterIndex),
                     case let .functionType(parameterType) = ctx.types.kind(
                         of: candidate.signature.parameterTypes[parameterIndex]
                     )
               else { return false }
               return !ctx.types.typeContainsAnyTypeParam(parameterType.returnType)
           })
        {
            mostSpecificCandidate = selectResult(
                from: evaluation,
                call: call,
                typeSystem: ctx.types,
                preserveMemberExtensionAmbiguity: false,
                preferInferredArguments: false
            ).chosenCallee
        } else {
            mostSpecificCandidate = nil
        }
        return ProbedCallResult(
            viableCandidates: viable.map { $0.toProbedCallCandidate() },
            failureDiagnostics: evaluation.failures,
            mostSpecificCandidate: mostSpecificCandidate
        )
    }

    /// If refinement made the selector return types equivalent, reapply ordinary
    /// specificity. Do not prefer one merely compatible selector result over a
    /// different one: e.g. an instantiated `() -> Int` versus `() -> Any`.
    func mostSpecificCandidateWithEquivalentRefinedLambdaResults(
        candidates: [SymbolID],
        call: CallExpr,
        lambdaArgumentIndex: Int,
        implicitReceiverType: TypeID?,
        candidateArgumentTypes: [SymbolID: [Int: TypeID]],
        resultIsDiscarded: Bool,
        requiresUnconstrainedNullaryGenericLambda: Bool = false,
        ctx: SemaModule
    ) -> SymbolID? {
        let evaluation = evaluateCandidates(
            candidates,
            call: call,
            expectedType: nil,
            implicitReceiverType: implicitReceiverType,
            candidateArgumentTypes: candidateArgumentTypes,
            ignoredLambdaReturnTypeArgumentIndices: [],
            resultIsDiscarded: resultIsDiscarded,
            ctx: ctx
        )
        let viable = evaluation.viable
        if requiresUnconstrainedNullaryGenericLambda,
           !viable.allSatisfy({ candidate in
               hasUnconstrainedNullaryGenericLambda(
                   candidate, at: lambdaArgumentIndex, types: ctx.types, symbols: ctx.symbols
               )
           }) {
            return nil
        }
        let selectorResults = viable.compactMap { candidate -> TypeID? in
            // Instantiated parameter types are stored in call-argument order.
            // The declaration mapping still establishes that this is a value argument.
            guard candidate.parameterMapping[lambdaArgumentIndex] != nil,
                  candidate.instantiatedParameterTypes.indices.contains(lambdaArgumentIndex),
                  case let .functionType(selector) = ctx.types.kind(
                      of: candidate.instantiatedParameterTypes[lambdaArgumentIndex]
                  )
            else { return nil }
            return selector.returnType
        }
        guard selectorResults.count == candidates.count,
              let resultType = selectorResults.first,
              selectorResults.dropFirst().allSatisfy({ $0 == resultType })
        else { return nil }
        return selectResult(
            from: evaluation,
            call: call,
            typeSystem: ctx.types,
            preserveMemberExtensionAmbiguity: false,
            preferInferredArguments: true
        ).chosenCallee
    }

    private func hasUnconstrainedNullaryGenericLambda(
        _ candidate: ViableCandidate,
        at lambdaArgumentIndex: Int,
        types: TypeSystem,
        symbols: SymbolTable
    ) -> Bool {
        let signature = candidate.signature
        guard signature.receiverType == nil, signature.contextParameterTypes.isEmpty,
              signature.typeParameterSymbols.count == 1, signature.classTypeParameterCount == 0,
              let typeParameter = signature.typeParameterSymbols.first,
              let parameterIndex = candidate.parameterMapping[lambdaArgumentIndex],
              signature.parameterTypes.indices.contains(parameterIndex),
              !candidate.usesVararg,
              case let .functionType(lambda) = types.kind(of: signature.parameterTypes[parameterIndex]),
              lambda.receiver == nil, lambda.contextReceivers.isEmpty, lambda.params.isEmpty,
              lambda.nullability == .nonNull, !lambda.isSuspend, !lambda.isCallableReference,
              lambda.throws.isEmpty,
              case let .typeParam(result) = types.kind(of: lambda.returnType),
              result.symbol == typeParameter, result.capture == nil, result.nullability == .nonNull
        else { return false }
        let bounds = signature.typeParameterUpperBoundsList.flatMap { $0 }
            + symbols.typeParameterUpperBounds(for: typeParameter)
        return bounds.allSatisfy { $0 == types.makeNullable(types.anyType) }
            && !signature.parameterTypes.enumerated().contains { index, type in
                index != parameterIndex && types.typeContainsTypeParam(type, symbol: typeParameter)
            }
    }

    /// Derives a partial type-variable substitution for `signature`'s type
    /// parameters from known argument types and explicitly typed lambda inputs.
    /// Used to seed a lambda argument's expected type before the lambda literal
    /// itself is type-checked (see `lambdaLiteralExpectedType` in
    /// `CallTypeChecker+LambdaReturnTypeOverload.swift`).
    /// A missing key in the result means that type parameter could not be
    /// constrained from the known arguments — callers must treat it as
    /// "unconstrained", not as an error.
    func probeArgumentTypeSubstitution(
        signature: FunctionSignature,
        typeVarBySymbol: [SymbolID: TypeVarID],
        knownArgumentTypes: [Int: TypeID],
        knownLambdaInputAnnotations: [Int: [TypeID?]] = [:],
        typeSystem: TypeSystem,
        blameRange: SourceRange? = nil,
        implicitReceiverType: TypeID? = nil
    ) -> [TypeVarID: TypeID] {
        guard !typeVarBySymbol.isEmpty else {
            return [:]
        }
        var constraints: [VariableConstraint] = []
        var lambdaInputTypeVariables: Set<TypeVarID> = []
        for (index, argType) in knownArgumentTypes {
            guard index >= 0, index < signature.parameterTypes.count else { continue }
            constraints.append(contentsOf: decomposeSubtypeConstraint(
                subtype: argType,
                supertype: signature.parameterTypes[index],
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: typeSystem,
                blameRange: blameRange
            ))
        }
        for (parameterIndex, annotations) in knownLambdaInputAnnotations {
            guard signature.parameterTypes.indices.contains(parameterIndex),
                  case let .functionType(functionType) = typeSystem.kind(
                      of: signature.parameterTypes[parameterIndex]
                  ),
                  functionType.params.count == annotations.count
            else { continue }
            for (expectedInput, annotation) in zip(functionType.params, annotations) {
                guard let annotation else { continue }
                for (symbol, variable) in typeVarBySymbol where typeSystem.typeContainsTypeParam(
                    expectedInput, symbol: symbol
                ) {
                    lambdaInputTypeVariables.insert(variable)
                }
                constraints.append(contentsOf: decomposeSubtypeConstraint(
                    subtype: expectedInput,
                    supertype: annotation,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: typeSystem,
                    blameRange: blameRange
                ))
            }
        }
        if let implicitReceiverType, let receiverType = signature.receiverType {
            constraints.append(contentsOf: decomposeSubtypeConstraint(
                subtype: implicitReceiverType,
                supertype: receiverType,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: typeSystem,
                blameRange: blameRange
            ))
        }
        guard !constraints.isEmpty else { return [:] }
        guard !usedTypeVariables(from: constraints).isEmpty else { return [:] }

        // A known argument can determine a type parameter indirectly through
        // another parameter's dependent upper bound. For example, a destination
        // argument can infer `M` in `M : MutableMap<in K, S>`, which in turn
        // determines `S` before the operation lambda is type-checked. Expand
        // those bounds while the probe still has concrete argument types; the
        // full call resolver performs the authoritative bound check later.
        var solution = ConstraintSolver().solve(
            vars: usedTypeVariables(from: constraints),
            constraints: constraints,
            typeSystem: typeSystem
        )
        guard solution.isSuccess else { return [:] }
        let symbolTable = typeSystem.symbolTable

        func concreteType(in operand: ConstraintOperand) -> TypeID? {
            guard case let .type(type) = operand,
                  !containsTypeVariable(type, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
            else {
                return nil
            }
            return type
        }
        func variable(in operand: ConstraintOperand) -> TypeVarID? {
            guard case let .variable(variable) = operand else { return nil }
            return variable
        }
        func concreteLowerVariable(left: ConstraintOperand, right: ConstraintOperand) -> TypeVarID? {
            guard concreteType(in: left) != nil else { return nil }
            return variable(in: right)
        }
        func addConcreteLowerEvidence(
            from constraintsToScan: [VariableConstraint],
            to concreteLowerVariables: inout Set<TypeVarID>
        ) {
            for constraint in constraintsToScan {
                switch constraint.kind {
                case .subtype:
                    if let variable = concreteLowerVariable(left: constraint.left, right: constraint.right) {
                        concreteLowerVariables.insert(variable)
                    }
                case .supertype:
                    if let variable = concreteLowerVariable(left: constraint.right, right: constraint.left) {
                        concreteLowerVariables.insert(variable)
                    }
                case .equal:
                    if let variable = concreteLowerVariable(left: constraint.left, right: constraint.right) {
                        concreteLowerVariables.insert(variable)
                    }
                    if let variable = concreteLowerVariable(left: constraint.right, right: constraint.left) {
                        concreteLowerVariables.insert(variable)
                    }
                }
            }
        }
        // Dependent-bound expansion needs positive evidence for the owner type.
        // An upper-only solution is only a bound on the owner, not a type that
        // can safely constrain the variables appearing in its own upper bound.
        var concreteLowerVariables: Set<TypeVarID> = []
        addConcreteLowerEvidence(from: constraints, to: &concreteLowerVariables)

        for _ in 0 ... max(1, signature.typeParameterSymbols.count) {
            var addedDependentConstraint = false
            for (index, typeParamSymbol) in signature.typeParameterSymbols.enumerated() {
                guard let typeVar = typeVarBySymbol[typeParamSymbol],
                      concreteLowerVariables.contains(typeVar),
                      let substitutedType = solution.substitution[typeVar],
                      !containsTypeVariable(substitutedType, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
                else {
                    continue
                }
                let upperBounds = inferenceUpperBounds(in: signature, at: index, symbols: symbolTable)
                for upperBound in upperBounds {
                    // A partial solution is not a fixed assignment. Keep
                    // inference variables in the bound symbolic so the
                    // concrete type can contribute constraints for them; for
                    // example, `R = Int` must not erase `R` from
                    // `M : MutableMap<in K, R>` before `M`'s nullable value
                    // type is considered.
                    let dependentBound = upperBound
                    guard containsTypeVariable(
                        dependentBound,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: typeSystem
                    ) else {
                        continue
                    }
                    let dependentConstraints = decomposeSubtypeConstraint(
                        subtype: substitutedType,
                        supertype: dependentBound,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: typeSystem,
                        blameRange: blameRange
                    )
                    let novelConstraints = dependentConstraints.filter { dependent in
                        !constraints.contains { existing in
                            existing.kind == dependent.kind
                                && existing.left == dependent.left
                                && existing.right == dependent.right
                        }
                    }
                    guard !usedTypeVariables(from: novelConstraints).isEmpty else {
                        continue
                    }
                    constraints.append(contentsOf: novelConstraints)
                    addConcreteLowerEvidence(from: novelConstraints, to: &concreteLowerVariables)
                    addedDependentConstraint = true
                }
            }
            guard addedDependentConstraint else { break }
            solution = ConstraintSolver().solve(
                vars: usedTypeVariables(from: constraints),
                constraints: constraints,
                typeSystem: typeSystem
            )
            guard solution.isSuccess else { return [:] }
        }

        // An upper bound derived from an ordinary argument is not a usable
        // lambda context. For example, Comparator<Any> passed to Comparator<in
        // R> only establishes R <: Any; the trailing selector still has to
        // infer R from its return type. Explicit lambda input annotations are
        // different: their input variables are solved candidate-locally, while
        // unrelated upper-only variables remain unresolved for the lambda pass.
        let lowerBoundedVariables: Set<TypeVarID> = Set(constraints.compactMap { constraint in
            guard case .type = constraint.left,
                  case let .variable(variable) = constraint.right
            else {
                return nil
            }
            return variable
        })
        return solution.substitution.filter {
            // An unbound variable carries no usable evidence. Returning
            // `errorType` would poison the lambda's expected type (e.g.
            // turning `(T) -> Unit` into `(<error>) -> Unit`), which then
            // surfaces as a spurious `<error>` upper bound when the
            // authoritative solve sees the lambda's argument type. Callers
            // already treat a missing key as "unconstrained".
            $0.value != typeSystem.errorType
                && (lowerBoundedVariables.contains($0.key)
                    || lambdaInputTypeVariables.contains($0.key))
        }
    }


    /// Preserve declaration order and supplement signature bounds with
    /// symbol-table bounds from the same binder. Probing and committed
    /// inference must see the same sources, even when an imported signature
    /// did not encode every bound directly.
    private func inferenceUpperBounds(
        in signature: FunctionSignature, at index: Int, symbols: SymbolTable?
    ) -> [TypeID] {
        let declared = index < signature.typeParameterUpperBoundsList.count
            ? signature.typeParameterUpperBoundsList[index] : []
        let stored = symbols?.typeParameterUpperBounds(for: signature.typeParameterSymbols[index]) ?? []
        return declared + stored.filter { !declared.contains($0) }
    }

    public func resolveCall(
        candidates: [SymbolID],
        call: CallExpr,
        expectedType: TypeID?,
        implicitReceiverType: TypeID? = nil,
        candidateArgumentTypes: [SymbolID: [Int: TypeID]] = [:],
        preserveMemberExtensionAmbiguity: Bool = false,
        preferInferredArguments: Bool = true,
        resultIsDiscarded: Bool = false,
        ctx: SemaModule
    ) -> ResolvedCall {
        ctx.types.attribution?.increment(.resolveCallAttempts)
        return withAttributionTiming(.resolveCall, attribution: ctx.types.attribution) {
            resolveCallWithCache(
                candidates: candidates, call: call, expectedType: expectedType,
                implicitReceiverType: implicitReceiverType, candidateArgumentTypes: candidateArgumentTypes,
                preserveMemberExtensionAmbiguity: preserveMemberExtensionAmbiguity,
                preferInferredArguments: preferInferredArguments,
                resultIsDiscarded: resultIsDiscarded, ctx: ctx
            )
        }
    }

    private func resolveCallWithCache(
        candidates: [SymbolID],
        call: CallExpr,
        expectedType: TypeID?,
        implicitReceiverType: TypeID? = nil,
        candidateArgumentTypes: [SymbolID: [Int: TypeID]] = [:],
        preserveMemberExtensionAmbiguity: Bool,
        preferInferredArguments: Bool,
        resultIsDiscarded: Bool = false,
        ctx: SemaModule
    ) -> ResolvedCall {
        // --- cache lookup ---
        // Per-candidate overrides, extension ambiguity rules, and discarded-result
        // inference bypass the shared cache because they are call-site specific.
        guard preferInferredArguments,
              !preserveMemberExtensionAmbiguity,
              !resultIsDiscarded,
              candidateArgumentTypes.isEmpty,
              call.typeAliasConstructor == nil,
              // Bound singleton dispatch can choose a different inherited
              // default owner than the explicit receiver used by the key.
              call.boundObjectDispatchReceiverCandidates.isEmpty,
              // Nested resolution must contribute its reads to the outer memo
              // instead of starting an independent recording or skipping reads.
              !ctx.symbols.isRecordingOverloadReads,
              ctx.types.symbolTable == nil || ctx.types.symbolTable === ctx.symbols,
              let cache = cacheContext
        else {
            return resolveCallUncached(
                candidates: candidates,
                call: call,
                expectedType: expectedType,
                implicitReceiverType: implicitReceiverType,
                candidateArgumentTypes: candidateArgumentTypes,
                preserveMemberExtensionAmbiguity: preserveMemberExtensionAmbiguity,
                preferInferredArguments: preferInferredArguments,
                resultIsDiscarded: resultIsDiscarded,
                ctx: ctx
            )
        }
        cache.prepareCallResolution(in: ctx)
        // Start before key construction: obtaining lazy signatures/default
        // owners can itself allocate captures. Never replay a call that
        // allocated a fresh identity, even if the final result erased it.
        let captureCount = ctx.types.captureAllocationCount
        let materializationCount = ctx.symbols.overloadMaterializationCount
        let defaultArgumentOwners = Dictionary(uniqueKeysWithValues: Set(candidates).compactMap { candidate in
            let inheritedOwner = implicitReceiverType.flatMap {
                ctx.symbols.inheritedDefaultsOwner(for: candidate, receiver: ctx.types.makeNonNullable($0))
            }
            let owner = inheritedOwner ?? ctx.symbols.expectActualDefaultArgumentOwner(for: candidate)
            return owner.map { (candidate, $0) }
        })
        let key = SemaCacheContext.makeCallResolutionKey(
            candidates: candidates,
            call: call,
            expectedType: expectedType,
            implicitReceiverType: implicitReceiverType,
            ctx: ctx,
            defaultArgumentOwners: defaultArgumentOwners
        )
        if captureCount == ctx.types.captureAllocationCount,
           materializationCount == ctx.symbols.overloadMaterializationCount,
           let cached = cache.cachedCallResolution(for: key, ctx: ctx),
           captureCount == ctx.types.captureAllocationCount,
           materializationCount == ctx.symbols.overloadMaterializationCount
        {
            cache.recordCallResolutionHit()
            ctx.types.attribution?.increment(.overloadMemoHits)
            return cached
        }
        cache.recordCallResolutionMiss()
        ctx.types.attribution?.increment(.overloadMemoMisses)
        let (result, reads) = ctx.symbols.collectOverloadReads {
            resolveCallUncached(
                candidates: candidates,
                call: call,
                expectedType: expectedType,
                implicitReceiverType: implicitReceiverType,
                candidateArgumentTypes: [:],
                preserveMemberExtensionAmbiguity: preserveMemberExtensionAmbiguity,
                preferInferredArguments: preferInferredArguments,
                resultIsDiscarded: false,
                ctx: ctx
            )
        }
        if captureCount == ctx.types.captureAllocationCount,
           materializationCount == ctx.symbols.overloadMaterializationCount,
           key.nominalDirectSupertypesVersion == ctx.types.nominalDirectSupertypesVersion,
           key.nominalLinkVersion == ctx.symbols.nominalLinkMutationVersion,
           key.nominalGenericMetadataVersion == ctx.types.nominalGenericMetadataVersion,
           key.symbolGenericMetadataVersion == ctx.symbols.genericMetadataMutationVersion,
           key.bindingDependencyVersions == ctx.symbols.overloadBindingVersions(for: key.bindingDependencySymbols)
        {
            cache.cacheCallResolution(result, for: key, reads: reads, ctx: ctx)
        }
        return result
    }

    private func resolveCallUncached(
        candidates: [SymbolID],
        call: CallExpr,
        expectedType: TypeID?,
        implicitReceiverType: TypeID?,
        candidateArgumentTypes: [SymbolID: [Int: TypeID]],
        preserveMemberExtensionAmbiguity: Bool,
        preferInferredArguments: Bool,
        resultIsDiscarded: Bool,
        ctx: SemaModule
    ) -> ResolvedCall {
        func attempt(_ call: CallExpr) -> ResolvedCall {
            let evaluation = evaluateCandidates(
                candidates,
                call: call,
                expectedType: expectedType,
                implicitReceiverType: implicitReceiverType,
                candidateArgumentTypes: candidateArgumentTypes,
                ignoredLambdaReturnTypeArgumentIndices: [],
                resultIsDiscarded: resultIsDiscarded,
                ctx: ctx
            )
            return selectResult(
                from: evaluation,
                call: call,
                typeSystem: ctx.types,
                preserveMemberExtensionAmbiguity: preserveMemberExtensionAmbiguity,
                preferInferredArguments: preferInferredArguments
            )
        }
        let resolved = attempt(call)
        guard resolved.diagnostic?.code == "KSWIFTK-SEMA-0003" else {
            return resolved
        }

        // Error types are subtypes of every type, so unrelated overloads can
        // remain ambiguous even though the argument already has a root error.
        // Retry with Any? to allow a broad recovery overload (such as
        // println(Any?)) to win; keep the original result if the retry fails.
        let errorArgumentTypes = Dictionary(uniqueKeysWithValues: call.args.enumerated().compactMap { index, argument in
            argument.type == ctx.types.errorType ? (index, ctx.types.nullableAnyType) : nil
        })
        guard !errorArgumentTypes.isEmpty else {
            return resolved
        }
        let recoveredCall = call.replacingArgumentTypes(errorArgumentTypes)
        let recovered = attempt(recoveredCall)
        return recovered.diagnostic == nil ? recovered : resolved
    }

    private func evaluateCandidates(
        _ candidates: [SymbolID],
        call: CallExpr,
        expectedType: TypeID?,
        implicitReceiverType: TypeID?,
        candidateArgumentTypes: [SymbolID: [Int: TypeID]],
        ignoredLambdaReturnTypeArgumentIndices: Set<Int>,
        resultIsDiscarded: Bool,
        ctx: SemaModule
    ) -> CandidateEvaluationBatch {
        ctx.types.attribution?.increment(.candidatesEvaluated, by: candidates.count)
        let solver = ConstraintSolver()
        var viable: [ViableCandidate] = []
        var failures: [Diagnostic] = []
        for candidate in candidates {
            let candidateCall = call.replacingArgumentTypes(candidateArgumentTypes[candidate] ?? [:])
            let evaluation = evaluateCandidate(
                candidate,
                call: candidateCall,
                expectedType: expectedType,
                implicitReceiverType: implicitReceiverType,
                ignoredLambdaReturnTypeArgumentIndices: ignoredLambdaReturnTypeArgumentIndices,
                resultIsDiscarded: resultIsDiscarded,
                solver: solver,
                ctx: ctx
            )
            switch evaluation {
            case let .viable(value):
                viable.append(value)
            case let .constraintFailure(diagnostic):
                // kotlinc names an argument mismatch ARGUMENT_TYPE_MISMATCH,
                // including when several candidates were evaluated, but
                // reports NONE_APPLICABLE for operator-syntax calls whose
                // overload set has several inapplicable candidates (`1 + x`
                // listing every `Int.plus` overload). Keep the generic
                // no-viable-overload diagnostic for that case so the upstream
                // name does not suppress it.
                if diagnostic.code == "KSWIFTK-SEMA-0473",
                   candidates.count > 1,
                   call.isOperatorCall
                {
                    continue
                }
                failures.append(diagnostic)
            case .rejected:
                continue
            }
        }
        ctx.types.attribution?.increment(.viableCandidates, by: viable.count)
        return CandidateEvaluationBatch(viable: viable, failures: failures)
    }

    private func evaluateCandidate(
        _ candidate: SymbolID,
        call: CallExpr,
        expectedType: TypeID?,
        implicitReceiverType: TypeID?,
        ignoredLambdaReturnTypeArgumentIndices: Set<Int>,
        resultIsDiscarded: Bool,
        solver: ConstraintSolver,
        ctx: SemaModule
    ) -> CandidateEvaluation {
        guard let symbol = ctx.symbols.symbol(candidate),
              symbol.kind == .function || symbol.kind == .constructor,
              let originalSignature = ctx.symbols.functionSignature(for: candidate)
        else {
            return .rejected
        }

        let aliasConstructor = symbol.kind == .constructor ? call.typeAliasConstructor : nil
        let signature: FunctionSignature
        if let aliasConstructor {
            guard let specialized = typeAliasConstructorSignature(aliasConstructor, original: originalSignature, sema: ctx)
            else { return .rejected }
            signature = specialized
        } else {
            signature = originalSignature
        }

        // An imported object member is already bound to its singleton dispatch
        // receiver, including direct and aliased imports. Derive this per
        // candidate so imports from different objects share an overload set.
        // Member extensions still require their separate extension receiver.
        let candidateImplicitReceiverType: TypeID?
        if call.boundObjectDispatchReceiverCandidates.contains(candidate),
           ctx.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
           let owner = ctx.symbols.parentSymbol(for: candidate),
           let importedReceiver = call.dispatchReceiverTypes.first(where: { receiver in
               guard case let .classType(receiverClass) = ctx.types.kind(of: ctx.types.makeNonNullable(receiver))
               else { return false }
               return ctx.types.isNominalSubtypeSymbol(receiverClass.classSymbol, of: owner)
           }) {
            // Use the imported singleton type, rather than the declaring
            // supertype's receiver, so generic supertype arguments are applied
            // to inherited members during overload resolution.
            candidateImplicitReceiverType = importedReceiver
        } else if call.boundObjectDispatchReceiverCandidates.contains(candidate),
                  ctx.symbols.memberExtensionOwnerSymbol(for: candidate) == nil,
                  let owner = ctx.symbols.parentSymbol(for: candidate),
                  ctx.symbols.symbol(owner)?.kind == .object,
                  let receiverType = signature.receiverType,
                  case let .classType(receiverClass) = ctx.types.kind(of: receiverType),
                  receiverClass.classSymbol == owner {
            candidateImplicitReceiverType = receiverType
        } else {
            candidateImplicitReceiverType = implicitReceiverType
        }

        let javaMapArgument = javaCollectionsMapArgument(symbol: symbol, signature: signature, call: call, ctx: ctx)
        guard javaMapArgument.compatible else { return .rejected }
        let call = javaMapArgument.replacement.map { call.replacingArgumentTypes([0: $0]) }
            ?? javaCheckedListCall(call, symbol: symbol, signature: signature, ctx: ctx)

        let typeVarBySymbol = ctx.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        // Flexible argument occurrences are distinct from their inference
        // variables. Only a binding already fixed by the caller may
        // instantiate T! before collecting argument constraints.
        let flexibleArgumentVariables: Set<TypeVarID> = if typeVarBySymbol.isEmpty {
            []
        } else {
            Set(signature.parameterTypes.compactMap { type -> TypeVarID? in
                guard case let .typeParam(parameter) = ctx.types.kind(of: type),
                      parameter.capture == nil, parameter.nullability == .platformType
                else { return nil }
                return typeVarBySymbol[parameter.symbol]
            })
        }
        var fixedFlexibleArguments: [TypeVarID: TypeID] = [:]
        func isFixedFlexibleArgument(_ type: TypeID) -> Bool {
            guard type != ctx.types.errorType else { return false }
            if !ctx.types.typeContainsAnyTypeParamIncludingCaptured(type) { return true }
            // A direct, declared caller parameter outside this candidate's
            // inference map is a rigid type. Preserve that parameter's identity
            // when instantiating its flexible occurrence; never substitute a
            // capture, synthetic inference variable or composite generic type.
            guard case let .typeParam(parameter) = ctx.types.kind(of: type),
                  parameter.capture == nil, parameter.nullability != .platformType,
                  typeVarBySymbol[parameter.symbol] == nil,
                  let declaration = ctx.symbols.symbol(parameter.symbol),
                  declaration.kind == .typeParameter, declaration.declSite != nil,
                  !declaration.flags.contains(.synthetic)
            else { return false }
            return true
        }

        // Apply explicit type argument constraints if provided.
        // For constructors, explicit type args map to the class type params
        // (e.g. ArrayDeque<Int>() — <Int> binds the class's E parameter).
        // For regular functions, only compare against the function's own type
        // params (skip leading class type params inferred from the receiver).
        let funcOwnTypeParamCount = signature.typeParameterSymbols.count - signature.classTypeParameterCount
        let isConstructor = symbol.kind == .constructor
        let constructorCapturedTypeParameterCount: Int = if isConstructor, aliasConstructor == nil,
                                                              let owner = ctx.symbols.parentSymbol(for: candidate) {
            ctx.types.enclosingTypeParameterSymbols(for: owner).count
        } else {
            0
        }
        let constructorOwnTypeParameterCount = max(
            0,
            signature.classTypeParameterCount - constructorCapturedTypeParameterCount
        )
        if !call.explicitTypeArgs.isEmpty {
            let expectedTypeArgCount = isConstructor
                ? (aliasConstructor?.typeParameterSymbols.count ?? constructorOwnTypeParameterCount)
                : funcOwnTypeParamCount
            guard call.explicitTypeArgs.count == expectedTypeArgCount else {
                return .rejected
            }
        }

        // Constructors synthesize their own receiver at the call site, so skip
        // the receiver constraint check that would reject them when there is no
        // implicit receiver in scope (e.g. `Dog()` called from a free function).
        var constraints: [VariableConstraint]
        var capturedOwnerTypeArguments: [TypeVarID: TypeID] = [:]
        if isConstructor {
            constraints = []
            let capturedOwnerArguments: [TypeArg]? = {
                guard constructorCapturedTypeParameterCount > 0,
                      aliasConstructor == nil,
                      let owner = ctx.symbols.parentSymbol(for: candidate)
                else { return nil }
                if let enclosingOwner = ctx.symbols.parentSymbol(for: owner),
                   let outerReceiverType = implicitReceiverType,
                   let receiverClassType = resolveClassType(outerReceiverType, sema: ctx),
                   let arguments = ctx.types.liftedNominalSupertypeArgs(
                       from: receiverClassType,
                       to: enclosingOwner
                   )
                {
                    return arguments
                }
                guard let expectedType,
                      let expectedClassType = resolveClassType(expectedType, sema: ctx),
                      let arguments = ctx.types.liftedNominalSupertypeArgs(
                          from: expectedClassType,
                          to: owner
                      )
                else {
                    return nil
                }
                return arguments
            }()
            if constructorCapturedTypeParameterCount > 0,
               aliasConstructor == nil,
               let owner = ctx.symbols.parentSymbol(for: candidate),
               let ownerArguments = capturedOwnerArguments
            {
                let enclosingTypeParameterSymbols = ctx.types.enclosingTypeParameterSymbols(for: owner)
                let variables = ctx.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
                for (index, typeParameter) in enclosingTypeParameterSymbols.enumerated()
                where index < constructorCapturedTypeParameterCount && index < ownerArguments.count {
                    guard let variable = variables[typeParameter] else { continue }
                    let argumentType: TypeID
                    switch ownerArguments[index] {
                    case let .invariant(type):
                        argumentType = type
                    case let .out(type):
                        argumentType = ctx.types.makeCapturedType(
                            parameter: typeParameter,
                            lower: ctx.types.nothingType,
                            upper: type,
                            writeForbidden: true
                        )
                    case let .in(type):
                        let bounds = ctx.types.declaredUpperBounds(for: typeParameter)
                        argumentType = ctx.types.makeCapturedType(
                            parameter: typeParameter,
                            lower: type,
                            upper: bounds.isEmpty ? ctx.types.nullableAnyType : ctx.types.glb(bounds)
                        )
                    case .star:
                        let bounds = ctx.types.declaredUpperBounds(for: typeParameter)
                        argumentType = ctx.types.makeCapturedType(
                            parameter: typeParameter,
                            lower: ctx.types.nothingType,
                            upper: bounds.isEmpty ? ctx.types.nullableAnyType : ctx.types.glb(bounds),
                            writeForbidden: true
                        )
                    }
                    capturedOwnerTypeArguments[variable] = argumentType
                    constraints.append(VariableConstraint(
                        kind: .equal,
                        left: .variable(variable),
                        right: .type(argumentType),
                        blameRange: call.range
                    ))
                }
            }

            // A constructor's own class parameters share symbols with the
            // class's lexical type parameters. Inside the class body an
            // argument type `T` or an expected type `P<T>` names the rigid
            // declaration parameter, but the constraint solver maps it to the
            // fresh constructor variable: a `key: T` argument constrains a
            // parameter's declared `Any?` into an unrelated `V <: Any?`
            // bound, and an expected `P<T>` collapses to a `V <: V`
            // tautology (KUU-3796). Bind the variables directly from the
            // expected type's owner arguments, projected by the owner's
            // declared variance — the same relation the substituted
            // constructor return type `P<V>` must satisfy.
            if aliasConstructor == nil,
               constructorOwnTypeParameterCount > 0,
               call.explicitTypeArgs.isEmpty,
               let expectedType,
               let owner = ctx.symbols.parentSymbol(for: candidate),
               let expectedClassType = resolveClassType(expectedType, sema: ctx),
               let ownerArguments = ctx.types.liftedNominalSupertypeArgs(
                   from: expectedClassType,
                   to: owner
               )
            {
                let ownerVariances = ctx.types.allTypeParameterVariances(for: owner)
                for (index, symbol) in signature.typeParameterSymbols
                    .prefix(signature.classTypeParameterCount).enumerated()
                where index >= constructorCapturedTypeParameterCount
                    && index < ownerArguments.count
                {
                    guard let variable = typeVarBySymbol[symbol] else { continue }
                    let variance = ownerVariances.indices.contains(index)
                        ? ownerVariances[index]
                        : .invariant
                    switch applyDeclarationVariance(
                        ownerArguments[index],
                        declarationVariance: variance
                    ) {
                    case let .invariant(argument):
                        constraints.append(VariableConstraint(
                            kind: .equal,
                            left: .variable(variable),
                            right: .type(argument),
                            blameRange: call.range
                        ))
                    case let .out(argument):
                        constraints.append(VariableConstraint(
                            kind: .subtype,
                            left: .variable(variable),
                            right: .type(argument),
                            blameRange: call.range
                        ))
                    case let .in(argument):
                        constraints.append(VariableConstraint(
                            kind: .subtype,
                            left: .type(argument),
                            right: .variable(variable),
                            blameRange: call.range
                        ))
                    case .star:
                        continue
                    }
                }
            }
        } else {
            let constraintReceiver: TypeID?
            let nullableReceiverRequirements: [VariableConstraint]
            if let actualReceiver = candidateImplicitReceiverType,
               let declaredReceiver = signature.receiverType,
               !isNominalMemberFunction(candidate, typeSystem: ctx.types)
                   || ctx.symbols.memberExtensionOwnerSymbol(for: candidate) != nil
            {
                constraintReceiver = captureInvariantExtensionReceiver(
                    actualReceiver,
                    declaredReceiver: declaredReceiver,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: ctx.types
                )
                nullableReceiverRequirements = nullableInvariantExtensionReceiverRequirements(
                    constraintReceiver ?? actualReceiver,
                    declaredReceiver: declaredReceiver,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: ctx.types,
                    blameRange: call.range
                )
            } else {
                constraintReceiver = candidateImplicitReceiverType
                nullableReceiverRequirements = []
            }
            guard let receiverConstraints = buildReceiverConstraints(
                signature: signature,
                implicitReceiverType: constraintReceiver,
                explicitTypeArgs: call.explicitTypeArgs,
                typeVarBySymbol: typeVarBySymbol,
                range: call.range,
                typeSystem: ctx.types
            ) else {
                return .rejected
            }
            constraints = receiverConstraints + nullableReceiverRequirements
        }

        // An alias may use type parameters from the enclosing class even though
        // an inner-class type stores only its own arguments. A member-style call
        // supplies the enclosing instance separately, so use it to infer the
        // alias parameters for those outer slots.
        if isConstructor,
           let aliasConstructor,
           let outerReceiverType = aliasConstructor.innerOuterReceiverType,
           case let .classType(aliasTarget) = ctx.types.kind(of: aliasConstructor.expandedType),
           ctx.symbols.symbol(aliasTarget.classSymbol)?.flags.contains(.innerClass) == true,
           let outerOwner = ctx.symbols.parentSymbol(for: aliasTarget.classSymbol)
        {
            let outerParameterCount = ctx.types.nominalTypeParameterSymbols(for: outerOwner).count
            if outerParameterCount > 0,
               case let .classType(receiverClass) = ctx.types.kind(of: ctx.types.makeNonNullable(outerReceiverType)),
               let receiverOuterArgs = ctx.types.liftedNominalSupertypeArgs(
                   from: receiverClass.classSymbol,
                   childArgs: receiverClass.args,
                   to: outerOwner
               ),
               receiverOuterArgs.count >= outerParameterCount
            {
                for (index, aliasParameter) in aliasConstructor.outerTypeParameterSymbols
                    .prefix(outerParameterCount).enumerated()
                {
                    guard let aliasVariable = typeVarBySymbol[aliasParameter] else { continue }
                    let receiverArgument: TypeID
                    switch receiverOuterArgs[index] {
                    case let .invariant(type), let .out(type), let .in(type): receiverArgument = type
                    case .star: continue
                    }
                    constraints.append(VariableConstraint(
                        kind: .equal,
                        left: .variable(aliasVariable),
                        right: .type(receiverArgument),
                        blameRange: call.range
                    ))
                }
            }
        }

        // Member extensions infer class parameters from their dispatch receiver;
        // the extension receiver still constrains the declared receiver type.
        let memberExtensionOwner = ctx.symbols.memberExtensionOwnerSymbol(for: candidate)
        let unapproximatedClassReceiverType: TypeID? = if let owner = memberExtensionOwner {
            call.dispatchReceiverTypes.first { receiver in
                guard case let .classType(receiverClass) = ctx.types.kind(
                    of: ctx.types.makeNonNullable(receiver)
                ) else { return false }
                return ctx.types.isNominalSubtypeSymbol(receiverClass.classSymbol, of: owner)
            }
        } else {
            candidateImplicitReceiverType
        }
        let classReceiverType = unapproximatedClassReceiverType.map { ctx.types.capturedReadableUpperBound(of: $0) }

        func nominalReceiverClassType(in type: TypeID, for owner: SymbolID) -> ClassType? {
            func matchingClassType(_ type: TypeID) -> ClassType? {
                guard case let .classType(classType) = ctx.types.kind(
                    of: ctx.types.makeNonNullable(type)
                ),
                    ctx.types.isNominalSubtypeSymbol(classType.classSymbol, of: owner)
                else {
                    return nil
                }
                return classType
            }

            switch ctx.types.kind(of: ctx.types.makeNonNullable(type)) {
            case let .intersection(parts):
                for part in parts {
                    if let classType = matchingClassType(part) {
                        return classType
                    }
                }
                return nil
            default:
                return matchingClassType(type)
            }
        }

        var starProjectedReceiverParameters: Set<SymbolID> = []
        let receiverOwner = memberExtensionOwner ?? ctx.symbols.parentSymbol(for: candidate)
        let matchingReceiverClassType: ClassType? = if let classReceiverType, let receiverOwner {
            if let nominal = nominalReceiverClassType(in: classReceiverType, for: receiverOwner) {
                nominal
            } else if memberExtensionOwner == nil,
                      let anchor = call.primitiveDispatchReceiverAnchor,
                      case .primitive = ctx.types.kind(of: ctx.types.makeNonNullable(classReceiverType)),
                      ctx.types.isNominalSubtypeSymbol(anchor, of: receiverOwner)
            {
                // Ordinary primitive member lookup already uses this exact
                // nominal anchor. Project its declared inherited arguments
                // before pinning the receiver-owned type parameters.
                ClassType(classSymbol: anchor, args: [], nullability: .nonNull)
            } else {
                nil
            }
        } else {
            nil
        }
        // A nominal member's leading type parameters belong to the declaring
        // class/interface. Constrain them from the dispatch receiver, not an
        // unrelated extension receiver. Otherwise an inherited
        // member such as OpenEndRange<T>.contains(T) can incorrectly infer T
        // from a Byte/Long argument instead of Int from IntRange, making an
        // inapplicable member steal the call from an exact user extension.
        if !isConstructor,
           signature.classTypeParameterCount > 0,
           let classReceiverType,
           (isNominalMemberFunction(candidate, typeSystem: ctx.types) || memberExtensionOwner != nil),
           let owner = receiverOwner,
           memberExtensionOwner != nil || signature.receiverType == nil || matchingReceiverClassType != nil
        {
            let ownerArguments: [TypeArg] = signature.typeParameterSymbols
                .prefix(signature.classTypeParameterCount)
                .map { typeParameter in
                    .invariant(ctx.types.make(.typeParam(TypeParamType(
                        symbol: typeParameter,
                        nullability: .nonNull
                    ))))
                }
            let enclosingOwnerTypeParameterCount = ctx.types.enclosingTypeParameterSymbols(for: owner).count
            let ownerType = ctx.types.make(.classType(ClassType(
                classSymbol: owner,
                args: Array(ownerArguments.dropFirst(enclosingOwnerTypeParameterCount)),
                enclosingTypeArgs: Array(ownerArguments.prefix(enclosingOwnerTypeParameterCount)),
                nullability: .nonNull
            )))
            let receiverOwnerType: TypeID = {
                guard let receiverClassType = matchingReceiverClassType,
                      let liftedArguments = ctx.types.liftedNominalSupertypeArgs(
                          from: receiverClassType,
                          to: owner
                      )
                else {
                    return classReceiverType
                }
                let receiverArguments: [TypeArg]
                if let anchor = call.primitiveDispatchReceiverAnchor,
                   receiverClassType.classSymbol == anchor,
                   case .primitive = ctx.types.kind(of: ctx.types.makeNonNullable(classReceiverType))
                {
                    // The nominal graph names the primitive's own class in
                    // inherited signatures. Its value type is the canonical
                    // primitive TypeID, not that nominal wrapper.
                    receiverArguments = liftedArguments.map { argument in
                        argument.mapTypes { type in
                            guard case let .classType(nominal) = ctx.types.kind(of: type),
                                  nominal.classSymbol == anchor, nominal.args.isEmpty
                            else { return type }
                            return ctx.types.withNullability(nominal.nullability, for: ctx.types.makeNonNullable(classReceiverType))
                        }
                    }
                } else {
                    receiverArguments = liftedArguments
                }
                return ctx.types.make(.classType(ClassType(
                    classSymbol: owner,
                    args: Array(receiverArguments.dropFirst(enclosingOwnerTypeParameterCount)),
                    enclosingTypeArgs: Array(receiverArguments.prefix(enclosingOwnerTypeParameterCount)),
                    nullability: .nonNull
                )))
            }()
            if case let .classType(receiverOwner) = ctx.types.kind(of: receiverOwnerType) {
                let receiverOwnerArguments = ctx.types.allTypeArguments(for: receiverOwner)
                let methodBounds = Array(signature.typeParameterUpperBoundsList
                    .dropFirst(signature.classTypeParameterCount).joined())
                    + signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount).flatMap {
                        ctx.symbols.typeParameterUpperBounds(for: $0)
                    }
                for (parameter, argument) in zip(
                    signature.typeParameterSymbols.prefix(signature.classTypeParameterCount), receiverOwnerArguments
                ) {
                    if case .star = argument,
                       !signature.parameterTypes.contains(where: {
                           ctx.types.typeContainsTypeParam($0, symbol: parameter)
                       }),
                       !methodBounds.contains(where: {
                           ctx.types.typeContainsTypeParam($0, symbol: parameter)
                       })
                    {
                        starProjectedReceiverParameters.insert(parameter)
                    }
                }
            }
            constraints.append(contentsOf: decomposeSubtypeConstraint(
                subtype: receiverOwnerType,
                supertype: ownerType,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: ctx.types,
                blameRange: call.range
            ))
            // A nominal member's class type arguments are fixed by its
            // receiver. For covariant classes such as List<E>, the ordinary
            // subtype constraint only makes the receiver's E a lower bound;
            // an incompatible method argument could then widen E to Any. Keep
            // the receiver's concrete projection bound exact so method inputs
            // are checked against the instantiated member signature.
            if signature.receiverType != nil || isNominalMemberFunction(candidate, typeSystem: ctx.types),
               case let .classType(receiverOwner) = ctx.types.kind(of: receiverOwnerType),
               receiverOwner.classSymbol == owner
            {
                let receiverOwnerArguments = ctx.types.allTypeArguments(for: receiverOwner)
                // Do not confuse the readable approximation of a projection
                // (or a captured receiver) with an exact invariant binding.
                let rawOwnerArguments: [TypeArg] = if !flexibleArgumentVariables.isEmpty,
                    let unapproximatedClassReceiverType,
                    case let .classType(rawOwner) = ctx.types.kind(
                        of: ctx.types.makeNonNullable(unapproximatedClassReceiverType)
                    ),
                    rawOwner.classSymbol == owner
                {
                    ctx.types.allTypeArguments(for: rawOwner)
                } else {
                    []
                }
                for (index, pair) in zip(
                    signature.typeParameterSymbols.prefix(signature.classTypeParameterCount),
                    receiverOwnerArguments
                ).enumerated() {
                    let (parameter, argument) = pair
                    guard let variable = typeVarBySymbol[parameter] else { continue }
                    let type: TypeID
                    switch argument {
                    case let .invariant(value), let .out(value), let .in(value): type = value
                    case .star: continue
                    }
                    constraints.append(VariableConstraint(
                        kind: .equal, left: .variable(variable), right: .type(type), blameRange: call.range
                    ))
                    if flexibleArgumentVariables.contains(variable),
                       case .invariant = argument,
                       rawOwnerArguments.indices.contains(index),
                       rawOwnerArguments[index] == argument,
                       isFixedFlexibleArgument(type)
                    {
                        fixedFlexibleArguments[variable] = type
                    }
                }
            }
        }

        let inheritedDefaultArgumentOwner = candidateImplicitReceiverType.flatMap {
            ctx.symbols.inheritedDefaultsOwner(for: candidate, receiver: ctx.types.makeNonNullable($0))
        }
        let defaultArgumentOwner = inheritedDefaultArgumentOwner
            ?? ctx.symbols.expectActualDefaultArgumentOwner(for: candidate)
        let inheritedDefaultValues = defaultArgumentOwner.flatMap {
            ctx.symbols.functionSignature(for: $0)?.valueParameterHasDefaultValues
        }
        let argumentMappings: CallArgumentMappings
        switch buildArgumentMappings(
            signature: signature,
            callArgs: call.args,
            symbols: ctx.symbols,
            typeSystem: ctx.types,
            inheritedDefaultValues: inheritedDefaultValues
        ) {
        case let .success(mappings):
            argumentMappings = mappings
        case let .missingParameterValue(name):
            // kotlinc reports NO_VALUE_FOR_PARAMETER when a required
            // parameter receives no argument (KUU-4168). Annotation
            // constructor calls share this resolution path, so `@A()` gets
            // the same dedicated diagnostic upstream does.
            let parameterName = name
                .flatMap { ctx.interner?.resolve($0) }
                .flatMap { $0.isEmpty ? nil : $0 }
            let message = parameterName.map {
                "No value passed for parameter '\($0)'."
            } ?? "No value passed for parameter."
            return .constraintFailure(Diagnostic(
                severity: .error,
                code: "KSWIFTK-SEMA-0480",
                message: message,
                primaryRange: call.range,
                secondaryRanges: []
            ))
        case .failure:
            return .rejected
        }
        let parameterMapping = argumentMappings.parameterMapping
        let contextParameterArgumentMapping = argumentMappings.contextParameterArgumentMapping

        // Add equality constraints for explicit type arguments.
        // For constructors, explicit type args bind class type params (offset 0).
        // For regular functions, map to function-own type params (after class type params).
        let typeArgOffset = isConstructor
            ? (aliasConstructor == nil ? constructorCapturedTypeParameterCount : 0)
            : signature.classTypeParameterCount
        var explicitTypeSubstitution: [TypeVarID: TypeID] = [:]
        for (index, explicitArg) in call.explicitTypeArgs.enumerated() {
            guard explicitArg != TypeID.invalid else { continue }
            let typeParamSymbol = aliasConstructor?.typeParameterSymbols[index]
                ?? signature.typeParameterSymbols[typeArgOffset + index]
            if let typeVar = typeVarBySymbol[typeParamSymbol] {
                explicitTypeSubstitution[typeVar] = explicitArg
                if flexibleArgumentVariables.contains(typeVar),
                   isFixedFlexibleArgument(explicitArg)
                {
                    fixedFlexibleArguments[typeVar] = explicitArg
                }
                constraints.append(
                    VariableConstraint(
                        kind: .equal,
                        left: .variable(typeVar),
                        right: .type(explicitArg),
                        blameRange: call.range
                    )
                )
            }
        }
        let viewParameter = javaCollectionViewParameter(
            symbol: symbol, signature: signature, call: call, expectedType: expectedType,
            typeVarBySymbol: typeVarBySymbol, ctx: ctx
        )
        // Unsuffixed integer literals can adopt a primitive type already
        // determined by this candidate's concrete inputs. Keep them out of a
        // preliminary solve so their default Int/UInt does not widen T before
        // the literal has a context. The authoritative solve below still
        // checks every input, explicit binding and declared bound.
        var literalTypeSubstitution = explicitTypeSubstitution
        let literalIndices = Set(call.args.indices.filter { index in
            call.args[index].signedIntegerLiteral != nil || call.args[index].unsignedIntegerLiteral != nil
        })
        if !typeVarBySymbol.isEmpty, !literalIndices.isEmpty {
            var nonLiteralConstraints = constraints
            if appendArgumentConstraints(
                to: &nonLiteralConstraints,
                call: call,
                parameterMapping: parameterMapping,
                contextParameterArgumentMapping: contextParameterArgumentMapping,
                signature: signature,
                typeVarBySymbol: typeVarBySymbol,
                explicitTypeSubstitution: explicitTypeSubstitution,
                fixedFlexibleArguments: fixedFlexibleArguments, viewParameter: viewParameter,
                ignoredLambdaReturnTypeArgumentIndices: ignoredLambdaReturnTypeArgumentIndices,
                ignoredIntegerLiteralArgumentIndices: literalIndices,
                sema: ctx
            ), case let .success(partial) = solveConstraints(
                nonLiteralConstraints, solver: solver, typeSystem: ctx.types
            ) {
                let concreteInputVariables = Set(nonLiteralConstraints.compactMap { constraint -> TypeVarID? in
                    if case .type = constraint.left, case let .variable(variable) = constraint.right {
                        return variable
                    }
                    if constraint.kind == .equal, case let .variable(variable) = constraint.left,
                       case .type = constraint.right {
                        return variable
                    }
                    return nil
                })
                for (variable, type) in partial where explicitTypeSubstitution[variable] == nil
                    && concreteInputVariables.contains(variable) {
                    guard case .primitive = ctx.types.kind(of: ctx.types.makeNonNullable(type)) else { continue }
                    literalTypeSubstitution[variable] = type
                }

                // If no concrete input inferred this parameter, an unambiguous
                // integer primitive upper bound can still contextualize a
                // constant literal. The normal solve and bound validation
                // below remain authoritative, including the literal's range.
                var boundSubstitution = partial
                for (variable, type) in explicitTypeSubstitution {
                    boundSubstitution[variable] = type
                }
                for literalIndex in literalIndices {
                    guard let parameterType = declaredParameter(
                        forArgument: literalIndex, in: signature,
                        parameterMapping: parameterMapping,
                        contextParameterArgumentMapping: contextParameterArgumentMapping
                    )?.type else { continue }
                    guard case let .typeParam(parameter) = ctx.types.kind(of: ctx.types.makeNonNullable(
                              parameterType
                          )),
                          let variable = typeVarBySymbol[parameter.symbol],
                          explicitTypeSubstitution[variable] == nil,
                          literalTypeSubstitution[variable] == nil,
                          partial[variable] == nil || partial[variable] == ctx.types.errorType,
                          let typeParameterIndex = signature.typeParameterSymbols.firstIndex(of: parameter.symbol)
                    else { continue }

                    let upperBounds = inferenceUpperBounds(in: signature, at: typeParameterIndex, symbols: ctx.symbols)
                    var firstIntegerBound: TypeID? = nil
                    var hasDistinctIntegerBound = false
                    for upperBound in upperBounds {
                        let substitutedBound = ctx.types.makeNonNullable(ctx.types.substituteTypeParameters(
                            in: upperBound,
                            substitution: boundSubstitution,
                            typeVarBySymbol: typeVarBySymbol
                        ))
                        guard case let .primitive(primitive, _) = ctx.types.kind(of: substitutedBound) else {
                            continue
                        }
                        switch primitive {
                        case .byte, .short, .int, .long, .ubyte, .ushort, .uint, .ulong:
                            if let firstIntegerBound {
                                if firstIntegerBound != substitutedBound {
                                    hasDistinctIntegerBound = true
                                }
                            } else {
                                firstIntegerBound = substitutedBound
                            }
                        default:
                            continue
                        }
                    }
                    if !hasDistinctIntegerBound, let bound = firstIntegerBound {
                        literalTypeSubstitution[variable] = bound
                    }
                }
            }
        }
        guard appendArgumentConstraints(
            to: &constraints,
            call: call,
            parameterMapping: parameterMapping,
            contextParameterArgumentMapping: contextParameterArgumentMapping,
            signature: signature,
            typeVarBySymbol: typeVarBySymbol,
            explicitTypeSubstitution: literalTypeSubstitution,
            fixedFlexibleArguments: fixedFlexibleArguments, viewParameter: viewParameter,
            ignoredLambdaReturnTypeArgumentIndices: ignoredLambdaReturnTypeArgumentIndices,
            sema: ctx
        ) else {
            return .rejected
        }
        var inputConstraints = constraints

        // An annotated Unit callback constrains call variables from
        // above. Include their concrete declaration bounds before solving:
        // `(String) -> Unit` can satisfy `(T : Number) -> Unit` with an
        // intersection, even though choosing String alone violates the bound.
        var callbackInputUpperBounds: [TypeVarID: [TypeID]] = [:]
        if !typeVarBySymbol.isEmpty {
            for (argumentIndex, parameterIndex) in parameterMapping {
                guard case let .functionType(parameter) = ctx.types.kind(of: signature.parameterTypes[parameterIndex]),
                      case let .functionType(argument) = ctx.types.kind(of: call.args[argumentIndex].type),
                      parameter.returnType == ctx.types.unitType || argument.returnType == ctx.types.unitType,
                      parameter.params.count == argument.params.count
                else { continue }
                for (expectedInput, actualInput) in zip(parameter.params, argument.params) {
                    let inputBounds = decomposeSubtypeConstraint(
                        subtype: expectedInput, supertype: actualInput,
                        typeVarBySymbol: typeVarBySymbol, typeSystem: ctx.types, blameRange: call.range
                    )
                    for constraint in inputBounds {
                        guard constraint.kind == .subtype,
                              case let .variable(variable) = constraint.left,
                              case let .type(bound) = constraint.right,
                              !containsTypeVariable(bound, typeVarBySymbol: typeVarBySymbol, typeSystem: ctx.types)
                        else { continue }
                        callbackInputUpperBounds[variable, default: []].append(bound)
                    }
                }
            }
            for (index, symbol) in signature.typeParameterSymbols.enumerated() {
                guard let variable = typeVarBySymbol[symbol],
                      let inputBounds = callbackInputUpperBounds[variable]
                else { continue }
                for bound in inferenceUpperBounds(in: signature, at: index, symbols: ctx.symbols) {
                    guard !containsTypeVariable(bound, typeVarBySymbol: typeVarBySymbol, typeSystem: ctx.types),
                          !inputBounds.contains(where: { ctx.types.isSubtype($0, bound) })
                    else { continue }
                    constraints.append(VariableConstraint(
                        kind: .subtype, left: .variable(variable), right: .type(bound), blameRange: call.range
                    ))
                }
            }
        }

        // Upper bounds can relate two function type parameters (for example
        // `where C : Collection<*>, C : R`). Add those relationships to the
        // inference graph before solving so a receiver lower bound can widen
        // the result type as required by Kotlin's self-type extensions.
        func shouldDeferNullableDependentBoundCheck(_ bound: TypeID, for parameter: SymbolID) -> Bool {
            guard case let .typeParam(boundParameter) = ctx.types.kind(of: bound),
                  boundParameter.nullability != .nonNull,
                  let parameterVariable = typeVarBySymbol[parameter],
                  let boundVariable = typeVarBySymbol[boundParameter.symbol]
            else {
                return false
            }
            return explicitTypeSubstitution[parameterVariable] != nil
                && explicitTypeSubstitution[boundVariable] != nil
        }

        for (index, typeParamSymbol) in signature.typeParameterSymbols.enumerated() {
            guard index < signature.typeParameterUpperBoundsList.count else {
                continue
            }
            let upperBounds = inferenceUpperBounds(in: signature, at: index, symbols: ctx.symbols)
            for upperBound in upperBounds {
                guard case let .typeParam(boundTypeParam) = ctx.types.kind(of: upperBound),
                      let typeParamVariable = typeVarBySymbol[typeParamSymbol],
                      let boundTypeParamVariable = typeVarBySymbol[boundTypeParam.symbol]
                else {
                    continue
                }
                // A nullable dependent bound such as `E : T?` cannot be
                // represented by this variable-to-variable edge without
                // dropping nullability. Explicit arguments are checked against
                // the fully substituted bound after solving.
                if shouldDeferNullableDependentBoundCheck(upperBound, for: typeParamSymbol) {
                    continue
                }
                constraints.append(VariableConstraint(
                    kind: .subtype,
                    left: .variable(typeParamVariable),
                    right: .variable(boundTypeParamVariable),
                    blameRange: call.range
                ))
            }
        }

        if resultIsDiscarded {
            let inputTypes = signature.parameterTypes
                + signature.contextReceiverTypes
                + signature.contextParameterTypes
                + (signature.receiverType.map { [$0] } ?? [])
            for (index, typeParamSymbol) in signature.typeParameterSymbols.enumerated() {
                // Discarding the value is not type evidence. A reified parameter
                // still affects generated code, so it cannot default to a bound.
                guard !signature.reifiedTypeParameterIndices.contains(index),
                      let typeVariable = typeVarBySymbol[typeParamSymbol],
                      explicitTypeSubstitution[typeVariable] == nil,
                      containsTypeVariable(
                          signature.returnType,
                          typeVarBySymbol: [typeParamSymbol: typeVariable],
                          typeSystem: ctx.types
                      ),
                      !inputTypes.contains(where: {
                          containsTypeVariable(
                              $0,
                              typeVarBySymbol: [typeParamSymbol: typeVariable],
                              typeSystem: ctx.types
                          )
                      })
                else {
                    continue
                }

                var defaultUpperBounds = inferenceUpperBounds(in: signature, at: index, symbols: ctx.symbols)
                if defaultUpperBounds.isEmpty {
                    defaultUpperBounds = [ctx.types.nullableAnyType]
                }
                constraints.append(contentsOf: defaultUpperBounds.map { upperBound in
                    VariableConstraint(
                        kind: .subtype,
                        left: .variable(typeVariable),
                        right: .type(upperBound),
                        blameRange: call.range
                    )
                })
            }
        }

        // Kotlin's Unit-coercion rule: a call whose result is used where Unit is
        // expected (e.g. the trailing expression of a `(T) -> Unit` lambda body,
        // such as `also { it.append(x) }`) does not need its return type to be
        // Unit — the value is simply discarded. Skip the return-type constraint
        // in that case so overload candidates aren't rejected solely because
        // none of them happen to return Unit.
        func hasInferredNonNullBoundedReturnParameter() -> Bool {
            guard let expectedType,
                  expectedType != ctx.types.unitType,
                  ctx.types.nullability(of: expectedType) != .nonNull,
                  case let .typeParam(returnParameter) = ctx.types.kind(of: signature.returnType),
                  let index = signature.typeParameterSymbols.firstIndex(of: returnParameter.symbol),
                  let typeVariable = typeVarBySymbol[returnParameter.symbol],
                  explicitTypeSubstitution[typeVariable] == nil
            else {
                return false
            }

            let upperBounds = inferenceUpperBounds(in: signature, at: index, symbols: ctx.symbols)
            return upperBounds.contains(where: ctx.types.isDefinitelyNonNull)
        }

        // A member of a generic declaration can see its own type parameters in
        // the expected type — for example `POS(element, element)` inside
        // `class POS<E>` returning `PS<E>`. The expected `E` is the lexical
        // parameter, not the call's inference variable, but it shares the same
        // symbol, so decomposing `POS<E'> <: PS<E>` collapses to a vacuous
        // `E' <: E'` self-constraint that gives the solver no usable bound
        // (KUU-3937). Pin the variable to the parameter itself — the same
        // binding an explicit `POS<E>(...)` supplies. The pin is only added
        // where decomposition actually produced that self-constraint, so an
        // expected type that merely mentions the parameter in a nested
        // position (e.g. `PS<List<E>>`, which correctly binds `E' = List<E>`)
        // keeps its ordinary decomposition.
        //
        // Type parameters the expected type mentions are caller-side rigid
        // types even when they share a symbol with the candidate's own
        // parameters (a member of `class Q<RowType>` sees `RowType` in both
        // roles). Without this the expected `QR<RowType?>` would decompose
        // against `QR<R>` as `R <: RowType-var`, and the receiver-bound
        // non-null `RowType` then rejects the nullable inference (KUU-4461).
        let expectedRigidTypeParameters = expectedType.map {
            rigidTypeParameterSymbols(
                in: $0, typeVarBySymbol: typeVarBySymbol, typeSystem: ctx.types
            )
        } ?? []
        if let expectedType {
            let expectedDecomposed = decomposeSubtypeConstraint(
                subtype: signature.returnType,
                supertype: expectedType,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: ctx.types,
                blameRange: call.range,
                rigidSupertypeTypeParameters: expectedRigidTypeParameters
            )
            var pinnedVariables: Set<TypeVarID> = []
            for constraint in expectedDecomposed {
                guard case let (.variable(left), .variable(right)) =
                        (constraint.left, constraint.right),
                      left == right,
                      explicitTypeSubstitution[left] == nil,
                      pinnedVariables.insert(left).inserted,
                      let symbol = signature.typeParameterSymbols.first(where: {
                          typeVarBySymbol[$0] == left
                      })
                else {
                    continue
                }
                let pinnedConstraint = VariableConstraint(
                    kind: .equal,
                    left: .variable(left),
                    right: .type(ctx.types.make(.typeParam(TypeParamType(
                        symbol: symbol,
                        nullability: .nonNull
                    )))),
                    blameRange: call.range
                )
                constraints.append(pinnedConstraint)
                inputConstraints.append(pinnedConstraint)
            }
        }

        func addReturnTypeHint(_ returnType: TypeID, _ expected: TypeID) -> Bool {
            let returnDecomposed = decomposeSubtypeConstraint(
                subtype: returnType,
                supertype: expected,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: ctx.types,
                blameRange: call.range,
                rigidSupertypeTypeParameters: expectedRigidTypeParameters
            )
            constraints.append(contentsOf: returnDecomposed)
            inputConstraints.append(contentsOf: returnDecomposed)
            return !returnDecomposed.isEmpty
        }

        func methodTypeVariableMap() -> [SymbolID: TypeVarID] {
            let methodTypeParameters = signature.typeParameterSymbols.dropFirst(
                signature.classTypeParameterCount
            )
            return typeVarBySymbol.filter { symbol, _ in
                methodTypeParameters.contains(symbol)
            }
        }

        let constraintsBeforeExpectedTypeHint = constraints
        let inputsBeforeExpectedTypeHint = inputConstraints
        var hasElvisLhsHintConstraints = false
        if let expectedType, expectedType != ctx.types.unitType {
            if call.elvisLhsExpectedTypeHint {
                let methodTypeVarBySymbol = methodTypeVariableMap()
                if containsTypeVariable(
                    signature.returnType,
                    typeVarBySymbol: methodTypeVarBySymbol,
                    typeSystem: ctx.types
                ) {
                    // The Elvis LHS only needs its definitely-non-null view to
                    // fit the expected type (`x?.let { ... } ?: fallback` still
                    // accepts a nullable `R`). For a bare type parameter that
                    // view is `R & Any`, which decomposes with nullable
                    // allowance (`R <: expected?`) instead of forcing
                    // `R <: expected` and rejecting `R = T?` (KUU-4279).
                    let returnTypeHint = if call.elvisRhsCallResultTypeHint != nil {
                        ctx.types.makeNonNullable(signature.returnType)
                    } else {
                        ctx.types.definitelyNonNullForm(of: signature.returnType)
                    }
                    let expectedTypeHint = ctx.types.makeNonNullable(expectedType)
                    hasElvisLhsHintConstraints = addReturnTypeHint(returnTypeHint, expectedTypeHint)
                }
            } else if hasInferredNonNullBoundedReturnParameter() {
                // A non-null upper bound lets a call infer from the non-null
                // projection of a nullable expected type while preserving the
                // declared upper-bound check after inference.
                let returnTypeHint = ctx.types.makeNonNullable(signature.returnType)
                let expectedTypeHint = ctx.types.makeNonNullable(expectedType)
                _ = addReturnTypeHint(returnTypeHint, expectedTypeHint)
            } else if containsTypeVariable(
                signature.returnType,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: ctx.types
            ) {
                _ = addReturnTypeHint(signature.returnType, expectedType)
            }
            // kotlinc only feeds the expected type into a call's inference
            // variables; when the return type is already fully concrete the
            // enclosing context performs the subtype check after the call
            // resolves. Without this gate `val r: LongRange = 1..10` vetoes
            // `Int.rangeTo(Int)` and silently retargets the literal `10`
            // into `Int.rangeTo(Long)` instead of reporting the IntRange
            // initializer mismatch (KUU-4141).
        }

        let constraintsBeforeElvisRhsHint = constraints
        var elvisRhsHintConstraints: [VariableConstraint] = []
        if let expectedTypeHint = call.elvisRhsCallResultTypeHint {
            let methodTypeVarBySymbol = methodTypeVariableMap()
            if containsTypeVariable(
                signature.returnType,
                typeVarBySymbol: methodTypeVarBySymbol,
                typeSystem: ctx.types
            ), case let .success(inputSubstitution) = solveConstraints(
                constraints, solver: solver, typeSystem: ctx.types
            ) {
                let inputConstrainedVariables = inputConstrainedTypeVariables(in: inputConstraints)
                let resultTypeHint = ctx.types.makeNonNullable(expectedTypeHint)
                let returnTypeHint = ctx.types.makeNonNullable(signature.returnType)
                let decomposedHints = decomposeSubtypeConstraint(
                    subtype: returnTypeHint,
                    supertype: resultTypeHint,
                    typeVarBySymbol: methodTypeVarBySymbol,
                    typeSystem: ctx.types,
                    blameRange: call.range,
                    rigidSupertypeTypeParameters: rigidTypeParameterSymbols(
                        in: resultTypeHint,
                        typeVarBySymbol: methodTypeVarBySymbol,
                        typeSystem: ctx.types
                    )
                )
                for hint in decomposedHints {
                    guard let left = replacingInputVariables(
                        in: hint.left,
                        constrainedVariables: inputConstrainedVariables,
                        substitution: inputSubstitution
                    ), let right = replacingInputVariables(
                        in: hint.right,
                        constrainedVariables: inputConstrainedVariables,
                        substitution: inputSubstitution
                    ) else {
                        continue
                    }
                    // The LHS type is only a seed for unresolved variables.
                    // Constraints that now mention only input-inferred types
                    // cannot refine the call, so they must not reject a valid
                    // heterogeneous Elvis LUB.
                    guard isVariable(left) || isVariable(right) else {
                        continue
                    }
                    elvisRhsHintConstraints.append(VariableConstraint(
                        kind: hint.kind,
                        left: left,
                        right: right,
                        blameRange: hint.blameRange
                    ))
                }
                constraints.append(contentsOf: elvisRhsHintConstraints)
            }
        }

        var solveResult = solveConstraints(
            constraints,
            solver: solver,
            typeSystem: ctx.types
        )
        func retryWithoutExpectedTypeHint() -> ConstraintSolveResult {
            constraints = constraintsBeforeExpectedTypeHint
            inputConstraints = inputsBeforeExpectedTypeHint
            return solveConstraints(constraints, solver: solver, typeSystem: ctx.types)
        }

        if !elvisRhsHintConstraints.isEmpty {
            switch solveResult {
            case .success:
                break
            case .constraintFailure, .rejected:
                // A type hint cannot make an otherwise valid call inapplicable.
                // Retry without it; any still-unresolved type variable will
                // receive the ordinary inference diagnostic below.
                constraints = constraintsBeforeElvisRhsHint
                solveResult = solveConstraints(
                    constraints,
                    solver: solver,
                    typeSystem: ctx.types
                )
            }
        }
        if hasElvisLhsHintConstraints {
            switch solveResult {
            case .success:
                break
            case .constraintFailure, .rejected:
                // An Elvis branch expectation is only an inference hint. It
                // cannot invalidate a type argument already determined by the
                // call's nullable inputs; the enclosing expression is checked
                // against its expected type separately.
                solveResult = retryWithoutExpectedTypeHint()
            }
        }
        switch solveResult {
        case .success:
            break
        case .constraintFailure:
            // `.rejected` is left alone: it is the silent "candidate does
            // not apply" signal that lets nested-call reinference retry the
            // argument with concrete parameter types, so turning it into a
            // solved-but-unbound result would surface SEMA-INFER where the
            // fallback used to recover.
            if constraints.count > constraintsBeforeExpectedTypeHint.count {
                // The expected-type decomposition is an inference hint, not
                // a veto: kotlinc feeds the expected type into a call's
                // inference variables but lets the enclosing context report
                // the position-specific mismatch (return/initializer/
                // argument) after the call resolves. Retrying without it
                // keeps `fun f(): Int = q.peekLast()` on the SEMA-0469
                // return-mismatch path instead of surfacing a generic
                // TYPE-0001 constraint failure at the call (KUU-4478).
                solveResult = retryWithoutExpectedTypeHint()
            }
        case .rejected:
            break
        }
        // Infer dependent parameters from concrete upper-bound projections, e.g.
        // R = IntRange and R : ClosedRange<T> imply T = Int, even for a null argument.
        for _ in 0 ..< signature.typeParameterSymbols.count {
            guard case let .success(partial) = solveResult else { break }
            var added = false
            for (index, symbol) in signature.typeParameterSymbols.enumerated() {
                guard let variable = typeVarBySymbol[symbol],
                      let inferred = partial[variable],
                      inferred != ctx.types.errorType
                else { continue }
                let bounds = inferenceUpperBounds(in: signature, at: index, symbols: ctx.symbols)
                let dependentVariables = typeVarBySymbol.filter { $0.key != symbol }
                for bound in bounds where containsTypeVariable(
                    bound, typeVarBySymbol: dependentVariables, typeSystem: ctx.types
                ) {
                    if shouldDeferNullableDependentBoundCheck(bound, for: symbol) {
                        continue
                    }
                    let projected = decomposeSubtypeConstraint(
                        subtype: inferred,
                        supertype: bound,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: ctx.types,
                        blameRange: call.range
                    )
                    for constraint in projected where !constraints.contains(where: {
                        $0.kind == constraint.kind && $0.left == constraint.left && $0.right == constraint.right
                    }) {
                        constraints.append(constraint)
                        added = true
                    }
                }
            }
            guard added else { break }
            solveResult = solveConstraints(constraints, solver: solver, typeSystem: ctx.types)
        }
        var substitution: [TypeVarID: TypeID]
        switch solveResult {
        case let .success(value):
            substitution = value
        case let .constraintFailure(diagnostic):
            return .constraintFailure(diagnostic)
        case .rejected:
            return .rejected
        }
        substitution.merge(capturedOwnerTypeArguments, uniquingKeysWith: { _, captured in captured })

        // A variable constrained only by itself — e.g. `FlowCollector<R>` in
        // `transform`'s signature matched against a receiver lambda whose
        // receiver type argument is that same type parameter — yields a
        // `V <: V` tautology and stays unbound. Anchor it to its own type
        // parameter so the caller's parameter flows through to the result,
        // instead of reporting the variable as uninferrable.
        for constraint in constraints {
            guard constraint.kind == .subtype,
                  case let .variable(left) = constraint.left,
                  case let .variable(right) = constraint.right,
                  left == right,
                  substitution[left] == nil || substitution[left] == ctx.types.errorType,
                  let symbol = typeVarBySymbol.first(where: { $0.value == left })?.key
            else {
                continue
            }
            substitution[left] = ctx.types.make(.typeParam(TypeParamType(
                symbol: symbol,
                nullability: .nonNull
            )))
        }

        // KUU-4463: retry a nullable solution with its non-null form when
        // an upper bound rejects it. A valid nullable solution must keep its
        // nullability, even when its non-null form also satisfies the constraints.
        for (index, typeParamSymbol) in signature.typeParameterSymbols.enumerated() {
            guard let typeVar = typeVarBySymbol[typeParamSymbol],
                  explicitTypeSubstitution[typeVar] == nil,
                  let solved = substitution[typeVar],
                  solved != ctx.types.errorType,
                  ctx.types.nullability(of: solved) == .nullable
            else {
                continue
            }
            let upperBounds = inferenceUpperBounds(in: signature, at: index, symbols: ctx.symbols)
            let violatesUpperBound = upperBounds.contains { bound in
                let substitutedBound = ctx.types.substituteTypeParameters(
                    in: bound,
                    substitution: substitution,
                    typeVarBySymbol: typeVarBySymbol
                )
                return !ctx.types.isSubtype(solved, substitutedBound)
            }
            guard violatesUpperBound else { continue }
            let nonNullSolved = ctx.types.makeNonNullable(solved)
            guard nonNullSolved != solved else { continue }

            var trialSubstitution = substitution
            trialSubstitution[typeVar] = nonNullSolved

            func resolveOperand(_ operand: ConstraintOperand) -> TypeID? {
                switch operand {
                case let .type(type): return type
                case let .variable(variable): return trialSubstitution[variable]
                }
            }
            let constraintsHold = constraints.allSatisfy { constraint in
                guard constraint.left == .variable(typeVar) || constraint.right == .variable(typeVar) else {
                    return true
                }
                guard let left = resolveOperand(constraint.left),
                      let right = resolveOperand(constraint.right)
                else {
                    return false
                }
                return constraint.kind.isSatisfied(
                    left: left,
                    right: right,
                    typeSystem: ctx.types
                )
            }
            guard constraintsHold, upperBounds.allSatisfy({ bound in
                let substitutedBound = ctx.types.substituteTypeParameters(
                    in: bound,
                    substitution: trialSubstitution,
                    typeVarBySymbol: typeVarBySymbol
                )
                return ctx.types.isSubtype(nonNullSolved, substitutedBound)
            }) else { continue }
            substitution[typeVar] = nonNullSolved
        }

        guard satisfiesOnlyInputTypes(
            signature: signature,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol,
            inputConstraints: inputConstraints,
            ctx: ctx
        ) else {
            return .rejected
        }

        // The input-only overload probe erased the selector's return. A
        // variable exclusively inferred there is pending, not uninferable.
        // The full applicability solve must still infer it and check bounds.
        let deferredLambdaReturnVariables: Set<TypeVarID> = if ignoredLambdaReturnTypeArgumentIndices.isEmpty {
            []
        } else {
            pendingLambdaReturnVariables(
                for: signature,
                call: call,
                parameterMapping: parameterMapping,
                ignoredArgumentIndices: ignoredLambdaReturnTypeArgumentIndices,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: ctx.types
            )
        }
        if let inferDiag = checkForUninferredTypeVariables(
            signature: signature,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol,
            range: call.range,
            typeSystem: ctx.types,
            deferredVariables: deferredLambdaReturnVariables
        ) {
            return .constraintFailure(inferDiag)
        }

        if let boundViolation = checkTypeParameterBounds(
            signature: signature,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol,
            starProjectedReceiverParameters: starProjectedReceiverParameters,
            reifiedKClassArgument: reifiedKClassReceiverArgument(classReceiverType, owner: receiverOwner, ctx: ctx),
            range: call.range,
            ctx: ctx
        ) {
            return .constraintFailure(boundViolation)
        }

        let bindingSubstitution: [TypeVarID: TypeID]
        if let aliasConstructor {
            bindingSubstitution = typeAliasConstructorBindingArguments(
                aliasConstructor, original: originalSignature, specialized: signature,
                substitution: substitution, types: ctx.types
            )
            if let boundViolation = checkTypeParameterBounds(
                signature: originalSignature,
                substitution: bindingSubstitution,
                typeVarBySymbol: ctx.types.makeTypeVarBySymbol(originalSignature.typeParameterSymbols),
                range: call.range,
                ctx: ctx
            ) {
                return .constraintFailure(boundViolation)
            }
        } else {
            bindingSubstitution = substitution
        }

        if !substitution.isEmpty, !call.args.isEmpty,
           candidateImplicitReceiverType != nil,
           !isNominalMemberFunction(candidate, typeSystem: ctx.types)
               || ctx.symbols.memberExtensionOwnerSymbol(for: candidate) != nil,
           let violation = capturedExtensionWriteLowerBoundViolation(
               signature: signature, call: call, parameterMapping: parameterMapping,
               substitution: substitution, typeVarBySymbol: typeVarBySymbol, sema: ctx
           )
        {
            return .constraintFailure(violation)
        }

        let instantiatedParameterTypes: [TypeID] = call.args.indices.compactMap { argIndex in
            guard let parameterType = self.declaredParameter(
                forArgument: argIndex, in: signature,
                parameterMapping: parameterMapping,
                contextParameterArgumentMapping: contextParameterArgumentMapping
            )?.type else { return nil }
            return ctx.types.substituteTypeParameters(
                in: parameterType,
                substitution: substitution,
                typeVarBySymbol: typeVarBySymbol
            )
        }
        guard instantiatedParameterTypes.count == call.args.count else {
            return .rejected
        }

        let instantiatedReceiverType = signature.receiverType.map {
            ctx.types.substituteTypeParameters(
                in: $0,
                substitution: substitution,
                typeVarBySymbol: typeVarBySymbol
            )
        }

        if let actualReceiver = candidateImplicitReceiverType,
           let instantiatedReceiverType,
           !typeVarBySymbol.isEmpty,
           !isNominalMemberFunction(candidate, typeSystem: ctx.types)
               || ctx.symbols.memberExtensionOwnerSymbol(for: candidate) != nil,
           !matchesNestedInvariantReceiverProjections(
               actualReceiver, instantiatedReceiverType: instantiatedReceiverType, typeSystem: ctx.types
           )
        {
            return .rejected
        }

        return .viable(ViableCandidate(
            symbol: candidate,
            signature: signature,
            instantiatedReceiverType: instantiatedReceiverType,
            instantiatedParameterTypes: instantiatedParameterTypes,
            substitutedTypeArguments: bindingSubstitution,
            parameterMapping: parameterMapping,
            contextParameterArgumentMapping: contextParameterArgumentMapping,
            defaultArgumentOwner: defaultArgumentOwner,
            effectiveDefaultValues: inheritedDefaultValues ?? signature.valueParameterHasDefaultValues,
            usesVararg: Self.normalizeFlags(signature.valueParameterIsVararg, count: signature.parameterTypes.count).contains(true),
            isLowPriorityInOverloadResolution: ctx.symbols.annotations(for: candidate).contains {
                $0.annotationFQName == KnownCompilerAnnotation.lowPriorityInOverloadResolution.qualifiedName
            }
        ))
    }

    func canSolveReceiverConstraint(
        signature: FunctionSignature,
        actualReceiver: TypeID,
        range: SourceRange,
        typeSystem: TypeSystem
    ) -> Bool {
        let typeVarBySymbol = typeSystem.makeTypeVarBySymbol(signature.typeParameterSymbols)
        guard !containsTypeVariable(actualReceiver, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem) else {
            return true
        }
        guard let constraints = buildReceiverConstraints(
            signature: signature,
            implicitReceiverType: actualReceiver,
            explicitTypeArgs: [],
            typeVarBySymbol: typeVarBySymbol,
            range: range,
            typeSystem: typeSystem
        ) else { return false }
        return ConstraintSolver().solve(
            vars: usedTypeVariables(from: constraints),
            constraints: constraints,
            typeSystem: typeSystem
        ).isSuccess
    }

    private func buildReceiverConstraints(
        signature: FunctionSignature,
        implicitReceiverType: TypeID?,
        explicitTypeArgs: [TypeID],
        typeVarBySymbol: [SymbolID: TypeVarID],
        range: SourceRange,
        typeSystem: TypeSystem
    ) -> [VariableConstraint]? {
        guard let receiverType = signature.receiverType else {
            return []
        }
        guard let implicitReceiverType else {
            return nil
        }
        // Fixed KClass receivers must retain the complete projection relation.
        // Decomposing their arguments would turn an in/out combination into
        // equality and discard the declaration's upper bound.
        let isKClassReceiver: Bool = switch typeSystem.kind(of: receiverType) {
        case .kClassType: true
        case let .classType(classType): classType.classSymbol == typeSystem.kClassInterfaceSymbol
        default: false
        }
        if isKClassReceiver,
           !containsTypeVariable(receiverType, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
        {
            return [VariableConstraint(
                kind: .subtype, left: .type(implicitReceiverType), right: .type(receiverType),
                blameRange: range
            )]
        }
        // Read-only extensions can use the projection's upper bound, but keep
        // the capture identity so subsequent operations still check its bounds.
        if explicitTypeArgs.isEmpty,
           signature.reifiedTypeParameterIndices.isEmpty,
           case let .classType(actualClass) = typeSystem.kind(of: implicitReceiverType),
           actualClass.classSymbol == typeSystem.kClassInterfaceSymbol,
           actualClass.args.count == 1,
           case .out = actualClass.args[0],
           case let .kClassType(declaredKClass) = typeSystem.kind(of: receiverType),
           case let .typeParam(parameter) = typeSystem.kind(of: declaredKClass.argument),
           typeVarBySymbol[parameter.symbol] != nil,
           !(signature.parameterTypes + signature.contextReceiverTypes).contains(where: {
               typeSystem.typeContainsTypeParam($0, symbol: parameter.symbol)
           }),
           !signature.typeParameterSymbols.enumerated().contains(where: { index, symbol in
               guard symbol != parameter.symbol else { return false }
               let bounds = (index < signature.typeParameterUpperBoundsList.count
                   ? signature.typeParameterUpperBoundsList[index] : [])
                   + (typeSystem.symbolTable?.typeParameterUpperBounds(for: symbol) ?? [])
               return bounds.contains { typeSystem.typeContainsTypeParam($0, symbol: parameter.symbol) }
           }),
           typeSystem.canApproximateCapturedUpperBound(
               in: signature.returnType, parameter: parameter.symbol
           )
        {
            return decomposeSubtypeConstraint(
                subtype: implicitReceiverType,
                supertype: receiverType, typeVarBySymbol: typeVarBySymbol,
                typeSystem: typeSystem, blameRange: range
            )
        }
        // Infer a receiver parameter from the receiver itself, not a LUB of its
        // separate bounds. Dependent bound arguments are projected after solving.
        if case let .typeParam(parameter) = typeSystem.kind(of: receiverType),
           typeVarBySymbol[parameter.symbol] != nil
        {
            return decomposeSubtypeConstraint(
                subtype: implicitReceiverType, supertype: receiverType,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: range
            )
        }
        // Use decomposeSubtypeConstraint to properly extract type variables
        // from generic receiver types (e.g. Class<T>) so the solver can
        // infer type arguments from projected receivers (e.g. Class<out Any>).
        // A receiver can itself be a type parameter with a non-recursive upper
        // bound (for example `M : MutableMap<in K, in V>`). Resolve the member
        // against that bound so calls such as `destination.put(key, value)`
        // infer the member's class type parameters from the projected bound.
        // Star-projected bounds erase those member type arguments, so preserve
        // the direct receiver constraint instead of inferring them as Any?.
        if case let .typeParam(typeParam) = typeSystem.kind(of: implicitReceiverType),
           typeVarBySymbol[typeParam.symbol] == nil,
           containsTypeVariable(receiverType, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem),
           let symbols = typeSystem.symbolTable
        {
            let upperBounds = typeParam.capture.map { [$0.upper] }
                ?? symbols.typeParameterUpperBounds(for: typeParam.symbol)
            let matchingBounds = upperBounds.filter { upperBound in
                guard !typeSystem.typeContainsTypeParam(upperBound, symbol: typeParam.symbol),
                      !containsStarProjection(upperBound, typeSystem: typeSystem)
                else {
                    return false
                }
                return receiverBoundMatches(
                    bound: upperBound,
                    receiverType: receiverType,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: typeSystem
                )
            }
            if !matchingBounds.isEmpty {
                return matchingBounds.flatMap { upperBound in
                    decomposeSubtypeConstraint(
                        subtype: upperBound,
                        supertype: receiverType,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: typeSystem,
                        blameRange: range
                    )
                }
            }
        }
        return decomposeSubtypeConstraint(
            subtype: implicitReceiverType,
            supertype: receiverType,
            typeVarBySymbol: typeVarBySymbol,
            typeSystem: typeSystem,
            blameRange: range
        )
    }

    /// A fixed contravariant argument bound has the same write-only lift
    /// as an inferred extension receiver, but no candidate type variables.
    func captureProjectedArgumentForContravariantBound(
        _ argument: TypeID, bound: TypeID, typeSystem: TypeSystem
    ) -> TypeID {
        captureInvariantExtensionReceiver(
            argument, declaredReceiver: bound, typeVarBySymbol: [:],
            typeSystem: typeSystem, allowConcreteContravariantTarget: true
        )
    }

    // Opening a projected receiver for an invariant extension gives its
    // argument an existential identity. Using only the readable upper bound
    // would let an invariant result such as Box<T> escape as Box<String>.
    private func captureInvariantExtensionReceiver(
        _ receiver: TypeID,
        declaredReceiver: TypeID,
        typeVarBySymbol: [SymbolID: TypeVarID],
        typeSystem: TypeSystem,
        allowConcreteContravariantTarget: Bool = false
    ) -> TypeID {
        guard case let .classType(actual) = typeSystem.kind(of: receiver),
              case let .classType(declared) = typeSystem.kind(of: declaredReceiver)
        else { return receiver }

        let actualArgs = typeSystem.allTypeArguments(for: actual)
        guard actualArgs.contains(where: { argument in
            if case .invariant = argument { return false }
            return true
        }) else { return receiver }
        let declaredArgs = typeSystem.allTypeArguments(for: declared)
        let declaredVariances = typeSystem.allTypeParameterVariances(for: declared.classSymbol)
        let inferredSlots = declaredArgs.indices.filter { index in
            guard declaredVariances.indices.contains(index), declaredVariances[index] == .invariant,
                  case let .invariant(declaredArg) = declaredArgs[index]
            else { return false }
            // Invariance also matters when a type variable is inside this
            // slot (for example Box<Nested<T>>). The capture must not be
            // flattened to Nested<T> merely because its upper bound is.
            return containsTypeVariable(
                declaredArg, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem
            )
        }
        let isDirectReceiver = actual.classSymbol == declared.classSymbol
        // A projected child is lifted through invariant supertype templates
        // before argument constraints are decomposed. For a wholly
        // contravariant inferred target, open the child captures first so
        // that this lift cannot widen their writable lower bounds. Mixed
        // readable/invariant target slots keep the existing capture path.
        let capturesInheritedWriteOnlyReceiver = !isDirectReceiver
            && inferredSlots.isEmpty
            && !declaredArgs.isEmpty
            && declaredArgs.indices.allSatisfy { index in
                guard declaredVariances.indices.contains(index),
                      case let .in(inner) = typeSystem.composedProjection(
                          declarationVariance: declaredVariances[index], useSite: declaredArgs[index]
                      )
                else { return false }
                if allowConcreteContravariantTarget { return true }
                guard case let .typeParam(parameter) = typeSystem.kind(of: inner),
                      parameter.capture == nil
                else { return false }
                return typeVarBySymbol[parameter.symbol] != nil
            }
        guard !inferredSlots.isEmpty || capturesInheritedWriteOnlyReceiver else { return receiver }
        guard isDirectReceiver || typeSystem.isNominalSubtypeSymbol(actual.classSymbol, of: declared.classSymbol)
        else { return receiver }

        let parameters = typeSystem.allTypeParameterSymbols(for: actual.classSymbol)
        let variances = typeSystem.allTypeParameterVariances(for: actual.classSymbol)
        var arguments = actualArgs
        for index in actualArgs.indices {
            // An inherited receiver may carry a child argument into a different
            // or nested slot. Capture it before the nominal lift substitutes
            // the supertype template, not after its projection has widened.
            guard !isDirectReceiver || inferredSlots.contains(index),
                  parameters.indices.contains(index),
                  variances.indices.contains(index), variances[index] == .invariant
            else { continue }

            let lower: TypeID
            let upper: TypeID
            let writeForbidden: Bool
            switch actualArgs[index] {
            case .invariant:
                continue
            case let .out(type):
                lower = typeSystem.nothingType
                upper = type
                writeForbidden = true
            case .in, .star:
                let bounds = typeSystem.declaredUpperBounds(for: parameters[index])
                guard !bounds.contains(where: { bound in
                    parameters.contains { typeSystem.typeContainsTypeParam(bound, symbol: $0) }
                }) else { continue }
                if case let .in(type) = actualArgs[index] {
                    lower = type
                    writeForbidden = false
                } else {
                    lower = typeSystem.nothingType
                    writeForbidden = true
                }
                upper = switch bounds.count {
                case 0: typeSystem.nullableAnyType
                case 1: bounds[0]
                default: typeSystem.make(.intersection(bounds))
                }
            }
            // The extension call opens this particular receiver. Do not
            // reuse another receiver's capture just because its type matches.
            let captured = typeSystem.makeCapturedType(
                parameter: parameters[index],
                lower: lower,
                upper: upper,
                writeForbidden: writeForbidden
            )
            // In this write-only lift the lower bound determines null
            // admission; a nullable upper bound alone must not admit null.
            // Explicit nullable occurrences in supertype templates are
            // applied by the existing nominal substitution.
            let receiverArgument = capturesInheritedWriteOnlyReceiver
                ? typeSystem.withNullability(typeSystem.nullability(of: lower), for: captured)
                : captured
            arguments[index] = .invariant(receiverArgument)
        }
        guard arguments != actualArgs else { return receiver }
        let capturedClass = typeSystem.classType(
            for: actual.classSymbol, arguments: arguments, nullability: actual.nullability
        )
        if capturesInheritedWriteOnlyReceiver {
            // Lower-normalized captures must not escape through a nested
            // readable type (e.g. Consumer<X>). Only direct lifted capture
            // slots are the write-only shape covered here.
            guard let lifted = typeSystem.liftedNominalSupertypeArgs(
                from: capturedClass, to: declared.classSymbol
            ), lifted.count == declaredArgs.count,
                lifted.allSatisfy({ argument in
                    guard case let .invariant(type) = argument else { return false }
                    if case .typeParam = typeSystem.kind(of: type) { return true }
                    return !typeSystem.typeContainsAnyTypeParamIncludingCaptured(type)
                })
            else { return receiver }
            return typeSystem.make(.classType(typeSystem.classType(
                for: declared.classSymbol, arguments: lifted, nullability: actual.nullability
            )))
        }
        return typeSystem.make(.classType(capturedClass))
    }

    /// A captured type's nullable upper bound describes reads, not permission
    /// to write null. For a direct unmarked extension type parameter, check
    /// supplied values against the actual capture lower bound without applying
    /// the upper bound's nullability. An explicitly nullable `T?` remains a
    /// different parameter contract, and an identical capture is still valid.
    private func capturedExtensionWriteLowerBoundViolation(
        signature: FunctionSignature,
        call: CallExpr,
        parameterMapping: [Int: Int],
        substitution: [TypeVarID: TypeID],
        typeVarBySymbol: [SymbolID: TypeVarID],
        sema: SemaModule
    ) -> Diagnostic? {
        guard let receiver = signature.receiverType else { return nil }
        let types = sema.types
        for (index, argument) in call.args.enumerated() {
            guard let parameterIndex = parameterMapping[index],
                  signature.parameterTypes.indices.contains(parameterIndex),
                  case let .typeParam(declared) = types.kind(of: signature.parameterTypes[parameterIndex]),
                  declared.capture == nil, declared.nullability == .nonNull,
                  let variable = typeVarBySymbol[declared.symbol],
                  let inferred = substitution[variable],
                  case let .typeParam(projected) = types.kind(of: inferred),
                  let capture = projected.capture, projected.nullability == .nullable, !projected.isMarkedNullableCapture,
                  types.nullability(of: capture.lower) != .nullable,
                  types.typeContainsTypeParam(receiver, symbol: declared.symbol)
            else { continue }
            let isVararg = signature.valueParameterIsVararg.indices.contains(parameterIndex)
                && signature.valueParameterIsVararg[parameterIndex]
            let actual: TypeID
            if isVararg, argument.label != nil || argument.isSpread {
                guard let element = varargArrayArgumentElementType(
                    argument.type, parameterType: signature.parameterTypes[parameterIndex], sema: sema
                ) else { continue }
                actual = element
            } else {
                actual = argument.type
            }
            guard types.canHoldNull(actual), !types.isSubtype(actual, capture.lower) else { continue }
            if case let .typeParam(actualParameter) = types.kind(of: actual),
               let actualCapture = actualParameter.capture,
               capture.isSameProjectedCapture(as: actualCapture) {
                continue
            }
            return Diagnostic(
                severity: .error,
                code: "KSWIFTK-TYPE-0001",
                message: "Type constraint is not satisfied: \(types.renderType(actual)) <: \(types.renderType(capture.lower)).",
                primaryRange: call.range,
                secondaryRanges: []
            )
        }
        return nil
    }

    // Receiver capture is shallow. Within an invariant slot, the resolved
    // nested types must remain equivalent, not just have equal readable
    // bounds after decomposing the type variables.
    private func matchesNestedInvariantReceiverProjections(
        _ receiver: TypeID,
        instantiatedReceiverType: TypeID,
        typeSystem: TypeSystem
    ) -> Bool {
        guard case let .classType(actual) = typeSystem.kind(of: receiver),
              case let .classType(instantiated) = typeSystem.kind(of: instantiatedReceiverType),
              let actualArgs = typeSystem.liftedNominalSupertypeArgs(from: actual, to: instantiated.classSymbol)
        else { return true }

        let declaredVariances = typeSystem.allTypeParameterVariances(for: instantiated.classSymbol)
        let instantiatedArgs = typeSystem.allTypeArguments(for: instantiated)
        for (index, (actualArg, instantiatedArg)) in zip(actualArgs, instantiatedArgs).enumerated() {
            guard declaredVariances.indices.contains(index), declaredVariances[index] == .invariant,
                  case let .invariant(actualType) = actualArg,
                  case let .invariant(instantiatedType) = instantiatedArg,
                  actualType != instantiatedType,
                  containsUseSiteProjection(in: [actualType, instantiatedType], typeSystem: typeSystem)
            else { continue }

            if !typeSystem.isSubtype(actualType, instantiatedType)
                || !typeSystem.isSubtype(instantiatedType, actualType)
            {
                return false
            }
        }
        return true
    }

    private func containsUseSiteProjection(in roots: [TypeID], typeSystem: TypeSystem) -> Bool {
        var pending = roots
        var visited: Set<TypeID> = []
        while let next = pending.popLast() {
            guard visited.insert(next).inserted else { continue }
            switch typeSystem.kind(of: next) {
            case let .classType(classType):
                for argument in typeSystem.allTypeArguments(for: classType) {
                    switch argument {
                    case let .invariant(type):
                        pending.append(type)
                    case .in, .out, .star:
                        return true
                    }
                }
            case let .functionType(function):
                pending.append(contentsOf: function.contextReceivers)
                pending.append(contentsOf: function.params)
                pending.append(contentsOf: function.throws)
                if let receiver = function.receiver { pending.append(receiver) }
                pending.append(function.returnType)
            case let .intersection(parts):
                pending.append(contentsOf: parts)
            case let .kClassType(kClassType):
                pending.append(kClassType.argument)
            default:
                continue
            }
        }
        return false
    }

    private func receiverBoundMatches(
        bound: TypeID,
        receiverType: TypeID,
        typeVarBySymbol: [SymbolID: TypeVarID],
        typeSystem: TypeSystem
    ) -> Bool {
        let nonNullBound = typeSystem.makeNonNullable(bound)
        let nonNullReceiver = typeSystem.makeNonNullable(receiverType)
        if case let .classType(superClass) = typeSystem.kind(of: nonNullReceiver) {
            if case let .classType(subClass) = typeSystem.kind(of: nonNullBound) {
                return subClass.classSymbol == superClass.classSymbol
                    || typeSystem.isNominalSubtypeSymbol(subClass.classSymbol, of: superClass.classSymbol)
            }
            return false
        }
        if case let .functionType(superFunc) = typeSystem.kind(of: nonNullReceiver) {
            if case let .functionType(subFunc) = typeSystem.kind(of: nonNullBound) {
                return subFunc.params.count == superFunc.params.count
            }
            return false
        }
        if case let .typeParam(superParam) = typeSystem.kind(of: nonNullReceiver),
           typeVarBySymbol[superParam.symbol] != nil
        {
            return true
        }
        return typeSystem.isSubtype(nonNullBound, nonNullReceiver)
    }

    func containsStarProjection(_ type: TypeID, typeSystem: TypeSystem) -> Bool {
        switch typeSystem.kind(of: type) {
        case let .classType(classType):
            typeSystem.allTypeArguments(for: classType).contains { argument in
                switch argument {
                case .star:
                    true
                case let .invariant(inner), let .out(inner), let .in(inner):
                    containsStarProjection(inner, typeSystem: typeSystem)
                }
            }
        case let .functionType(functionType):
            functionType.contextReceivers.contains { containsStarProjection($0, typeSystem: typeSystem) }
                || functionType.receiver.map { containsStarProjection($0, typeSystem: typeSystem) } == true
                || functionType.params.contains { containsStarProjection($0, typeSystem: typeSystem) }
                || containsStarProjection(functionType.returnType, typeSystem: typeSystem)
                || functionType.throws.contains { containsStarProjection($0, typeSystem: typeSystem) }
        case let .intersection(parts):
            parts.contains { containsStarProjection($0, typeSystem: typeSystem) }
        case let .kClassType(kClassType):
            containsStarProjection(kClassType.argument, typeSystem: typeSystem)
        default:
            false
        }
    }

    /// Symbols occurring in `type` that collide with the candidate's
    /// inference variables. On the caller-derived side of a constraint these
    /// name rigid types, not bindable variables: an expected type written
    /// inside a generic declaration mentions the enclosing parameters, which
    /// share symbols with the candidate's own class/function parameters
    /// (KUU-4461).
    private func rigidTypeParameterSymbols(
        in type: TypeID,
        typeVarBySymbol: [SymbolID: TypeVarID],
        typeSystem: TypeSystem
    ) -> Set<SymbolID> {
        Set(typeVarBySymbol.keys.filter {
            typeSystem.typeContainsTypeParam(type, symbol: $0)
        })
    }

    private func declaredParameter(
        forArgument index: Int,
        in signature: FunctionSignature,
        parameterMapping: [Int: Int],
        contextParameterArgumentMapping: [Int: Int]
    ) -> (type: TypeID, valueParameterIndex: Int?)? {
        if let parameterIndex = parameterMapping[index],
           signature.parameterTypes.indices.contains(parameterIndex)
        {
            return (signature.parameterTypes[parameterIndex], parameterIndex)
        }
        if let contextIndex = contextParameterArgumentMapping[index],
           signature.contextParameterTypes.indices.contains(contextIndex)
        {
            return (signature.contextParameterTypes[contextIndex], nil)
        }
        return nil
    }

    private func appendArgumentConstraints(
        to constraints: inout [VariableConstraint],
        call: CallExpr,
        parameterMapping: [Int: Int],
        contextParameterArgumentMapping: [Int: Int] = [:],
        signature: FunctionSignature,
        typeVarBySymbol: [SymbolID: TypeVarID],
        explicitTypeSubstitution: [TypeVarID: TypeID],
        fixedFlexibleArguments: [TypeVarID: TypeID],
        viewParameter: TypeID?,
        ignoredLambdaReturnTypeArgumentIndices: Set<Int>,
        ignoredIntegerLiteralArgumentIndices: Set<Int> = [],
        sema: SemaModule
    ) -> Bool {
        let typeSystem = sema.types
        let isVararg = Self.normalizeFlags(signature.valueParameterIsVararg, count: signature.parameterTypes.count)
        // The argument type is caller-derived: a type parameter it names (for
        // a recursive call it can share the candidate's own symbol) is a rigid
        // type, never the candidate's inference variable (KUU-3960). Only the
        // parameters actually present on the argument side qualify: a symbol
        // that appears solely in the parameter type can resurface on the
        // subtype side when invariant arguments decompose in both directions,
        // and marking it rigid there would constrain the candidate's own
        // variable against itself (KUU-4461).
        func rigidSubtypeTypeParameters(
            of type: TypeID,
            against expectedType: TypeID,
            argument: CallArg
        ) -> Set<SymbolID> {
            var symbols = Set(typeVarBySymbol.keys.filter {
                typeSystem.typeContainsTypeParam(type, symbol: $0)
            })
            // Callable references can be specialized from this candidate's
            // expected function type. A type parameter occurring on both sides
            // is therefore a solver variable, not a rigid caller input (KUU-4512).
            if argument.isCallableReference {
                symbols.subtract(typeVarBySymbol.keys.filter {
                    typeSystem.typeContainsTypeParam(expectedType, symbol: $0)
                })
            }
            return symbols
        }
        for argIndex in call.args.indices {
            if ignoredIntegerLiteralArgumentIndices.contains(argIndex) { continue }
            let paramType: TypeID
            let isVarargParameter: Bool
            if let parameter = declaredParameter(
                forArgument: argIndex, in: signature,
                parameterMapping: parameterMapping,
                contextParameterArgumentMapping: contextParameterArgumentMapping
            ) {
                if let viewParameter, parameter.valueParameterIndex == 0 {
                    paramType = viewParameter
                } else if !fixedFlexibleArguments.isEmpty,
                   case let .typeParam(typeParameter) = typeSystem.kind(of: parameter.type),
                   typeParameter.capture == nil, typeParameter.nullability == .platformType,
                   let variable = typeVarBySymbol[typeParameter.symbol],
                   fixedFlexibleArguments[variable] != nil
                {
                    // A fixed Java T! admits the nullable side of its
                    // instantiated type (Any!, not the variable's fixed Any).
                    // Keep the equality and declaration bounds in the solver;
                    // only this occurrence changes argument admission.
                    paramType = typeSystem.substituteTypeParameters(
                        in: parameter.type,
                        substitution: fixedFlexibleArguments,
                        typeVarBySymbol: typeVarBySymbol
                    )
                } else {
                    paramType = parameter.type
                }
                isVarargParameter = parameter.valueParameterIndex.map { isVararg[$0] } ?? false
            } else {
                constraints.removeAll(keepingCapacity: false)
                return false
            }
            let arg = call.args[argIndex]
            // Explicit bindings and concrete non-literal inputs supply the
            // literal expectation; constraints still target the original T.
            let literalParameterType = typeSystem.substituteTypeParameters(
                in: paramType,
                substitution: explicitTypeSubstitution,
                typeVarBySymbol: typeVarBySymbol
            )
            let allowsImplicitIntegerCoercion = sema.implicitSignedToUnsignedIntegerConversionEnabled
                && (parameterMapping[argIndex].map { paramIndex in
                    paramIndex < signature.valueParameterSymbols.count
                        && hasImplicitIntegerCoercionAnnotation(
                            sema.symbols.annotations(for: signature.valueParameterSymbols[paramIndex]),
                            forParameter: true
                        )
                } ?? false)
            let inferredArgType = !arg.isSpread
                ? (integerLiteralType(
                    arg,
                    parameterType: literalParameterType,
                    allowsImplicitIntegerCoercion: allowsImplicitIntegerCoercion,
                    types: typeSystem
                ) ?? arg.type)
                : arg.type
            var argType = !arg.isSpread
                ? (typeSystem.functionArgumentConversionType(from: inferredArgType, to: paramType) ?? inferredArgType)
                : inferredArgType
            // A literal lambda can adopt a receiver-function expected type
            // (`Ck<T>.() -> Unit`); function *values* cannot (KUU-4456).
            if arg.isLambdaLiteral, !arg.isSpread,
               let converted = typeSystem.lambdaLiteralReceiverConversionType(
                   from: argType, to: paramType
               )
            {
                argType = converted
            }

            // A named vararg supplies the whole array even without '*'.
            // An unnamed spread also supplies an array, but retains error recovery.
            if isVarargParameter, arg.label != nil || arg.isSpread {
                if arg.label == nil, argType == typeSystem.errorType {
                    continue
                }
                guard let elementType = varargArrayArgumentElementType(
                    argType, parameterType: paramType, sema: sema
                ) else {
                    return false
                }
                constraints.append(contentsOf: decomposeSubtypeConstraint(
                    subtype: elementType,
                    supertype: paramType,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: typeSystem,
                    blameRange: call.range,
                    rigidSubtypeTypeParameters: rigidSubtypeTypeParameters(
                        of: elementType, against: paramType, argument: arg
                    )
                ).map { $0.withOrigin(.callArgument) })
                continue
            }

            if ignoredLambdaReturnTypeArgumentIndices.contains(argIndex) {
                let constraintCountBeforeLambda = constraints.count
                if appendLambdaInputConstraintsIgnoringReturn(
                    to: &constraints,
                    argType: argType,
                    paramType: paramType,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: typeSystem,
                    blameRange: call.range
                ) {
                    for index in constraintCountBeforeLambda ..< constraints.count {
                        constraints[index] = constraints[index].withOrigin(.callArgument)
                    }
                    continue
                }
            }

            // SAM adaptation is a call-site conversion, not nominal subtyping.
            // Constrain the function value against the SAM method so generic
            // interface arguments participate in ordinary candidate inference.
            let constraintParameterType: TypeID
            let constraintArgumentType: TypeID
            if !arg.isSpread,
               let samFunction = TypeCheckHelpers().samFunctionType(for: paramType, sema: sema)
            {
                let samFunctionType = typeSystem.withNullability(
                    typeSystem.nullability(of: paramType),
                    for: typeSystem.make(.functionType(samFunction))
                )
                let functionArgumentType: TypeID?
                if case .functionType = typeSystem.kind(of: argType) {
                    functionArgumentType = argType
                } else {
                    functionArgumentType = typeSystem.functionTypeWitness(
                        from: argType,
                        compatibleWith: samFunctionType
                    )
                }
                if let functionArgumentType {
                    constraintParameterType = samFunctionType
                    // Function argument adaptations also apply when the target is
                    // represented by a SAM interface at this call site.
                    constraintArgumentType = typeSystem.functionArgumentConversionType(
                        from: functionArgumentType,
                        to: constraintParameterType
                    ) ?? functionArgumentType
                } else {
                    constraintParameterType = paramType
                    constraintArgumentType = argType
                }
            } else {
                constraintParameterType = paramType
                constraintArgumentType = argType
            }
            let (subtype, supertype) = arg.lambdaInputAnnotations.map {
                removingEchoedLambdaInputs(
                    argType: constraintArgumentType,
                    paramType: constraintParameterType,
                    annotatedInputs: $0,
                    typeSystem: typeSystem
                )
            } ?? (constraintArgumentType, constraintParameterType)
            let decomposed = decomposeSubtypeConstraint(
                subtype: subtype,
                supertype: supertype,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: typeSystem,
                blameRange: call.range,
                rigidSubtypeTypeParameters: rigidSubtypeTypeParameters(
                    of: subtype, against: supertype, argument: arg
                )
            )
            // An unsuffixed integer literal keeps its JVM literal-type
            // provenance through constraint recording: the join can then tell
            // literal-adoptable bounds (`1` in `arrayOf(1, 2L)`) from declared
            // ones (`i` in `arrayOf(i, 2L)`) that stay rigid on the JVM.
            let integerLiteralProvenance: IntegerLiteralProvenance? =
                arg.signedIntegerLiteral.map { .signed($0) }
                    ?? arg.unsignedIntegerLiteral.map { .unsigned($0) }
            constraints.append(contentsOf: decomposed.map {
                var constraint = $0.withOrigin(.callArgument)
                if let integerLiteralProvenance {
                    constraint = constraint.withIntegerLiteral(integerLiteralProvenance)
                }
                return constraint
            })
        }
        return true
    }

    /// Infer a literal against this candidate, rather than treating an
    /// unsuffixed literal's previously inferred Int as its only possible type.
    private func integerLiteralType(
        _ argument: CallArg,
        parameterType: TypeID,
        allowsImplicitIntegerCoercion: Bool,
        types: TypeSystem
    ) -> TypeID? {
        guard let primitive = types.primitiveTypeForIntegerLiteralContext(parameterType) else { return nil }
        if let value = argument.signedIntegerLiteral {
            if allowsImplicitIntegerCoercion,
               let coercion = implicitSignedIntegerCoercion(
                   value, parameterType: parameterType, types: types
               )
            {
                return coercion.type
            }
            switch primitive {
            case .byte where (-128...127).contains(value): return types.byteType
            case .short where (-32768...32767).contains(value): return types.shortType
            case .long: return types.longType
            default: return nil
            }
        }
        if let value = argument.unsignedIntegerLiteral {
            switch primitive {
            case .ubyte where value <= UInt64(UInt8.max): return types.ubyteType
            case .ushort where value <= UInt64(UInt16.max): return types.ushortType
            case .ulong: return types.ulongType
            default: return nil
            }
        }
        return nil
    }

    /// Validates a whole-array vararg argument before exposing its element type.
    /// Primitive varargs require their matching primitive array, while other
    /// varargs require a reference array whose element can satisfy the parameter.
    private func varargArrayArgumentElementType(
        _ type: TypeID,
        parameterType: TypeID,
        sema: SemaModule
    ) -> TypeID? {
        guard sema.types.nullability(of: type) != .nullable,
              let (_, symbol) = resolveClassTypeSymbol(type, sema: sema),
              let interner = sema.interner
        else {
            return nil
        }
        // Primitive varargs require their primitive array; reference, nullable
        // primitive, and generic varargs require Array<out T>.
        let arrayName: String
        if case let .primitive(primitive, .nonNull) = sema.types.kind(of: parameterType) {
            arrayName = primitive.kotlinName + "Array"
        } else {
            arrayName = "Array"
        }
        guard symbol.fqName == [interner.intern("kotlin"), interner.intern(arrayName)] else {
            return nil
        }
        return spreadArgumentElementType(type, sema: sema)
    }

    /// Reference arrays carry the element in their first type argument;
    /// primitive arrays require the interner to identify the class.
    private func spreadArgumentElementType(_ type: TypeID, sema: SemaModule) -> TypeID? {
        guard let (classType, symbol) = resolveClassTypeSymbol(type, sema: sema) else {
            return nil
        }
        if let firstArgument = classType.args.first {
            switch firstArgument {
            case let .invariant(element), let .out(element):
                return element
            case .in:
                return nil
            case .star:
                return sema.types.nullableAnyType
            }
        }
        guard let interner = sema.interner else {
            return nil
        }
        let knownNames = KnownCompilerNames(interner: interner)
        switch symbol.name {
        case knownNames.intArray:
            return sema.types.intType
        case knownNames.shortArray:
            return sema.types.shortType
        case knownNames.byteArray:
            return sema.types.byteType
        case knownNames.longArray:
            return sema.types.longType
        case knownNames.ubyteArray:
            return sema.types.ubyteType
        case knownNames.ushortArray:
            return sema.types.ushortType
        case knownNames.uintArray:
            return sema.types.uintType
        case knownNames.ulongArray:
            return sema.types.ulongType
        case knownNames.doubleArray:
            return sema.types.doubleType
        case knownNames.floatArray:
            return sema.types.floatType
        case knownNames.booleanArray:
            return sema.types.booleanType
        case knownNames.charArray:
            return sema.types.charType
        default:
            return nil
        }
    }

    private func pendingLambdaReturnVariables(
        for signature: FunctionSignature,
        call: CallExpr,
        parameterMapping: [Int: Int],
        ignoredArgumentIndices: Set<Int>,
        typeVarBySymbol: [SymbolID: TypeVarID],
        typeSystem: TypeSystem
    ) -> Set<TypeVarID> {
        var inputTypes = signature.contextReceiverTypes + signature.contextParameterTypes
            + (signature.receiverType.map { [$0] } ?? [])
        var ignoredReturnTypes: [TypeID] = []
        for (argumentIndex, parameterIndex) in parameterMapping {
            let parameter = signature.parameterTypes[parameterIndex]
            if ignoredArgumentIndices.contains(argumentIndex),
               case let .functionType(argument) = typeSystem.kind(of: call.args[argumentIndex].type),
               case let .functionType(function) = typeSystem.kind(of: parameter),
               function.isSuspend || !argument.isSuspend
            {
                let inputs = function.contextReceivers + (function.receiver.map { [$0] } ?? []) + function.params
                let argumentCount = argument.contextReceivers.count + argument.params.count + (argument.receiver == nil ? 0 : 1)
                if inputs.count == argumentCount {
                    inputTypes.append(contentsOf: inputs)
                    ignoredReturnTypes.append(function.returnType)
                    continue
                }
            }
            inputTypes.append(parameter)
        }
        guard !ignoredReturnTypes.isEmpty else { return [] }
        return Set(typeVarBySymbol.compactMap { symbol, variable in
            let relevantParameter = [symbol: variable]
            func mentionsParameter(_ type: TypeID) -> Bool {
                containsTypeVariable(type, typeVarBySymbol: relevantParameter, typeSystem: typeSystem)
            }
            return ignoredReturnTypes.contains(where: mentionsParameter)
                && !inputTypes.contains(where: mentionsParameter) ? variable : nil
        })
    }

    private func removingEchoedLambdaInputs(
        argType: TypeID,
        paramType: TypeID,
        annotatedInputs: [Bool],
        typeSystem: TypeSystem
    ) -> (TypeID, TypeID) {
        guard case let .functionType(argFunction) = typeSystem.kind(of: argType),
              let paramFunction = typeSystem.nominalFunctionType(for: paramType) ?? {
                  if case let .functionType(function) = typeSystem.kind(of: paramType) { return function }
                  return nil
              }()
        else {
            return (argType, paramType)
        }
        let argInputs = argFunction.contextReceivers
            + (argFunction.receiver.map { [$0] } ?? []) + argFunction.params
        let paramInputs = paramFunction.contextReceivers
            + (paramFunction.receiver.map { [$0] } ?? []) + paramFunction.params
        guard argInputs.count == paramInputs.count else {
            return (argType, paramType)
        }
        let firstDeclaredInput = argInputs.count - annotatedInputs.count
        let evidence = argInputs.indices.filter { index in
            let isAnnotated = annotatedInputs.indices.contains(index - firstDeclaredInput)
                && annotatedInputs[index - firstDeclaredInput]
            return isAnnotated || argInputs[index] != paramInputs[index]
        }
        guard evidence.count != argInputs.count else {
            return (argType, paramType)
        }
        func keepingEvidence(_ function: FunctionType, inputs: [TypeID]) -> TypeID {
            typeSystem.make(.functionType(FunctionType(
                params: evidence.map { inputs[$0] },
                returnType: function.returnType,
                isSuspend: function.isSuspend,
                isCallableReference: function.isCallableReference,
                nullability: function.nullability,
                throws: function.throws
            )))
        }
        return (
            keepingEvidence(argFunction, inputs: argInputs),
            keepingEvidence(paramFunction, inputs: paramInputs)
        )
    }

    private func appendLambdaInputConstraintsIgnoringReturn(
        to constraints: inout [VariableConstraint],
        argType: TypeID,
        paramType: TypeID,
        typeVarBySymbol: [SymbolID: TypeVarID],
        typeSystem: TypeSystem,
        blameRange: SourceRange
    ) -> Bool {
        guard case let .functionType(argFunction) = typeSystem.kind(of: argType),
              case let .functionType(paramFunction) = typeSystem.kind(of: paramType),
              // Non-suspend arguments satisfy suspend parameters
              // (`() -> T <: suspend () -> T`), not the reverse.
              paramFunction.isSuspend || !argFunction.isSuspend
        else {
            return false
        }

        // Context receivers and a receiver fold into the leading parameter
        // list (`context(C) (A) -> B`, `C.(A) -> B`, `(C, A) -> B` share one
        // shape), matching decomposeSubtypeConstraintImpl's effective
        // parameter pairing (KUU-4098).
        let argInputs = argFunction.contextReceivers
            + (argFunction.receiver.map { [$0] } ?? []) + argFunction.params
        let paramInputs = paramFunction.contextReceivers
            + (paramFunction.receiver.map { [$0] } ?? []) + paramFunction.params
        guard argInputs.count == paramInputs.count else {
            return false
        }

        // Function type parameters are contravariant — flip direction
        // (matching decomposeSubtypeConstraintImpl in Resolution+TypeConstraints.swift).
        for (argParameter, paramParameter) in zip(argInputs, paramInputs) {
            constraints.append(contentsOf: decomposeSubtypeConstraint(
                subtype: paramParameter,
                supertype: argParameter,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: typeSystem,
                blameRange: blameRange
            ))
        }
        return true
    }

    private func solveConstraints(
        _ constraints: [VariableConstraint],
        solver: ConstraintSolver,
        typeSystem: TypeSystem
    ) -> ConstraintSolveResult {
        let varsToSolve = usedTypeVariables(from: constraints)
        if varsToSolve.isEmpty {
            for constraint in constraints
            where !isConstraintSatisfiedWithoutVariables(constraint, typeSystem: typeSystem) {
                // A call-argument constraint failing without inference
                // variables is an argument/parameter type mismatch — the
                // single-candidate diagnostic upstream reports as
                // ARGUMENT_TYPE_MISMATCH (KUU-3953).
                if constraint.origin == .callArgument {
                    return .constraintFailure(Diagnostic(
                        severity: .error,
                        code: "KSWIFTK-SEMA-0473",
                        message: "Argument type mismatch.",
                        primaryRange: constraint.blameRange,
                        secondaryRanges: []
                    ))
                }
                return .rejected
            }
            return .success([:])
        }
        let solution = solver.solve(
            vars: varsToSolve,
            constraints: constraints,
            typeSystem: typeSystem
        )
        if solution.isSuccess {
            return .success(solution.substitution)
        }
        if let failure = solution.failure {
            return .constraintFailure(failure)
        }
        return .rejected
    }

    private func inputConstrainedTypeVariables(in constraints: [VariableConstraint]) -> Set<TypeVarID> {
        var variables: Set<TypeVarID> = []
        for constraint in constraints {
            if case let .variable(variable) = constraint.left {
                variables.insert(variable)
            }
            if case let .variable(variable) = constraint.right {
                variables.insert(variable)
            }
        }
        return variables
    }

    private func replacingInputVariables(
        in operand: ConstraintOperand,
        constrainedVariables: Set<TypeVarID>,
        substitution: [TypeVarID: TypeID]
    ) -> ConstraintOperand? {
        guard case let .variable(variable) = operand,
              constrainedVariables.contains(variable)
        else {
            return operand
        }
        guard let type = substitution[variable], type != .invalid else {
            return nil
        }
        return .type(type)
    }

    private func isVariable(_ operand: ConstraintOperand) -> Bool {
        if case .variable = operand { return true }
        return false
    }

    private func selectResult(
        from evaluation: CandidateEvaluationBatch,
        call: CallExpr,
        typeSystem: TypeSystem,
        preserveMemberExtensionAmbiguity: Bool,
        preferInferredArguments: Bool
    ) -> ResolvedCall {
        let viable = evaluation.viable
        let context = OverloadSelectionContext(
            resolver: self,
            candidates: viable,
            call: call,
            typeSystem: typeSystem,
            preserveMemberExtensionAmbiguity: preserveMemberExtensionAmbiguity,
            preferInferredArguments: preferInferredArguments
        )
        let decision = withUnsafePointer(to: context) { context in
            LeanParser.selectOverload(
                candidateCount: viable.count,
                argumentCount: call.args.count,
                context: context,
                query: { context, kind, left, right, position in
                    context.assumingMemoryBound(to: OverloadSelectionContext.self).pointee
                        .query(kind, left: left, right: right, position: position)
                }
            )
        }
        switch decision {
        case .noCandidates:
            if let first = evaluation.failures.first {
                // A mapped candidate with a mismatched supplied argument
                // gives a more relevant error than another overload missing a
                // required parameter. Keep the existing failure order and
                // operator filtering for every other case.
                let diagnostic = first.code == "KSWIFTK-SEMA-0480"
                    ? evaluation.failures.first(where: { $0.code == "KSWIFTK-SEMA-0473" }) ?? first
                    : first
                return ResolvedCall(
                    chosenCallee: nil,
                    substitutedTypeArguments: [:],
                    parameterMapping: [:],
                    diagnostic: diagnostic
                )
            }
            return errorResult(
                code: "KSWIFTK-SEMA-0002",
                message: "No viable overload found for call.",
                range: call.range
            )
        case .ambiguous:
            return errorResult(
                code: "KSWIFTK-SEMA-0003",
                message: "Ambiguous overload resolution.",
                range: call.range,
                secondaryRanges: candidateDeclSites(viable, typeSystem: typeSystem)
            )
        case let .winner(index):
            return viable[index].toResolvedCall()
        case nil:
            fatalError("Lean overload selection failed")
        }
    }

    /// ARCH-031: declaration sites of the ambiguous overload candidates,
    /// deduplicated and sorted by source position so diagnostics stay
    /// deterministic.
    private func candidateDeclSites(
        _ candidates: [ViableCandidate],
        typeSystem: TypeSystem
    ) -> [SourceRange] {
        typeSystem.symbolTable?.sortedDeclSites(of: candidates.map(\.symbol)) ?? []
    }

    private func errorResult(
        code: String,
        message: String,
        range: SourceRange,
        secondaryRanges: [SourceRange] = []
    ) -> ResolvedCall {
        ResolvedCall(
            chosenCallee: nil,
            substitutedTypeArguments: [:],
            parameterMapping: [:],
            diagnostic: Diagnostic(
                severity: .error,
                code: code,
                message: message,
                primaryRange: range,
                secondaryRanges: secondaryRanges
            )
        )
    }

    private struct ViableCandidate {
        let symbol: SymbolID
        let signature: FunctionSignature
        let instantiatedReceiverType: TypeID?
        let instantiatedParameterTypes: [TypeID]
        let substitutedTypeArguments: [TypeVarID: TypeID]
        let parameterMapping: [Int: Int]
        let contextParameterArgumentMapping: [Int: Int]
        let defaultArgumentOwner: SymbolID?
        let effectiveDefaultValues: [Bool]
        let usesVararg: Bool
        let isLowPriorityInOverloadResolution: Bool

        func toResolvedCall() -> ResolvedCall {
            ResolvedCall(
                chosenCallee: symbol,
                substitutedTypeArguments: substitutedTypeArguments,
                parameterMapping: parameterMapping,
                contextParameterArgumentMapping: contextParameterArgumentMapping,
                diagnostic: nil,
                defaultArgumentOwner: defaultArgumentOwner
            )
        }

        func toProbedCallCandidate() -> ProbedCallCandidate {
            ProbedCallCandidate(symbol: symbol)
        }
    }

    /// The ordered outcomes of one evaluation pass. Selection must read viable
    /// candidates and their diagnostics from the same pass, including recovery.
    private struct CandidateEvaluationBatch {
        let viable: [ViableCandidate]
        let failures: [Diagnostic]
    }

    private enum CandidateEvaluation {
        case viable(ViableCandidate)
        case constraintFailure(Diagnostic)
        case rejected
    }

    private enum ConstraintSolveResult {
        case success([TypeVarID: TypeID])
        case constraintFailure(Diagnostic)
        case rejected
    }

    private struct OverloadSelectionContext {
        private enum Query: UInt8 {
            case candidate = 0
            case adaptationSpecificity = 1
            case naturallySatisfied = 2
            case collapsibleMember = 3
            case equivalentParameters = 4
            case strictlyBetterParameters = 5
            case equivalentParameterTieBreak = 6
            case sharedDeclaredParameterCount = 7
            case declaredParameter = 8
            case functionArgumentParameters = 9
        }

        let resolver: OverloadResolver
        let candidates: [ViableCandidate]
        let call: CallExpr
        let typeSystem: TypeSystem
        let preserveMemberExtensionAmbiguity: Bool
        let preferInferredArguments: Bool

        func query(_ kind: UInt8, left: Int, right: Int, position: Int) -> UInt64 {
            guard let kind = Query(rawValue: kind) else {
                preconditionFailure("Invalid Lean overload-selection query")
            }
            let candidate = candidates[left]
            switch kind {
            case .candidate:
                // Flip the sign bit to preserve signed SymbolID order in Lean's unsigned key.
                let symbol = UInt32(bitPattern: candidate.symbol.rawValue ^ Int32.min)
                let lowPriority: UInt64 = candidate.isLowPriorityInOverloadResolution ? 1 : 0
                let synthetic: UInt64 = typeSystem.symbolTable?.symbol(candidate.symbol)?.flags.contains(.synthetic) == true ? 2 : 0
                return (UInt64(symbol) << 2) | lowPriority | synthetic
            case .adaptationSpecificity:
                switch resolver.adaptationSpecificity(candidate, than: candidates[right], call: call, typeSystem: typeSystem) {
                case .some(true): return 1
                case .some(false): return 2
                case nil: return 0
                }
            case .naturallySatisfied:
                return preferInferredArguments && isNaturallySatisfied(candidate) ? 1 : 0
            case .collapsibleMember:
                // Imported singleton members are independently bound callables.
                let symbol = candidate.symbol
                if resolver.omittedDefaultCount(candidate) > 0,
                   let owner = typeSystem.symbolTable?.parentSymbol(for: symbol),
                   candidates.contains(where: {
                       $0.instantiatedParameterTypes == candidate.instantiatedParameterTypes
                           && $0.signature.parameterTypes != candidate.signature.parameterTypes
                           && typeSystem.symbolTable?.parentSymbol(for: $0.symbol) == owner
                   }) {
                    return 0
                }
                return !call.boundObjectDispatchReceiverCandidates.contains(symbol)
                    && (!preserveMemberExtensionAmbiguity || typeSystem.symbolTable?.memberExtensionOwnerSymbol(for: symbol) == nil)
                    && resolver.isNominalMemberFunction(symbol, typeSystem: typeSystem) ? 1 : 0
            case .equivalentParameters:
                let lhsTypes = candidate.instantiatedParameterTypes
                let rhsTypes = candidates[right].instantiatedParameterTypes
                guard lhsTypes.count == rhsTypes.count else { return 0 }
                return zip(lhsTypes, rhsTypes).allSatisfy {
                    $0 == $1 || (typeSystem.isSubtype($0, $1) && typeSystem.isSubtype($1, $0))
                } ? 1 : 0
            case .strictlyBetterParameters:
                return resolver.hasStrictlyBetterParameters(candidate, than: candidates[right], call: call, typeSystem: typeSystem) ? 1 : 0
            case .equivalentParameterTieBreak:
                return resolver.breaksEquivalentParameterTie(candidate, than: candidates[right], typeSystem: typeSystem) ? 1 : 0
            case .sharedDeclaredParameterCount:
                let count = candidate.signature.parameterTypes.count
                return count == candidates[right].signature.parameterTypes.count ? UInt64(count) : 0
            case .declaredParameter:
                let lhs = candidate.signature.parameterTypes[position]
                let rhs = candidates[right].signature.parameterTypes[position]
                if lhs == rhs { return 16 }
                return parameterKinds(lhs, rhs)
            case .functionArgumentParameters:
                let other = candidates[right]
                guard case .functionType = typeSystem.kind(of: call.args[position].type),
                      let lhs = candidate.parameterMapping[position],
                      let rhs = other.parameterMapping[position],
                      candidate.signature.parameterTypes.indices.contains(lhs),
                      other.signature.parameterTypes.indices.contains(rhs)
                else {
                    return 0
                }
                return parameterKinds(candidate.signature.parameterTypes[lhs], other.signature.parameterTypes[rhs])
            }
        }

        // Each parameter uses two bits. The identity flag is bit 4.
        private func parameterKinds(_ lhs: TypeID, _ rhs: TypeID) -> UInt64 {
            func kind(_ type: TypeID) -> UInt64 {
                switch typeSystem.kind(of: typeSystem.makeNonNullable(type)) {
                case .typeParam: 1
                case .functionType: 2
                default: 0
                }
            }
            return kind(lhs) | (kind(rhs) << 2)
        }

        // The original argument type may need candidate-specific reinference to fit.
        private func isNaturallySatisfied(_ candidate: ViableCandidate) -> Bool {
            call.args.indices.allSatisfy { argIndex in
                guard let parameterIndex = candidate.parameterMapping[argIndex],
                      candidate.instantiatedParameterTypes.indices.contains(argIndex),
                      candidate.signature.valueParameterIsVararg.indices.contains(parameterIndex),
                      !candidate.signature.valueParameterIsVararg[parameterIndex]
                else {
                    return true
                }
                let argumentType = call.args[argIndex].type
                return argumentType == typeSystem.errorType
                    || typeSystem.isSubtype(argumentType, candidate.instantiatedParameterTypes[argIndex])
            }
        }
    }

    /// True when `symbol` is a function declared directly inside a nominal
    /// (class/interface/object) — as opposed to a package-scope extension or a
    /// local function — so multiple copies reached via supertypes denote the
    /// same unified Kotlin member.
    private func isNominalMemberFunction(
        _ symbol: SymbolID,
        typeSystem: TypeSystem
    ) -> Bool {
        guard let symbols = typeSystem.symbolTable,
              let declaration = symbols.symbol(symbol),
              let parentID = symbols.parentSymbol(for: symbol),
              let parent = symbols.symbol(parentID),
              declaration.fqName == parent.fqName + [declaration.name]
        else {
            return false
        }
        return parent.kind == .class
            || parent.kind == .interface
            || parent.kind == .object
            || parent.kind == .enumClass
            || parent.kind == .annotationClass
    }

    private func isZeroArgumentJVMFunctionalInterface(_ type: TypeID, symbols: SymbolTable, types: TypeSystem) -> Bool {
        guard case let .classType(nominal) = types.kind(of: type),
              symbols.symbol(nominal.classSymbol)?.flags.contains(.funInterface) == true,
              let method = TypeCheckHelpers().effectiveSamAbstractMethod(for: nominal.classSymbol, symbols: symbols, types: types),
              let signature = symbols.functionSignature(for: method)
        else { return false }
        return signature.parameterTypes.isEmpty
    }

    private func adaptationSpecificity(
        _ lhs: ViableCandidate,
        than rhs: ViableCandidate,
        call: CallExpr,
        typeSystem: TypeSystem
    ) -> Bool? {
        // Kotlin prefers the callable overload that accepts the function value
        // without adaptation. Keep nominal overloads (for example SAM versus
        // Any) on the usual rules.
        var prefersFunctionParameter = false
        for (index, pair) in zip(lhs.instantiatedParameterTypes, rhs.instantiatedParameterTypes).enumerated() {
            let lhsIsFunction: Bool = if case .functionType = typeSystem.kind(of: pair.0) { true } else { false }
            let rhsIsFunction: Bool = if case .functionType = typeSystem.kind(of: pair.1) { true } else { false }
            if lhsIsFunction, rhsIsFunction {
                let lhsRequiresSuspendConversion = typeSystem.suspendConversionType(
                    from: call.args[index].type,
                    to: pair.0
                ) != nil
                let rhsRequiresSuspendConversion = typeSystem.suspendConversionType(
                    from: call.args[index].type,
                    to: pair.1
                ) != nil
                if lhsRequiresSuspendConversion != rhsRequiresSuspendConversion {
                    if lhsRequiresSuspendConversion {
                        return false
                    }
                    prefersFunctionParameter = true
                }
            }
            guard case .functionType = typeSystem.kind(of: call.args[index].type) else { continue }
            func isSam(_ type: TypeID) -> Bool {
                guard case let .classType(nominal) = typeSystem.kind(of: type) else { return false }
                return typeSystem.symbolTable?.symbol(nominal.classSymbol)?.flags.contains(.funInterface) == true
            }
            if lhsIsFunction, isSam(pair.1) { prefersFunctionParameter = true }
            if rhsIsFunction, isSam(pair.0) { return false }
        }
        if prefersFunctionParameter { return true }

        // JVM overloads often provide Runnable plus a generic Callable sibling.
        // Prefer the non-generic callable for a bare lambda, as both SAM
        // conversions have the same parameter shape before its body is checked.
        if let symbols = typeSystem.symbolTable,
           symbols.isJVMJavaMethod(lhs.symbol), symbols.isJVMJavaMethod(rhs.symbol),
           lhs.instantiatedParameterTypes.count == 1, rhs.instantiatedParameterTypes.count == 1,
           call.args.count == 1, case .functionType = typeSystem.kind(of: call.args[0].type),
           isZeroArgumentJVMFunctionalInterface(lhs.instantiatedParameterTypes[0], symbols: symbols, types: typeSystem),
           isZeroArgumentJVMFunctionalInterface(rhs.instantiatedParameterTypes[0], symbols: symbols, types: typeSystem)
        {
            let lhsGeneric = lhs.signature.typeParameterSymbols.count > lhs.signature.classTypeParameterCount
            let rhsGeneric = rhs.signature.typeParameterSymbols.count > rhs.signature.classTypeParameterCount
            if lhsGeneric != rhsGeneric {
                // A generic candidate whose SAM parameter type is a subtype
                // of the non-generic sibling is still the more specific
                // overload — a derived SAM (Special<T> : Callable<T>) must
                // win over its base SAM.
                func samInherits(_ a: TypeID, _ b: TypeID) -> Bool {
                    guard case let .classType(na) = typeSystem.kind(of: a),
                          case let .classType(nb) = typeSystem.kind(of: b) else { return false }
                    var visited: Set<SymbolID> = [na.classSymbol]
                    var queue = symbols.directSupertypes(for: na.classSymbol)
                    while let current = queue.popLast() {
                        if current == nb.classSymbol { return true }
                        guard visited.insert(current).inserted else { continue }
                        queue.append(contentsOf: symbols.directSupertypes(for: current))
                    }
                    return false
                }
                if lhsGeneric, samInherits(lhs.instantiatedParameterTypes[0], rhs.instantiatedParameterTypes[0]) { return true }
                if rhsGeneric, samInherits(rhs.instantiatedParameterTypes[0], lhs.instantiatedParameterTypes[0]) { return false }
                return !lhsGeneric
            }
        }

        return nil
    }

    private func hasStrictlyBetterParameters(
        _ lhs: ViableCandidate,
        than rhs: ViableCandidate,
        call: CallExpr,
        typeSystem: TypeSystem
    ) -> Bool {
        // Extension receivers are non-default parameters of both declarations.
        // A candidate with narrower value parameters cannot forward those
        // arguments if its receiver cannot also be forwarded. Dispatch receivers
        // of ordinary members are not part of this comparison.
        if let lhsReceiver = lhs.instantiatedReceiverType,
           let rhsReceiver = rhs.instantiatedReceiverType,
           lhsReceiver != rhsReceiver,
           isExtension(lhs, typeSystem: typeSystem),
           isExtension(rhs, typeSystem: typeSystem),
           !typeSystem.isSubtype(lhsReceiver, rhsReceiver)
        {
            return false
        }
        let lhsTypes = lhs.instantiatedParameterTypes
        let rhsTypes = rhs.instantiatedParameterTypes
        return lhsTypes != rhsTypes && isMoreSpecific(lhsTypes, than: rhsTypes, call: call, typeSystem: typeSystem)
    }

    private func isExtension(_ candidate: ViableCandidate, typeSystem: TypeSystem) -> Bool {
        candidate.instantiatedReceiverType != nil
            && (!isNominalMemberFunction(candidate.symbol, typeSystem: typeSystem)
                || typeSystem.symbolTable?.memberExtensionOwnerSymbol(for: candidate.symbol) != nil)
    }

    private func breaksEquivalentParameterTie(
        _ lhs: ViableCandidate,
        than rhs: ViableCandidate,
        typeSystem: TypeSystem
    ) -> Bool {
        // A context-only local function and an extension can both consume the
        // same implicit receiver. When their single context type and extension
        // receiver are equivalent, prefer the context function for a bare call.
        if hasEquivalentContextParameterAndReceiver(lhs, rhs, typeSystem: typeSystem) {
            return true
        }
        if hasEquivalentContextParameterAndReceiver(rhs, lhs, typeSystem: typeSystem) {
            return false
        }
        var unrelatedExtensionReceivers = false
        if let lhsReceiver = lhs.instantiatedReceiverType,
           let rhsReceiver = rhs.instantiatedReceiverType,
           lhsReceiver != rhsReceiver
        {
            let comparesExtensionReceivers = isExtension(lhs, typeSystem: typeSystem)
                && isExtension(rhs, typeSystem: typeSystem)
            if comparesExtensionReceivers
                || (lhs.instantiatedParameterTypes == rhs.instantiatedParameterTypes
                    && lhs.usesVararg == rhs.usesVararg
                    && omittedDefaultCount(lhs) == omittedDefaultCount(rhs))
            {
                let lhsReceiverSubRhs = typeSystem.isSubtype(lhsReceiver, rhsReceiver)
                let rhsReceiverSubLhs = typeSystem.isSubtype(rhsReceiver, lhsReceiver)
                if lhsReceiverSubRhs != rhsReceiverSubLhs {
                    return lhsReceiverSubRhs
                }
                unrelatedExtensionReceivers = comparesExtensionReceivers && !lhsReceiverSubRhs
            }
        }
        let lhsHasTypeParameter = signatureContainsTypeParameter(lhs.signature, typeSystem: typeSystem)
        let rhsHasTypeParameter = signatureContainsTypeParameter(rhs.signature, typeSystem: typeSystem)
        if lhsHasTypeParameter != rhsHasTypeParameter {
            return !lhsHasTypeParameter
        }
        // Defaults and varargs only break a tie between mutually forwardable
        // candidates, not between overloads on unrelated extension receivers.
        if unrelatedExtensionReceivers { return false }
        let lhsOwnTypeParamCount = lhs.signature.typeParameterSymbols.count - lhs.signature.classTypeParameterCount
        let rhsOwnTypeParamCount = rhs.signature.typeParameterSymbols.count - rhs.signature.classTypeParameterCount
        if lhsOwnTypeParamCount != rhsOwnTypeParamCount {
            return lhsOwnTypeParamCount < rhsOwnTypeParamCount
        }
        if hasMoreSpecificTypeParameterBounds(lhs.signature, than: rhs.signature, typeSystem: typeSystem) {
            return true
        }
        if lhs.usesVararg != rhs.usesVararg {
            return !lhs.usesVararg
        }
        return omittedDefaultCount(lhs) < omittedDefaultCount(rhs)
    }

    private func omittedDefaultCount(_ candidate: ViableCandidate) -> Int {
        let defaults = candidate.effectiveDefaultValues
        guard defaults.contains(true) else { return 0 }
        let bound = Set(candidate.parameterMapping.values)
        return defaults.enumerated().reduce(into: 0) { count, parameter in
            if parameter.element && !bound.contains(parameter.offset) {
                count += 1
            }
        }
    }

    private func hasEquivalentContextParameterAndReceiver(
        _ contextCandidate: ViableCandidate,
        _ extensionCandidate: ViableCandidate,
        typeSystem: TypeSystem
    ) -> Bool {
        guard contextCandidate.signature.receiverType == nil,
              contextCandidate.signature.contextParameterTypes.count == 1,
              extensionCandidate.signature.contextParameterTypes.isEmpty,
              let receiverType = extensionCandidate.instantiatedReceiverType
        else {
            return false
        }
        let signature = contextCandidate.signature
        let contextType = typeSystem.substituteTypeParameters(
            in: signature.contextParameterTypes[0],
            substitution: contextCandidate.substitutedTypeArguments,
            typeVarBySymbol: typeSystem.makeTypeVarBySymbol(signature.typeParameterSymbols)
        )
        return typeSystem.isSubtype(contextType, receiverType)
            && typeSystem.isSubtype(receiverType, contextType)
    }

    private func hasMoreSpecificTypeParameterBounds(
        _ lhs: FunctionSignature,
        than rhs: FunctionSignature,
        typeSystem: TypeSystem
    ) -> Bool {
        guard !lhs.typeParameterSymbols.isEmpty,
              lhs.typeParameterSymbols.count == rhs.typeParameterSymbols.count,
              let symbols = typeSystem.symbolTable
        else { return false }
        let rhsVariables = typeSystem.makeTypeVarBySymbol(rhs.typeParameterSymbols)
        var renaming: [TypeVarID: TypeID] = [:]
        for (left, right) in zip(lhs.typeParameterSymbols, rhs.typeParameterSymbols) {
            guard let variable = rhsVariables[right] else { return false }
            renaming[variable] = typeSystem.make(.typeParam(TypeParamType(symbol: left, nullability: .nonNull)))
        }
        func renamed(_ type: TypeID) -> TypeID {
            typeSystem.substituteTypeParameters(in: type, substitution: renaming, typeVarBySymbol: rhsVariables)
        }
        // Compare bounds only for alpha-equivalent declaration shapes; concrete
        // instantiations alone lose the distinction between T : Any and Comparable<T>.
        guard lhs.parameterTypes == rhs.parameterTypes.map(renamed),
              lhs.receiverType == rhs.receiverType.map(renamed),
              lhs.contextParameterTypes == rhs.contextParameterTypes.map(renamed)
        else { return false }
        func bounds(_ signature: FunctionSignature, _ index: Int) -> [TypeID] {
            let result = inferenceUpperBounds(in: signature, at: index, symbols: symbols)
            return result.isEmpty ? [typeSystem.nullableAnyType] : result
        }
        var strictlyMoreSpecific = false
        for index in lhs.typeParameterSymbols.indices {
            let left = typeSystem.glb(bounds(lhs, index))
            let right = typeSystem.glb(bounds(rhs, index).map(renamed))
            guard typeSystem.isSubtype(left, right) else { return false }
            if !typeSystem.isSubtype(right, left) { strictlyMoreSpecific = true }
        }
        return strictlyMoreSpecific
    }

    private func signatureContainsTypeParameter(
        _ signature: FunctionSignature,
        typeSystem: TypeSystem
    ) -> Bool {
        var typesToCheck: [TypeID] = signature.parameterTypes
        if let receiver = signature.receiverType {
            typesToCheck.append(receiver)
        }
        return typesToCheck.contains { typeSystem.typeContainsAnyTypeParamIncludingCaptured($0) }
    }

    func isMoreSpecific(
        _ lhs: [TypeID],
        than rhs: [TypeID],
        call: CallExpr? = nil,
        typeSystem: TypeSystem
    ) -> Bool {
        if lhs.count != rhs.count {
            return false
        }
        var sawStrict = false
        for (index, pair) in zip(lhs, rhs).enumerated() {
            let (lhsParam, rhsParam) = pair
            let lhsSubRhs = typeSystem.isSubtype(lhsParam, rhsParam)
            if !lhsSubRhs {
                // Kotlin's integer overload preference is not subtyping:
                // Int beats Byte/Short/Long, and Short beats Byte; UInt beats
                // UByte/UShort/ULong, and UShort beats UByte. Both use the same
                // ordering for literal or bottom-typed arguments once applicable.
                // Double similarly beats Float for a bottom-typed argument.
                let arg = call.flatMap { $0.args.indices.contains(index) ? $0.args[index] : nil }
                let signedLiteral = arg?.isSpread == false && arg?.signedIntegerLiteral != nil
                let unsignedLiteral = arg?.isSpread == false && arg?.unsignedIntegerLiteral != nil
                // For one supplied argument and one parameter, no candidate-specific
                // named/default/vararg remapping is needed to relate the operand.
                let isUnmappedBottom: Bool = if lhs.count == 1, call?.args.count == 1,
                                                let arg, !arg.isSpread,
                                                case .nothing = typeSystem.kind(of: arg.type) { true } else { false }
                guard case let .primitive(lhsPrimitive, _) = typeSystem.kind(of: typeSystem.makeNonNullable(lhsParam)),
                      case let .primitive(rhsPrimitive, _) = typeSystem.kind(of: typeSystem.makeNonNullable(rhsParam)),
                      ((signedLiteral || isUnmappedBottom)
                          && ((lhsPrimitive == .int && [.byte, .short, .long].contains(rhsPrimitive))
                              || (lhsPrimitive == .short && rhsPrimitive == .byte)))
                          || ((unsignedLiteral || isUnmappedBottom)
                              && ((lhsPrimitive == .uint && [.ubyte, .ushort, .ulong].contains(rhsPrimitive))
                                  || (lhsPrimitive == .ushort && rhsPrimitive == .ubyte)))
                          || (isUnmappedBottom && lhsPrimitive == .double && rhsPrimitive == .float)
                else { return false }
                sawStrict = true
                continue
            }
            let rhsSubLhs = typeSystem.isSubtype(rhsParam, lhsParam)
            if lhsSubRhs, !rhsSubLhs {
                sawStrict = true
            }
        }
        return sawStrict
    }
}
