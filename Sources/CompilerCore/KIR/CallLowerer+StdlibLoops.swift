
extension CallLowerer {
    func lowerRepeatCallExpr(
        _ exprID: ExprID,
        args sourceArgs: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard sourceArgs.count == 2,
              isBundledRepeatCall(exprID, sema: sema, interner: interner)
        else {
            return nil
        }

        var args = sourceArgs
        // The literal action is inlined below, not evaluated into a closure.
        // For the exact reversed named binding only, put the two expressions
        // in their formal roles. The count remains the first evaluated value.
        if args[0].label != nil, args[1].label != nil,
           !args[0].isSpread, !args[1].isSpread,
           let action = ast.arena.expr(args[0].expr), case .lambdaLiteral = action,
           let binding = sema.bindings.callBinding(for: exprID),
           binding.parameterMapping == [0: 1, 1: 0],
           binding.contextParameterArgumentMapping.isEmpty,
           binding.contextParameterReceiverSymbols.isEmpty
        {
            args.swapAt(0, 1)
        }

        let intType = sema.types.intType
        let boolType = sema.types.booleanType
        let unitType = sema.types.unitType
        let lessThanCallee = interner.intern("kk_op_lt")
        let addCallee = interner.intern("kk_op_add")
        let unboxIntCallee = ABILoweringPass.primitiveUnboxingCallee(for: .int, interner: interner)

        let rawCountExpr = driver.lowerExpr(
            args[0].expr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let actionExprNode = ast.arena.expr(args[1].expr)
        let countExpr: KIRExprID
        let evaluatedAction: KIRExprID?
        if case .lambdaLiteral = actionExprNode {
            countExpr = rawCountExpr
            evaluatedAction = nil
        } else {
            // Nonliteral action expressions are call arguments, evaluated
            // once even when repeat's body never executes.
            if !sema.symbols.isRecordingOverloadReads,
               needsEvaluationOrderFreeze(args[0].expr, ast: ast, sema: sema),
               expressionMayMutateState(args[1].expr, ast: ast),
               sema.bindings.exprTypes[args[0].expr] == intType,
               arena.exprType(rawCountExpr) == intType,
               driver.ctx.callableValueInfo(for: rawCountExpr) == nil,
               arena.callableValueInfo(for: rawCountExpr) == nil,
               arena.platformNullAssertMessages[rawCountExpr] == nil,
               !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(rawCountExpr)
            {
                countExpr = freezeEvaluationOrderOperand(rawCountExpr, arena: arena, instructions: &instructions)
            } else {
                countExpr = rawCountExpr
            }
            evaluatedAction = driver.lowerExpr(
                args[1].expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }
        let indexExpr = arena.appendTemporary(type: intType)
        let oneExpr = arena.appendExpr(.intLiteral(1), type: intType)
        let falseExpr = arena.appendExpr(.boolLiteral(false), type: boolType)
        instructions.append(.constValue(result: indexExpr, value: .intLiteral(0)))
        instructions.append(.constValue(result: oneExpr, value: .intLiteral(1)))
        instructions.append(.constValue(result: falseExpr, value: .boolLiteral(false)))

        let conditionLabel = driver.ctx.makeLoopLabel()
        let exitLabel = driver.ctx.makeLoopLabel()
        let continueLabel = driver.ctx.makeLoopLabel()
        instructions.append(.label(conditionLabel))

        let conditionExpr = arena.appendTemporary(type: boolType)
        instructions.append(.call(callee: lessThanCallee, arguments: [indexExpr, countExpr], result: conditionExpr, canThrow: true))
        instructions.append(.jumpIfEqual(lhs: conditionExpr, rhs: falseExpr, target: exitLabel))

        if let actionExprNode,
           case let .lambdaLiteral(_, bodyExpr, lambdaLabel, _) = actionExprNode
        {
            // Inline repeat's lambda body so suspend calls inside the loop body
            // stay in the enclosing suspend function and can be coroutine-lowered.
            let lambdaParamSymbol = driver.lambdaLowerer.syntheticLambdaParamSymbol(
                lambdaExprID: args[1].expr,
                paramIndex: 0
            )
            let previousLocalValue = driver.ctx.localValue(for: lambdaParamSymbol)
            driver.ctx.setLocalValue(indexExpr, for: lambdaParamSymbol)
            driver.ctx.pushLoopControl(
                continueLabel: continueLabel,
                breakLabel: exitLabel,
                name: lambdaLabel ?? interner.intern("repeat")
            )
            _ = driver.lowerExpr(
                bodyExpr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            driver.ctx.popLoopControl()
            if let previousLocalValue {
                driver.ctx.setLocalValue(previousLocalValue, for: lambdaParamSymbol)
            } else {
                driver.ctx.clearLocalValue(for: lambdaParamSymbol)
            }
        } else if let actionExpr = evaluatedAction {
            if let callableInfo = driver.ctx.callableValueInfo(for: actionExpr) {
                let actionResult = arena.appendTemporary(type: unitType)
                instructions.append(.call(
                    symbol: callableInfo.symbol,
                    callee: callableInfo.callee,
                    arguments: callableInfo.captureArguments + [indexExpr],
                    result: actionResult,
                    canThrow: false
                ))
            }
        }

        instructions.append(.label(continueLabel))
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

        return emitConstant(.unit, type: unitType, arena: arena, into: &instructions)
    }

    private func isBundledRepeatCall(
        _ exprID: ExprID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let chosenCallee = sema.bindings.callBinding(for: exprID)?.chosenCallee,
              let repeatSymbol = sema.symbols.lookup(fqName: [
                  interner.intern("kotlin"),
                  interner.intern("repeat"),
              ])
        else {
            return false
        }
        return chosenCallee == repeatSymbol
    }
}
