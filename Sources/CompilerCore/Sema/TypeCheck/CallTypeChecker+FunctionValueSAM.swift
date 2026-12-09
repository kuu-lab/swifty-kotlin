extension CallTypeChecker {
    func functionValueSamArgumentExpectedType(
        _ exprID: ExprID,
        parameterType: TypeID,
        ctx: TypeInferenceContext
    ) -> TypeID {
        var candidates: [SymbolID] = []
        return LeanParser.functionValueSamExpectedType(parameterType) { query in
            functionValueSamFacts(query, expression: exprID, sema: ctx.sema) {
                switch query {
                case let .withParameterNullability(function, parameter):
                    return .type(ctx.sema.types.withNullability(ctx.sema.types.nullability(of: parameter), for: function))
                case .namedCallCandidateCount:
                    if case let .call(callee, _, _, _) = ctx.ast.arena.expr(exprID),
                       case let .nameRef(name, _) = ctx.ast.arena.expr(callee)
                    {
                        candidates = ctx.cachedScopeLookup(name).filter {
                            ctx.sema.symbols.functionSignature(for: $0) != nil
                        }
                    }
                    return .count(candidates.count)
                case let .candidateReturnsFunction(index):
                    guard let type = ctx.sema.symbols.functionSignature(for: candidates[index])?.returnType,
                          case .functionType = ctx.sema.types.kind(of: type)
                    else { return .flag(false) }
                    return .flag(true)
                default:
                    preconditionFailure("Unexpected query while selecting a SAM expected type")
                }
            }
        }
    }

    func bindResolvedFunctionValueSamArguments(
        _ id: ExprID,
        chosen: SymbolID,
        resolved: ResolvedCall,
        sema: SemaModule
    ) {
        let args: [CallArgument]
        switch driver.ast.arena.expr(id) {
        case let .call(_, _, arguments, _), let .memberCall(_, _, _, arguments, _):
            args = arguments
        default:
            return
        }
        guard let signature = sema.symbols.functionSignature(for: chosen) else { return }
        let typeVars = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        for (index, argument) in args.enumerated() {
            let expression = argument.expr
            let binding = LeanParser.resolvedFunctionValueSamBinding(isSpread: argument.isSpread) { query in
                functionValueSamFacts(query, expression: expression, sema: sema) {
                    switch query {
                    case .wasSamConverted:
                        return .flag(sema.bindings.isSamConversion(expression))
                    case .isLambda:
                        if case .lambdaLiteral = driver.ast.arena.expr(expression) { return .flag(true) }
                        return .flag(false)
                    case .underlyingFunction:
                        return .type(sema.bindings.samUnderlyingFunctionType(for: expression))
                    case .mappedParameter:
                        guard let parameterIndex = resolved.parameterMapping[index],
                              signature.parameterTypes.indices.contains(parameterIndex)
                        else { return .type(nil) }
                        return .type(sema.types.substituteTypeParameters(
                            in: signature.parameterTypes[parameterIndex],
                            substitution: resolved.substitutedTypeArguments,
                            typeVarBySymbol: typeVars
                        ))
                    case let .isClass(type):
                        if case .classType = sema.types.kind(of: type) { return .flag(true) }
                        return .flag(false)
                    case let .isClassWhenNonNullable(type):
                        if case .classType = sema.types.kind(of: sema.types.makeNonNullable(type)) { return .flag(true) }
                        return .flag(false)
                    case let .isSubtype(source, target):
                        return .flag(sema.types.isSubtype(source, target))
                    default:
                        preconditionFailure("Unexpected query while binding a resolved SAM argument")
                    }
                }
            }
            guard let binding else { continue }

            sema.bindings.markSamConversion(expression)
            sema.bindings.bindSamUnderlyingFunctionType(expression, type: binding.function)
            sema.bindings.bindSamInterfaceType(expression, type: binding.interface)
            if binding.rebindExpression { sema.bindings.bindExprType(expression, type: binding.interface) }
        }
    }

    private func functionValueSamFacts(
        _ query: LeanParser.FunctionValueSamQuery,
        expression: ExprID,
        sema: SemaModule,
        additionalFacts: () -> LeanParser.FunctionValueSamAnswer
    ) -> LeanParser.FunctionValueSamAnswer {
        switch query {
        case let .samFunction(interface):
            return .type(driver.helpers.samFunctionType(for: interface, sema: sema).map {
                sema.types.make(.functionType($0))
            })
        case .expressionType:
            return .type(sema.bindings.exprType(for: expression))
        case let .isFunction(type):
            if case .functionType = sema.types.kind(of: type) { return .flag(true) }
            return .flag(false)
        case let .hasWitness(source, target):
            return .flag(sema.types.functionTypeWitness(from: source, compatibleWith: target) != nil)
        default:
            return additionalFacts()
        }
    }
}
