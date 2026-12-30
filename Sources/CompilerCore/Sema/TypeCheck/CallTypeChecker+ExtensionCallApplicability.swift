extension CallTypeChecker {
    func extensionCandidateMatchesCallShape(
        _ candidate: SymbolID,
        request: MemberCallInferenceRequest,
        argumentTypes: [TypeID],
        receiverType: TypeID,
        referenceLocals: LocalBindings? = nil
    ) -> Bool {
        guard let signature = request.sema.symbols.functionSignature(for: candidate) else { return false }
        if !request.explicitTypeArgs.isEmpty {
            let isConstructor = request.sema.symbols.symbol(candidate)?.kind == .constructor
            guard LeanParser.extensionCallTypeArgumentsMatch(
                hasExplicitTypeArgs: true,
                isConstructor: isConstructor,
                typeParameterCount: signature.typeParameterSymbols.count,
                classTypeParameterCount: signature.classTypeParameterCount,
                explicitTypeArgCount: request.explicitTypeArgs.count
            ) else { return false }
        }
        guard let mapping = parameterMappingForCallArguments(
            request.args, in: signature, callRange: request.range, ctx: request.ctx
        ) else { return false }

        for (index, argument) in request.args.enumerated() {
            var facts = LeanExtensionCallArgumentFacts()
            facts.mappingFound = mapping[index] != nil
            facts.isSpread = argument.isSpread

            var parameterType: TypeID?
            var expectedType: TypeID?
            var actualType: TypeID?
            if let parameterIndex = mapping[index],
               let rawType = contextualCallArgumentType(
                   argument, parameterIndex: parameterIndex, in: signature, ctx: request.ctx
               )
            {
                facts.rawTypeFound = true
                let explicitType = applyExplicitTypeArgs(
                    to: rawType, signature: signature, candidate: candidate,
                    explicitTypeArgs: request.explicitTypeArgs, sema: request.sema
                )
                let substitutedParameterType = applyReceiverClassTypeArgs(
                    to: explicitType, signature: signature, candidate: candidate,
                    receiverType: receiverType, sema: request.sema
                )
                let expected = request.sema.types.makeNonNullable(substitutedParameterType)
                parameterType = substitutedParameterType
                expectedType = expected
                facts.expectedIsAny = expected == request.sema.types.anyType
                facts.expectedIsError = expected == request.sema.types.errorType

                switch request.ctx.ast.arena.expr(argument.expr) {
                case let .lambdaLiteral(parameters, _, _, _):
                    facts.shape = .lambda
                    facts.lambdaParametersEmpty = parameters.isEmpty
                    facts.lambdaParameterCount = UInt64(parameters.count)
                    if case let .functionType(function) = request.sema.types.kind(of: expected) {
                        facts.expectedIsFunctionType = true
                        facts.expectedFunctionParamCount = UInt64(function.params.count)
                        // An explicitly annotated lambda input is an
                        // applicability fact, not a body-inference result.
                        // Reject a proven incompatible nearer overload before
                        // lexical scope selection hides the outer candidate.
                        if let annotations = explicitLambdaInputAnnotations(
                            at: index, args: request.args, ctx: request.ctx
                        ), annotations.count == function.params.count,
                           zip(function.params, annotations).contains(where: { input, annotation in
                               guard let annotation,
                                     !request.sema.types.typeContainsAnyTypeParam(input),
                                     annotation != request.sema.types.errorType
                               else { return false }
                               return !request.sema.types.isSubtype(input, annotation)
                           })
                        {
                            return false
                        }
                    }
                case .callableRef:
                    facts.shape = .callableRef
                    if let referenceLocals, request.ctx.builderInference == nil,
                       case .functionType = request.sema.types.kind(of: expected),
                       !request.sema.types.typeContainsAnyTypeParam(expected),
                       !typeContainsErrorType(expected, sema: request.sema),
                       !callableReferenceAcceptsArgumentType(
                           argument.expr, parameter: expected, ctx: request.ctx, locals: referenceLocals,
                           requireConcreteFunctionTargetProof: true
                       )
                    {
                        return false
                    }
                default:
                    facts.shape = .normal
                    if argumentTypes.indices.contains(index) {
                        let actual = argumentTypes[index]
                        actualType = actual
                        facts.hasActualType = true
                        facts.actualIsError = actual == request.sema.types.errorType
                        facts.actualIsAny = actual == request.sema.types.anyType
                        if !facts.actualIsError && !facts.actualIsAny && !facts.expectedIsError {
                            facts.actualContainsAnyTypeParam = request.sema.types.typeContainsAnyTypeParam(actual)
                            if !facts.actualContainsAnyTypeParam {
                                facts.parameterContainsAnyTypeParam = request.sema.types.typeContainsAnyTypeParam(substitutedParameterType)
                            }
                        }
                    }
                }
            }

            var stage = LeanExtensionCallOracleStage.initial
            oracleLoop: while true {
                switch LeanParser.extensionCallArgumentAction(facts: facts, stage: stage) {
                case .accept:
                    break oracleLoop
                case .reject:
                    return false
                case .needExpectedSAM:
                    guard stage == .initial, let expected = expectedType else {
                        preconditionFailure("Lean requested the expected-type SAM oracle out of order")
                    }
                    if let functionType = driver.helpers.samFunctionType(for: expected, sema: request.sema) {
                        facts.expectedSAMFunctionFound = true
                        facts.expectedSAMFunctionParamCount = UInt64(functionType.params.count)
                    } else if !facts.expectedIsAny && !facts.expectedIsError {
                        facts.expectedContainsAnyTypeParam = request.sema.types.typeContainsAnyTypeParam(expected)
                    }
                    stage = .expectedSAM
                case .needSubtype:
                    guard stage == .initial, let actual = actualType, let parameter = parameterType else {
                        preconditionFailure("Lean requested the subtype oracle out of order")
                    }
                    facts.subtypeMatch = request.sema.types.isSubtype(actual, parameter)
                    stage = .subtype
                case .needConversion:
                    guard stage == .subtype, let actual = actualType, let parameter = parameterType else {
                        preconditionFailure("Lean requested the conversion oracle out of order")
                    }
                    facts.conversionAvailable = request.sema.types.functionArgumentConversionType(
                        from: actual, to: parameter
                    ) != nil
                    stage = .conversion
                case .needIntegerLiteral:
                    guard stage == .conversion, let parameter = parameterType else {
                        preconditionFailure("Lean requested the integer-literal oracle out of order")
                    }
                    facts.integerLiteralFits = integerLiteralFitsParameter(
                        argument.expr, parameterType: parameter, ctx: request.ctx
                    )
                    stage = .integerLiteral
                case .needParameterSAM:
                    guard stage == .integerLiteral, let actual = actualType, let parameter = parameterType else {
                        preconditionFailure("Lean requested the parameter SAM oracle out of order")
                    }
                    if case .functionType = request.sema.types.kind(of: request.sema.types.makeNonNullable(actual)) {
                        facts.actualIsFunctionType = true
                        facts.parameterSAMFunctionFound = driver.helpers.samFunctionType(
                            for: parameter, sema: request.sema
                        ) != nil
                    }
                    stage = .parameterSAM
                }
            }
        }
        return true
    }
}
