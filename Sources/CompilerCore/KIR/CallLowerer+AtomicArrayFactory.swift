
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
        let boolType = sema.types.booleanType
        let unitType = sema.types.unitType
        let resultType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
        let createCallee = interner.intern(createCalleeName)
        let storeAtCallee = interner.intern(storeAtCalleeName)
        let lessThanCallee = interner.intern("kk_op_lt")
        let addCallee = interner.intern("kk_op_add")
        let unboxIntCallee = ABILoweringPass.primitiveUnboxingCallee(for: .int, interner: interner)

        let sizeExpr = driver.lowerExpr(
            args[0].expr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )

        // An immutable Int value parameter cannot be rewritten by the
        // initializer factory. Mutable sizes need the ordinary argument
        // freeze policy, and remain outside this restricted eager route.
        func hasStableEagerSize() -> Bool {
            switch ast.arena.expr(args[0].expr) {
            case let .intLiteral(size, _):
                return size >= 0
            case .nameRef:
                guard let symbol = sema.bindings.identifierSymbol(for: args[0].expr),
                      let info = sema.symbols.symbol(symbol),
                      info.kind == .valueParameter,
                      !info.flags.contains(.mutable),
                      sema.bindings.exprTypes[args[0].expr] == intType,
                      arena.exprType(sizeExpr) == intType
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
           hasStableEagerSize(),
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

        let indexExpr = arena.appendTemporary(type: intType)
        let oneExpr = arena.appendExpr(.intLiteral(1), type: intType)
        let falseExpr = arena.appendExpr(.boolLiteral(false), type: boolType)
        instructions.append(.constValue(result: indexExpr, value: .intLiteral(0)))
        instructions.append(.constValue(result: oneExpr, value: .intLiteral(1)))
        instructions.append(.constValue(result: falseExpr, value: .boolLiteral(false)))

        let conditionLabel = driver.ctx.makeLoopLabel()
        let exitLabel = driver.ctx.makeLoopLabel()
        instructions.append(.label(conditionLabel))

        let conditionExpr = arena.appendTemporary(type: boolType)
        instructions.append(.call(callee: lessThanCallee, arguments: [indexExpr, sizeExpr], result: conditionExpr, canThrow: true))
        instructions.append(.jumpIfEqual(lhs: conditionExpr, rhs: falseExpr, target: exitLabel))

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

        let nextIndexBoxedExpr = arena.appendTemporary(type: intType)
        instructions.append(.call(callee: addCallee, arguments: [indexExpr, oneExpr], result: nextIndexBoxedExpr, canThrow: true))
        let nextIndexExpr = emitNonThrowingCall(
            callee: unboxIntCallee,
            arg: nextIndexBoxedExpr,
            resultType: intType,
            arena: arena,
            into: &instructions
        )
        instructions.append(.copy(from: nextIndexExpr, to: indexExpr))
        instructions.append(.jump(conditionLabel))
        instructions.append(.label(exitLabel))

        return arrayExpr
    }
}
