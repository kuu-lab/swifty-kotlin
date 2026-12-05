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

        let carriesComponent = !kirIsRuntimeBridgedCallee(chosenCallee, sema: sema)
            && sema.symbols.symbol(chosenCallee)?.flags.contains(.legacyReifiedClassTokenABI) != true
        let intType = sema.types.make(.primitive(.int, .nonNull))
        for index in signature.reifiedTypeParameterIndices.sorted() {
            let concreteType = index < callBinding.substitutedTypeArguments.count
                ? callBinding.substitutedTypeArguments[index]
                : sema.types.anyType
            var forwardedParameter: TypeParamType?
            var tokenType = concreteType
            switch sema.types.kind(of: concreteType) {
            case let .typeParam(parameter):
                forwardedParameter = parameter
            case let .intersection(parts):
                if parts.contains(sema.types.anyType),
                   let parameter = parts.compactMap({ part -> TypeParamType? in
                       if case let .typeParam(parameter) = sema.types.kind(of: part) { return parameter }
                       return nil
                   }).first {
                    if sema.symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) == true {
                        forwardedParameter = parameter
                    } else {
                        // Kotlin 2.3.10 erases an unreified U & Any to Any for
                        // this reified invocation, rather than rejecting it.
                        tokenType = sema.types.anyType
                    }
                }
            default:
                break
            }
            let componentType = forwardedParameter.map { sema.types.make(.typeParam($0)) } ?? tokenType
            if let parameter = forwardedParameter,
               sema.symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) == true {
                let tokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter.symbol)
                let tokenExpr: KIRExprID
                if let capturedToken = driver.ctx.localValue(for: tokenSymbol) {
                    tokenExpr = capturedToken
                } else {
                    tokenExpr = arena.appendExpr(.symbolRef(tokenSymbol), type: intType)
                    instructions.append(.constValue(result: tokenExpr, value: .symbolRef(tokenSymbol)))
                }
                if parameter.nullability == .nullable {
                    arguments.append(RuntimeTypeCheckToken.emitNullableToken(
                        tokenExpr, sema: sema, interner: interner, arena: arena, instructions: &instructions
                    ))
                } else {
                    arguments.append(tokenExpr)
                }
                if carriesComponent {
                    arguments.append(driver.lowerKTypeExpr(
                        for: componentType, sema: sema, arena: arena,
                        interner: interner, instructions: &instructions
                    ))
                }
                continue
            }
            let encodedToken = RuntimeTypeCheckToken.encode(type: tokenType, sema: sema, interner: interner)
            let tokenExpr = arena.appendExpr(
                .intLiteral(encodedToken),
                type: intType
            )
            instructions.append(.constValue(result: tokenExpr, value: .intLiteral(encodedToken)))
            arguments.append(tokenExpr)
            if carriesComponent {
                arguments.append(driver.lowerKTypeExpr(
                    for: componentType, sema: sema, arena: arena,
                    interner: interner, instructions: &instructions
                ))
            }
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
