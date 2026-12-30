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
        guard let chosenCallee, let signature = sema.symbols.functionSignature(for: chosenCallee) else {
            return
        }
        // Some linked non-reified conversions explicitly consume the
        // instantiated result's nominal type token. Forward a genuine caller
        // witness or encode the actual concrete type; never fabricate zero.
        if requiresRuntimeCallResultTypeToken(target: chosenCallee, sema: sema) {
            if let actual = instantiatedRuntimeCallResultTypeToken(target: chosenCallee, binding: callBinding,
                sema: sema, interner: interner) {
                if case let .typeParam(parameter) = sema.types.kind(of: actual),
                   parameter.capture == nil, parameter.nullability == .nonNull,
                   sema.symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) == true,
                   let witness = driver.ctx.localValue(for: SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter.symbol)) {
                    // The ordinary function parameter/capture binding must
                    // actually contain this token. A reified flag alone is
                    // not permission to emit an unbound symbol reference.
                    arguments.append(witness)
                    return
                }
                if case let .classType(nominal) = sema.types.kind(of: actual), nominal.nullability == .nonNull {
                    let token = RuntimeTypeCheckToken.encode(type: actual, sema: sema, interner: interner)
                    if token & RuntimeTypeCheckToken.baseMask == RuntimeTypeCheckToken.nominalBase {
                        arguments.append(emitConstant(.intLiteral(token), type: sema.types.intType,
                            arena: arena, into: &instructions))
                        return
                    }
                }
            }
            sema.diagnostics.error("KSWIFTK-KIR-RESULT-TOKEN",
                "Linked pointer conversion requires a concrete instantiated pointee type or a reified caller witness; erased generic conversion is not supported.",
                range: nil)
            return
        }
        guard let callBinding,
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
                let tokenExpr = lowerReifiedTypeToken(
                    parameter.symbol, tokenType: intType, arena: arena, instructions: &instructions
                )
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

        let mapping = callableValueCallBinding.parameterMapping
        let targets = providedArguments.enumerated().map { index, argument -> UInt64 in
            guard argument != .invalid, let parameter = mapping[index] else { return .max }
            return UInt64(exactly: parameter) ?? .max
        }
        guard let order = LeanParser.callableValueArgumentOrder(
            parameterCount: functionType.params.count,
            mappingCount: mapping.count,
            argumentTargets: targets
        ) else {
            return providedArguments
        }
        return order.map { providedArguments[$0] }
    }

    /// Reuse an already selected declaration without running nominal fallback lookup.
    func recoverSelectedMemberCallBinding(
        exprID: ExprID,
        argumentCount: Int,
        sema: SemaModule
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
            return recoveredMemberCallBinding(
                chosenCallee: symbol, parameterMapping: existingBinding?.parameterMapping,
                argumentCount: argumentCount
            )
        }
        return nil
    }

    func recoverMemberCallBinding(
        exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        argumentExprs: [ExprID],
        sema: SemaModule,
        interner: StringInterner
    ) -> CallBinding? {
        if let selected = recoverSelectedMemberCallBinding(
            exprID: exprID, argumentCount: argumentExprs.count, sema: sema
        ) {
            return selected
        }
        let existingBinding = sema.bindings.callBindings[exprID]
        guard let receiverType = sema.bindings.exprTypes[receiverExpr] else {
            return nil
        }
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        guard let classType = resolveClassType(nonNullReceiverType, sema: sema) else {
            return nil
        }
        let argumentTypes = argumentExprs.map { exprID in
            sema.bindings.exprTypes[exprID] ?? sema.types.anyType
        }
        guard let chosen = LeanMemberCallBindingPlanner.select(
            rootOwner: classType.classSymbol,
            nullableReceiver: receiverType != nonNullReceiverType,
            nonNullReceiverType: nonNullReceiverType,
            argumentTypes: argumentTypes,
            calleeName: calleeName,
            sema: sema,
            interner: interner,
            ownerTypeArguments: classType.args
        ) else {
            return nil
        }

        return recoveredMemberCallBinding(
            chosenCallee: chosen, parameterMapping: existingBinding?.parameterMapping,
            argumentCount: argumentExprs.count
        )
    }

    private func recoveredMemberCallBinding(
        chosenCallee: SymbolID,
        parameterMapping: [Int: Int]?,
        argumentCount: Int
    ) -> CallBinding {
        let mapping: [Int: Int]
        if let parameterMapping, !parameterMapping.isEmpty {
            mapping = parameterMapping
        } else {
            var positionalMapping: [Int: Int] = [:]
            for index in 0 ..< argumentCount {
                positionalMapping[index] = index
            }
            mapping = positionalMapping
        }
        return CallBinding(chosenCallee: chosenCallee, substitutedTypeArguments: [], parameterMapping: mapping)
    }
}
