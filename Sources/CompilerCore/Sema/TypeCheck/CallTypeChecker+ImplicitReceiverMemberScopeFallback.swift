extension CallTypeChecker {
    func preferScopeCandidatesForInapplicableImplicitMembers(
        args: [CallArgument],
        callRange: SourceRange,
        calleeName: InternedString?,
        scopeCandidates: [SymbolID],
        candidates: inout [SymbolID],
        receiverType: inout TypeID?,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) {
        guard let calleeName,
              locals[calleeName] == nil,
              let implicitReceiverType = ctx.implicitReceiverType,
              !candidates.isEmpty
        else { return }
        let members = Set(driver.helpers.collectMemberFunctionCandidates(
            named: calleeName, receiverType: implicitReceiverType, sema: ctx.sema, interner: ctx.interner
        ))
        guard candidates.allSatisfy({ members.contains($0) }) else { return }
        var fallbackCandidates = scopeCandidates.filter { !members.contains($0) }
        if fallbackCandidates.isEmpty {
            let outerCandidates = ctx.scope.lookup(calleeName, matching: { candidate in
                guard !members.contains(candidate),
                      let symbol = ctx.cachedSymbol(candidate)
                else { return false }
                return symbol.kind == .function || symbol.kind == .constructor
            }).filter { !ctx.isCandidateBlockedByDslMarker($0) }
            fallbackCandidates = ctx.filterByVisibility(outerCandidates).visible
        }
        guard !fallbackCandidates.isEmpty else { return }

        let checkpoint = ctx.sema.diagnostics.checkpoint()
        defer { ctx.sema.diagnostics.rollback(to: checkpoint) }
        let acquisitionMethods = LeanParser.implicitMemberProbeAcquisitionMethods(
            shapes: args.map { implicitMemberProbeArgumentShape(exprID: $0.expr, arena: ctx.ast.arena) }
        )
        var probeLocals = locals
        var nonLambdaArgumentTypes: [Int: TypeID] = [:]
        for (index, argument) in args.enumerated() {
            switch acquisitionMethods[index] {
            case .inferLiteral, .inferSignedIntegerUnary:
                nonLambdaArgumentTypes[index] = driver.inferExpr(argument.expr, ctx: ctx, locals: &probeLocals)
            case .inferNameRefThenCompanion:
                let type = driver.inferExpr(argument.expr, ctx: ctx, locals: &probeLocals)
                nonLambdaArgumentTypes[index] = driver.helpers.retypeClassNameAsCompanionValue(
                    argument.expr, currentType: type, ast: ctx.ast, sema: ctx.sema
                ) ?? type
            case .stringType:
                nonLambdaArgumentTypes[index] = ctx.sema.types.stringType
            case .booleanType:
                nonLambdaArgumentTypes[index] = ctx.sema.types.booleanType
            case .unavailable:
                break
            }
        }
        guard narrowedCallCandidates(
            candidates: candidates, args: args, callRange: callRange,
            inferredNonLambdaArgTypes: nonLambdaArgumentTypes,
            receiverType: receiverType, forImplicitMemberApplicability: true, ctx: ctx
        ).isEmpty else { return }

        candidates = fallbackCandidates
        receiverType = ctx.implicitReceiverMemberLookupEntries().first { entry in
            candidates.contains { candidate in
                guard let declaredReceiver = ctx.sema.symbols.functionSignature(for: candidate)?.receiverType
                else { return false }
                return extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: entry.type, declaredReceiver: declaredReceiver, sema: ctx.sema
                )
            }
        }?.type ?? ctx.implicitReceiverType
    }
}

private func implicitMemberProbeExpressionKind(_ expression: Expr?) -> ImplicitMemberProbeExpressionKind {
    guard let expression else { return .other }
    switch expression {
    case .intLiteral: return .intLiteral
    case .longLiteral: return .longLiteral
    case .uintLiteral: return .uintLiteral
    case .ulongLiteral: return .ulongLiteral
    case .floatLiteral: return .floatLiteral
    case .doubleLiteral: return .doubleLiteral
    case .charLiteral: return .charLiteral
    case .nullLiteral: return .nullLiteral
    case .boolLiteral: return .boolLiteral
    case .stringLiteral: return .stringLiteral
    case .stringTemplate: return .stringTemplate
    case .nameRef: return .nameRef
    case .binary: return .binary
    case .unaryExpr: return .unaryExpr
    default: return .other
    }
}

private func implicitMemberProbeBinaryOperator(_ operatorKind: BinaryOp) -> ImplicitMemberProbeBinaryOperator {
    switch operatorKind {
    case .add: return .add
    case .subtract: return .subtract
    case .multiply: return .multiply
    case .divide: return .divide
    case .modulo: return .modulo
    case .equal: return .equal
    case .notEqual: return .notEqual
    case .identityEqual: return .identityEqual
    case .notIdentityEqual: return .notIdentityEqual
    case .lessThan: return .lessThan
    case .lessOrEqual: return .lessOrEqual
    case .greaterThan: return .greaterThan
    case .greaterOrEqual: return .greaterOrEqual
    case .logicalAnd: return .logicalAnd
    case .logicalOr: return .logicalOr
    case .elvis: return .elvis
    case .rangeTo: return .rangeTo
    case .rangeUntil: return .rangeUntil
    case .downTo: return .downTo
    case .step: return .step
    case .bitwiseAnd: return .bitwiseAnd
    case .bitwiseOr: return .bitwiseOr
    case .bitwiseXor: return .bitwiseXor
    case .shl: return .shl
    case .shr: return .shr
    case .ushr: return .ushr
    }
}

private func implicitMemberProbeUnaryOperator(_ operatorKind: UnaryOp) -> ImplicitMemberProbeUnaryOperator {
    switch operatorKind {
    case .not: return .logicalNot
    case .unaryPlus: return .unaryPlus
    case .unaryMinus: return .unaryMinus
    }
}

private func implicitMemberProbeArgumentShape(exprID: ExprID, arena: ASTArena) -> ImplicitMemberProbeArgumentShape {
    guard let expression = arena.expr(exprID) else {
        return ImplicitMemberProbeArgumentShape(
            expressionKind: .other,
            binaryOperator: .notBinary,
            unaryOperator: .notUnary,
            unaryOperandKind: .other
        )
    }
    let expressionKind = implicitMemberProbeExpressionKind(expression)
    switch expression {
    case let .binary(operatorKind, _, _, _):
        return ImplicitMemberProbeArgumentShape(
            expressionKind: expressionKind,
            binaryOperator: implicitMemberProbeBinaryOperator(operatorKind),
            unaryOperator: .notUnary,
            unaryOperandKind: .other
        )
    case let .unaryExpr(operatorKind, operand, _):
        return ImplicitMemberProbeArgumentShape(
            expressionKind: expressionKind,
            binaryOperator: .notBinary,
            unaryOperator: implicitMemberProbeUnaryOperator(operatorKind),
            unaryOperandKind: implicitMemberProbeExpressionKind(arena.expr(operand))
        )
    default:
        return ImplicitMemberProbeArgumentShape(
            expressionKind: expressionKind,
            binaryOperator: .notBinary,
            unaryOperator: .notUnary,
            unaryOperandKind: .other
        )
    }
}
