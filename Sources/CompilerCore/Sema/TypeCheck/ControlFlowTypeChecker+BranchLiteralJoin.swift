extension ControlFlowTypeChecker {
    func contextualizeBranchJoin(
        _ inferredType: TypeID,
        branchTypes: [TypeID],
        expectedType: TypeID?,
        ctx: TypeInferenceContext
    ) -> TypeID {
        let types = ctx.sema.types
        guard let expectedType,
              inferredType != types.errorType,
              expectedType != types.errorType,
              !branchTypes.contains(types.errorType),
              !types.isSubtype(inferredType, expectedType),
              branchTypes.allSatisfy({ types.isSubtype($0, expectedType) })
        else {
            return inferredType
        }
        return expectedType
    }

    func adaptCallableReferenceBranches(
        expressions: [ExprID],
        branchTypes: [TypeID],
        resultType: TypeID,
        ctx: TypeInferenceContext
    ) {
        Self.adaptCallableReferenceBranches(
            expressions: expressions,
            branchTypes: branchTypes,
            resultType: resultType,
            ast: ctx.ast,
            sema: ctx.sema
        )
    }

    static func adaptCallableReferenceBranches(
        expressions: [ExprID],
        branchTypes: [TypeID],
        resultType: TypeID,
        ast: ASTModule,
        sema: SemaModule
    ) {
        guard case .functionType = sema.types.kind(of: resultType) else { return }
        let branches = zip(expressions, branchTypes).map { pair in
            let (expression, branchType) = pair
            return CallableReferenceBranchFacts(
                sameTypeAsResult: branchType == resultType,
                isFunctionType: {
                    if case .functionType = sema.types.kind(of: branchType) { return true }
                    return false
                }(),
                isSubtypeOfResult: sema.types.isSubtype(branchType, resultType),
                path: callableReferenceBranchPath(for: expression, ast: ast, sema: sema)
            )
        }
        let plans = LeanParser.callableReferenceBranchAdaptationPlans(
            expressionCount: expressions.count,
            branchTypeCount: branchTypes.count,
            branches: branches
        )
        for plan in plans {
            let reference = plan.reference
            guard case .callableRef = ast.arena.expr(reference),
                  sema.bindings.callableRefKind(for: reference) == .functionRef
            else {
                preconditionFailure("Lean selected a non-function callable reference branch.")
            }
            let binding = sema.bindings.callableReferenceBinding(for: reference)
            guard let chosenCallee = binding?.chosenCallee
                    ?? sema.bindings.identifierSymbol(for: reference)
            else {
                continue
            }
            sema.bindings.bindCallableReference(reference, binding: Self.callableReferenceAdapterBinding(
                from: binding,
                fallbackCallee: chosenCallee
            ))
            sema.bindings.bindExprType(reference, type: resultType)
            for wrapper in plan.wrappers {
                sema.bindings.bindExprType(wrapper, type: resultType)
            }
        }
    }

    static func callableReferenceAdapterBinding(
        from binding: CallBinding?,
        fallbackCallee: SymbolID
    ) -> CallBinding {
        CallBinding(
            chosenCallee: binding?.chosenCallee ?? fallbackCallee,
            substitutedTypeArguments: binding?.substitutedTypeArguments ?? [],
            parameterMapping: binding?.parameterMapping ?? [:],
            contextParameterArgumentMapping: binding?.contextParameterArgumentMapping ?? [:],
            defaultArgumentOwner: binding?.defaultArgumentOwner,
            dispatchReceiverSymbol: binding?.dispatchReceiverSymbol,
            contextParameterReceiverSymbols: binding?.contextParameterReceiverSymbols ?? [],
            isCallableReferenceAdapter: true,
            hidesKCallable: binding?.hidesKCallable ?? false,
            boundContextParameterTypes: binding?.boundContextParameterTypes ?? []
        )
    }

    private static func callableReferenceBranchPath(
        for expression: ExprID,
        ast: ASTModule,
        sema: SemaModule
    ) -> [CallableReferenceBranchPathNode] {
        var path: [CallableReferenceBranchPathNode] = []
        var current = expression
        while true {
            switch ast.arena.expr(current) {
            case let .blockExpr(_, trailingExpr?, _):
                path.append(.init(kind: .block, expression: current))
                current = trailingExpr
            case .blockExpr:
                path.append(.init(kind: .blockWithoutTrailingExpression, expression: current))
                return path
            case .callableRef:
                switch sema.bindings.callableRefKind(for: current) {
                case .functionRef:
                    path.append(.init(kind: .functionReference, expression: current))
                case .propertyRef:
                    path.append(.init(kind: .propertyReference, expression: current))
                case nil:
                    path.append(.init(kind: .other, expression: current))
                }
                return path
            default:
                path.append(.init(kind: .other, expression: current))
                return path
            }
        }
    }

    func contextualizeLongBranchLiterals(
        expressions: [ExprID],
        types: [TypeID],
        ctx: TypeInferenceContext
    ) -> [TypeID] {
        let sema = ctx.sema
        let branchKinds: [LeanParser.LongBranchKind] = types.map { type in
            switch sema.types.makeNonNullable(type) {
            case sema.types.longType: .long
            case sema.types.nothingType: .nothing
            case _ where type == sema.types.intType: .int
            default: .other
            }
        }
        guard let candidateIndices = LeanParser.longBranchLiteralCandidates(
            branchKinds,
            pairedCount: min(expressions.count, types.count)
        ) else {
            sema.diagnostics.error(
                "KSWIFTK-SEMA-0499",
                "Lean Long branch literal candidate selection is unavailable.",
                range: nil
            )
            return types
        }
        var literalNodes: [(index: Int, nodes: [ExprID])] = []
        for index in candidateIndices {
            guard let nodes = integerBranchLiteralNodes(expressions[index], ctx: ctx) else {
                return types
            }
            literalNodes.append((index, nodes))
        }
        var contextualized = types
        for (index, nodes) in literalNodes {
            for node in nodes {
                sema.bindings.bindExprType(node, type: sema.types.longType)
            }
            contextualized[index] = sema.types.longType
        }
        return contextualized
    }

    private func integerBranchLiteralNodes(_ id: ExprID, ctx: TypeInferenceContext) -> [ExprID]? {
        switch ctx.ast.arena.expr(id) {
        case .intLiteral:
            return [id]
        case let .unaryExpr(op, operand, _) where op == .unaryMinus || op == .unaryPlus:
            guard case .intLiteral = ctx.ast.arena.expr(operand) else { return nil }
            return [operand, id]
        case let .blockExpr(_, trailingExpr?, _):
            guard let nodes = integerBranchLiteralNodes(trailingExpr, ctx: ctx) else { return nil }
            return nodes + [id]
        case let .ifExpr(_, thenExpr, elseExpr?, _):
            guard let thenNodes = integerBranchLiteralNodes(thenExpr, ctx: ctx),
                  let elseNodes = integerBranchLiteralNodes(elseExpr, ctx: ctx)
            else { return nil }
            return thenNodes + elseNodes + [id]
        case let .whenExpr(_, branches, elseExpr, _):
            var nodes: [ExprID] = []
            for body in branches.map(\.body) + (elseExpr.map { [$0] } ?? []) {
                guard let branchNodes = integerBranchLiteralNodes(body, ctx: ctx) else { return nil }
                nodes += branchNodes
            }
            return nodes + [id]
        default:
            return nil
        }
    }
}
