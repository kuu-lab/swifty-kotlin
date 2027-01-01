struct ContextualCallableReferenceBinding {
    let functionType: TypeID
    let typeArguments: [TypeID]
    let parameterMapping: [Int: Int]
    let requiresAdapter: Bool
    let isSignatureAdapted: Bool
    let boundContextParameterTypes: [TypeID]
    let defaultArgumentOwner: SymbolID?
}

private struct CallableReferenceFunctionShape {
    let functionType: TypeID
    let parameterMapping: [Int: Int]
    let requiresAdapter: Bool
    let isSignatureAdapted: Bool
    let isScalarVarargAdaptation: Bool
    let contextArgumentTypes: [TypeID]
    let boundContextParameterTypes: [TypeID]
}

extension TypeCheckHelpers {
    func isNominalSubtype(
        _ candidate: SymbolID,
        of base: SymbolID,
        symbols: SymbolTable
    ) -> Bool {
        Self.isNominalSubtype(candidate, of: base, symbols: symbols)
    }

    static func isNominalSubtype(
        _ candidate: SymbolID,
        of base: SymbolID,
        symbols: SymbolTable
    ) -> Bool {
        if candidate == base {
            return true
        }
        var queue = symbols.directSupertypes(for: candidate)
        var visited: Set<SymbolID> = [candidate]
        while !queue.isEmpty {
            let next = queue.removeFirst()
            if next == base {
                return true
            }
            if visited.insert(next).inserted {
                queue.append(contentsOf: symbols.directSupertypes(for: next))
            }
        }
        return false
    }

    func callableTargetForCalleeExpr(
        _ calleeExprID: ExprID,
        sema: SemaModule
    ) -> CallableTarget? {
        if let explicitTarget = sema.bindings.callableTarget(for: calleeExprID) {
            return explicitTarget
        }
        guard let symbol = sema.bindings.identifierSymbol(for: calleeExprID) else {
            return nil
        }
        guard let semanticSymbol = sema.symbols.symbol(symbol) else {
            return .localValue(symbol)
        }
        if semanticSymbol.kind == .function || semanticSymbol.kind == .constructor {
            return .symbol(symbol)
        }
        return .localValue(symbol)
    }

    func callableFunctionType(
        for signature: FunctionSignature,
        bindReceiver: Bool,
        boundReceiver: (symbol: SymbolID, receiverType: TypeID)? = nil,
        unboundReceiverType: TypeID? = nil,
        specializeGenericReceiver: Bool = true,
        packVarargs: Bool = true,
        targetSymbol: SymbolID? = nil,
        interner: StringInterner? = nil,
        sema: SemaModule
    ) -> TypeID {
        var params = signature.parameterTypes
        var returnType = signature.returnType
        func specialize(receiverType: TypeID, ownerSymbol: SymbolID) {
            func resolve(_ type: TypeID) -> TypeID {
                resolveMemberPropertyType(
                    type,
                    receiverType: receiverType,
                    ownerSymbol: ownerSymbol,
                    sema: sema
                )
            }
            params = params.map(resolve)
            returnType = resolve(returnType)
        }
        if specializeGenericReceiver,
           let boundReceiver, let declaredReceiver = signature.receiverType,
           !signature.typeParameterSymbols.isEmpty
        {
            let variables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            let resolver = OverloadResolver()
            // The receiver may itself be the generic self type (`this:
            // Outer<T>`), so its arguments can mention the very symbols being
            // solved. Keep them rigid: `T <: T` would otherwise collapse to a
            // variable-variable constraint with no concrete bound and the
            // solver would substitute errorType (KUU-4468).
            let constraints = resolver.decomposeSubtypeConstraint(
                subtype: boundReceiver.receiverType, supertype: declaredReceiver,
                typeVarBySymbol: variables, typeSystem: sema.types, blameRange: nil,
                rigidSubtypeTypeParameters: Set(signature.typeParameterSymbols)
            )
            let solution = ConstraintSolver().solve(
                vars: resolver.usedTypeVariables(from: constraints), constraints: constraints,
                typeSystem: sema.types
            )
            if solution.isSuccess {
                params = params.map {
                    sema.types.substituteTypeParameters(in: $0, substitution: solution.substitution, typeVarBySymbol: variables)
                }
                returnType = sema.types.substituteTypeParameters(
                    in: returnType, substitution: solution.substitution, typeVarBySymbol: variables
                )
            }
        }
        if let boundReceiver,
           let owner = sema.symbols.parentSymbol(for: boundReceiver.symbol),
           sema.symbols.symbol(owner)?.kind == .class || sema.symbols.symbol(owner)?.kind == .interface
        {
            specialize(receiverType: boundReceiver.receiverType, ownerSymbol: owner)
        }
        if !bindReceiver,
           let unboundReceiverType,
           let targetSymbol,
           let owner = sema.symbols.parentSymbol(for: targetSymbol),
           sema.symbols.symbol(owner)?.kind == .class || sema.symbols.symbol(owner)?.kind == .interface
        {
            // `Comparable<Ranked>::compareTo` is an unbound member reference:
            // the receiver becomes the first function parameter, and the
            // remaining signature still needs the explicit owner's type
            // arguments. Without this substitution a stored reference keeps
            // the declaration's `T` and cannot adapt to `Comparator<Ranked>`
            // after generic inference resolves the call site.
            specialize(receiverType: unboundReceiverType, ownerSymbol: owner)
        }
        if !bindReceiver,
           let unboundReceiverType,
           let targetSymbol,
           sema.symbols.symbol(targetSymbol)?.kind == .constructor,
           let innerClass = sema.symbols.parentSymbol(for: targetSymbol),
           sema.symbols.symbol(innerClass)?.flags.contains(.innerClass) == true,
           let outerOwner = sema.symbols.parentSymbol(for: innerClass),
           !sema.types.enclosingTypeParameterSymbols(for: innerClass).isEmpty
        {
            specialize(receiverType: unboundReceiverType, ownerSymbol: outerOwner)
        }
        if packVarargs, let interner {
            for index in params.indices where signature.valueParameterIsVararg.indices.contains(index)
                && signature.valueParameterIsVararg[index] {
                params[index] = primitiveVarargArrayType(
                    elementType: signature.parameterTypes[index], sema: sema, interner: interner
                ) ?? referenceVarargArrayType(elementType: params[index], sema: sema, interner: interner)
                    ?? params[index]
            }
        }
        let isAnonymous: Bool
        if let targetSymbol, let interner {
            isAnonymous = sema.symbols.isAnonymousFunction(targetSymbol, interner: interner)
        } else {
            isAnonymous = false
        }
        var receiver: TypeID?
        if !bindReceiver, let receiverType = unboundReceiverType ?? signature.receiverType {
            let input = boundReceiver?.receiverType ?? receiverType
            if isAnonymous {
                receiver = input
            } else {
                params.insert(input, at: 0)
            }
        }
        return sema.types.make(.functionType(FunctionType(
            contextReceivers: signature.contextParameterTypes,
            receiver: receiver,
            params: params,
            returnType: returnType,
            isSuspend: signature.isSuspend,
            isCallableReference: !isAnonymous,
            nullability: .nonNull
        )))
    }

    func unitCoercedCallableReferenceType(
        _ callableType: TypeID,
        expectedFunctionType: TypeID,
        sema: SemaModule
    ) -> TypeID? {
        let types = sema.types
        guard case let .functionType(expectedFunction) = types.kind(of: expectedFunctionType),
              expectedFunction.returnType == types.unitType,
              case let .functionType(function) = types.kind(of: callableType),
              function.isCallableReference,
              function.returnType != types.unitType
        else {
            return nil
        }
        return types.make(.functionType(FunctionType(
            contextReceivers: function.contextReceivers,
            receiver: function.receiver,
            params: function.params,
            returnType: types.unitType,
            isSuspend: function.isSuspend,
            isCallableReference: true,
            nullability: function.nullability,
            throws: function.throws
        )))
    }

    private func capturingStarProjectedCallableReferenceInputs(
        in expectedFunctionType: TypeID,
        matching callableFunctionType: TypeID,
        typeVariables: [SymbolID: TypeVarID],
        sema: SemaModule
    ) -> TypeID {
        let types = sema.types

        func projectedType(in argument: TypeArg) -> TypeID? {
            switch argument {
            case let .invariant(type), let .out(type), let .in(type): type
            case .star: nil
            }
        }

        func replacingProjectedType(in argument: TypeArg, with type: TypeID) -> TypeArg {
            switch argument {
            case .invariant: .invariant(type)
            case .out: .out(type)
            case .in: .in(type)
            case .star: .star
            }
        }

        func rewrite(_ expectedType: TypeID, matching actualType: TypeID) -> TypeID {
            switch (types.kind(of: expectedType), types.kind(of: actualType)) {
            case let (.classType(expectedClass), .classType(actualClass))
                where expectedClass.classSymbol == actualClass.classSymbol:
                let expectedArguments = types.allTypeArguments(for: expectedClass)
                let actualArguments = types.allTypeArguments(for: actualClass)
                let classTypeParameters = types.allTypeParameterSymbols(for: expectedClass.classSymbol)
                guard expectedArguments.count == actualArguments.count else { return expectedType }

                var arguments = expectedArguments
                var changed = false
                for index in expectedArguments.indices {
                    let expectedArgument = expectedArguments[index]
                    let actualArgument = actualArguments[index]
                    if case .star = expectedArgument,
                       let actualInner = projectedType(in: actualArgument),
                       case let .typeParam(actualParameter) = types.kind(of: actualInner),
                       actualParameter.capture == nil,
                       typeVariables[actualParameter.symbol] != nil,
                       classTypeParameters.indices.contains(index)
                    {
                        let projectedCapture = types.capturedTypeForStarProjection(
                            parameter: classTypeParameters[index],
                            ownerTypeParameters: classTypeParameters,
                            owner: expectedClass.classSymbol, argumentIndex: index
                        )
                        let upperBound = types.capturedReadableUpperBound(of: projectedCapture)
                        let capture = types.makeCapturedType(
                            parameter: actualParameter.symbol,
                            lower: types.nothingType,
                            upper: upperBound,
                            writeForbidden: true
                        )
                        arguments[index] = .invariant(capture)
                        changed = true
                    } else if let expectedInner = projectedType(in: expectedArgument),
                              let actualInner = projectedType(in: actualArgument) {
                        let rewrittenInner = rewrite(expectedInner, matching: actualInner)
                        if rewrittenInner != expectedInner {
                            arguments[index] = replacingProjectedType(in: expectedArgument, with: rewrittenInner)
                            changed = true
                        }
                    }
                }
                guard changed else { return expectedType }
                return types.make(.classType(types.classType(
                    for: expectedClass.classSymbol,
                    arguments: arguments,
                    nullability: expectedClass.nullability
                )))

            case let (.functionType(expectedFunction), .functionType(actualFunction)):
                guard expectedFunction.contextReceivers.count == actualFunction.contextReceivers.count else {
                    return expectedType
                }
                let expectedInputs = (expectedFunction.receiver.map { [$0] } ?? []) + expectedFunction.params
                let actualInputs = (actualFunction.receiver.map { [$0] } ?? []) + actualFunction.params
                guard expectedInputs.count == actualInputs.count else { return expectedType }

                var changed = false
                let contextReceivers = zip(expectedFunction.contextReceivers, actualFunction.contextReceivers).map {
                    expectedReceiver, actualReceiver in
                    let rewritten = rewrite(expectedReceiver, matching: actualReceiver)
                    changed = changed || rewritten != expectedReceiver
                    return rewritten
                }
                let inputs = zip(expectedInputs, actualInputs).map { expectedInput, actualInput in
                    let rewritten = rewrite(expectedInput, matching: actualInput)
                    changed = changed || rewritten != expectedInput
                    return rewritten
                }
                guard changed else { return expectedType }
                let receiver = expectedFunction.receiver == nil ? nil : inputs.first
                let params = expectedFunction.receiver == nil ? inputs : Array(inputs.dropFirst())
                return types.make(.functionType(FunctionType(
                    contextReceivers: contextReceivers,
                    receiver: receiver,
                    params: params,
                    returnType: expectedFunction.returnType,
                    isSuspend: expectedFunction.isSuspend,
                    isCallableReference: expectedFunction.isCallableReference,
                    nullability: expectedFunction.nullability,
                    throws: expectedFunction.throws
                )))

            default:
                return expectedType
            }
        }

        return rewrite(expectedFunctionType, matching: callableFunctionType)
    }

    func suspendConvertedCallableReferenceExpectedType(
        _ callableType: TypeID,
        expectedFunctionType: TypeID,
        sema: SemaModule
    ) -> TypeID? {
        let types = sema.types
        guard case let .functionType(callable) = types.kind(of: callableType),
              callable.isCallableReference,
              types.suspendConversionType(from: callableType, to: expectedFunctionType) != nil,
              case let .functionType(expected) = types.kind(of: expectedFunctionType),
              expected.isSuspend
        else {
            return nil
        }
        return types.make(.functionType(FunctionType(
            contextReceivers: expected.contextReceivers,
            receiver: expected.receiver,
            params: expected.params,
            returnType: expected.returnType,
            isSuspend: false,
            isCallableReference: expected.isCallableReference,
            nullability: expected.nullability,
            throws: expected.throws
        )))
    }

    func declaresExtensionReceiver(_ symbolID: SymbolID, sema: SemaModule, interner: StringInterner) -> Bool {
        guard let signature = sema.symbols.functionSignature(for: symbolID),
              let receiverType = signature.receiverType
        else { return false }
        guard let parentID = sema.symbols.parentSymbol(for: symbolID),
              let parent = sema.symbols.symbol(parentID),
              parent.kind != .package
        else { return true }
        if let symbol = sema.symbols.symbol(symbolID),
           symbol.flags.contains(.extensionMemberAlias)
               || Array(symbol.fqName.dropLast()) != parent.fqName
        {
            return true
        }
        if let symbol = sema.symbols.symbol(symbolID),
           isOwnedStructuralStringOperator(symbol, receiverType: receiverType, sema: sema) {
            return false
        }
        let receiverNominals = allNominalSymbols(
            of: receiverType,
            types: sema.types,
            symbols: sema.symbols,
            interner: interner
        )
        if receiverNominals.contains(parentID) {
            return false
        }
        // Builtin nominal shells can be recreated under a fresh SymbolID while
        // bundled sources are collected; compare FQ identity as well before
        // concluding the receiver is foreign to the declaring owner.
        let parentFQName = parent.fqName
        return !parentFQName.isEmpty
            && !receiverNominals.contains(where: {
                sema.symbols.symbol($0)?.fqName == parentFQName
            })
    }

    func chooseCallableReferenceTarget(
        from candidates: [SymbolID],
        expectedType: TypeID?,
        bindReceiver: Bool,
        boundReceiverType: TypeID? = nil,
        unboundReceiverType: TypeID? = nil,
        expectedCallableReferenceReturnType: TypeID? = nil,
        postponedReturnTypeParameter: SymbolID? = nil,
        interner: StringInterner? = nil,
        availableContextReceiverTypes: [TypeID] = [],
        enclosingInferenceParameters: Set<SymbolID> = [],
        sema: SemaModule
    ) -> SymbolID? {
        let deferredInferenceParameters = candidates.count == 1 ? enclosingInferenceParameters : []
        var exactType: TypeID?
        var relaxedType: TypeID?
        var expectedFunction: FunctionType?

        // The existing exact probe visits every candidate. Preserve its top
        // rank (direct concrete) witnesses so ordinary parameter specificity
        // can resolve a proven tie without rerunning contextual inference.
        var exactConcrete: Set<SymbolID> = []
        var comparableParameters: [SymbolID: [TypeID]] = [:]
        var defaultAdapters: [SymbolID: (owner: SymbolID, shape: TypeID, omitted: Int)] = [:]
        let selected = LeanParser.chooseCallableReferenceTarget(
            candidates: candidates,
            expectedContext: {
                guard let expectedType else { return .unconstrained }
                let functionType: TypeID
                if case .functionType = sema.types.kind(of: expectedType) {
                    functionType = expectedType
                } else if let sam = self.samFunctionType(for: expectedType, sema: sema) {
                    functionType = sema.types.make(.functionType(sam))
                } else {
                    return expectedCallableReferenceReturnType == nil ? .unconstrained : .returnOnly
                }
                guard case let .functionType(function) = sema.types.kind(of: functionType) else {
                    return .invalid
                }
                exactType = functionType
                expectedFunction = function
                guard sema.types.typeContainsAnyTypeParam(function.returnType) else { return .function }
                let relaxed = sema.types.make(.functionType(FunctionType(
                    contextReceivers: function.contextReceivers,
                    receiver: function.receiver,
                    params: function.params,
                    returnType: sema.types.nullableAnyType,
                    isSuspend: function.isSuspend,
                    isCallableReference: function.isCallableReference,
                    nullability: function.nullability,
                    throws: function.throws
                )))
                guard relaxed != functionType else { return .function }
                relaxedType = relaxed
                return .functionWithRelaxedReturn
            },
            probe: { probe, symbolID in
                guard let signature = sema.symbols.functionSignature(for: symbolID) else { return .none }
                let functionType: TypeID? = switch probe {
                case .returnOnly: nil
                case .exactFunction: exactType
                case .relaxedReturn: relaxedType
                }
                guard let binding = self.contextualCallableReferenceBinding(
                    for: signature,
                    targetSymbol: symbolID,
                    bindReceiver: bindReceiver,
                    boundReceiver: boundReceiverType.map { (symbolID, $0) },
                    unboundReceiverType: unboundReceiverType,
                    expectedFunctionType: functionType,
                    expectedCallableReferenceReturnType: probe == .returnOnly ? expectedCallableReferenceReturnType : nil,
                    postponedReturnTypeParameter: probe == .returnOnly ? nil : postponedReturnTypeParameter,
                    interner: interner,
                    availableContextReceiverTypes: availableContextReceiverTypes,
                    enclosingInferenceParameters: deferredInferenceParameters,
                    sema: sema
                ) else { return .none }
                switch (binding.isSignatureAdapted, signature.typeParameterSymbols.isEmpty) {
                case (false, true):
                    if probe == .exactFunction {
                        exactConcrete.insert(symbolID)
                        if let symbol = sema.symbols.symbol(symbolID), symbol.kind == .function,
                           !symbol.flags.contains(.localFunction),
                           sema.symbols.isSourceBackedSymbol(symbolID),
                           !sema.symbols.isSyntheticStubSymbol(symbolID),
                           sema.symbols.parentSymbol(for: symbolID).map({
                               sema.symbols.symbol($0)?.kind == .package
                           }) != false,
                           signature.receiverType == nil,
                           signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty,
                           !signature.isSuspend, !signature.valueParameterHasDefaultValues.contains(true),
                           !signature.valueParameterIsVararg.contains(true),
                           signature.parameterTypes.allSatisfy({
                               !sema.types.typeContainsAnyTypeParamIncludingCaptured($0)
                                   && !LeanParser.nestedCallTypeContains(.error, in: $0, types: sema.types, depth: 0)
                           })
                        {
                            comparableParameters[symbolID] = signature.parameterTypes
                        }
                    }
                    return .directConcrete
                case (false, false): return .directGeneric
                case (true, true):
                    if probe == .exactFunction, signature.receiverType != nil,
                       signature.valueParameterHasDefaultValues.contains(true),
                       let owner = sema.symbols.parentSymbol(for: symbolID)
                    {
                        let omitted = signature.parameterTypes.count - Set(binding.parameterMapping.values).count
                        if omitted > 0 {
                            defaultAdapters[symbolID] = (owner, binding.functionType, omitted)
                        }
                    }
                    return .adapterConcrete
                case (true, false): return .adapterGeneric
                }
            },
            allowsUnmatched: { symbolID in
                guard let expectedFunction else { return false }
                // Only the enclosing call's unsolved variables justify an
                // unmatched singleton. A lexical declaration parameter is
                // rigid, so an incompatible member must not mask extensions.
                func containsDeferredInput(_ type: TypeID) -> Bool {
                    self.callableReferenceExpectedTypeHasInferenceParameters(
                        type, inferenceParameters: deferredInferenceParameters, sema: sema
                    )
                }
                return expectedFunction.params.contains(where: containsDeferredInput)
                    || (expectedFunction.receiver.map(containsDeferredInput) ?? false)
                    || sema.symbols.functionSignature(for: symbolID).map {
                        !$0.reifiedTypeParameterIndices.isEmpty
                    } == true
            }
        )
        if let selected, let adapter = defaultAdapters[selected] {
            let matches = defaultAdapters.filter { $0.value.owner == adapter.owner && $0.value.shape == adapter.shape }
            let minimum = matches.values.map(\.omitted).min()
            let best = matches.filter { $0.value.omitted == minimum }
            return best.count == 1 ? best.first?.key : nil
        }
        guard let selected, exactConcrete.contains(selected), exactConcrete.count > 1,
              exactConcrete.count == comparableParameters.count,
              let expectedType, case let .functionType(expected) = sema.types.kind(of: expectedType),
              expected.receiver == nil, expected.contextReceivers.isEmpty, !expected.isSuspend,
              !sema.types.typeContainsAnyTypeParamIncludingCaptured(expectedType),
              !LeanParser.nestedCallTypeContains(.error, in: expectedType, types: sema.types, depth: 0)
        else { return selected }
        let resolver = OverloadResolver()
        // All candidates here have the same highest exact priority. A unique
        // strict dominator wins; incomparable parameters are ambiguous.
        // Return nil directly rather than retrying relaxed return matching.
        let strongest = comparableParameters.filter { lhs, lhsParameters in
            comparableParameters.allSatisfy { rhs, rhsParameters in
                lhs == rhs || resolver.isMoreSpecific(lhsParameters, than: rhsParameters, typeSystem: sema.types)
            }
        }
        return strongest.count == 1 ? strongest.first?.key : nil
    }

    func contextualCallableFunctionType(
        for signature: FunctionSignature,
        targetSymbol: SymbolID? = nil,
        bindReceiver: Bool,
        boundReceiver: (symbol: SymbolID, receiverType: TypeID)? = nil,
        unboundReceiverType: TypeID? = nil,
        expectedFunctionType: TypeID,
        interner: StringInterner? = nil,
        allowScalarVarargAdaptation: Bool = true,
        availableContextReceiverTypes: [TypeID] = [],
        sema: SemaModule
    ) -> TypeID? {
        contextualCallableReferenceBinding(
            for: signature, targetSymbol: targetSymbol, bindReceiver: bindReceiver, boundReceiver: boundReceiver,
            unboundReceiverType: unboundReceiverType,
            expectedFunctionType: expectedFunctionType, interner: interner,
            allowScalarVarargAdaptation: allowScalarVarargAdaptation,
            availableContextReceiverTypes: availableContextReceiverTypes, sema: sema
        )?.functionType
    }

    func specializeInnerConstructorExpectedFunctionType(
        _ expectedFunctionType: TypeID,
        targetSymbol: SymbolID,
        unboundReceiverType: TypeID,
        inferenceParameters: Set<SymbolID>,
        sema: SemaModule
    ) -> TypeID? {
        guard case let .functionType(expected) = sema.types.kind(of: expectedFunctionType),
              sema.symbols.symbol(targetSymbol)?.kind == .constructor,
              let innerClass = sema.symbols.parentSymbol(for: targetSymbol),
              sema.symbols.symbol(innerClass)?.flags.contains(.innerClass) == true,
              let outerOwner = sema.symbols.parentSymbol(for: innerClass),
              let expectedReceiverType = expected.receiver ?? expected.params.first,
              case let .classType(expectedReceiver) = sema.types.kind(of: sema.types.makeNonNullable(
                  sema.types.capturedReadableUpperBound(of: expectedReceiverType)
              )),
              case let .classType(actualReceiver) = sema.types.kind(of: sema.types.makeNonNullable(
                  sema.types.capturedReadableUpperBound(of: unboundReceiverType)
              )),
              let expectedOwnerArguments = sema.types.liftedNominalSupertypeArgs(
                  from: expectedReceiver, to: outerOwner
              ),
              let actualOwnerArguments = sema.types.liftedNominalSupertypeArgs(
                  from: actualReceiver, to: outerOwner
              )
        else {
            return nil
        }

        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(Array(inferenceParameters))
        var substitution: [TypeVarID: TypeID] = [:]
        for (expectedArgument, actualArgument) in zip(expectedOwnerArguments, actualOwnerArguments) {
            guard case let .invariant(expectedType) = expectedArgument,
                  case let .typeParam(parameter) = sema.types.kind(of: expectedType),
                  inferenceParameters.contains(parameter.symbol),
                  let typeVariable = typeVarBySymbol[parameter.symbol],
                  case let .invariant(actualType) = actualArgument
            else {
                continue
            }
            substitution[typeVariable] = actualType
        }
        guard !substitution.isEmpty else { return nil }
        return sema.types.substituteTypeParameters(
            in: expectedFunctionType,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }

    // A nullable nominal receiver is not a subtype of an unspecialized
    // generic receiver until its type variables are solved. Keep this probe
    // restricted to the same nominal nullable class and real extensions; the
    // caller still has to solve and verify the receiver subtype constraint.
    func nullableGenericCallableReferenceReceiver(
        actual: TypeID,
        signature: FunctionSignature,
        targetSymbol: SymbolID,
        interner: StringInterner,
        sema: SemaModule
    ) -> (actual: TypeID, declared: TypeID)? {
        let types = sema.types
        guard let declared = signature.receiverType,
              types.nullability(of: actual) == .nullable,
              types.nullability(of: declared) == .nullable,
              case let .classType(actualClass) = types.kind(of: actual),
              case let .classType(declaredClass) = types.kind(of: declared),
              actualClass.classSymbol == declaredClass.classSymbol,
              signature.typeParameterSymbols.contains(where: {
                  types.typeContainsTypeParam(declared, symbol: $0)
              }),
              declaresExtensionReceiver(targetSymbol, sema: sema, interner: interner)
        else { return nil }
        let captured = capturingStarProjectedCallableReferenceInputs(
            in: actual, matching: declared,
            typeVariables: types.makeTypeVarBySymbol(signature.typeParameterSymbols),
            sema: sema
        )
        return (captured, declared)
    }

    func contextualCallableReferenceBinding(
        for signature: FunctionSignature,
        targetSymbol: SymbolID? = nil,
        bindReceiver: Bool,
        boundReceiver: (symbol: SymbolID, receiverType: TypeID)? = nil,
        unboundReceiverType: TypeID? = nil,
        expectedFunctionType: TypeID?,
        expectedCallableReferenceReturnType: TypeID? = nil,
        postponedReturnTypeParameter: SymbolID? = nil,
        interner: StringInterner? = nil,
        allowScalarVarargAdaptation: Bool = true,
        availableContextReceiverTypes: [TypeID] = [],
        enclosingInferenceParameters: Set<SymbolID> = [],
        sema: SemaModule
    ) -> ContextualCallableReferenceBinding? {
        // An expected type that still mentions the enclosing call's own
        // inference parameters cannot be checked rigidly here: those
        // parameters are solved by the call's constraint system, not by
        // this binding (KUU-4467). When ordinary specialization fails, the
        // reference still reports a legal instantiation — its type
        // parameters at their declared upper bounds — so the call solver
        // can verify the argument type for real.
        let nullableReceiverConstraint: (actual: TypeID, declared: TypeID)? = (boundReceiver?.receiverType ?? unboundReceiverType).flatMap { actual in
            guard let symbol = targetSymbol ?? boundReceiver?.symbol, let interner else { return nil }
            return nullableGenericCallableReferenceReceiver(
                actual: actual, signature: signature, targetSymbol: symbol, interner: interner, sema: sema
            )
        }
        let defersToEnclosingInference = !enclosingInferenceParameters.isEmpty
            && expectedFunctionType.map {
                callableReferenceExpectedTypeHasInferenceParameters(
                    $0,
                    inferenceParameters: enclosingInferenceParameters,
                    sema: sema
                )
            } == true
        let defaultArgumentOwner = (targetSymbol ?? boundReceiver?.symbol).flatMap { target in
            let inheritedOwner = (boundReceiver?.receiverType ?? unboundReceiverType).flatMap {
                sema.symbols.inheritedDefaultsOwner(for: target, receiver: sema.types.makeNonNullable($0))
            }
            return inheritedOwner ?? sema.symbols.expectActualDefaultArgumentOwner(for: target)
        }
        func isInnerConstructor(_ symbol: SymbolID) -> Bool {
            guard sema.symbols.symbol(symbol)?.kind == .constructor,
                  let owner = sema.symbols.parentSymbol(for: symbol)
            else {
                return false
            }
            return sema.symbols.symbol(owner)?.flags.contains(.innerClass) == true
        }
        func functionShapes() -> [CallableReferenceFunctionShape] {
            let callableType = callableFunctionType(
                for: signature,
                bindReceiver: bindReceiver,
                boundReceiver: boundReceiver,
                unboundReceiverType: unboundReceiverType,
                specializeGenericReceiver: false,
                packVarargs: false,
                targetSymbol: targetSymbol,
                interner: interner,
                sema: sema
            )
            guard let expectedFunctionType,
                  case let .functionType(expected) = sema.types.kind(of: expectedFunctionType),
                  case let .functionType(base) = sema.types.kind(of: callableType)
            else {
                let packedCallableType = callableFunctionType(
                    for: signature,
                    bindReceiver: bindReceiver,
                    boundReceiver: boundReceiver,
                    unboundReceiverType: unboundReceiverType,
                    specializeGenericReceiver: false,
                    packVarargs: true,
                    targetSymbol: targetSymbol,
                    interner: interner,
                    sema: sema
                )
                return [CallableReferenceFunctionShape(
                    functionType: packedCallableType,
                    parameterMapping: Dictionary(uniqueKeysWithValues: signature.parameterTypes.indices.map { ($0, $0) }),
                    requiresAdapter: false,
                    isSignatureAdapted: false,
                    isScalarVarargAdaptation: false,
                    contextArgumentTypes: [],
                    boundContextParameterTypes: []
                )]
            }

            let types = sema.types
            let isAnonymousExtension: Bool
            if let targetSymbol, let interner {
                isAnonymousExtension = sema.symbols.isAnonymousFunction(targetSymbol, interner: interner)
            } else {
                isAnonymousExtension = false
            }
            let receiverOffset = !bindReceiver && (unboundReceiverType != nil || signature.receiverType != nil) && !isAnonymousExtension ? 1 : 0
            let expectedInputCount = expected.contextReceivers.count
                + (expected.receiver == nil ? 0 : 1) + expected.params.count
            let ambientlyBoundContextCount = expected.contextReceivers.isEmpty
                ? base.contextReceivers.count : 0
            let expectedArity = expectedInputCount
                - (base.contextReceivers.count - ambientlyBoundContextCount)
            let expectedValueArity = isAnonymousExtension ? expected.params.count : (expectedArity - receiverOffset)
            guard expectedValueArity >= 0 else { return [] }
            let parameterCount = signature.parameterTypes.count
            var contextBindingChoices: [[TypeID]] = [[]]
            if expected.contextReceivers.isEmpty, !base.contextReceivers.isEmpty {
                for requiredType in base.contextReceivers {
                    let matchingTypes = availableContextReceiverTypes.filter { availableType in
                        types.typeContainsAnyTypeParam(requiredType)
                            || types.isSubtype(
                                types.makeNonNullable(availableType),
                                types.makeNonNullable(requiredType)
                            )
                    }
                    if matchingTypes.isEmpty {
                        contextBindingChoices = []
                        break
                    }
                    contextBindingChoices = contextBindingChoices.flatMap { prefix in
                        matchingTypes.map { prefix + [$0] }
                    }
                }
            }
            let hasDefaults = OverloadResolver.normalizeFlags(
                defaultArgumentOwner.flatMap { sema.symbols.functionSignature(for: $0)?.valueParameterHasDefaultValues }
                    ?? signature.valueParameterHasDefaultValues,
                count: parameterCount
            )
            let isVararg = OverloadResolver.normalizeFlags(signature.valueParameterIsVararg, count: parameterCount)
            func canOmitTrailingParameters(from firstIndex: Int) -> Bool {
                guard (0 ... parameterCount).contains(firstIndex) else { return false }
                return (firstIndex ..< parameterCount).allSatisfy { hasDefaults[$0] || isVararg[$0] }
            }
            // Both packed and scalar shapes use the already validated expected
            // function's same input layout.
            let expectedInputs = expected.contextReceivers
                + (expected.receiver.map { [$0] } ?? []) + expected.params
            func makeShape(
                sourceParameterCount: Int,
                scalarVarargCount: Int? = nil,
                contextArgumentTypes: [TypeID] = []
            ) -> CallableReferenceFunctionShape {
                var params = Array(base.params.prefix(receiverOffset + sourceParameterCount))
                var mapping = Dictionary(uniqueKeysWithValues: (0 ..< sourceParameterCount).map { ($0, $0) })
                if let scalarVarargCount,
                   let varargIndex = isVararg.firstIndex(of: true)
                {
                    let scalarType = base.params[receiverOffset + varargIndex]
                    params = Array(base.params.prefix(receiverOffset + varargIndex))
                        + Array(repeating: scalarType, count: scalarVarargCount)
                    mapping = Dictionary(uniqueKeysWithValues: (0 ..< varargIndex).map { ($0, $0) })
                    for argumentIndex in varargIndex ..< varargIndex + scalarVarargCount {
                        mapping[argumentIndex] = varargIndex
                    }
                } else if let varargIndex = isVararg.firstIndex(of: true), varargIndex < sourceParameterCount {
                    let index = receiverOffset + varargIndex
                    let elementType = base.params[index]
                    if let interner {
                        params[index] = primitiveVarargArrayType(
                            elementType: signature.parameterTypes[varargIndex], sema: sema, interner: interner
                        ) ?? referenceVarargArrayType(elementType: elementType, sema: sema, interner: interner)
                            ?? elementType
                    }
                }
                var requiresErasedPrimitiveInputAdapter = false
                for sourceParameterIndex in 0 ..< sourceParameterCount {
                    let shapeIndex = receiverOffset + sourceParameterIndex
                    let expectedIndex = expected.contextReceivers.count
                        + receiverOffset + sourceParameterIndex
                    guard params.indices.contains(shapeIndex),
                          expectedInputs.indices.contains(expectedIndex)
                    else {
                        continue
                    }
                    let expectedType = expectedInputs[expectedIndex]
                    let targetKind = types.kind(of: types.makeNonNullable(params[shapeIndex]))
                    let expectedKind = types.kind(of: types.makeNonNullable(expectedType))
                    guard case .primitive = expectedKind else { continue }
                    switch targetKind {
                    case .any:
                        params[shapeIndex] = expectedType
                    case let .typeParam(parameter):
                        if !signature.typeParameterSymbols.contains(parameter.symbol) {
                            params[shapeIndex] = expectedType
                        }
                    default:
                        continue
                    }
                    requiresErasedPrimitiveInputAdapter = true
                }
                let functionType = types.make(.functionType(FunctionType(
                    contextReceivers: contextArgumentTypes.isEmpty ? base.contextReceivers : [],
                    receiver: base.receiver,
                    params: params,
                    returnType: base.returnType,
                    isSuspend: base.isSuspend,
                    isCallableReference: base.isCallableReference,
                    nullability: base.nullability,
                    throws: base.throws
                )))
                let isSignatureAdapted = scalarVarargCount != nil || sourceParameterCount != parameterCount
                    || !contextArgumentTypes.isEmpty
                return CallableReferenceFunctionShape(
                    functionType: functionType,
                    parameterMapping: mapping,
                    requiresAdapter: isSignatureAdapted || requiresErasedPrimitiveInputAdapter,
                    isSignatureAdapted: isSignatureAdapted,
                    isScalarVarargAdaptation: scalarVarargCount != nil,
                    contextArgumentTypes: contextArgumentTypes,
                    boundContextParameterTypes: contextArgumentTypes.isEmpty ? [] : base.contextReceivers
                )
            }

            let varargIndex = isVararg.firstIndex(of: true)
            var shapes: [CallableReferenceFunctionShape] = []
            if expectedValueArity <= parameterCount,
               canOmitTrailingParameters(from: expectedValueArity)
            {
                shapes = contextBindingChoices.map {
                    makeShape(sourceParameterCount: expectedValueArity, contextArgumentTypes: $0)
                }
            }
            guard let varargIndex,
                  allowScalarVarargAdaptation,
                  expectedValueArity > varargIndex,
                  (varargIndex + 1 ..< parameterCount).allSatisfy({ hasDefaults[$0] })
            else { return shapes }

            let expectedVarargIndex = expected.contextReceivers.count
                + receiverOffset + varargIndex
            let arrayShapedVarargContext: Bool = if let interner,
                                                    expectedInputs.indices.contains(expectedVarargIndex),
                                                    case let .classType(arrayType) = types.kind(of: types.makeNonNullable(
                                                        expectedInputs[expectedVarargIndex]
                                                    )),
                                                    let arraySymbol = sema.symbols.symbol(arrayType.classSymbol)
            {
                arraySymbol.fqName == KnownCompilerNames(interner: interner).kotlinArrayFQName
            } else {
                false
            }
            guard !arrayShapedVarargContext else { return shapes }
            shapes.append(contentsOf: contextBindingChoices.map {
                makeShape(
                    sourceParameterCount: expectedValueArity,
                    scalarVarargCount: expectedValueArity - varargIndex,
                    contextArgumentTypes: $0
                )
            })
            return shapes
        }

        func upperBounds(_ index: Int, _ symbol: SymbolID) -> [TypeID] {
            let declared = index < signature.typeParameterUpperBoundsList.count
                ? signature.typeParameterUpperBoundsList[index] : []
            let stored = sema.symbols.typeParameterUpperBounds(for: symbol)
            return declared + stored.filter { !declared.contains($0) }
        }

        // The receiver fixes these slots even when the enclosing call still
        // has unsolved parameters. A lexical T in this position is already a
        // concrete argument for this reference, including on the deferred path.
        func boundOwnerArguments() -> [TypeID] {
            let types = sema.types
            guard signature.classTypeParameterCount > 0,
                  let boundReceiver, !isInnerConstructor(boundReceiver.symbol),
                  let owner = sema.symbols.parentSymbol(for: boundReceiver.symbol),
                  case let .classType(receiver) = types.kind(of: types.makeNonNullable(
                      types.capturedReadableUpperBound(of: boundReceiver.receiverType)
                  )),
                  types.isNominalSubtypeSymbol(receiver.classSymbol, of: owner),
                  let ownerArgs = types.liftedNominalSupertypeArgs(
                      from: receiver.classSymbol, childArgs: receiver.args, to: owner
                  )
            else { return [] }
            return signature.typeParameterSymbols.prefix(min(signature.classTypeParameterCount, ownerArgs.count)).map { symbol in
                resolveMemberPropertyType(
                    types.make(.typeParam(TypeParamType(symbol: symbol))),
                    receiverType: boundReceiver.receiverType, ownerSymbol: owner, sema: sema
                )
            }
        }

        func attempt(shape: CallableReferenceFunctionShape) -> ContextualCallableReferenceBinding? {
            let callableType = shape.functionType
            let inferredType = expectedFunctionType.flatMap { expected in
                unitCoercedCallableReferenceType(callableType, expectedFunctionType: expected, sema: sema)
            } ?? callableType
            let types = sema.types
            let typeVars = types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            let constraintExpectedFunctionType = expectedFunctionType.flatMap { expected in
                suspendConvertedCallableReferenceExpectedType(
                    inferredType, expectedFunctionType: expected, sema: sema
                )
            } ?? expectedFunctionType
            let matchingExpectedFunctionType = constraintExpectedFunctionType.map { expected in
                capturingStarProjectedCallableReferenceInputs(
                    in: expected,
                    matching: inferredType,
                    typeVariables: typeVars,
                    sema: sema
                )
            }
            guard !typeVars.isEmpty else {
                guard callableReferenceTypeMatches(
                    inferredType,
                    expected: matchingExpectedFunctionType,
                    expectedCallableReferenceReturnType: expectedCallableReferenceReturnType,
                    postponedReturn: postponedReturnTypeParameter,
                    deferScalarVarargInputTypeParameters: shape.isScalarVarargAdaptation,
                    sema: sema
                ) else { return nil }
                return ContextualCallableReferenceBinding(
                    functionType: inferredType,
                    typeArguments: [],
                    parameterMapping: shape.parameterMapping,
                    requiresAdapter: shape.requiresAdapter,
                    isSignatureAdapted: shape.isSignatureAdapted,
                    boundContextParameterTypes: shape.boundContextParameterTypes,
                    defaultArgumentOwner: defaultArgumentOwner
                )
            }
            let resolver = OverloadResolver()
            var constraints: [VariableConstraint]
            if let postponedReturnTypeParameter {
                guard let matchingExpectedFunctionType,
                      case let .functionType(actual) = types.kind(of: inferredType),
                      case let .functionType(expected) = types.kind(of: matchingExpectedFunctionType),
                      case let .typeParam(resultParameter) = types.kind(of: expected.returnType),
                      resultParameter.symbol == postponedReturnTypeParameter else { return nil }
                let actualInputs = (actual.receiver.map { [$0] } ?? []) + actual.params
                let expectedInputs = (expected.receiver.map { [$0] } ?? []) + expected.params
                guard actualInputs.count == expectedInputs.count,
                      actual.contextReceivers.count == expected.contextReceivers.count,
                      expected.isSuspend || !actual.isSuspend,
                      actual.nullability == expected.nullability || expected.nullability == .nullable,
                      !(expectedInputs + expected.contextReceivers).contains(where: {
                          types.typeContainsTypeParam($0, symbol: postponedReturnTypeParameter)
                      }) else { return nil }
                constraints = zip(expectedInputs + expected.contextReceivers,
                                  actualInputs + actual.contextReceivers).flatMap {
                    resolver.decomposeSubtypeConstraint(
                        subtype: $0.0, supertype: $0.1, typeVarBySymbol: typeVars,
                        typeSystem: types, blameRange: nil
                    )
                }
            } else if let matchingExpectedFunctionType {
                constraints = resolver.decomposeSubtypeConstraint(
                    subtype: inferredType, supertype: matchingExpectedFunctionType,
                    typeVarBySymbol: typeVars, typeSystem: types, blameRange: nil
                )
            } else if let expectedCallableReferenceReturnType,
                      case let .functionType(actual) = types.kind(of: inferredType)
            {
                constraints = resolver.decomposeSubtypeConstraint(
                    subtype: actual.returnType,
                    supertype: expectedCallableReferenceReturnType,
                    typeVarBySymbol: typeVars,
                    typeSystem: types,
                    blameRange: nil
                )
            } else { constraints = [] }
            for (actualType, requiredType) in zip(
                shape.contextArgumentTypes, shape.boundContextParameterTypes
            ) {
                constraints += resolver.decomposeSubtypeConstraint(
                    subtype: actualType,
                    supertype: requiredType,
                    typeVarBySymbol: typeVars,
                    typeSystem: types,
                    blameRange: nil
                )
            }
            let hasBoundEnclosingInstance = boundReceiver.map { isInnerConstructor($0.symbol) } ?? false
            let ownerArguments = boundOwnerArguments()
            // A direct nominal receiver has already supplied its complete
            // owner slots. For a read-only projection those slots are captures,
            // not the concrete upper bounds inferred by a second receiver
            // constraint. Equating both would reject a valid callable shape.
            let hasCompleteProjectedOwnerReceiver: Bool = {
                guard let boundReceiver, !hasBoundEnclosingInstance,
                      signature.classTypeParameterCount == signature.typeParameterSymbols.count,
                      !ownerArguments.isEmpty,
                      ownerArguments.count == signature.classTypeParameterCount,
                      let owner = sema.symbols.parentSymbol(for: boundReceiver.symbol),
                      let receiverType = signature.receiverType,
                      case let .classType(receiver) = types.kind(of: boundReceiver.receiverType),
                      case let .classType(declared) = types.kind(of: receiverType),
                      receiver.classSymbol == owner, declared.classSymbol == owner,
                      receiver.nullability == .nonNull, declared.nullability == .nonNull,
                      types.allTypeParameterSymbols(for: owner) == signature.typeParameterSymbols
                else { return false }
                let declaredArguments = types.allTypeArguments(for: declared)
                let actualArguments = types.allTypeArguments(for: receiver)
                guard declaredArguments.count == ownerArguments.count,
                      actualArguments.count == ownerArguments.count,
                      zip(declaredArguments, signature.typeParameterSymbols).allSatisfy({ argument, symbol in
                          guard case let .invariant(type) = argument,
                                case let .typeParam(parameter) = types.kind(of: type)
                          else { return false }
                          return parameter.symbol == symbol && parameter.capture == nil
                      })
                else { return false }
                var hasReadProjection = false
                for (index, pair) in zip(actualArguments, ownerArguments).enumerated() {
                    switch pair.0 {
                    case .invariant: continue
                    case .in: return false
                    case .star, .out:
                        // Ordinary star captures have a Nothing lower bound
                        // without the explicit-out writeForbidden marker.
                        guard case let .typeParam(parameter) = types.kind(of: pair.1),
                              let capture = parameter.capture,
                              capture.lower == types.nothingType,
                              capture.origin?.argumentIndex == index,
                              capture.origin?.receiverType == boundReceiver.receiverType,
                              parameter.symbol == signature.typeParameterSymbols[index]
                        else { return false }
                        hasReadProjection = true
                    }
                }
                return hasReadProjection
            }()
            if let nullableReceiverConstraint {
                constraints += resolver.decomposeSubtypeConstraint(
                    subtype: nullableReceiverConstraint.actual,
                    supertype: nullableReceiverConstraint.declared,
                    typeVarBySymbol: typeVars,
                    typeSystem: types,
                    blameRange: nil
                )
            } else if let boundReceiver, let receiverType = signature.receiverType,
               !hasBoundEnclosingInstance, !hasCompleteProjectedOwnerReceiver
            {
                constraints += resolver.decomposeSubtypeConstraint(
                    subtype: boundReceiver.receiverType,
                    supertype: receiverType,
                    typeVarBySymbol: typeVars,
                    typeSystem: types,
                    blameRange: nil
                )
            }
            // Seed real owner slots even when their argument is the same
            // lexical T; subtype T <: T alone supplies no solver substitution.
            if let boundReceiver, let owner = sema.symbols.parentSymbol(for: boundReceiver.symbol) {
                if isInnerConstructor(boundReceiver.symbol) {
                    let capturedParameters = types.enclosingTypeParameterSymbols(for: owner)
                    let capturedArguments = types.implicitInnerClassEnclosingArgs(
                        for: owner, enclosingInstanceTypes: [boundReceiver.receiverType]
                    )
                    for (symbol, typeArgument) in zip(
                        signature.typeParameterSymbols.prefix(capturedParameters.count), capturedArguments
                    ) {
                        guard let variable = typeVars[symbol] else { continue }
                        let argument: TypeID
                        switch typeArgument {
                        case let .invariant(type), let .out(type), let .in(type): argument = type
                        case .star: continue
                        }
                        constraints.append(VariableConstraint(
                            kind: .equal, left: .variable(variable), right: .type(argument)
                        ))
                    }
                } else {
                    for (symbol, argument) in zip(signature.typeParameterSymbols, ownerArguments) {
                        guard let variable = typeVars[symbol] else { continue }
                        constraints.append(VariableConstraint(
                            kind: .equal, left: .variable(variable), right: .type(argument)
                        ))
                    }
                }
            }
            if let unboundReceiverType,
               let targetSymbol,
               sema.symbols.symbol(targetSymbol)?.kind == .constructor,
               let innerClass = sema.symbols.parentSymbol(for: targetSymbol),
               sema.symbols.symbol(innerClass)?.flags.contains(.innerClass) == true,
               let outerOwner = sema.symbols.parentSymbol(for: innerClass),
               case let .classType(receiver) = types.kind(of: types.makeNonNullable(
                   types.capturedReadableUpperBound(of: unboundReceiverType)
               )),
               let ownerArguments = types.liftedNominalSupertypeArgs(from: receiver, to: outerOwner)
            {
                for (parameter, argument) in zip(
                    types.enclosingTypeParameterSymbols(for: innerClass), ownerArguments
                ) {
                    guard let variable = typeVars[parameter] else { continue }
                    let argumentType: TypeID
                    switch argument {
                    case let .invariant(type):
                        argumentType = type
                    case let .out(type):
                        argumentType = types.makeCapturedType(
                            parameter: parameter,
                            lower: types.nothingType,
                            upper: type,
                            writeForbidden: true
                        )
                    case let .in(type):
                        let bounds = types.declaredUpperBounds(for: parameter)
                        argumentType = types.makeCapturedType(
                            parameter: parameter,
                            lower: type,
                            upper: bounds.isEmpty ? types.nullableAnyType : types.glb(bounds)
                        )
                    case .star:
                        let bounds = types.declaredUpperBounds(for: parameter)
                        argumentType = types.makeCapturedType(
                            parameter: parameter,
                            lower: types.nothingType,
                            upper: bounds.isEmpty ? types.nullableAnyType : types.glb(bounds),
                            writeForbidden: true
                        )
                    }
                    constraints.append(VariableConstraint(
                        kind: .equal,
                        left: .variable(variable),
                        right: .type(argumentType)
                    ))
                }
            }
            let contextualVariables = Set(resolver.usedTypeVariables(from: constraints))
            for (index, symbol) in signature.typeParameterSymbols.enumerated() {
                guard let variable = typeVars[symbol], contextualVariables.contains(variable) else { continue }
                for bound in upperBounds(index, symbol)
                    where !resolver.containsTypeVariable(bound, typeVarBySymbol: typeVars, typeSystem: types)
                {
                    constraints.append(VariableConstraint(
                        kind: .subtype, left: .variable(variable), right: .type(bound)
                    ))
                }
            }
            var solution = ConstraintSolver().solve(
                vars: resolver.usedTypeVariables(from: constraints),
                constraints: constraints,
                typeSystem: types
            )
            for _ in 0 ..< signature.typeParameterSymbols.count {
                guard solution.isSuccess else { return nil }
                var added = false
                for (index, symbol) in signature.typeParameterSymbols.enumerated() {
                    guard let variable = typeVars[symbol],
                          let argument = solution.substitution[variable],
                          argument != types.errorType
                    else { continue }
                    for bound in upperBounds(index, symbol) {
                        let substitutedBound = types.substituteTypeParameters(
                            in: bound, substitution: solution.substitution, typeVarBySymbol: typeVars
                        )
                        let decomposed = resolver.decomposeSubtypeConstraint(
                            subtype: argument,
                            supertype: substitutedBound,
                            typeVarBySymbol: typeVars,
                            typeSystem: types,
                            blameRange: nil
                        )
                        constraints += decomposed
                        added = added || !resolver.usedTypeVariables(from: decomposed).isEmpty
                    }
                }
                solution = ConstraintSolver().solve(
                    vars: resolver.usedTypeVariables(from: constraints),
                    constraints: constraints,
                    typeSystem: types
                )
                if !added { break }
            }
            guard solution.isSuccess else { return nil }
            var arguments: [TypeID] = []
            for (index, symbol) in signature.typeParameterSymbols.enumerated() {
                guard let variable = typeVars[symbol],
                      let argument = solution.substitution[variable],
                      argument != types.errorType
                else {
                    return nil
                }
                for bound in upperBounds(index, symbol) {
                    let substitutedBound = types.substituteTypeParameters(
                        in: bound, substitution: solution.substitution, typeVarBySymbol: typeVars
                    )
                    guard types.isSubtype(argument, substitutedBound) else { return nil }
                }
                arguments.append(argument)
            }
            if let nullableReceiverConstraint {
                let specializedReceiver = types.substituteTypeParameters(
                    in: nullableReceiverConstraint.declared,
                    substitution: solution.substitution, typeVarBySymbol: typeVars
                )
                guard types.isSubtype(nullableReceiverConstraint.actual, specializedReceiver) else { return nil }
            }
            let specializedType = types.substituteTypeParameters(
                in: inferredType, substitution: solution.substitution, typeVarBySymbol: typeVars
            )
            let expressionType: TypeID = {
                guard matchingExpectedFunctionType != constraintExpectedFunctionType,
                      let expectedFunctionType,
                      case let .functionType(expected) = types.kind(of: expectedFunctionType),
                      case let .functionType(specialized) = types.kind(of: specializedType)
                else {
                    return specializedType
                }
                return types.make(.functionType(FunctionType(
                    contextReceivers: expected.contextReceivers,
                    receiver: expected.receiver,
                    params: expected.params,
                    returnType: specialized.returnType,
                    isSuspend: specialized.isSuspend,
                    isCallableReference: specialized.isCallableReference,
                    nullability: specialized.nullability,
                    throws: specialized.throws
                )))
            }()
            let specializedContextTypes = shape.boundContextParameterTypes.map {
                types.substituteTypeParameters(
                    in: $0, substitution: solution.substitution, typeVarBySymbol: typeVars
                )
            }
            guard zip(shape.contextArgumentTypes, specializedContextTypes).allSatisfy({ actualType, requiredType in
                types.isSubtype(
                    types.makeNonNullable(actualType),
                    types.makeNonNullable(requiredType)
                )
            }) else { return nil }
            guard callableReferenceTypeMatches(
                specializedType, expected: matchingExpectedFunctionType,
                expectedCallableReferenceReturnType: expectedCallableReferenceReturnType,
                postponedReturn: postponedReturnTypeParameter,
                deferScalarVarargInputTypeParameters: shape.isScalarVarargAdaptation,
                sema: sema
            ) else { return nil }
            return ContextualCallableReferenceBinding(
                functionType: expressionType,
                typeArguments: arguments,
                parameterMapping: shape.parameterMapping,
                requiresAdapter: shape.requiresAdapter,
                isSignatureAdapted: shape.isSignatureAdapted,
                boundContextParameterTypes: specializedContextTypes,
                defaultArgumentOwner: defaultArgumentOwner
            )
        }
        func deferredToEnclosingInference(
            shape: CallableReferenceFunctionShape
        ) -> ContextualCallableReferenceBinding? {
            guard defersToEnclosingInference,
                  nullableReceiverConstraint == nil,
                  !signature.typeParameterSymbols.isEmpty
            else { return nil }
            let types = sema.types
            let callableType = shape.functionType
            let inferredType = expectedFunctionType.flatMap { expected in
                unitCoercedCallableReferenceType(callableType, expectedFunctionType: expected, sema: sema)
            } ?? callableType
            let typeVars = types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            // A type parameter that occurs only in the reference's return type
            // has no input evidence to solve it, and binding it to its upper
            // bound here would hide it from the enclosing call's solver (the
            // expected return is the call's own postponed inference parameter).
            // Defer it to that parameter instead, so the call's other
            // arguments can still determine the final instantiation. Only the
            // exact `T`-as-return shape qualifies: a parameter nested inside a
            // compound return (`Box<T>`) is not interchangeable with the whole
            // expected return, parameters with real upper bounds must keep
            // those bounds checked here, and reified parameters still require
            // concrete call-site arguments. Only the nullable `Any?` bound is
            // exempt: nothing downstream re-checks a deferred parameter's
            // declared bounds once the enclosing call solves its inference
            // parameter, and `Any?` accepts every type (including nullable
            // ones) while a non-null `Any` bound does not.
            var deferredReturnSubstitution: [SymbolID: TypeID] = [:]
            if let postponedReturnTypeParameter,
               let expectedFunctionType,
               case let .functionType(expectedFunction) = types.kind(of: expectedFunctionType),
               case let .typeParam(expectedParameter) = types.kind(of: expectedFunction.returnType),
               expectedParameter.symbol == postponedReturnTypeParameter,
               case let .functionType(actualFunction) = types.kind(of: inferredType),
               case let .typeParam(actualReturnParameter) = types.kind(of: actualFunction.returnType)
            {
                let inputs = actualFunction.contextReceivers
                    + (actualFunction.receiver.map { [$0] } ?? [])
                    + actualFunction.params
                for (index, symbol) in signature.typeParameterSymbols.enumerated() {
                    guard actualReturnParameter.symbol == symbol,
                          !signature.reifiedTypeParameterIndices.contains(index),
                          upperBounds(index, symbol).allSatisfy({
                              $0 == types.nullableAnyType
                          }),
                          !inputs.contains(where: { types.typeContainsTypeParam($0, symbol: symbol) })
                    else { continue }
                    deferredReturnSubstitution[symbol] = expectedFunction.returnType
                }
            }
            var substitution: [TypeVarID: TypeID] = [:]
            var arguments: [TypeID] = []
            let ownerArguments = boundOwnerArguments()
            for (index, symbol) in signature.typeParameterSymbols.enumerated() {
                guard let variable = typeVars[symbol] else { return nil }
                var argument: TypeID
                if ownerArguments.indices.contains(index) {
                    argument = ownerArguments[index]
                } else if let deferred = deferredReturnSubstitution[symbol] {
                    argument = deferred
                } else {
                    let bounds = upperBounds(index, symbol)
                    argument = bounds.isEmpty ? types.nullableAnyType : types.glb(bounds)
                    // An F-bounded parameter (`T : Comparable<T>`) would
                    // substitute to a type still mentioning the parameter
                    // itself; fall back to the trivial bound instead of
                    // leaking an unsubstituted type parameter.
                    if signature.typeParameterSymbols.contains(where: {
                        types.typeContainsTypeParam(argument, symbol: $0)
                    }) {
                        argument = types.nullableAnyType
                    }
                }
                substitution[variable] = argument
                arguments.append(argument)
            }
            let specializedType = types.substituteTypeParameters(
                in: inferredType, substitution: substitution, typeVarBySymbol: typeVars
            )
            if let expectedFunctionType,
               case let .functionType(expectedFunction) = types.kind(of: expectedFunctionType),
               case let .functionType(specializedFunction) = types.kind(of: specializedType),
               case let .classType(expectedReturn) = types.kind(of: types.makeNonNullable(expectedFunction.returnType)),
               case let .classType(actualReturn) = types.kind(of: types.makeNonNullable(specializedFunction.returnType)),
               !types.isNominalSubtypeSymbol(actualReturn.classSymbol, of: expectedReturn.classSymbol)
            {
                return nil
            }
            return ContextualCallableReferenceBinding(
                functionType: specializedType,
                typeArguments: arguments,
                parameterMapping: shape.parameterMapping,
                requiresAdapter: shape.requiresAdapter,
                isSignatureAdapted: shape.isSignatureAdapted,
                boundContextParameterTypes: shape.boundContextParameterTypes.map {
                    types.substituteTypeParameters(
                        in: $0, substitution: substitution, typeVarBySymbol: typeVars
                    )
                },
                defaultArgumentOwner: defaultArgumentOwner
            )
        }
        let shapes = functionShapes()
        for shape in shapes {
            if let result = attempt(shape: shape) { return result }
        }
        for shape in shapes {
            if let result = deferredToEnclosingInference(shape: shape) { return result }
        }
        return nil
    }

    private func callableReferenceTypeMatches(
        _ actualType: TypeID,
        expected: TypeID?,
        expectedCallableReferenceReturnType: TypeID? = nil,
        postponedReturn: SymbolID?,
        deferScalarVarargInputTypeParameters: Bool = false,
        sema: SemaModule
    ) -> Bool {
        if let expectedCallableReferenceReturnType {
            guard case let .functionType(actual) = sema.types.kind(of: actualType),
                  sema.types.isSubtype(actual.returnType, expectedCallableReferenceReturnType)
            else { return false }
        }
        guard let expected else { return true }
        var matchingExpected = suspendConvertedCallableReferenceExpectedType(
            actualType, expectedFunctionType: expected, sema: sema
        ) ?? expected
        if deferScalarVarargInputTypeParameters,
           case let .functionType(actual) = sema.types.kind(of: actualType),
           case let .functionType(context) = sema.types.kind(of: matchingExpected)
        {
            let actualInputs = (actual.receiver.map { [$0] } ?? []) + actual.params
            var expectedInputs = (context.receiver.map { [$0] } ?? []) + context.params
            guard actualInputs.count == expectedInputs.count else { return false }
            var deferredInput = false
            for index in expectedInputs.indices where sema.types.typeContainsAnyTypeParam(expectedInputs[index]) {
                expectedInputs[index] = actualInputs[index]
                deferredInput = true
            }
            if deferredInput {
                let receiverCount = context.receiver == nil ? 0 : 1
                let deferredExpected = sema.types.make(.functionType(FunctionType(
                    contextReceivers: context.contextReceivers,
                    receiver: receiverCount == 0 ? nil : expectedInputs.first,
                    params: Array(expectedInputs.dropFirst(receiverCount)),
                    returnType: context.returnType,
                    isSuspend: context.isSuspend,
                    isCallableReference: context.isCallableReference,
                    nullability: context.nullability,
                    throws: context.throws
                )))
                matchingExpected = deferredExpected
            }
        }
        guard let postponedReturn,
              case let .functionType(actual) = sema.types.kind(of: actualType),
              case let .functionType(context) = sema.types.kind(of: matchingExpected),
              case let .typeParam(parameter) = sema.types.kind(of: context.returnType),
              parameter.symbol == postponedReturn
        else {
            return sema.types.isSubtype(actualType, matchingExpected)
                || contextFlattenedCallableReferenceMatch(
                    actualType, expected: matchingExpected, sema: sema
                )
        }
        for bound in sema.symbols.typeParameterUpperBounds(for: postponedReturn)
            where !sema.types.typeContainsAnyTypeParam(bound) {
            let resultBound = parameter.nullability == .nullable ? sema.types.makeNullable(bound) : bound
            guard sema.types.isSubtype(actual.returnType, resultBound) else { return false }
        }
        let comparison = sema.types.make(.functionType(FunctionType(
            contextReceivers: context.contextReceivers, receiver: context.receiver,
            params: context.params, returnType: actual.returnType,
            isSuspend: context.isSuspend, isCallableReference: context.isCallableReference,
            nullability: context.nullability, throws: context.throws
        )))
        return sema.types.isSubtype(actualType, comparison)
    }

    func contextFlattenedFunctionType(_ type: TypeID, sema: SemaModule) -> TypeID {
        guard case let .functionType(function) = sema.types.kind(of: type),
              !function.contextReceivers.isEmpty
        else { return type }
        return sema.types.make(.functionType(FunctionType(
            receiver: nil,
            params: function.contextReceivers
                + (function.receiver.map { [$0] } ?? [])
                + function.params,
            returnType: function.returnType,
            isSuspend: function.isSuspend,
            isCallableReference: function.isCallableReference,
            nullability: function.nullability,
            throws: function.throws
        )))
    }

    private func contextFlattenedCallableReferenceMatch(
        _ actualType: TypeID,
        expected: TypeID?,
        sema: SemaModule
    ) -> Bool {
        guard let expected,
              case let .functionType(actual) = sema.types.kind(of: actualType),
              case let .functionType(expectedFunction) = sema.types.kind(of: expected),
              !actual.contextReceivers.isEmpty || !expectedFunction.contextReceivers.isEmpty
        else { return false }
        return sema.types.isSubtype(
            contextFlattenedFunctionType(actualType, sema: sema),
            contextFlattenedFunctionType(expected, sema: sema)
        )
    }

    func reflectiveCallableReferenceReturnType(
        from expectedType: TypeID,
        sema: SemaModule
    ) -> TypeID? {
        guard let kFunctionSymbol = sema.types.kFunctionInterfaceSymbol,
              case let .classType(functionType) = sema.types.kind(of: sema.types.makeNonNullable(expectedType)),
              functionType.classSymbol == kFunctionSymbol,
              functionType.args.count == 1
        else { return nil }
        switch functionType.args[0] {
        case let .invariant(type), let .out(type): return type
        case .in, .star: return nil
        }
    }

}
