// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func tryInferMemberCallStringRangeComparatorSpecials(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: inout LocalBindings
    ) -> TypeID? {
        // Preserve early literal-width selection for the range membership
        // operator. Other range calls go through the regular resolver first.
        if request.calleeName == request.knownNames.contains,
           request.sema.bindings.isRangeExpr(request.receiverID),
           contextualizedULongRangeLiteralMember(request, receiverType: receiverType) == nil,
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
        if let boundType = tryInferStringHOF(request, receiverType: stringHOFReceiverType, locals: &locals) {
            return boundType
        }

        prepareComparatorMemberCall(request, receiverType: receiverType, locals: &locals)
        return nil
    }

    private func prepareComparatorMemberCall(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: inout LocalBindings
    ) {
        let argumentCount = request.args.count
        guard (1 ... 2).contains(argumentCount), let selector = request.args.last else { return }
        let member = ComparatorMemberInference.Member(name: request.interner.resolve(request.calleeName))
        guard argumentCount == 1 || member != .other,
              let elementType = resolvedComparatorElementType(
                  of: receiverType, sema: request.sema, interner: request.interner
              )
        else {
            return
        }

        let isLambda = request.ast.arena.expr(selector.expr)?.isLambdaOrCallableRef == true
        let plan = ComparatorMemberInference.plan(
            member: member, argumentCount: UInt8(argumentCount), isLambdaOrCallableRef: isLambda
        )
        let params: [TypeID]
        let returnType: TypeID
        switch plan {
        case .skip:
            return
        case .markOnly:
            request.sema.bindings.markCollectionHOFLambdaExpr(selector.expr)
            return
        case .selector:
            params = [elementType]
            returnType = request.sema.types.nullableAnyType
        case .comparison:
            params = [elementType, elementType]
            returnType = request.sema.types.intType
        case .comparatorAndSelector:
            let comparatorType = driver.inferExpr(request.args[0].expr, ctx: request.ctx, locals: &locals)
            guard let keyType = resolvedComparatorElementType(
                of: comparatorType, sema: request.sema, interner: request.interner
            ) else {
                return
            }
            params = [elementType]
            returnType = keyType
        }

        if isLambda {
            request.sema.bindings.markCollectionHOFLambdaExpr(selector.expr)
        }
        let expectedType = request.sema.types.make(.functionType(FunctionType(
            params: params,
            returnType: returnType,
            isSuspend: false,
            nullability: .nonNull
        )))
        _ = driver.inferExpr(selector.expr, ctx: request.ctx, locals: &locals, expectedType: expectedType)
    }
}
