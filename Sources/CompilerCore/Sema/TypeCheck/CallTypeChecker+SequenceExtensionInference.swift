extension CallTypeChecker {
    func sequenceBuilderExtensionElementTypes(
        lambdaExprID: ExprID,
        ctx: TypeInferenceContext
    ) -> [TypeID] {
        let builderReceiver = SyntheticSymbolScheme.lambdaReceiverSymbol(for: lambdaExprID)
        var events: [UInt64] = []
        collectSequenceExtensionEvents(in: lambdaExprID, ctx: ctx, events: &events)
        return requireLeanResult(LeanParser.sequenceBuilderExtensionElementTypes(
            builderReceiver: builderReceiver,
            events: events
        ))
    }

    private func collectSequenceExtensionEvents(
        in id: ExprID,
        ctx: TypeInferenceContext,
        events: inout [UInt64]
    ) {
        guard let expr = ctx.ast.arena.expr(id) else { return }
        var isLambda = false
        let children: [ExprID]
        switch expr {
        case let .lambdaLiteral(_, body, _, _):
            let hasReceiver: Bool
            if let type = ctx.sema.bindings.exprType(for: id),
               case let .functionType(function) = ctx.sema.types.kind(of: type) {
                hasReceiver = function.receiver != nil
            } else {
                hasReceiver = false
            }
            events.append(0)
            events.append(hasReceiver ? 1 : 0)
            events.append(sequenceBuilderWireValue(SyntheticSymbolScheme.lambdaReceiverSymbol(for: id)))
            isLambda = true
            children = [body]
        case let .call(callee, _, args, _):
            appendSequenceExtensionCallEvent(
                id: id,
                syntax: 0,
                explicitReceiver: nil,
                ctx: ctx,
                events: &events
            )
            children = [callee] + args.map(\.expr)
        case let .memberCall(base, _, _, args, _):
            appendSequenceExtensionCallEvent(
                id: id,
                syntax: 1,
                explicitReceiver: ctx.sema.bindings.identifierSymbol(for: base),
                ctx: ctx,
                events: &events
            )
            children = [base] + args.map(\.expr)
        case let .safeMemberCall(base, _, _, args, _):
            appendSequenceExtensionCallEvent(
                id: id,
                syntax: 2,
                explicitReceiver: ctx.sema.bindings.identifierSymbol(for: base),
                ctx: ctx,
                events: &events
            )
            children = [base] + args.map(\.expr)
        case let .blockExpr(statements, trailing, _):
            children = statements + (trailing.map { [$0] } ?? [])
        case let .localDecl(_, _, _, value, _, _, _), let .returnExpr(value, _, _):
            children = value.map { [$0] } ?? []
        case let .forExpr(_, iterable, body, _, _), let .forDestructuringExpr(_, iterable, body, _, _),
             let .whileExpr(iterable, body, _, _), let .doWhileExpr(iterable, body, _, _):
            children = [iterable, body]
        case let .ifExpr(condition, thenExpr, elseExpr, _):
            children = [condition, thenExpr] + (elseExpr.map { [$0] } ?? [])
        case let .whenExpr(subject, branches, elseExpr, _):
            children = (subject.map { [$0] } ?? [])
                + branches.flatMap { $0.conditions + ($0.guard_.map { [$0] } ?? []) + [$0.body] }
                + (elseExpr.map { [$0] } ?? [])
        case let .tryExpr(body, catches, finallyExpr, _):
            children = [body] + catches.map(\.body) + (finallyExpr.map { [$0] } ?? [])
        case let .binary(_, lhs, rhs, _), let .inExpr(lhs, rhs, _), let .notInExpr(lhs, rhs, _):
            children = [lhs, rhs]
        case let .unaryExpr(_, value, _), let .nullAssert(value, _), let .throwExpr(value, _),
             let .asCast(value, _, _, _), let .isCheck(value, _, _, _),
             let .localAssign(_, value, _), let .compoundAssign(_, _, value, _),
             let .destructuringDecl(_, _, value, _):
            children = [value]
        case let .memberAssign(base, _, value, _), let .safeMemberAssign(base, _, value, _),
             let .memberCompoundAssign(_, base, _, value, _):
            children = [base, value]
        case let .indexedAccess(base, indices, _):
            children = [base] + indices
        case let .indexedAssign(base, indices, value, _), let .indexedCompoundAssign(_, base, indices, value, _):
            children = [base] + indices + [value]
        case let .stringTemplate(parts, _):
            children = parts.compactMap { if case let .expression(value) = $0 { return value }; return nil }
        default:
            children = []
        }
        for child in children {
            collectSequenceExtensionEvents(in: child, ctx: ctx, events: &events)
        }
        if isLambda {
            events.append(1)
        }
    }

    private func appendSequenceExtensionCallEvent(
        id: ExprID,
        syntax: UInt64,
        explicitReceiver: SymbolID?,
        ctx: TypeInferenceContext,
        events: inout [UInt64]
    ) {
        let sema = ctx.sema
        let scopeName = ["kotlin", "sequences", "SequenceScope"].map(ctx.interner.intern)
        var candidate: UInt64 = 0
        var signatureHasReceiver = false
        var receiverIsSequenceScope = false
        var projection: UInt64 = 0
        var projectedType: UInt64 = 0
        var isMemberExtension = false
        if let binding = sema.bindings.callBindings[id] {
            let callee = binding.chosenCallee
            isMemberExtension = sema.symbols.memberExtensionOwnerSymbol(for: callee) != nil
            if isScopeExtensionCandidate(callee, ctx: ctx) {
                candidate = 1
            } else if isMemberExtension {
                candidate = 2
            }
            if let signature = sema.symbols.functionSignature(for: callee),
               let declaredReceiver = signature.receiverType {
                signatureHasReceiver = true
                let variables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
                var substitution: [TypeVarID: TypeID] = [:]
                for (symbol, type) in zip(signature.typeParameterSymbols, binding.substitutedTypeArguments) {
                    if let variable = variables[symbol] { substitution[variable] = type }
                }
                let specializedReceiver = sema.types.substituteTypeParameters(
                    in: declaredReceiver,
                    substitution: substitution,
                    typeVarBySymbol: variables
                )
                if let receiverClass = resolveClassType(specializedReceiver, sema: sema),
                   sema.symbols.symbol(receiverClass.classSymbol)?.fqName == scopeName,
                   let argument = receiverClass.args.first {
                    receiverIsSequenceScope = true
                    switch argument {
                    case let .invariant(type):
                        projection = 1
                        projectedType = sequenceBuilderWireValue(type)
                    case let .in(type):
                        projection = 2
                        projectedType = sequenceBuilderWireValue(type)
                    case let .out(type):
                        projection = 3
                        projectedType = sequenceBuilderWireValue(type)
                    case .star:
                        projection = 4
                    }
                }
            }
        }
        let implicitReceiver = syntax == 0 ? sema.bindings.implicitExtensionReceiver(for: id) : nil
        let outerReceiver = syntax == 0 && !isMemberExtension
            ? sema.bindings.implicitReceiverOuterReceiver(for: id)
            : nil
        events.append(2)
        events.append(syntax)
        events.append(explicitReceiver == nil ? 0 : 1)
        events.append(sequenceBuilderWireValue(explicitReceiver))
        events.append(candidate)
        events.append(sema.bindings.exprType(for: id) != sema.types.errorType ? 1 : 0)
        events.append(signatureHasReceiver ? 1 : 0)
        events.append(implicitReceiver == nil ? 0 : 1)
        events.append(sequenceBuilderWireValue(implicitReceiver))
        events.append(outerReceiver == nil ? 0 : 1)
        events.append(sequenceBuilderWireValue(outerReceiver))
        events.append(receiverIsSequenceScope ? 1 : 0)
        events.append(projection)
        events.append(projectedType)
    }
}

private func sequenceBuilderWireValue(_ symbol: SymbolID?) -> UInt64 {
    guard let symbol else { return 0 }
    return UInt64(UInt32(bitPattern: symbol.rawValue))
}

private func sequenceBuilderWireValue(_ type: TypeID) -> UInt64 {
    UInt64(UInt32(bitPattern: type.rawValue))
}
