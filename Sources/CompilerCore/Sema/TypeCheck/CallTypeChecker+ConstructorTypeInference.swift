extension CallTypeChecker {
    func validateConstructorTypeInference(
        _ resolved: ResolvedCall,
        args: [CallArgument],
        argTypes: [TypeID],
        explicitTypeArgs: [TypeID],
        expectedType: TypeID?,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> ResolvedCall {
        let sema = ctx.sema
        guard resolved.diagnostic == nil,
              let chosen = resolved.chosenCallee,
              sema.symbols.symbol(chosen)?.kind == .constructor,
              let signature = sema.symbols.functionSignature(for: chosen),
              signature.classTypeParameterCount > 0
        else { return resolved }
        let lexicalParameters = driver.helpers.lexicalTypeParameterSymbols(in: ctx)
        let capturedEnclosingParameters: Set<SymbolID> = sema.symbols.parentSymbol(for: chosen)
            .map { Set(sema.types.enclosingTypeParameterSymbols(for: $0)) } ?? []
        let variables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        let classParameters = signature.typeParameterSymbols.prefix(signature.classTypeParameterCount)
        let session = ctx.builderInference
        let selection = LeanParser.firstConstructorInferenceDiagnostic(
            count: classParameters.count,
            facts: { parameterIndex in
                let symbol = classParameters[parameterIndex]
                let selfSubstitution: Bool
                if let variable = variables[symbol],
                   let inferred = resolved.substitutedTypeArguments[variable],
                   case let .typeParam(parameter) = sema.types.kind(of: inferred)
                {
                    selfSubstitution = parameter.capture == nil && parameter.symbol == symbol
                } else {
                    selfSubstitution = false
                }
                return LeanParser.ConstructorParameterFacts(
                    selfSubstitution: selfSubstitution,
                    capturedEnclosing: capturedEnclosingParameters.contains(symbol),
                    activeBuilderInference: session.map { !$0.isFinalized && $0.typeVarBySymbol[symbol] != nil } ?? false,
                    lexical: lexicalParameters.contains(symbol)
                )
            },
            evidence: { parameterIndex in
                let symbol = classParameters[parameterIndex]
                let hasExpectedEvidence = expectedType.map { expected in
                    guard let variable = variables[symbol] else { return false }
                    return ctx.resolver.decomposeSubtypeConstraint(
                        subtype: signature.returnType, supertype: expected,
                        typeVarBySymbol: variables, typeSystem: sema.types, blameRange: range
                    ).contains { constraint in
                        switch (constraint.left, constraint.right) {
                        case let (.variable(left), .variable(right)):
                            return left == variable && right == variable
                        case let (.variable(constrained), .type(bound)),
                             let (.type(bound), .variable(constrained)):
                            return constrained == variable && sema.types.typeContainsTypeParam(bound, symbol: symbol)
                        default:
                            return false
                        }
                    }
                } ?? false
                let hasExplicitEvidence = resolvedExplicitTypeArgument(at: parameterIndex, in: explicitTypeArgs)
                    .map { sema.types.typeContainsTypeParam($0, symbol: symbol) } ?? false
                let hasArgumentEvidence = args.indices.contains { argumentIndex in
                    guard let parameterIndex = resolved.parameterMapping[argumentIndex],
                          signature.parameterTypes.indices.contains(parameterIndex),
                          sema.types.typeContainsTypeParam(signature.parameterTypes[parameterIndex], symbol: symbol),
                          argTypes.indices.contains(argumentIndex)
                    else { return false }
                    let argument = args[argumentIndex]
                    let type = argTypes[argumentIndex]
                    if case let .lambdaLiteral(params, _, _, _) = ctx.ast.arena.expr(argument.expr) {
                        let annotations = driver.exprChecker.resolveLambdaParamAnnotations(
                            argument.expr, ctx: ctx, paramCount: params.count
                        )
                        return annotations?.contains { annotation in
                            annotation.map { sema.types.typeContainsTypeParam($0, symbol: symbol) } ?? false
                        } ?? false
                    }
                    return sema.types.typeContainsTypeParam(type, symbol: symbol)
                }
                return LeanParser.ConstructorInferenceEvidence(
                    expectedType: hasExpectedEvidence,
                    explicitType: hasExplicitEvidence,
                    argument: hasArgumentEvidence
                )
            }
        )
        switch selection {
        case .none:
            return resolved
        case .unavailable:
            LeanParser.reportUnavailable(sema.diagnostics, at: range)
            return resolved
        case .parameter:
            return ResolvedCall(
                chosenCallee: nil,
                substitutedTypeArguments: [:],
                parameterMapping: [:],
                diagnostic: Diagnostic(
                    severity: .error,
                    code: "KSWIFTK-SEMA-INFER",
                    message: "Cannot infer type argument from the call arguments and expected type; provide explicit type arguments or an explicit expected type.",
                    primaryRange: range,
                    secondaryRanges: []
                )
            )
        }
    }
}
