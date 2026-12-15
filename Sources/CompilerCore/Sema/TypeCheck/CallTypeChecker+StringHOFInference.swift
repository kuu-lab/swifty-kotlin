extension CallTypeChecker {
    func tryInferStringHOF(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: inout LocalBindings
    ) -> TypeID? {
        guard (1 ... 4).contains(request.args.count) else { return nil }
        let isString = request.args.count == 1
            && request.sema.types.isSubtype(receiverType, request.sema.types.stringType)
        let isStringLike = !isString && isSyntheticStringLikeType(receiverType, sema: request.sema)
        guard isString || isStringLike else { return nil }
        let explicitType = resolvedExplicitTypeArgument(at: 0, in: request.explicitTypeArgs)
        guard let plan = LeanParser.stringHOFPlan(
            name: request.interner.resolve(request.calleeName),
            argumentCount: request.args.count,
            isString: isString,
            isStringLike: isStringLike,
            typeArgumentCount: request.explicitTypeArgs.count,
            hasExplicitType: explicitType != nil,
            hasExpectedType: request.expectedType != nil
        ) else { return nil }

        if plan.kind == .windowed {
            return tryBindStringWindowedTransform(request, plan: plan, explicitType: explicitType, locals: &locals)
        }

        let sema = request.sema
        let argument = request.args[0].expr
        if request.ast.arena.expr(argument)?.isLambdaOrCallableRef == true {
            sema.bindings.markCollectionHOFLambdaExpr(argument)
        }
        if plan.invalidTransformTypeArguments {
            sema.bindings.bindExprType(request.id, type: sema.types.anyType)
            return sema.types.anyType
        }

        _ = driver.inferExpr(
            argument, ctx: request.ctx, locals: &locals,
            expectedType: stringHOFLambdaExpectedType(plan, explicitType: explicitType, sema: sema)
        )
        if plan.kind == .zipWithNext {
            let element = plan.resultElement(
                body: inferredLambdaReturnType(argExpr: argument, ast: request.ast, sema: sema),
                explicitType: explicitType,
                types: sema.types
            ) ?? sema.types.anyType
            return bindStringZipWithNext(request, receiverType: receiverType, plan: plan, element: element)
        }

        let types = sema.types
        var argumentType = sema.bindings.exprType(for: argument) ?? types.anyType
        let bodyType = plan.refineLambdaArgument
            ? inferredLambdaReturnType(argExpr: argument, ast: request.ast, sema: sema)
            : types.anyType
        let element = plan.resultElement(body: bodyType, explicitType: explicitType, types: types)

        // Resolving against the placeholder Any? would give R a spurious lower bound.
        if plan.refineLambdaArgument,
           case let .functionType(function) = types.kind(of: argumentType),
           function.returnType == types.nullableAnyType,
           bodyType != function.returnType
        {
            argumentType = types.make(.functionType(FunctionType(
                contextReceivers: function.contextReceivers,
                receiver: function.receiver,
                params: function.params,
                returnType: bodyType,
                isSuspend: function.isSuspend,
                isCallableReference: function.isCallableReference,
                nullability: function.nullability,
                throws: function.`throws`
            )))
        }

        if let boundType = tryBindSyntheticStringMemberFallback(
            request.id,
            calleeName: request.calleeName,
            receiverType: receiverType,
            args: request.args,
            argTypes: [argumentType],
            range: request.range,
            ctx: request.ctx,
            expectedType: request.expectedType,
            explicitTypeArgs: request.explicitTypeArgs,
            safeCall: request.safeCall
        ) {
            guard plan.replaceUnconstrainedResult,
                  boundType != types.errorType,
                  let element,
                  let binding = sema.bindings.callBinding(for: request.id),
                  let signature = sema.symbols.functionSignature(for: binding.chosenCallee),
                  signature.typeParameterSymbols.count == 1
            else {
                return boundType
            }
            sema.bindings.bindCall(
                request.id,
                binding: CallBinding(
                    chosenCallee: binding.chosenCallee,
                    substitutedTypeArguments: [element],
                    parameterMapping: binding.parameterMapping,
                    defaultArgumentOwner: binding.defaultArgumentOwner,
                    isCallableReferenceAdapter: binding.isCallableReferenceAdapter,
                    hidesKCallable: binding.hidesKCallable
                )
            )
        } else {
            bindSyntheticStringMemberDirectlyIfAvailable(
                request.id,
                calleeName: request.calleeName,
                argumentCount: request.args.count,
                receiverType: receiverType,
                sema: sema,
                interner: request.interner
            )
        }

        return bindStringHOFResult(request, result: plan.result, element: element ?? types.anyType)
    }

    private func bindStringZipWithNext(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        plan: StringHOFPlan,
        element: TypeID
    ) -> TypeID {
        let sema = request.sema
        let interner = request.interner
        if let chosen = sema.symbols.lookupAll(fqName: [
            interner.intern("kotlin"),
            interner.intern("text"),
            request.calleeName,
        ]).first(where: { candidate in
            isSyntheticStringMemberCandidate(
                candidate,
                named: request.calleeName,
                receiverType: receiverType,
                sema: sema,
                interner: interner
            )
                && (sema.symbols.functionSignature(for: candidate)?.parameterTypes.count ?? Int.max) == request.args.count
        }) {
            sema.bindings.bindCall(
                request.id,
                binding: CallBinding(
                    chosenCallee: chosen,
                    substitutedTypeArguments: [element],
                    parameterMapping: [0: 0]
                )
            )
            sema.bindings.bindCallableTarget(request.id, target: .symbol(chosen))
        }
        return bindStringHOFResult(request, result: plan.result, element: element)
    }

    func stringHOFLambdaExpectedType(_ plan: StringHOFPlan, explicitType: TypeID?, sema: SemaModule) -> TypeID {
        let types = sema.types
        let parameters: [TypeID] = switch plan.parameters {
        case .char: [types.charType]
        case .indexedChar: [types.intType, types.charType]
        case .charPair: [types.charType, types.charType]
        case .charSequence: [syntheticCharSequenceType(sema: sema) ?? types.stringType]
        }
        let returnType: TypeID = switch plan.lambdaResult {
        case .boolean: types.booleanType
        case .nullableAny: types.nullableAnyType
        case .any: types.anyType
        case .explicit: explicitType ?? types.anyType
        }
        return types.make(.functionType(FunctionType(
            params: parameters, returnType: returnType, isSuspend: false, nullability: .nonNull
        )))
    }

    func bindStringHOFResult(
        _ request: MemberCallInferenceRequest,
        result: StringHOFPlan.Result,
        element: TypeID
    ) -> TypeID {
        let sema = request.sema
        let types = sema.types
        let resultType: TypeID = switch result {
        case .int: types.intType
        case .string: types.stringType
        case .list:
            makeSyntheticListType(symbols: sema.symbols, types: types, interner: request.interner, elementType: element)
        case .sequence:
            makeSyntheticSequenceType(symbols: sema.symbols, types: types, interner: request.interner, elementType: element)
        }
        let finalType = request.safeCall ? types.makeNullable(resultType) : resultType
        sema.bindings.bindExprType(request.id, type: finalType)
        return finalType
    }
}

extension StringHOFPlan {
    func resultElement(body: @autoclosure () -> TypeID, explicitType: TypeID?, types: TypeSystem) -> TypeID? {
        switch element {
        case .none: nil
        case .body: body()
        case .nonNullBody: types.makeNonNullable(body())
        case .explicit: explicitType
        }
    }
}
