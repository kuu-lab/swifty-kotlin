private enum ReifiedCallTokenAction: UInt64 {
    case encodeArgument = 0
    case forwardParameter = 1
    case forwardNullableParameter = 2
    case encodeAny = 3
}

private enum ReifiedCallComponentAction: UInt64 {
    case omit = 0
    case argument = 1
    case typeParameter = 2
    case any = 3
}

extension CallLowerer {
    func appendReifiedTypeTokens(
        chosenCallee: SymbolID?,
        callBinding: CallBinding?,
        sema: SemaModule,
        interner: StringInterner,
        arena: KIRArena,
        instructions: inout [KIRInstruction],
        arguments: inout [KIRExprID]
    ) {
        guard let chosenCallee,
              let callBinding,
              let signature = sema.symbols.functionSignature(for: chosenCallee),
              !signature.reifiedTypeParameterIndices.isEmpty
        else {
            return
        }

        let indices = signature.reifiedTypeParameterIndices.sorted()
        var facts: [UInt64] = []
        var sourceTypeParameters: [TypeParamType?] = []
        facts.reserveCapacity(indices.count * 3)
        sourceTypeParameters.reserveCapacity(indices.count)
        for index in indices {
            let concreteType = index < callBinding.substitutedTypeArguments.count
                ? callBinding.substitutedTypeArguments[index]
                : sema.types.anyType
            let shape: UInt64
            let sourceParameter: TypeParamType?
            switch sema.types.kind(of: concreteType) {
            case let .typeParam(parameter):
                shape = 1
                sourceParameter = parameter
            case let .intersection(parts):
                if parts.contains(sema.types.anyType),
                   let parameter = parts.compactMap({ part -> TypeParamType? in
                       if case let .typeParam(parameter) = sema.types.kind(of: part) { return parameter }
                       return nil
                   }).first {
                    shape = 2
                    sourceParameter = parameter
                } else {
                    shape = 0
                    sourceParameter = nil
                }
            default:
                shape = 0
                sourceParameter = nil
            }
            facts.append(shape)
            facts.append(sourceParameter.flatMap { sema.symbols.symbol($0.symbol) }?
                .flags.contains(.reifiedTypeParameter) == true ? 1 : 0)
            facts.append(sourceParameter?.nullability == .nullable ? 1 : 0)
            sourceTypeParameters.append(sourceParameter)
        }

        let plan = requireLeanResult(LeanParser.runScan(ReifiedCallTokenPlanInput(
            facts: facts,
            runtimeBridge: kirIsRuntimeBridgedCallee(chosenCallee, sema: sema),
            legacyABI: sema.symbols.symbol(chosenCallee)?.flags.contains(.legacyReifiedClassTokenABI) == true
        ))).words
        precondition(plan.count == indices.count * 2, "Invalid Lean reified call token plan")

        let intType = sema.types.make(.primitive(.int, .nonNull))
        for (position, index) in indices.enumerated() {
            let concreteType = index < callBinding.substitutedTypeArguments.count
                ? callBinding.substitutedTypeArguments[index]
                : sema.types.anyType
            let sourceParameter = sourceTypeParameters[position]
            guard let tokenAction = ReifiedCallTokenAction(rawValue: plan[position * 2]),
                  let componentAction = ReifiedCallComponentAction(rawValue: plan[position * 2 + 1])
            else {
                preconditionFailure("Invalid Lean reified call token action")
            }

            switch tokenAction {
            case .encodeArgument, .encodeAny:
                let tokenType = tokenAction == .encodeAny ? sema.types.anyType : concreteType
                let encodedToken = RuntimeTypeCheckToken.encode(type: tokenType, sema: sema, interner: interner)
                let tokenExpr = arena.appendExpr(.intLiteral(encodedToken), type: intType)
                instructions.append(.constValue(result: tokenExpr, value: .intLiteral(encodedToken)))
                arguments.append(tokenExpr)
            case .forwardParameter, .forwardNullableParameter:
                guard let parameter = sourceParameter else {
                    preconditionFailure("Lean forwarded a missing reified source type parameter")
                }
                let tokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter.symbol)
                let tokenExpr: KIRExprID
                if let capturedToken = driver.ctx.localValue(for: tokenSymbol) {
                    tokenExpr = capturedToken
                } else {
                    tokenExpr = arena.appendExpr(.symbolRef(tokenSymbol), type: intType)
                    instructions.append(.constValue(result: tokenExpr, value: .symbolRef(tokenSymbol)))
                }
                if tokenAction == .forwardNullableParameter {
                    arguments.append(RuntimeTypeCheckToken.emitNullableToken(
                        tokenExpr, sema: sema, interner: interner, arena: arena, instructions: &instructions
                    ))
                } else {
                    arguments.append(tokenExpr)
                }
            }

            let componentType: TypeID
            switch componentAction {
            case .omit:
                continue
            case .argument:
                componentType = concreteType
            case .typeParameter:
                guard let sourceParameter else {
                    preconditionFailure("Lean selected a missing reified component type parameter")
                }
                componentType = sema.types.make(.typeParam(sourceParameter))
            case .any:
                componentType = sema.types.anyType
            }
            arguments.append(driver.lowerKTypeExpr(
                for: componentType, sema: sema, arena: arena,
                interner: interner, instructions: &instructions
            ))
        }
    }

    func appendDefaultMaskArgument(
        _ defaultMask: Int64,
        sema: SemaModule,
        arena: KIRArena,
        instructions: inout [KIRInstruction],
        arguments: inout [KIRExprID]
    ) {
        let maskType = sema.types.make(.primitive(.long, .nonNull))
        let maskExpr = arena.appendExpr(.intLiteral(Int64(defaultMask)), type: maskType)
        instructions.append(.constValue(result: maskExpr, value: .intLiteral(Int64(defaultMask))))
        arguments.append(maskExpr)
    }

    func appendDefaultMaskArguments(
        _ defaultMasks: [Int64],
        sema: SemaModule,
        arena: KIRArena,
        instructions: inout [KIRInstruction],
        arguments: inout [KIRExprID]
    ) {
        for defaultMask in defaultMasks {
            appendDefaultMaskArgument(
                defaultMask,
                sema: sema,
                arena: arena,
                instructions: &instructions,
                arguments: &arguments
            )
        }
    }

    func normalizedCallableValueArguments(
        providedArguments: [KIRExprID],
        callableValueCallBinding: CallableValueCallBinding?,
        sema: SemaModule
    ) -> [KIRExprID] {
        guard let callableValueCallBinding,
              case let .functionType(functionType) = sema.types.kind(of: callableValueCallBinding.functionType)
        else {
            return providedArguments
        }

        let parameterCount = functionType.params.count
        guard parameterCount == providedArguments.count,
              !callableValueCallBinding.parameterMapping.isEmpty
        else {
            return providedArguments
        }

        var reordered = Array(repeating: KIRExprID.invalid, count: parameterCount)
        for (argIndex, paramIndex) in callableValueCallBinding.parameterMapping {
            guard argIndex >= 0,
                  argIndex < providedArguments.count,
                  paramIndex >= 0,
                  paramIndex < parameterCount,
                  reordered[paramIndex] == .invalid
            else {
                return providedArguments
            }
            reordered[paramIndex] = providedArguments[argIndex]
        }

        guard !reordered.contains(.invalid) else {
            return providedArguments
        }
        return reordered
    }

    func recoverMemberCallBinding(
        exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        argumentExprs: [ExprID],
        sema: SemaModule,
        interner: StringInterner
    ) -> CallBinding? {
        let existingBinding = sema.bindings.callBindings[exprID]
        if let existing = existingBinding,
           existing.chosenCallee != .invalid,
           sema.symbols.symbol(existing.chosenCallee) != nil
        {
            return existing
        }
        if case let .symbol(symbol)? = sema.bindings.callableTarget(for: exprID),
           symbol != .invalid,
           let signature = sema.symbols.functionSignature(for: symbol),
           signature.receiverType != nil
        {
            let parameterMapping = normalizedParameterMapping(
                existingBinding?.parameterMapping,
                argumentCount: argumentExprs.count
            )
            return CallBinding(
                chosenCallee: symbol,
                substitutedTypeArguments: [],
                parameterMapping: parameterMapping
            )
        }

        guard let receiverType = sema.bindings.exprTypes[receiverExpr] else {
            return nil
        }
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        guard let classType = resolveClassType(nonNullReceiverType, sema: sema) else {
            return nil
        }
        var ownerQueue: [SymbolID] = [classType.classSymbol]
        var visitedOwners: Set<SymbolID> = []
        var candidates: [SymbolID] = []
        while let owner = ownerQueue.first {
            ownerQueue.removeFirst()
            guard visitedOwners.insert(owner).inserted,
                  let ownerSymbol = sema.symbols.symbol(owner)
            else {
                continue
            }
            let memberFQName = ownerSymbol.fqName + [calleeName]
            for candidate in sema.symbols.lookupAll(fqName: memberFQName) {
                // The fqName lookup already scopes candidates to this owner;
                // comparing parentSymbol IDs is wrong when the same nominal
                // owner exists twice (e.g. a stdlib artifact import beside a
                // bundled declaration gives members a different SymbolID
                // under the identical fqName).
                guard let symbol = sema.symbols.symbol(candidate),
                      symbol.kind == .function
                else {
                    continue
                }
                candidates.append(candidate)
            }
            ownerQueue.append(contentsOf: sema.symbols.directSupertypes(for: owner))
        }
        if receiverType != nonNullReceiverType {
            candidates.append(contentsOf: extensionCandidates(
                named: calleeName,
                nonNullReceiverType: nonNullReceiverType,
                argumentCount: argumentExprs.count,
                sema: sema,
                interner: interner
            ))
        }
        // Duplicate registrations (bundled source decl beside an artifact
        // import) share the fqName; prefer the imported symbol — its link
        // name is the one the artifact actually exports, while a bundled
        // decl's `kk_fn_*` symbol exists only in source-injection mode.
        candidates.sort { lhs, rhs in
            let lhsImported = sema.symbols.symbol(lhs)?.declSite == nil
            let rhsImported = sema.symbols.symbol(rhs)?.declSite == nil
            if lhsImported != rhsImported {
                return lhsImported
            }
            return lhs.rawValue < rhs.rawValue
        }
        guard !candidates.isEmpty else {
            return nil
        }

        let argumentTypes = argumentExprs.map { exprID in
            sema.bindings.exprTypes[exprID] ?? sema.types.anyType
        }

        let matched = candidates.first { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == argumentTypes.count
            else {
                return false
            }
            // Member signatures are declared against the owner's nominal type
            // parameters (`MutableList<E>.add(element: E)`); check argument
            // compatibility after substituting the receiver's type arguments
            // so `MutableList<Any>.add` accepts a concrete enum/class element
            // instead of leaving the call unbound.
            let candidateOwner = sema.symbols.parentSymbol(for: candidate)
            return zip(argumentTypes, signature.parameterTypes).allSatisfy { argumentType, parameterType in
                let effectiveParameterType = candidateOwner.map {
                    sema.types.substituteNominalTypeParameters(
                        in: parameterType, owner: $0, ownerArgs: classType.args
                    )
                } ?? parameterType
                return sema.types.isSubtype(argumentType, effectiveParameterType)
            }
        }

        guard let chosen = matched else {
            return nil
        }

        let parameterMapping = normalizedParameterMapping(
            existingBinding?.parameterMapping,
            argumentCount: argumentExprs.count
        )
        return CallBinding(
            chosenCallee: chosen,
            substitutedTypeArguments: [],
            parameterMapping: parameterMapping
        )
    }

    private func extensionCandidates(
        named calleeName: InternedString,
        nonNullReceiverType: TypeID,
        argumentCount: Int,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        func receiverMatches(_ candidate: SymbolID) -> Bool {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType,
                  signature.parameterTypes.count == argumentCount
            else {
                return false
            }
            let declaredNonNullReceiver = sema.types.makeNonNullable(declaredReceiver)
            if sema.types.isSubtype(nonNullReceiverType, declaredNonNullReceiver) {
                return true
            }
            // Generic nullable-receiver predicates such as Map<K, V>?.isNullOrEmpty()
            // do not reduce to a plain subtype check once their type parameters are
            // left as symbols. For these zero-argument collection predicates, match
            // the nominal receiver instead so KIR can still recover the stdlib call.
            guard argumentCount == 0,
                  interner.resolve(calleeName) == "isNullOrEmpty",
                  let actualClassType = resolveClassType(nonNullReceiverType, sema: sema),
                  let declaredClassType = resolveClassType(declaredNonNullReceiver, sema: sema)
            else {
                return false
            }
            let actualReceiverSymbol = actualClassType.classSymbol
            let declaredReceiverSymbol = declaredClassType.classSymbol
            return actualReceiverSymbol == declaredReceiverSymbol
                || sema.types.isNominalSubtypeSymbol(actualReceiverSymbol, of: declaredReceiverSymbol)
        }

        return sema.symbols.lookupByShortName(calleeName).compactMap { candidate in
            guard let symbol = sema.symbols.symbol(candidate) else {
                return nil
            }
            switch symbol.kind {
            case .function:
                return receiverMatches(candidate) ? candidate : nil
            case .property:
                guard argumentCount == 0,
                      let getter = sema.symbols.extensionPropertyGetterAccessor(for: candidate),
                      receiverMatches(getter)
                else {
                    return nil
                }
                return getter
            default:
                return nil
            }
        }
    }

    private func normalizedParameterMapping(
        _ parameterMapping: [Int: Int]?,
        argumentCount: Int
    ) -> [Int: Int] {
        if let parameterMapping, !parameterMapping.isEmpty {
            return parameterMapping
        }
        var positionalMapping: [Int: Int] = [:]
        for index in 0 ..< argumentCount {
            positionalMapping[index] = index
        }
        return positionalMapping
    }
}
