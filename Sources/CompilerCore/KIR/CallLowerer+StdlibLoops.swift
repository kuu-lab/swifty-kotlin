// Shared control-flow shell; caller-specific evaluation stays at the call site.
struct IntCountedLoop {
    let index, one: KIRExprID
    let conditionLabel, exitLabel, continueLabel: Int32
    let indexType: TypeID
}

extension CallLowerer {
    func beginIntCountedLoop(
        count: KIRExprID, sema: SemaModule, lessThanCallee: InternedString,
        needsContinueLabel: Bool = false, arena: KIRArena,
        instructions: inout [KIRInstruction]
    ) -> IntCountedLoop {
        let intType = sema.types.intType
        let boolType = sema.types.booleanType
        let index = arena.appendTemporary(type: intType)
        let one = arena.appendExpr(.intLiteral(1), type: intType)
        let falseExpr = arena.appendExpr(.boolLiteral(false), type: boolType)
        instructions.append(.constValue(result: index, value: .intLiteral(0)))
        instructions.append(.constValue(result: one, value: .intLiteral(1)))
        instructions.append(.constValue(result: falseExpr, value: .boolLiteral(false)))

        let condition = driver.ctx.makeLoopLabel()
        let exit = driver.ctx.makeLoopLabel()
        // Only repeat consumes a third label ID.
        let continueLabel = needsContinueLabel ? driver.ctx.makeLoopLabel() : condition
        instructions.append(.label(condition))
        let comparison = arena.appendTemporary(type: boolType)
        instructions.append(.call(callee: lessThanCallee, arguments: [index, count], result: comparison, canThrow: true))
        instructions.append(.jumpIfEqual(lhs: comparison, rhs: falseExpr, target: exit))
        return IntCountedLoop(index: index, one: one, conditionLabel: condition, exitLabel: exit, continueLabel: continueLabel, indexType: intType)
    }

    func finishIntCountedLoop(
        _ loop: IntCountedLoop, addCallee: InternedString, unboxIntCallee: InternedString,
        arena: KIRArena, instructions: inout [KIRInstruction]
    ) {
        let nextIndexBoxedExpr = arena.appendTemporary(type: loop.indexType)
        instructions.append(.call(callee: addCallee, arguments: [loop.index, loop.one], result: nextIndexBoxedExpr, canThrow: true))
        let nextIndexExpr = emitNonThrowingCall(
            callee: unboxIntCallee,
            arg: nextIndexBoxedExpr,
            resultType: loop.indexType, arena: arena, into: &instructions
        )
        instructions.append(.copy(from: nextIndexExpr, to: loop.index))
        instructions.append(.jump(loop.conditionLabel))
        instructions.append(.label(loop.exitLabel))
    }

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
        let loop = beginIntCountedLoop(
            count: countExpr, sema: sema, lessThanCallee: lessThanCallee,
            needsContinueLabel: true, arena: arena, instructions: &instructions
        )
        let indexExpr = loop.index
        let continueLabel = loop.continueLabel
        let exitLabel = loop.exitLabel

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
            _ = emitIndexedFunctionValueCall(
                actionExpr, index: indexExpr, indexType: intType, resultType: unitType,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }

        instructions.append(.label(continueLabel))
        finishIntCountedLoop(
            loop, addCallee: addCallee, unboxIntCallee: unboxIntCallee,
            arena: arena, instructions: &instructions
        )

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
