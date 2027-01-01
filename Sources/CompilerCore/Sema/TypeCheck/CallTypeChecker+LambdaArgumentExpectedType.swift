
extension CallTypeChecker {
    private struct LambdaParameterCandidate {
        let originalType: TypeID
        let functionType: FunctionType
    }

    func applyExplicitTypeArgs(
        to parameterType: TypeID,
        signature: FunctionSignature,
        candidate: SymbolID,
        explicitTypeArgs: [TypeID],
        sema: SemaModule
    ) -> TypeID {
        guard !explicitTypeArgs.isEmpty, !signature.typeParameterSymbols.isEmpty else {
            return parameterType
        }
        let isConstructor = sema.symbols.symbol(candidate)?.kind == .constructor
        let constructorOwner = isConstructor ? sema.symbols.parentSymbol(for: candidate) : nil
        let enclosingOwnerTypeParameterCount = constructorOwner.map {
            sema.types.enclosingTypeParameterSymbols(for: $0).count
        } ?? 0
        guard let assignmentTargets = LeanParser.explicitTypeArgumentAssignmentTargets(
            argumentValidities: explicitTypeArgs.map { $0 != TypeID.invalid },
            isConstructor: isConstructor,
            hasConstructorOwner: constructorOwner != nil,
            enclosingOwnerTypeParameterCount: enclosingOwnerTypeParameterCount,
            memberClassTypeParameterCount: signature.classTypeParameterCount,
            typeParameterCount: signature.typeParameterSymbols.count
        ) else {
            preconditionFailure("Lean explicit type argument assignment is unavailable")
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        var substitution: [TypeVarID: TypeID] = [:]
        for (idx, explicitTypeArg) in explicitTypeArgs.enumerated() {
            guard let symbolIndex = assignmentTargets[idx] else { continue }
            let sym = signature.typeParameterSymbols[symbolIndex]
            if let typeVar = typeVarBySymbol[sym] {
                substitution[typeVar] = explicitTypeArg
            }
        }
        guard !substitution.isEmpty else { return parameterType }
        return sema.types.substituteTypeParameters(
            in: parameterType,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }

    func applyDispatchReceiverClassTypeArgs(
        to parameterType: TypeID,
        signature: FunctionSignature,
        candidate: SymbolID,
        ctx: TypeInferenceContext
    ) -> TypeID {
        let sema = ctx.sema
        guard sema.symbols.symbol(candidate)?.kind != .constructor,
              signature.classTypeParameterCount > 0,
              let owner = sema.symbols.parentSymbol(for: candidate)
        else { return parameterType }
        let receivers = ctx.implicitReceiverStack.reversed().map(\.type)
            + [ctx.implicitReceiverType].compactMap { $0 }
            + ctx.outerReceiverTypes.reversed().map(\.type)
        for receiver in receivers {
            guard let receiverClass = resolveClassType(receiver, sema: sema),
                  let ownerArgs = sema.types.liftedNominalSupertypeArgs(
                      from: receiverClass.classSymbol,
                      childArgs: receiverClass.args,
                      to: owner
                  ),
                  ownerArgs.count >= signature.classTypeParameterCount
            else { continue }
            let variables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            var substitution: [TypeVarID: TypeID] = [:]
            for (index, symbol) in signature.typeParameterSymbols
                .prefix(signature.classTypeParameterCount)
                .enumerated()
            {
                guard let variable = variables[symbol] else { continue }
                switch ownerArgs[index] {
                case let .invariant(type), let .in(type), let .out(type):
                    substitution[variable] = type
                case .star:
                    break
                }
            }
            return sema.types.substituteTypeParameters(
                in: parameterType, substitution: substitution, typeVarBySymbol: variables
            )
        }
        return parameterType
    }

    func applyReceiverClassTypeArgs(
        to parameterType: TypeID,
        signature: FunctionSignature,
        candidate: SymbolID,
        receiverType: TypeID?,
        classTypeParametersOnly: Bool = false,
        sema: SemaModule
    ) -> TypeID {
        guard sema.symbols.symbol(candidate)?.kind != .constructor,
              !signature.typeParameterSymbols.isEmpty,
              let callSiteReceiverType = receiverType
        else {
            return parameterType
        }

        let declaredReceiverClass = signature.receiverType.flatMap { resolveClassType($0, sema: sema) }
        let receiverOwner = declaredReceiverClass?.classSymbol ?? sema.symbols.parentSymbol(for: candidate)
        let callSiteClass = resolveClassType(callSiteReceiverType, sema: sema)
            ?? receiverOwner.flatMap {
                receiverClassTypeFromUpperBounds(callSiteReceiverType, matching: $0, sema: sema)
            }
        guard let callSiteClass else { return parameterType }

        let declaredClassArgs: [TypeArg]
        let concreteClassArgs: [TypeArg]
        if let declaredClass = declaredReceiverClass {
            if declaredClass.classSymbol == callSiteClass.classSymbol,
               declaredClass.args.count == callSiteClass.args.count {
                declaredClassArgs = declaredClass.args
                concreteClassArgs = callSiteClass.args
            } else if sema.types.isNominalSubtypeSymbol(callSiteClass.classSymbol, of: declaredClass.classSymbol) {
                declaredClassArgs = declaredClass.args
                guard let lifted = sema.types.liftedNominalSupertypeArgs(
                    from: callSiteClass.classSymbol,
                    childArgs: callSiteClass.args,
                    to: declaredClass.classSymbol
                ), lifted.count == declaredClassArgs.count else {
                    return parameterType
                }
                concreteClassArgs = lifted
            } else {
                return parameterType
            }
        } else if signature.classTypeParameterCount > 0 {
            declaredClassArgs = signature.typeParameterSymbols.prefix(signature.classTypeParameterCount).map {
                .invariant(sema.types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))))
            }
            if let owner = sema.symbols.parentSymbol(for: candidate),
               let lifted = sema.types.liftedNominalSupertypeArgs(
                   from: callSiteClass.classSymbol, childArgs: callSiteClass.args, to: owner
               ), lifted.count >= signature.classTypeParameterCount {
                concreteClassArgs = Array(lifted.prefix(signature.classTypeParameterCount))
            } else if callSiteClass.args.count >= signature.classTypeParameterCount {
                concreteClassArgs = Array(callSiteClass.args.prefix(signature.classTypeParameterCount))
            } else {
                return parameterType
            }
        } else {
            return parameterType
        }

        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        var substitution: [TypeVarID: TypeID] = [:]
        for index in 0 ..< declaredClassArgs.count {
            let declaredArg: TypeID
            switch declaredClassArgs[index] {
            case let .invariant(type), let .out(type), let .in(type):
                declaredArg = type
            case .star:
                continue
            }
            guard case let .typeParam(declaredTypeParam) = sema.types.kind(of: declaredArg),
                  let typeVar = typeVarBySymbol[declaredTypeParam.symbol]
            else {
                continue
            }
            // An extension's own type parameter is only constrained by the
            // receiver (`Array<out T>` accepts `Array<IntArray>` with any
            // `T :> IntArray`), so it must stay open for the other arguments.
            if classTypeParametersOnly,
               !signature.typeParameterSymbols.prefix(signature.classTypeParameterCount)
                   .contains(declaredTypeParam.symbol)
            {
                continue
            }
            substitution[typeVar] = concreteReceiverArgumentType(
                concreteClassArgs[index], declaredTypeParam: declaredTypeParam, sema: sema
            )
        }
        guard !substitution.isEmpty else { return parameterType }
        return sema.types.substituteTypeParameters(
            in: parameterType,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }

    func applyContextualReceiverTypeArgs(
        to declaredParameterType: TypeID,
        signature: FunctionSignature,
        candidate: SymbolID,
        receiverType: TypeID?,
        sema: SemaModule
    ) -> TypeID {
        let parameterType = applyReceiverClassTypeArgs(
            to: declaredParameterType,
            signature: signature,
            candidate: candidate,
            receiverType: receiverType,
            classTypeParametersOnly: true,
            sema: sema
        )
        guard sema.symbols.symbol(candidate)?.kind != .constructor,
              signature.classTypeParameterCount < signature.typeParameterSymbols.count,
              let callSiteReceiverType = receiverType,
              let declaredReceiver = signature.receiverType,
              let declaredClass = resolveClassType(declaredReceiver, sema: sema)
        else {
            return parameterType
        }
        let callSiteClass = resolveClassType(callSiteReceiverType, sema: sema)
            ?? receiverClassTypeFromUpperBounds(
                callSiteReceiverType, matching: declaredClass.classSymbol, sema: sema
            )
        guard let callSiteClass else { return parameterType }

        let concreteClassArgs: [TypeArg]
        if callSiteClass.classSymbol == declaredClass.classSymbol,
           callSiteClass.args.count == declaredClass.args.count {
            concreteClassArgs = callSiteClass.args
        } else if sema.types.isNominalSubtypeSymbol(callSiteClass.classSymbol, of: declaredClass.classSymbol),
                  let lifted = sema.types.liftedNominalSupertypeArgs(
                      from: callSiteClass.classSymbol,
                      childArgs: callSiteClass.args,
                      to: declaredClass.classSymbol
                  ),
                  lifted.count == declaredClass.args.count {
            concreteClassArgs = lifted
        } else {
            return parameterType
        }

        let declaredClassArgs = declaredClass.args
        let functionTypeParameterSymbols = Set(
            signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount)
        )
        let variances = sema.types.normalizedNominalVariances(
            for: declaredClass.classSymbol, arity: declaredClassArgs.count
        )
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        var substitution: [TypeVarID: TypeID] = [:]
        for index in 0 ..< declaredClassArgs.count {
            let declaredVariance = variances[index]
            let projection = sema.types.composedProjection(
                declarationVariance: declaredVariance, useSite: declaredClassArgs[index]
            )
            let declaredArg: TypeID
            switch projection {
            case let .invariant(type), let .in(type):
                declaredArg = type
            case .out, .star, .invalid:
                continue
            }
            guard case let .typeParam(declaredTypeParam) = sema.types.kind(of: declaredArg),
                  functionTypeParameterSymbols.contains(declaredTypeParam.symbol),
                  let typeVar = typeVarBySymbol[declaredTypeParam.symbol]
            else {
                continue
            }
            substitution[typeVar] = concreteReceiverArgumentType(
                concreteClassArgs[index], declaredTypeParam: declaredTypeParam, sema: sema
            )
        }
        guard !substitution.isEmpty else { return parameterType }
        return sema.types.substituteTypeParameters(
            in: parameterType,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }

    private func concreteReceiverArgumentType(
        _ argument: TypeArg,
        declaredTypeParam: TypeParamType,
        sema: SemaModule
    ) -> TypeID {
        var concreteType: TypeID
        switch argument {
        case let .invariant(type), let .out(type), let .in(type):
            concreteType = type
        case .star:
            let bounds = sema.symbols.typeParameterUpperBounds(for: declaredTypeParam.symbol)
            concreteType = bounds.isEmpty ? sema.types.nullableAnyType : sema.types.glb(bounds)
        }
        // A nullable declared argument owns its `?`: matching `C<T?>`
        // against `C<X?>` determines `T` only up to `{X, X?}`, mirroring
        // the `X <: T` bound `decomposeSubtypeConstraintImpl` derives
        // from `X? <: T?` (KUU-3976). When every upper bound of `T` is
        // non-nullable (`T : Any`), `X` is the unique solution, so the
        // substituted types must use it: binding `X?` here would violate
        // the bound once it reaches the argument check. When a bound
        // still admits null (`T : Any?`), the whole `X?` argument stays —
        // it matches the variable Kotlin's `Nothing? <: T` picks.
        if declaredTypeParam.nullability == .nullable {
            let bounds = sema.symbols.typeParameterUpperBounds(for: declaredTypeParam.symbol)
            if !bounds.isEmpty,
               bounds.allSatisfy({ sema.types.nullability(of: $0) == .nonNull })
            {
                concreteType = sema.types.makeNonNullable(concreteType)
            }
        }
        return concreteType
    }

    private func receiverClassTypeFromUpperBounds(
        _ receiverType: TypeID,
        matching receiverOwner: SymbolID,
        sema: SemaModule
    ) -> ClassType? {
        var pending = [receiverType]
        var visitedTypes: Set<TypeID> = []
        while let current = pending.popLast() {
            let readable = sema.types.makeNonNullable(sema.types.capturedReadableUpperBound(of: current))
            guard visitedTypes.insert(readable).inserted else { continue }
            switch sema.types.kind(of: readable) {
            case .classType:
                guard let nominal = resolveClassType(readable, sema: sema),
                      nominal.classSymbol == receiverOwner
                          || sema.types.isNominalSubtypeSymbol(nominal.classSymbol, of: receiverOwner)
                else {
                    continue
                }
                return nominal
            case let .typeParam(parameter):
                let bounds = parameter.capture.map { [$0.upper] }
                    ?? sema.symbols.typeParameterUpperBounds(for: parameter.symbol)
                pending.append(contentsOf: bounds.reversed())
            case let .intersection(parts):
                pending.append(contentsOf: parts.reversed())
            default:
                continue
            }
        }
        return nil
    }

    func applyFunctionReceiverTypeArgs(
        to parameterType: TypeID,
        signature: FunctionSignature,
        receiverType: TypeID?,
        sema: SemaModule
    ) -> TypeID {
        guard let receiverType,
              let declaredReceiver = signature.receiverType,
              !signature.typeParameterSymbols.isEmpty
        else {
            return parameterType
        }
        let nonNullDeclaredReceiver = sema.types.makeNonNullable(declaredReceiver)
        guard case let .typeParam(receiverTypeParam) = sema.types.kind(of: nonNullDeclaredReceiver) else {
            return parameterType
        }
        if let index = signature.typeParameterSymbols.firstIndex(of: receiverTypeParam.symbol),
           index < signature.classTypeParameterCount {
            return parameterType
        }
        let substitutionReceiverType = declaredReceiver == nonNullDeclaredReceiver
            ? receiverType
            : sema.types.makeNonNullable(receiverType)
        guard !sema.types.typeContainsTypeParam(substitutionReceiverType, symbol: receiverTypeParam.symbol) else {
            return parameterType
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        guard let typeVar = typeVarBySymbol[receiverTypeParam.symbol] else {
            return parameterType
        }
        let substitution: [TypeVarID: TypeID] = [typeVar: substitutionReceiverType]
        return sema.types.substituteTypeParameters(
            in: parameterType,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }

    private func applyInferredArgumentTypeArgs(
        to parameterType: TypeID,
        signature: FunctionSignature,
        contextualCallResultType: TypeID? = nil,
        inferredNonLambdaArgTypes: [Int: TypeID],
        inferredLambdaInputAnnotations: [Int: [TypeID?]] = [:],
        nonLambdaArgumentTypes: [Int: TypeID] = [:],
        resolver: OverloadResolver?,
        sema: SemaModule
    ) -> TypeID {
        guard let resolver,
              !signature.typeParameterSymbols.isEmpty
        else {
            return parameterType
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        var result = parameterType
        if !inferredNonLambdaArgTypes.isEmpty || !inferredLambdaInputAnnotations.isEmpty {
            var substitution = resolver.probeArgumentTypeSubstitution(
                signature: signature,
                typeVarBySymbol: typeVarBySymbol,
                knownArgumentTypes: inferredNonLambdaArgTypes,
                knownLambdaInputAnnotations: inferredLambdaInputAnnotations,
                typeSystem: sema.types
            )
            // Kotlin fixes only the variables a lambda's input types mention
            // before analysing it; variables occurring solely in the lambda's
            // return type (e.g. `R` in `fold(f: (T) -> R, g: (Throwable) -> R)`)
            // stay open so this lambda's own return type contributes a lower
            // bound to the final solve. Seeding them from a sibling argument's
            // already-inferred type would wrongly pin `R`:
            // `fold({ it + 1 }, { it.message })` would check the second lambda
            // against `(Throwable) -> Int`.
            if case let .functionType(lambdaFunctionType) = sema.types.kind(of: result) {
                let lambdaInputs = lambdaFunctionType.params
                    + lambdaFunctionType.contextReceivers
                    + (lambdaFunctionType.receiver.map { [$0] } ?? [])
                var inputVariables: Set<TypeVarID> = []
                for (symbol, variable) in typeVarBySymbol
                where lambdaInputs.contains(where: {
                    sema.types.typeContainsTypeParam($0, symbol: symbol)
                }) {
                    inputVariables.insert(variable)
                }
                // A return-only variable is still fixed when a plain (non
                // lambda/callable-reference) argument already determines it:
                // `combineInternal`'s `{ arrayOfNulls(flows.size) }` must see
                // `Array<T>` with T bound from `flows`, or the body's own
                // generic call has no expected type to infer its type
                // argument from.
                var returnOnlySafeVariables = Set<TypeVarID>()
                if !nonLambdaArgumentTypes.isEmpty {
                    let nonLambdaSubstitution = resolver.probeArgumentTypeSubstitution(
                        signature: signature,
                        typeVarBySymbol: typeVarBySymbol,
                        knownArgumentTypes: nonLambdaArgumentTypes,
                        typeSystem: sema.types
                    )
                    returnOnlySafeVariables = Set(nonLambdaSubstitution.keys)
                        .subtracting(inputVariables)
                }
                substitution = substitution.filter { variable, type in
                    if inputVariables.contains(variable) { return true }
                    guard returnOnlySafeVariables.contains(variable) else { return false }
                    // A null seed is compatible with any nullable result. Do not fix a
                    // return-only variable to Nothing? before the lambda body can infer it.
                    if case .nothing = sema.types.kind(of: type) { return false }
                    return true
                }
                // A direct null seed supplies only a nullability lower bound.
                // Use the contextual result to type an otherwise bottom-typed
                // lambda input, without widening an invariant argument or an
                // explicitly annotated lambda parameter.
                if let contextualCallResultType,
                   contextualCallResultType != sema.types.errorType,
                   case let .typeParam(resultParameter) = sema.types.kind(of: signature.returnType),
                   resultParameter.nullability == .nonNull,
                   let variable = typeVarBySymbol[resultParameter.symbol],
                   inputVariables.contains(variable),
                   substitution[variable] == sema.types.nullableNothingType,
                   inferredLambdaInputAnnotations.isEmpty,
                   !nonLambdaArgumentTypes.isEmpty,
                   nonLambdaArgumentTypes.contains(where: { index, type in
                       signature.parameterTypes.indices.contains(index)
                           && signature.parameterTypes[index] == signature.returnType
                           && type == sema.types.nullableNothingType
                   }),
                   inferredNonLambdaArgTypes.allSatisfy({ index, type in
                       guard signature.parameterTypes.indices.contains(index) else { return true }
                       let parameter = signature.parameterTypes[index]
                       return !sema.types.typeContainsTypeParam(parameter, symbol: resultParameter.symbol)
                           || (parameter == signature.returnType && type == sema.types.nullableNothingType)
                   }),
                   sema.types.isSubtype(sema.types.nullableNothingType, contextualCallResultType)
                {
                    let bounds = (signature.typeParameterSymbols.firstIndex(of: resultParameter.symbol)
                        .flatMap { index in
                            signature.typeParameterUpperBoundsList.indices.contains(index)
                                ? signature.typeParameterUpperBoundsList[index] : nil
                        } ?? [])
                        + sema.symbols.typeParameterUpperBounds(for: resultParameter.symbol)
                    if bounds.allSatisfy({ sema.types.isSubtype(contextualCallResultType, $0) }) {
                        substitution[variable] = contextualCallResultType
                    }
                }
            }
            if !substitution.isEmpty {
                result = sema.types.substituteTypeParameters(
                    in: result,
                    substitution: substitution,
                    typeVarBySymbol: typeVarBySymbol
                )
            }
        }
        return result
    }

    /// Solve the receiver together with already-known arguments before any
    /// positional receiver hints bind the lambda inputs. A covariant position
    /// supplies a lower bound, not an equality: e.g. both Child types in
    /// Product<ChildA, ChildB> must constrain T in Product<T, T>.
    private func applyReceiverConstraintsToLambdaInputs(
        _ parameterType: TypeID,
        signature: FunctionSignature,
        receiverType: TypeID?,
        inferredNonLambdaArgTypes: [Int: TypeID],
        inferredLambdaInputAnnotations: [Int: [TypeID?]],
        resolver: OverloadResolver?,
        sema: SemaModule
    ) -> TypeID {
        guard let resolver,
              let receiverType,
              let declaredReceiver = signature.receiverType,
              case let .functionType(functionType) = sema.types.kind(of: parameterType)
        else { return parameterType }
        let lambdaInputs = functionType.contextReceivers + functionType.params
            + (functionType.receiver.map { [$0] } ?? [])
        let typeParameters = signature.typeParameterSymbols
        let parameterIndices = Dictionary(uniqueKeysWithValues: typeParameters.enumerated().map { ($1, $0) })
        var receiverSymbols = Set(typeParameters.filter {
            sema.types.typeContainsTypeParam(declaredReceiver, symbol: $0)
        })
        var pending = Array(receiverSymbols)
        // A receiver can bind a lambda input indirectly through a dependent
        // bound; unrelated argument-only bindings belong to the later pass.
        while let symbol = pending.popLast(), let index = parameterIndices[symbol] {
            let bounds = (signature.typeParameterUpperBoundsList.indices.contains(index)
                ? signature.typeParameterUpperBoundsList[index] : [])
                + sema.symbols.typeParameterUpperBounds(for: symbol)
            for related in typeParameters where bounds.contains(where: {
                sema.types.typeContainsTypeParam($0, symbol: related)
            }) {
                if receiverSymbols.insert(related).inserted {
                    pending.append(related)
                }
            }
        }

        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(typeParameters)
        let inputVariables = Set(receiverSymbols.compactMap { symbol -> TypeVarID? in
            guard lambdaInputs.contains(where: { sema.types.typeContainsTypeParam($0, symbol: symbol) }) else {
                return nil
            }
            return typeVarBySymbol[symbol]
        })
        guard !inputVariables.isEmpty else { return parameterType }
        let substitution = resolver.probeArgumentTypeSubstitution(
            signature: signature,
            typeVarBySymbol: typeVarBySymbol,
            knownArgumentTypes: inferredNonLambdaArgTypes,
            knownLambdaInputAnnotations: inferredLambdaInputAnnotations,
            typeSystem: sema.types,
            implicitReceiverType: receiverType
        ).filter { inputVariables.contains($0.key) }
        guard !substitution.isEmpty else { return parameterType }
        func substituted(_ type: TypeID) -> TypeID {
            sema.types.substituteTypeParameters(
                in: type, substitution: substitution, typeVarBySymbol: typeVarBySymbol
            )
        }
        // If an inferred variable occurs on both sides of the function type,
        // it must have the same binding on each side. Leave return-only
        // variables (e.g. R in (T) -> R) open for the lambda body to infer.
        let returnType = sema.types.substituteTypeParameters(
            in: functionType.returnType,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
        return sema.types.make(.functionType(FunctionType(
            contextReceivers: functionType.contextReceivers.map(substituted),
            receiver: functionType.receiver.map(substituted),
            params: functionType.params.map(substituted),
            returnType: returnType,
            isSuspend: functionType.isSuspend,
            isCallableReference: functionType.isCallableReference,
            nullability: functionType.nullability,
            throws: functionType.throws, receiverDslMarkers: functionType.receiverDslMarkers
        )))
    }

    private func contextualCallableParameterType(
        _ parameterType: TypeID,
        signature: FunctionSignature,
        candidate: SymbolID,
        explicitTypeArgs: [TypeID],
        receiverType: TypeID?,
        fixesReceiverBoundInputs: Bool = false,
        contextualCallResultType: TypeID? = nil,
        inferredNonLambdaArgTypes: [Int: TypeID] = [:],
        inferredLambdaInputAnnotations: [Int: [TypeID?]] = [:],
        nonLambdaArgumentTypes: [Int: TypeID] = [:],
        resolver: OverloadResolver? = nil,
        sema: SemaModule
    ) -> TypeID {
        let explicitSubstituted = applyExplicitTypeArgs(
            to: parameterType,
            signature: signature,
            candidate: candidate,
            explicitTypeArgs: explicitTypeArgs,
            sema: sema
        )
        // The dispatch receiver fixes its class arguments; unlike an
        // extension's own inferred variables, they cannot widen to fit a
        // sibling value argument.
        let classSubstituted = if fixesReceiverBoundInputs, signature.classTypeParameterCount > 0 {
            applyReceiverClassTypeArgs(
                to: explicitSubstituted,
                signature: signature,
                candidate: candidate,
                receiverType: receiverType,
                classTypeParametersOnly: true,
                sema: sema
            )
        } else {
            explicitSubstituted
        }
        let constraintSubstituted = if fixesReceiverBoundInputs {
            applyReceiverConstraintsToLambdaInputs(
                classSubstituted,
                signature: signature,
                receiverType: receiverType,
                inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                inferredLambdaInputAnnotations: inferredLambdaInputAnnotations,
                resolver: resolver,
                sema: sema
            )
        } else {
            classSubstituted
        }
        let receiverSubstituted = applyReceiverClassTypeArgs(
            to: constraintSubstituted,
            signature: signature,
            candidate: candidate,
            receiverType: receiverType,
            sema: sema
        )
        let functionReceiverSubstituted = applyFunctionReceiverTypeArgs(
            to: receiverSubstituted,
            signature: signature,
            receiverType: receiverType,
            sema: sema
        )
        return applyInferredArgumentTypeArgs(
            to: functionReceiverSubstituted,
            signature: signature,
            contextualCallResultType: contextualCallResultType,
            inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
            inferredLambdaInputAnnotations: inferredLambdaInputAnnotations,
            nonLambdaArgumentTypes: nonLambdaArgumentTypes,
            resolver: resolver,
            sema: sema
        )
    }

    private func contextualInferenceInputsForLambda(
        at lambdaArgumentIndex: Int,
        args: [CallArgument],
        callRange: SourceRange,
        signature: FunctionSignature,
        inferredNonLambdaArgTypes: [Int: TypeID],
        lambdaInputAnnotations: [TypeID?]?,
        ctx: TypeInferenceContext
    ) -> (argumentTypes: [Int: TypeID], lambdaInputAnnotations: [Int: [TypeID?]], nonLambdaArgumentTypes: [Int: TypeID]) {
        guard let mapping = parameterMappingForCallArguments(
            args, in: signature, callRange: callRange, ctx: ctx
        ) else {
            return ([:], [:], [:])
        }

        let lambdaParameterIndex = mapping[lambdaArgumentIndex]
        let lambdaFunctionType: FunctionType?
        if let lambdaParameterIndex,
           signature.parameterTypes.indices.contains(lambdaParameterIndex),
           case let .functionType(functionType) = ctx.sema.types.kind(
               of: signature.parameterTypes[lambdaParameterIndex]
           ) {
            lambdaFunctionType = functionType
        } else {
            lambdaFunctionType = nil
        }
        let usableAnnotations: [TypeID?]? = if let lambdaInputAnnotations,
                                               let lambdaFunctionType,
                                               lambdaInputAnnotations.count == lambdaFunctionType.params.count,
                                               lambdaInputAnnotations.contains(where: { $0 != nil }) {
            lambdaInputAnnotations
        } else {
            nil
        }

        let constrainedTypeParameters = Set(signature.typeParameterSymbols.filter { symbol in
            guard let usableAnnotations, let lambdaFunctionType else { return false }
            return zip(lambdaFunctionType.params, usableAnnotations).contains { expectedInput, annotation in
                annotation != nil && ctx.sema.types.typeContainsTypeParam(expectedInput, symbol: symbol)
            }
        })

        var argumentTypes: [Int: TypeID] = [:]
        var nonLambdaArgumentTypes: [Int: TypeID] = [:]
        for (argumentIndex, type) in inferredNonLambdaArgTypes {
            guard args.indices.contains(argumentIndex),
                  let parameterIndex = mapping[argumentIndex],
                  signature.parameterTypes.indices.contains(parameterIndex)
            else { continue }
            if usableAnnotations != nil,
               isFlexibleLambdaInferenceArgument(args[argumentIndex].expr, ctx: ctx),
               constrainedTypeParameters.contains(where: { symbol in
                   ctx.sema.types.typeContainsTypeParam(
                       signature.parameterTypes[parameterIndex], symbol: symbol
                   )
               }) {
                continue
            }
            argumentTypes[parameterIndex] = type
            if !isLambdaShapedArgument(args[argumentIndex].expr, ctx: ctx) {
                nonLambdaArgumentTypes[parameterIndex] = type
            }
        }

        let lambdaAnnotationsByParameter: [Int: [TypeID?]]
        if let usableAnnotations, let lambdaParameterIndex {
            lambdaAnnotationsByParameter = [lambdaParameterIndex: usableAnnotations]
        } else {
            lambdaAnnotationsByParameter = [:]
        }
        return (argumentTypes, lambdaAnnotationsByParameter, nonLambdaArgumentTypes)
    }

    private func isLambdaShapedArgument(_ expr: ExprID, ctx: TypeInferenceContext) -> Bool {
        switch ctx.ast.arena.expr(expr) {
        case .lambdaLiteral, .callableRef:
            return true
        case .blockExpr:
            return ctx.ast.arena.isAnonymousFunction(expr)
        default:
            return false
        }
    }

    private func isFlexibleLambdaInferenceArgument(_ expr: ExprID, ctx: TypeInferenceContext) -> Bool {
        switch ctx.ast.arena.expr(expr) {
        case .intLiteral, .uintLiteral, .nullLiteral:
            return true
        case let .unaryExpr(op, operand, _) where op == .unaryPlus || op == .unaryMinus:
            switch ctx.ast.arena.expr(operand) {
            case .intLiteral, .uintLiteral: return true
            default: return false
            }
        default:
            return false
        }
    }

    func annotatedAnonymousFunctionParameterTypeRefs(
        _ expr: ExprID,
        ctx: TypeInferenceContext
    ) -> [TypeRefID?]? {
        guard ctx.ast.arena.isAnonymousFunction(expr),
              case let .blockExpr(statements, _, _) = ctx.ast.arena.expr(expr),
              statements.count == 1,
              let declaration = statements.first,
              case let .localFunDecl(_, receiver, parameters, _, _, _, _, typeParams, _) = ctx.ast.arena.expr(declaration),
              receiver == nil, typeParams.isEmpty,
              ctx.ast.arena.localFunContextReceivers(for: declaration).isEmpty
        else { return nil }
        let refs = parameters.map(\.type)
        return refs.contains(where: { $0 != nil }) ? refs : nil
    }

    func explicitLambdaInputAnnotations(
        at index: Int,
        args: [CallArgument],
        ctx: TypeInferenceContext
    ) -> [TypeID?]? {
        guard args.indices.contains(index) else { return nil }
        let expr = args[index].expr
        if let refs = annotatedAnonymousFunctionParameterTypeRefs(expr, ctx: ctx) {
            return driver.exprChecker.resolveLambdaInputAnnotations(refs, ctx: ctx)
        }
        guard case let .lambdaLiteral(parameters, _, _, _) = ctx.ast.arena.expr(expr),
              ctx.ast.arena.lambdaParamTypeRefs(for: expr)?.contains(where: { $0 != nil }) == true
        else { return nil }
        return driver.exprChecker.resolveLambdaParamAnnotations(
            expr, ctx: ctx, paramCount: parameters.count
        )
    }

    private func fixesReceiverBoundLambdaInputs(
        at index: Int,
        args: [CallArgument],
        explicitTypeArgs: [TypeID],
        ctx: TypeInferenceContext
    ) -> Bool {
        explicitTypeArgs.isEmpty
            && index < args.count
            && ctx.ast.arena.lambdaParamTypeRefs(for: args[index].expr)?.contains(where: { $0 != nil }) != true
            && annotatedAnonymousFunctionParameterTypeRefs(args[index].expr, ctx: ctx) == nil
    }

    func callableReferenceExpectedType(
        at index: Int,
        argumentLabel: InternedString?,
        args: [CallArgument],
        callRange: SourceRange,
        candidates: [SymbolID],
        explicitTypeArgs: [TypeID] = [],
        receiverType: TypeID? = nil,
        inferredNonLambdaArgTypes: [Int: TypeID] = [:],
        resolver: OverloadResolver? = nil,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        var matchingParameterTypes: [TypeID] = []
        for candidate in candidates {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let parameterIndex = parameterIndexForCallArgument(
                      at: index, label: argumentLabel, in: signature, sema: sema
                  ),
                  parameterIndex < signature.parameterTypes.count
            else {
                continue
            }
            let parameterMapping = parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx)
            var knownParameterTypes: [Int: TypeID] = [:]
            for (argumentIndex, type) in inferredNonLambdaArgTypes {
                if let parameterIndex = parameterMapping?[argumentIndex] {
                    knownParameterTypes[parameterIndex] = type
                }
            }
            func contextualType() -> TypeID {
                contextualCallableParameterType(
                    signature.parameterTypes[parameterIndex],
                    signature: signature,
                    candidate: candidate,
                    explicitTypeArgs: explicitTypeArgs,
                    receiverType: receiverType,
                    inferredNonLambdaArgTypes: knownParameterTypes,
                    resolver: resolver,
                    sema: sema
                )
            }
            let parameterType = contextualType()
            if candidates.count == 1 {
                if explicitTypeArgs.isEmpty, args.indices.contains(index),
                   let witness = callableReferenceWitness(
                       for: args[index].expr, parameter: signature.parameterTypes[parameterIndex],
                       provisionalType: parameterType, signature: signature,
                       knownArguments: knownParameterTypes, ctx: ctx
                   ) {
                    knownParameterTypes[parameterIndex] = witness
                    return contextualType()
                }
                return parameterType
            }
            if case .functionType = sema.types.kind(of: parameterType) {
                matchingParameterTypes.append(parameterType)
            } else if driver.helpers.samFunctionType(for: parameterType, sema: sema) != nil {
                matchingParameterTypes.append(parameterType)
            }
        }
        guard let firstType = matchingParameterTypes.first else {
            return nil
        }
        let allSame = matchingParameterTypes.dropFirst().allSatisfy { $0 == firstType }
        return allSame ? firstType : nil
    }

    func lambdaParameterTypeForArgument(
        at index: Int,
        args: [CallArgument],
        callRange: SourceRange,
        in signature: FunctionSignature,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        guard let mapping = parameterMappingForCallArguments(
            args, in: signature, callRange: callRange, ctx: ctx
        ), let parameterIndex = mapping[index],
              signature.parameterTypes.indices.contains(parameterIndex)
        else {
            return nil
        }
        return signature.parameterTypes[parameterIndex]
    }

    func lambdaLiteralExpectedType(
        at index: Int,
        args: [CallArgument],
        callRange: SourceRange,
        candidates: [SymbolID],
        explicitTypeArgs: [TypeID] = [],
        receiverType: TypeID? = nil,
        contextualCallResultType: TypeID? = nil,
        inferredNonLambdaArgTypes: [Int: TypeID] = [:],
        resolver: OverloadResolver? = nil,
        sema: SemaModule,
        ctx: TypeInferenceContext
    ) -> (
        type: TypeID?,
        isInputOnly: Bool,
        blocksRefinement: Bool,
        hasAmbiguousImplicitParameterShape: Bool
    ) {
        let effectiveReceiverType = receiverType ?? ctx.implicitReceiverType
        let lambdaInputAnnotations = explicitLambdaInputAnnotations(at: index, args: args, ctx: ctx)

        // The empty input-only link set cannot match a nonempty candidate
        // list. Preserve the original first lookup's lazy metadata demand.
        if let first = candidates.first {
            _ = sema.symbols.externalLinkName(for: first)
        }

        if candidates.count == 1,
           let substituted = contextualLambdaParameterType(
               at: index, args: args, callRange: callRange, candidate: candidates[0],
               explicitTypeArgs: explicitTypeArgs, receiverType: effectiveReceiverType,
               contextualCallResultType: contextualCallResultType,
               inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
               lambdaInputAnnotations: lambdaInputAnnotations, resolver: resolver,
               fixReceiverBeforeInferenceInputs: false, sema: sema, ctx: ctx
           )
        {
            return (substituted, false, false, false)
        }

        // An explicit type-argument list may prove one ordinary SAM
        // overload's shape even when the other overloads supply conflicting
        // structural lambda hints. Contextualize only the actual mapped SAM
        // lambda, not the entire argument list or overload candidate set.
        if let proved = uniqueExplicitSAMLambdaContextCandidate(
            at: index, args: args, callRange: callRange, candidates: candidates,
            explicitTypeArgs: explicitTypeArgs, receiverType: effectiveReceiverType, ctx: ctx
        ), let substituted = contextualLambdaParameterType(
            at: index, args: args, callRange: callRange, candidate: proved.candidate,
            explicitTypeArgs: explicitTypeArgs, receiverType: effectiveReceiverType,
            contextualCallResultType: contextualCallResultType,
            inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
            lambdaInputAnnotations: lambdaInputAnnotations, resolver: resolver,
            fixReceiverBeforeInferenceInputs: false, sema: sema, ctx: ctx
        ), substituted == proved.expectedType {
            return (substituted, false, false, false)
        }

        let parameterCandidates = lambdaParameterCandidates(
            at: index,
            args: args,
            callRange: callRange,
            candidates: candidates,
            explicitTypeArgs: explicitTypeArgs,
            receiverType: effectiveReceiverType,
            inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
            lambdaInputAnnotations: lambdaInputAnnotations,
            resolver: resolver,
            sema: sema,
            ctx: ctx
        )
        guard !parameterCandidates.isEmpty else {
            return (nil, false, false, false)
        }

        let annotationCompatibleCandidates = parameterCandidates.filter { candidate in
            guard let lambdaInputAnnotations,
                  lambdaInputAnnotations.count == candidate.functionType.params.count
            else {
                return true
            }
            return zip(candidate.functionType.params, lambdaInputAnnotations).allSatisfy { expected, annotation in
                guard let annotation else { return true }
                return sema.types.isSubtype(expected, annotation)
            }
        }
        let contextualCandidates = annotationCompatibleCandidates.isEmpty
            ? parameterCandidates
            : annotationCompatibleCandidates

        if let first = contextualCandidates.first,
           contextualCandidates.dropFirst().allSatisfy({ $0.originalType == first.originalType })
        {
            return (first.originalType, false, false, false)
        }

        guard let sharedType = sharedLambdaInputOnlyType(
            from: contextualCandidates,
            types: sema.types
        ) else {
            let concreteCandidates = contextualCandidates.filter {
                !typeMentionsTypeParameter($0.originalType, sema: sema)
            }
            if let firstConcrete = concreteCandidates.first,
               !concreteCandidates.isEmpty,
               concreteCandidates.dropFirst().allSatisfy({ $0.originalType == firstConcrete.originalType })
            {
                return (firstConcrete.originalType, false, false, false)
            }
            let isImplicitSingleParameterAmbiguous = contextualCandidates.allSatisfy { candidate in
                guard candidate.functionType.params.count == 1,
                      let onlyParam = candidate.functionType.params.first
                else {
                    return false
                }
                return !typeMentionsTypeParameter(onlyParam, sema: sema)
            }
            return (nil, false, contextualCandidates.count > 1, isImplicitSingleParameterAmbiguous)
        }
        return (sharedType, true, false, false)
    }

    private func uniqueExplicitSAMLambdaContextCandidate(
        at index: Int, args: [CallArgument], callRange: SourceRange,
        candidates: [SymbolID], explicitTypeArgs: [TypeID],
        receiverType: TypeID?, ctx: TypeInferenceContext
    ) -> (candidate: SymbolID, expectedType: TypeID)? {
        let sema = ctx.sema
        let types = sema.types
        guard candidates.count > 1, args.count > 1, args.indices.contains(index),
              !explicitTypeArgs.isEmpty,
              explicitTypeArgs.allSatisfy({
                  $0 != TypeID.invalid && !typeContainsErrorType($0, sema: sema)
                      && !types.typeContainsAnyTypeParam($0)
              }),
              receiverType == nil, ctx.implicitReceiverMemberLookupEntries().isEmpty,
              ctx.builderInference == nil, !args.contains(where: \.isSpread),
              case let .lambdaLiteral(parameters, _, _, _) = ctx.ast.arena.expr(args[index].expr),
              !parameters.isEmpty
        else { return nil }

        var matching: (SymbolID, FunctionSignature)?
        for candidate in candidates {
            // With no class-owned, constructor or context parameters, the
            // ordinary resolver's explicit own arity is exactly this count.
            // Any candidate outside that proved domain leaves context alone.
            guard let symbol = sema.symbols.symbol(candidate), symbol.kind == .function,
                  !symbol.flags.contains(.localFunction),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  signature.receiverType == nil, signature.classTypeParameterCount == 0,
                  signature.contextParameterSymbols.isEmpty,
                  signature.contextParameterTypes.isEmpty,
                  signature.contextReceiverTypes.isEmpty,
                  !symbol.fqName.isEmpty
            else { return nil }
            let packagePath = Array(symbol.fqName.dropLast())
            if let parent = sema.symbols.parentSymbol(for: candidate) {
                guard let owner = sema.symbols.symbol(parent),
                      owner.kind == .package, owner.fqName == packagePath
                else { return nil }
            } else if !packagePath.isEmpty {
                // Source headers may omit the package parent edge. Only
                // accept a known package path with no competing owner kind.
                let owners = sema.symbols.lookupAll(fqName: packagePath)
                guard !owners.isEmpty, owners.allSatisfy({
                    sema.symbols.symbol($0)?.kind == .package
                }) else { return nil }
            }
            guard signature.typeParameterSymbols.count == explicitTypeArgs.count else { continue }
            guard matching == nil else { return nil }
            matching = (candidate, signature)
        }
        guard let (candidate, signature) = matching,
              !signature.valueParameterIsVararg.contains(true),
              let mapping = parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx),
              mapping.count == args.count, let slot = mapping[index],
              signature.parameterTypes.indices.contains(slot)
        else { return nil }
        let specialized = applyExplicitTypeArgs(
            to: signature.parameterTypes[slot], signature: signature,
            candidate: candidate, explicitTypeArgs: explicitTypeArgs, sema: sema
        )
        guard !types.typeContainsAnyTypeParam(specialized),
              !typeContainsErrorType(specialized, sema: sema),
              let sam = driver.helpers.samFunctionType(for: specialized, sema: sema),
              sam.receiver == nil, sam.contextReceivers.isEmpty, !sam.isSuspend,
              sam.throws.isEmpty, sam.params.count == parameters.count,
              (sam.params + [sam.returnType]).allSatisfy({
                  !types.typeContainsAnyTypeParam($0) && !typeContainsErrorType($0, sema: sema)
              })
        else { return nil }
        return (candidate, specialized)
    }

    func typeMentionsTypeParameter(_ type: TypeID, sema: SemaModule) -> Bool {
        switch sema.types.kind(of: sema.types.makeNonNullable(type)) {
        case .typeParam:
            return true
        case let .classType(classType):
            return classType.args.contains { arg in
                switch arg {
                case let .invariant(inner), let .out(inner), let .in(inner):
                    typeMentionsTypeParameter(inner, sema: sema)
                case .star:
                    false
                }
            }
        case let .functionType(functionType):
            return functionType.params.contains { typeMentionsTypeParameter($0, sema: sema) }
                || typeMentionsTypeParameter(functionType.returnType, sema: sema)
                || (functionType.receiver.map { typeMentionsTypeParameter($0, sema: sema) } ?? false)
        case let .intersection(members):
            return members.contains { typeMentionsTypeParameter($0, sema: sema) }
        default:
            return false
        }
    }

    private func contextualLambdaParameterType(
        at index: Int, args: [CallArgument], callRange: SourceRange, candidate: SymbolID,
        explicitTypeArgs: [TypeID], receiverType: TypeID?, contextualCallResultType: TypeID?,
        inferredNonLambdaArgTypes: [Int: TypeID], lambdaInputAnnotations: [TypeID?]?,
        resolver: OverloadResolver?, fixReceiverBeforeInferenceInputs: Bool,
        sema: SemaModule, ctx: TypeInferenceContext
    ) -> TypeID? {
        guard let signature = sema.symbols.functionSignature(for: candidate),
              let rawType = lambdaParameterTypeForArgument(
                  at: index, args: args, callRange: callRange, in: signature, ctx: ctx
              )
        else { return nil }

        // The multiple-candidate path originally computes this before
        // gathering inference inputs; the single-candidate path does so after.
        let earlyFix: Bool? = fixReceiverBeforeInferenceInputs
            ? fixesReceiverBoundLambdaInputs(at: index, args: args, explicitTypeArgs: explicitTypeArgs, ctx: ctx)
            : nil
        let inferenceInputs = contextualInferenceInputsForLambda(
            at: index,
            args: args,
            callRange: callRange,
            signature: signature,
            inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
            lambdaInputAnnotations: lambdaInputAnnotations,
            ctx: ctx
        )
        return contextualCallableParameterType(
            rawType,
            signature: signature,
            candidate: candidate,
            explicitTypeArgs: explicitTypeArgs,
            receiverType: receiverType,
            fixesReceiverBoundInputs: earlyFix ?? fixesReceiverBoundLambdaInputs(
                at: index, args: args, explicitTypeArgs: explicitTypeArgs, ctx: ctx
            ),
            contextualCallResultType: contextualCallResultType,
            inferredNonLambdaArgTypes: inferenceInputs.argumentTypes,
            inferredLambdaInputAnnotations: inferenceInputs.lambdaInputAnnotations,
            nonLambdaArgumentTypes: inferenceInputs.nonLambdaArgumentTypes,
            resolver: resolver,
            sema: sema
        )
    }

    private func lambdaParameterCandidates(
        at index: Int,
        args: [CallArgument],
        callRange: SourceRange,
        candidates: [SymbolID],
        explicitTypeArgs: [TypeID] = [],
        receiverType: TypeID? = nil,
        inferredNonLambdaArgTypes: [Int: TypeID] = [:],
        lambdaInputAnnotations: [TypeID?]?,
        resolver: OverloadResolver? = nil,
        sema: SemaModule,
        ctx: TypeInferenceContext
    ) -> [LambdaParameterCandidate] {
        candidates.compactMap { candidate in
            guard let parameterType = contextualLambdaParameterType(
                at: index, args: args, callRange: callRange, candidate: candidate,
                explicitTypeArgs: explicitTypeArgs, receiverType: receiverType,
                contextualCallResultType: nil,
                inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                lambdaInputAnnotations: lambdaInputAnnotations, resolver: resolver,
                fixReceiverBeforeInferenceInputs: true, sema: sema, ctx: ctx
            ) else { return nil }
            guard case let .functionType(functionType) = sema.types.kind(of: parameterType) else {
                return nil
            }
            return LambdaParameterCandidate(
                originalType: parameterType,
                functionType: functionType
            )
        }
    }

    private func sharedLambdaInputOnlyType(
        from candidates: [LambdaParameterCandidate],
        types: TypeSystem
    ) -> TypeID? {
        guard let first = candidates.first else {
            return nil
        }
        let sharedInputs = candidates.dropFirst().allSatisfy { candidate in
            functionTypesShareInputShape(first.functionType, candidate.functionType)
        }
        guard sharedInputs else {
            return nil
        }
        return types.make(.functionType(FunctionType(
            receiver: first.functionType.receiver,
            params: first.functionType.params,
            returnType: types.nullableAnyType,
            isSuspend: first.functionType.isSuspend,
            nullability: first.functionType.nullability,
            receiverDslMarkers: first.functionType.receiverDslMarkers
        )))
    }

    private func functionTypesShareInputShape(
        _ lhs: FunctionType,
        _ rhs: FunctionType
    ) -> Bool {
        guard lhs.isSuspend == rhs.isSuspend,
              lhs.params.count == rhs.params.count,
              lhs.receiver == rhs.receiver, lhs.receiverDslMarkers == rhs.receiverDslMarkers
        else {
            return false
        }
        return zip(lhs.params, rhs.params).allSatisfy { $0 == $1 }
    }
}
