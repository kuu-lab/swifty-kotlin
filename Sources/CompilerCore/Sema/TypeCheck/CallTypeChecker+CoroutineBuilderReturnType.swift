
extension CallTypeChecker {
    func coroutineScopeType(sema: SemaModule, interner: StringInterner) -> TypeID? {
        let symbol = sema.symbols.lookupNominal(fqName: [
            interner.intern("kotlinx"),
            interner.intern("coroutines"),
            interner.intern("CoroutineScope"),
        ])
        guard let symbol else { return nil }
        return sema.types.make(.classType(ClassType(
            classSymbol: symbol,
            args: [],
            nullability: .nonNull
        )))
    }

    func isCoroutineScopeType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let expected = coroutineScopeType(sema: sema, interner: interner) else {
            return false
        }
        return sema.types.isSubtype(
            sema.types.makeNonNullable(type),
            sema.types.makeNonNullable(expected)
        )
    }

    func markCoroutineScopeImplicitReceiverCallIfNeeded(
        _ expr: ExprID,
        chosenCallee: SymbolID,
        receiverType: TypeID,
        ctx: TypeInferenceContext
    ) {
        guard ctx.isCoroutineBuilderLambdaScope,
              isCoroutineScopeType(receiverType, sema: ctx.sema, interner: ctx.interner),
              let signature = ctx.sema.symbols.functionSignature(for: chosenCallee),
              signature.receiverType != nil
        else {
            return
        }
        ctx.sema.bindings.markCoroutineScopeImplicitReceiverCall(expr)
    }

    func coroutineBuilderNarrowedReturnType(
        id: ExprID,
        launcherName: String,
        lambdaArgExpr: ExprID,
        fallback: TypeID,
        ast: ASTModule,
        sema: SemaModule
    ) -> TypeID {
        let lambdaBodyExpr: ExprID? = if case let .lambdaLiteral(_, bodyExpr, _, _) = ast.arena.expr(lambdaArgExpr) {
            bodyExpr
        } else {
            nil
        }
        let lambdaBodyType = lambdaBodyExpr.flatMap { sema.bindings.exprType(for: $0) }
        let functionValueReturnType: TypeID? = if lambdaBodyExpr == nil,
            let type = sema.bindings.exprType(for: lambdaArgExpr),
            case let .functionType(function) = sema.types.kind(of: type)
        {
            function.returnType
        } else {
            nil
        }
        let plan = LeanParser.coroutineBuilderReturnPlan(
            launcherName: launcherName,
            isLambdaLiteral: lambdaBodyExpr != nil,
            hasLambdaBodyType: lambdaBodyType != nil,
            hasFunctionValueReturnType: functionValueReturnType != nil
        )
        let bodyReturnType: TypeID? = switch plan.bodySource {
        case .missing: nil
        case .lambdaBody: lambdaBodyType
        case .functionValue: functionValueReturnType
        }
        switch (plan.action, bodyReturnType) {
        case (.fallback, _):
            return fallback
        case let (.body, body?):
            return body
        case let (.nullableBody, body?):
            return sema.types.makeNullable(body)
        case (.deferred, _):
            if let bodyReturnType {
                sema.bindings.bindDeferredElementType(bodyReturnType, forExpr: id)
            }
            return wellKindedDeferredReturnType(fallback: fallback, elementType: bodyReturnType, sema: sema)
        default:
            preconditionFailure("Lean coroutine builder plan requires an unavailable body type")
        }
    }

    func deferredExpectedElementType(
        _ expectedType: TypeID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard let expectedType,
              case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(expectedType)),
              sema.symbols.symbol(classType.classSymbol)?.fqName == [
                  interner.intern("kotlinx"), interner.intern("coroutines"), interner.intern("Deferred"),
              ],
              let argument = classType.args.first
        else {
            return nil
        }
        switch argument {
        case let .invariant(type), let .out(type), let .in(type):
            return type
        case .star:
            return nil
        }
    }

    func wellKindedDeferredReturnType(
        fallback: TypeID,
        elementType: TypeID?,
        sema: SemaModule
    ) -> TypeID {
        let fallbackClass: ClassType? = if case let .classType(classType) = sema.types.kind(of: fallback) {
            classType
        } else {
            nil
        }
        let typeParameters = fallbackClass.map { sema.types.nominalTypeParameterSymbols(for: $0.classSymbol) } ?? []
        let action = LeanParser.deferredReturnAction(
            parameterCount: typeParameters.count,
            argumentCount: fallbackClass?.args.count ?? 0,
            hasElement: elementType != nil
        )
        let filledElement: TypeID
        switch (action, elementType) {
        case (.fallback, _):
            return fallback
        case let (.projectElement, element?):
            filledElement = element
        case (.projectNullableAny, _):
            filledElement = sema.types.nullableAnyType
        default:
            preconditionFailure("Lean Deferred return plan requires an unavailable element type")
        }
        guard let classType = fallbackClass else {
            preconditionFailure("Lean Deferred return plan requires a nominal type")
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: classType.classSymbol,
            args: typeParameters.map { _ in .out(filledElement) },
            enclosingTypeArgs: classType.enclosingTypeArgs,
            nullability: classType.nullability
        )))
    }

    func deferredAwaitResultType(
        receiverID: ExprID,
        chosen: SymbolID,
        resolved: ResolvedCall,
        fallback: TypeID,
        ast: ASTModule,
        sema: SemaModule
    ) -> TypeID {
        // A genuine Deferred<T>.await declaration has already resolved T
        // through the receiver's declared type. Initializer-side element
        // information must not narrow a widened or projected receiver.
        // Keep that information only for incomplete legacy/bootstrap shapes.
        if sema.symbols.isSourceBackedSymbol(chosen),
           !sema.symbols.isSyntheticStubSymbol(chosen),
           let signature = sema.symbols.functionSignature(for: chosen),
           signature.classTypeParameterCount == 1,
           signature.typeParameterSymbols.count == 1,
           let receiver = signature.receiverType,
           case let .classType(receiverClass) = sema.types.kind(of: receiver),
           sema.symbols.parentSymbol(for: chosen) == receiverClass.classSymbol,
           case let .typeParam(result) = sema.types.kind(of: signature.returnType),
           let variable = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)[result.symbol],
           resolved.substitutedTypeArguments[variable] == fallback
        {
            return fallback
        }
        if let elementType = sema.bindings.deferredElementType(forExpr: receiverID) {
            return elementType
        }
        if case .nameRef = ast.arena.expr(receiverID),
           let receiverSymbol = sema.bindings.identifierSymbol(for: receiverID),
           let elementType = sema.bindings.deferredElementType(forSymbol: receiverSymbol)
        {
            return elementType
        }
        return fallback
    }
}
