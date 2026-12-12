// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func tryInferMemberCallStringRangeComparatorSpecials(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: inout LocalBindings
    ) -> TypeID? {
        if request.sema.bindings.isRangeExpr(request.receiverID),
           !request.args.isEmpty
        {
            if let fallbackType = tryRangeMemberFallback(
                request.id,
                calleeName: request.calleeName,
                isClassNameReceiver: false,
                safeCall: request.safeCall,
                receiverID: request.receiverID,
                args: request.args,
                ctx: request.ctx,
                locals: &locals
            ) {
                return fallbackType
            }
        }

        let stringHOFReceiverType = request.safeCall
            ? request.sema.types.makeNonNullable(receiverType)
            : receiverType
        if request.calleeName == request.knownNames.toCollection,
           request.args.count == 1,
           isSyntheticStringLikeType(stringHOFReceiverType, sema: request.sema)
        {
            let destinationExpectedType = mutableCollectionDestinationExpectedType(
                argumentExpr: request.args[0].expr,
                elementType: request.sema.types.make(.primitive(.char, .nonNull)),
                expectedType: request.expectedType,
                sema: request.sema,
                interner: request.interner,
                ast: request.ast
            )
            let destinationType = driver.inferExpr(
                request.args[0].expr,
                ctx: request.ctx,
                locals: &locals,
                expectedType: destinationExpectedType
            )
            bindSyntheticStringMemberDirectlyIfAvailable(
                request.id,
                calleeName: request.calleeName,
                argumentCount: request.args.count,
                receiverType: stringHOFReceiverType,
                sema: request.sema,
                interner: request.interner
            )
            let finalType = request.safeCall ? request.sema.types.makeNullable(destinationType) : destinationType
            request.sema.bindings.bindExprType(request.id, type: finalType)
            return finalType
        }
        if let boundType = tryInferStringHOF(request, receiverType: stringHOFReceiverType, locals: &locals) {
            return boundType
        }

        if request.args.count == 2,
           ["thenBy", "thenByDescending"].contains(request.interner.resolve(request.calleeName)),
           let comparatorElementType = resolvedComparatorElementType(
               of: receiverType,
               sema: request.sema,
               interner: request.interner
           )
        {
            let keyComparatorType = driver.inferExpr(request.args[0].expr, ctx: request.ctx, locals: &locals)
            if let keyType = resolvedComparatorElementType(of: keyComparatorType, sema: request.sema, interner: request.interner) {
                if let lambdaExpr = request.ast.arena.expr(request.args[1].expr),
                   lambdaExpr.isLambdaOrCallableRef
                {
                    request.sema.bindings.markCollectionHOFLambdaExpr(request.args[1].expr)
                }
                let lambdaExpectedType = request.sema.types.make(.functionType(FunctionType(
                    params: [comparatorElementType],
                    returnType: keyType,
                    isSuspend: false,
                    nullability: .nonNull
                )))
                _ = driver.inferExpr(request.args[1].expr, ctx: request.ctx, locals: &locals, expectedType: lambdaExpectedType)
            }
        }
        if request.args.count == 1 {
            let calleeStr = request.interner.resolve(request.calleeName)
            if let comparatorElementType = resolvedComparatorElementType(
                of: receiverType,
                sema: request.sema,
                interner: request.interner
            ) {
                guard let lambdaExpr = request.ast.arena.expr(request.args[0].expr),
                      lambdaExpr.isLambdaOrCallableRef
                else {
                    return nil
                }
                request.sema.bindings.markCollectionHOFLambdaExpr(request.args[0].expr)
                switch calleeStr {
                case "thenBy", "thenByDescending":
                    let lambdaExpectedType = request.sema.types.make(.functionType(FunctionType(
                        params: [comparatorElementType],
                        returnType: request.sema.types.nullableAnyType,
                        isSuspend: false,
                        nullability: .nonNull
                    )))
                    _ = driver.inferExpr(request.args[0].expr, ctx: request.ctx, locals: &locals, expectedType: lambdaExpectedType)
                case "thenComparator", "thenDescending":
                    let lambdaExpectedType = request.sema.types.make(.functionType(FunctionType(
                        params: [comparatorElementType, comparatorElementType],
                        returnType: request.sema.types.intType,
                        isSuspend: false,
                        nullability: .nonNull
                    )))
                    _ = driver.inferExpr(request.args[0].expr, ctx: request.ctx, locals: &locals, expectedType: lambdaExpectedType)
                default:
                    break
                }
            }
        }
        return nil
    }
}
