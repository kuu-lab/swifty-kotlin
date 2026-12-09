extension ControlFlowTypeChecker {
    func canCompleteNormally(_ id: ExprID, ctx: TypeInferenceContext) -> Bool {
        canCompleteNormally(id, inlinedLambda: nil, ctx: ctx)
    }

    private func canCompleteNormally(
        _ id: ExprID,
        inlinedLambda: ExprID?,
        ctx: TypeInferenceContext
    ) -> Bool {
        guard let expr = ctx.ast.arena.expr(id) else { return true }
        func completes(_ child: ExprID) -> Bool {
            canCompleteNormally(child, inlinedLambda: inlinedLambda, ctx: ctx)
        }

        func evaluate(
            _ shape: LeanParser.CompletionShape, count: Int = 0,
            read: (LeanParser.CompletionQuery, Int) -> Bool = { _, _ in
                preconditionFailure("Unexpected normal completion query")
            }
        ) -> Bool {
            LeanParser.normalCompletion(shape, inlined: inlinedLambda != nil, count: count) { query, index in
                switch query {
                case .isNothing:
                    return ctx.sema.bindings.exprType(for: id) == ctx.sema.types.nothingType
                case .returnsThroughLambda:
                    guard let inlinedLambda else { return false }
                    return ctx.sema.bindings.functionReturnLambdaPaths[id]?.contains(inlinedLambda) == true
                case .hasLambdaReturnTarget:
                    return ctx.sema.bindings.lambdaReturnTargets[id] != nil
                default:
                    return read(query, index)
                }
            }
        }

        func indexed(_ receiver: ExprID, _ indices: [ExprID], _ value: ExprID?) -> Bool {
            evaluate(.indexed, count: indices.count) { query, index in
                switch query {
                case .guardedReceiver: return receiverChainIsGuardedBySafeCall(receiver, ctx: ctx)
                case .primary: return completes(receiver)
                case .alternative: return completes(indices[index])
                case .tail: return value.map(completes) ?? true
                default: preconditionFailure("Unexpected indexed completion query")
                }
            }
        }

        func call(_ receiver: ExprID, _ arguments: [CallArgument]) -> Bool {
            var inlineBody: ((Int) -> (literal: ExprID, body: ExprID)?)?
            return evaluate(.call, count: arguments.count) { query, index in
                switch query {
                case .primary: return completes(receiver)
                case .alternative: return completes(arguments[index].expr)
                case .hasInlineSignature:
                    inlineBody = inlineLambdaBodyLookup(id, arguments: arguments, ctx: ctx)
                    return inlineBody != nil
                case .inlineBodyCompletes:
                    guard let lambda = inlineBody?(index) else { return true }
                    return canCompleteNormally(lambda.body, inlinedLambda: lambda.literal, ctx: ctx)
                default: preconditionFailure("Unexpected call completion query")
                }
            }
        }

        func pair(_ first: ExprID, _ second: ExprID) -> Bool {
            evaluate(.pair) { query, _ in
                switch query {
                case .primary: return completes(first)
                case .secondary: return completes(second)
                default: preconditionFailure("Unexpected pair completion query")
                }
            }
        }

        switch expr {
        case .returnExpr:
            return evaluate(.returnExpr)
        case let .tryExpr(body, catchClauses, finallyExpr, _):
            return evaluate(.tryExpr, count: catchClauses.count) { query, index in
                switch query {
                case .finallyBody: return finallyExpr.map(completes) ?? true
                case .primary: return completes(body)
                case .alternative: return completes(catchClauses[index].body)
                default: preconditionFailure("Unexpected try completion query")
                }
            }
        case let .blockExpr(statements, trailingExpr, _):
            return evaluate(.block, count: statements.count) { query, index in
                switch query {
                case .directBlockReturn:
                    let statement = statements[index]
                    guard let inlinedLambda, case .returnExpr = ctx.ast.arena.expr(statement) else { return false }
                    return ctx.sema.bindings.lambdaReturnTargets[statement] == inlinedLambda
                case .containsBlockReturn:
                    guard let inlinedLambda else { return false }
                    return statementMayReturnToLambda(statements[index], lambda: inlinedLambda, ctx: ctx)
                case .alternative: return completes(statements[index])
                case .tail: return trailingExpr.map(completes) ?? true
                default: preconditionFailure("Unexpected block completion query")
                }
            }
        case let .ifExpr(condition, thenExpr, elseExpr, _):
            return evaluate(.ifExpr) { query, _ in
                switch query {
                case .primary: return completes(condition)
                case .secondary: return completes(thenExpr)
                case .tail: return elseExpr.map(completes) ?? true
                default: preconditionFailure("Unexpected if completion query")
                }
            }
        case let .whenExpr(subject, branches, elseExpr, _):
            return evaluate(.whenExpr, count: branches.count) { query, index in
                switch query {
                case .primary: return subject.map(completes) ?? true
                case .isExhaustive: return ctx.sema.bindings.whenExhaustiveness[id] == true
                case .alternative: return completes(branches[index].body)
                case .tail: return elseExpr.map(completes) ?? false
                default: preconditionFailure("Unexpected when completion query")
                }
            }
        case let .localDecl(_, _, _, initializer, _, _, _):
            return evaluate(.primary) { _, _ in initializer.map(completes) ?? true }
        case let .localAssign(_, value, _), let .compoundAssign(_, _, value, _),
             let .destructuringDecl(_, _, value, _):
            return evaluate(.primary) { _, _ in completes(value) }
        case let .memberAssign(receiver, _, value, _),
             let .memberCompoundAssign(_, receiver, _, value, _):
            return pair(receiver, value)
        case let .safeMemberAssign(receiver, _, _, _), let .safeMemberCall(receiver, _, _, _, _):
            return evaluate(.primary) { _, _ in completes(receiver) }
        case let .indexedAssign(receiver, indices, value, _),
             let .indexedCompoundAssign(_, receiver, indices, value, _):
            return indexed(receiver, indices, value)
        case let .call(callee, _, args, _):
            return call(callee, args)
        case let .memberCall(receiver, _, _, args, _):
            return call(receiver, args)
        case let .indexedAccess(receiver, indices, _):
            return indexed(receiver, indices, nil)
        case let .binary(op, lhs, rhs, _):
            switch op {
            case .logicalAnd, .logicalOr, .elvis:
                return evaluate(.primary) { _, _ in completes(lhs) }
            default:
                return pair(lhs, rhs)
            }
        case let .unaryExpr(_, operand, _), let .isCheck(operand, _, _, _),
             let .asCast(operand, _, _, _), let .nullAssert(operand, _):
            return evaluate(.primary) { _, _ in completes(operand) }
        case let .inExpr(lhs, rhs, _), let .notInExpr(lhs, rhs, _):
            return pair(lhs, rhs)
        default:
            return evaluate(.leaf)
        }
    }

    private func receiverChainIsGuardedBySafeCall(_ id: ExprID, ctx: TypeInferenceContext) -> Bool {
        var current = id
        while let expr = ctx.ast.arena.expr(current) {
            switch expr {
            case .safeMemberCall, .safeMemberAssign:
                return true
            case let .indexedAccess(receiver, _, _),
                 let .indexedAssign(receiver, _, _, _),
                 let .indexedCompoundAssign(_, receiver, _, _, _):
                current = receiver
            default:
                return false
            }
        }
        return false
    }

    private func statementMayReturnToLambda(
        _ statement: ExprID,
        lambda: ExprID,
        ctx: TypeInferenceContext
    ) -> Bool {
        guard let statementRange = ctx.ast.arena.exprRange(statement) else { return false }
        return ctx.sema.bindings.lambdaReturnTargets.contains { returnID, target in
            guard target == lambda,
                  let range = ctx.ast.arena.exprRange(returnID),
                  range.start.file == statementRange.start.file
            else { return false }
            return range.start.offset >= statementRange.start.offset
                && range.end.offset <= statementRange.end.offset
        }
    }

    private func inlineLambdaBodyLookup(
        _ call: ExprID,
        arguments: [CallArgument],
        ctx: TypeInferenceContext
    ) -> ((Int) -> (literal: ExprID, body: ExprID)?)? {
        guard let binding = ctx.sema.bindings.callBindings[call],
              let callee = ctx.sema.symbols.symbol(binding.chosenCallee),
              callee.flags.contains(.inlineFunction),
              let signature = ctx.sema.symbols.functionSignature(for: binding.chosenCallee)
        else {
            return nil
        }

        let invocationEffects = ctx.sema.symbols.contractCallsInPlaceEffects(for: binding.chosenCallee)
        return { argumentIndex in
            let parameterIndex = binding.parameterMapping[argumentIndex] ?? argumentIndex
            guard signature.valueParameterSymbols.indices.contains(parameterIndex),
                  !signature.valueParameterAllowsNonLocalReturn.indices.contains(parameterIndex)
                    || signature.valueParameterAllowsNonLocalReturn[parameterIndex],
                  invocationEffects.contains(where: { effect in
                      effect.parameterSymbol == signature.valueParameterSymbols[parameterIndex]
                          && (effect.kind == .exactlyOnce || effect.kind == .atLeastOnce)
                  })
            else { return nil }
            let argument = arguments[argumentIndex].expr
            guard case let .lambdaLiteral(_, body, _, _) = ctx.ast.arena.expr(argument) else { return nil }
            return (argument, body)
        }
    }
}
