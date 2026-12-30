
extension CallLowerer {
    func lowerAtomicIntArrayFactoryCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        lowerAtomicNumericArrayFactoryCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions,
            specialKind: .atomicIntArrayFactory,
            valueType: sema.types.intType,
            createCalleeName: "kk_atomic_int_array_create",
            storeAtCalleeName: "__kk_atomic_int_array_store"
        )
    }

    func lowerAtomicLongArrayFactoryCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        lowerAtomicNumericArrayFactoryCallExpr(
            exprID,
            args: args,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions,
            specialKind: .atomicLongArrayFactory,
            valueType: sema.types.longType,
            createCalleeName: "kk_atomic_long_array_create",
            storeAtCalleeName: "__kk_atomic_long_array_store"
        )
    }

    private func lowerAtomicNumericArrayFactoryCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction],
        specialKind: StdlibSpecialCallKind,
        valueType: TypeID,
        createCalleeName: String,
        storeAtCalleeName: String
    ) -> KIRExprID? {
        guard sema.bindings.stdlibSpecialCallKind(for: exprID) == specialKind,
              args.count == 1 || args.count == 2
        else {
            return nil
        }

        let intType = sema.types.intType
        let unitType = sema.types.unitType
        let resultType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
        let createCallee = interner.intern(createCalleeName)
        let storeAtCallee = interner.intern(storeAtCalleeName)
        let lessThanCallee = interner.intern("kk_op_lt")
        let addCallee = interner.intern("kk_op_add")
        let unboxIntCallee = ABILoweringPass.primitiveUnboxingCallee(for: .int, interner: interner)

        let firstSizeExpression = arena.expressions.count
        var sizeExpr = driver.lowerExpr(
            args[0].expr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )

        // Existing stable size routes and a selected source call whose fresh
        // result is already materialized can be evaluated before the factory.
        // Mutable Int locals still use the ordinary argument freeze policy.
        func hasAdmittedEagerSize() -> Bool {
            switch ast.arena.expr(args[0].expr) {
            case let .intLiteral(size, _):
                return size >= 0
            case .nameRef:
                guard let symbol = sema.bindings.identifierSymbol(for: args[0].expr),
                      let info = sema.symbols.symbol(symbol),
                      sema.bindings.exprTypes[args[0].expr] == intType,
                      arena.exprType(sizeExpr) == intType
                else { return false }
                let needsFreeze = needsEvaluationOrderFreeze(args[0].expr, ast: ast, sema: sema)
                if info.kind == .valueParameter, !info.flags.contains(.mutable) {
                    return !needsFreeze
                }
                return info.kind == .local && info.flags.contains(.mutable) && needsFreeze
            case .call:
                // The ordinary call already evaluated the size. Require its
                // actual result, rather than assuming all call syntax produces
                // fresh storage (special or inline calls may return an alias).
                guard sema.bindings.exprTypes[args[0].expr] == intType,
                      arena.exprType(sizeExpr) == intType,
                      Int(sizeExpr.rawValue) >= firstSizeExpression,
                      case .temporary = arena.expr(sizeExpr),
                      sema.bindings.stdlibSpecialCallKind(for: args[0].expr) == nil,
                      let binding = sema.bindings.callBinding(for: args[0].expr),
                      sema.symbols.isSourceBackedSymbol(binding.chosenCallee),
                      sema.symbols.externalLinkNameIfKnown(for: binding.chosenCallee) == nil,
                      case let .call(symbol, _, _, result, _, _, _, _)? = instructions.last,
                      symbol == binding.chosenCallee, result == sizeExpr
                else { return false }
                return !needsEvaluationOrderFreeze(args[0].expr, ast: ast, sema: sema)
            default:
                return false
            }
        }

        // The initializer factory is an argument expression, not the callback body.
        // Evaluate an ordinary source factory once before allocation, including size zero.
        var eagerActionExpr: KIRExprID? = nil
        if args.count == 2,
           args.allSatisfy({ $0.label == nil && !$0.isSpread }),
           !sema.symbols.isRecordingOverloadReads,
           hasAdmittedEagerSize(),
           case let .call(_, _, factoryArgs, _) = ast.arena.expr(args[1].expr),
           factoryArgs.isEmpty,
           sema.bindings.stdlibSpecialCallKind(for: args[1].expr) == nil,
           let factoryBinding = sema.bindings.callBinding(for: args[1].expr),
           factoryBinding.contextParameterArgumentMapping.isEmpty,
           factoryBinding.contextParameterReceiverSymbols.isEmpty,
           factoryBinding.boundContextParameterTypes.isEmpty,
           factoryBinding.dispatchReceiverSymbol == nil,
           sema.symbols.isSourceBackedSymbol(factoryBinding.chosenCallee),
           sema.symbols.externalLinkNameIfKnown(for: factoryBinding.chosenCallee) == nil,
           let factorySignature = sema.symbols.functionSignature(for: factoryBinding.chosenCallee),
           factorySignature.receiverType == nil,
           factorySignature.parameterTypes.isEmpty,
           factorySignature.contextReceiverTypes.isEmpty,
           factorySignature.contextParameterTypes.isEmpty,
           !factorySignature.isSuspend,
           factorySignature.returnType == sema.bindings.exprTypes[args[1].expr],
           case let .functionType(function) = sema.types.kind(of: factorySignature.returnType),
           function.params == [intType],
           function.returnType == valueType,
           function.receiver == nil,
           function.contextReceivers.isEmpty,
           !function.isSuspend,
           function.nullability == .nonNull
        {
            if needsEvaluationOrderFreeze(args[0].expr, ast: ast, sema: sema),
               expressionMayMutateState(args[1].expr, ast: ast)
            {
                sizeExpr = freezeEvaluationOrderOperand(sizeExpr, arena: arena, instructions: &instructions)
            }
            eagerActionExpr = driver.lowerExpr(
                args[1].expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }

        let arrayExpr = arena.appendTemporary(type: resultType)
        emitNonThrowingCall(
            callee: createCallee,
            arg: sizeExpr,
            result: arrayExpr,
            into: &instructions
        )

        guard args.count == 2 else {
            return arrayExpr
        }

        let loop = beginIntCountedLoop(
            count: sizeExpr, sema: sema, lessThanCallee: lessThanCallee,
            arena: arena, instructions: &instructions
        )
        let indexExpr = loop.index

        var lambdaResultExpr: KIRExprID?
        if let actionExprNode = ast.arena.expr(args[1].expr),
           case let .lambdaLiteral(_, bodyExpr, _, _) = actionExprNode
        {
            let lambdaParamSymbol = driver.lambdaLowerer.syntheticLambdaParamSymbol(
                lambdaExprID: args[1].expr,
                paramIndex: 0
            )
            let previousLocalValue = driver.ctx.localValue(for: lambdaParamSymbol)
            driver.ctx.setLocalValue(indexExpr, for: lambdaParamSymbol)
            lambdaResultExpr = driver.lowerExpr(
                bodyExpr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            if let previousLocalValue {
                driver.ctx.setLocalValue(previousLocalValue, for: lambdaParamSymbol)
            } else {
                driver.ctx.clearLocalValue(for: lambdaParamSymbol)
            }
        } else {
            let actionExpr = eagerActionExpr ?? driver.lowerExpr(
                args[1].expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            lambdaResultExpr = emitIndexedFunctionValueCall(
                actionExpr, index: indexExpr, indexType: intType, resultType: valueType,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }

        if let lambdaResult = lambdaResultExpr {
            let storeResult = arena.appendTemporary(type: unitType)
            instructions.append(.call(callee: storeAtCallee, arguments: [arrayExpr, indexExpr, lambdaResult], result: storeResult, canThrow: false))
        }

        finishIntCountedLoop(
            loop, addCallee: addCallee, unboxIntCallee: unboxIntCallee,
            arena: arena, instructions: &instructions
        )

        return arrayExpr
    }
}
