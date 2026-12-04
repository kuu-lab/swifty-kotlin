private struct TypeQualifierPathNode {
    enum Kind: UInt64 {
        case name = 0
        case member = 1
        case call = 2
    }

    let word: UInt64
    let name: InternedString?
    let typeArgs: [TypeRefID]

    init(
        _ kind: Kind,
        name: InternedString? = nil,
        typeArgs: [TypeRefID] = [],
        hasValueArguments: Bool = false,
        marked: Bool = false
    ) {
        self.word = kind.rawValue
            | (typeArgs.isEmpty ? 0 : 4)
            | (hasValueArguments ? 8 : 0)
            | (marked ? 16 : 0)
        self.name = name
        self.typeArgs = typeArgs
    }
}

extension CallTypeChecker {
    func inferTypeQualifierCallExpr(
        _ id: ExprID,
        calleeID: ExprID,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let ast = ctx.ast
        let sema = ctx.sema

        guard let path = planTypeQualifierPath(from: calleeID, arena: ast.arena) else { return nil }
        let typeRefID = ast.arena.appendTypeRef(path.typeRef)
        let resolved = driver.helpers.resolveTypeRef(
            typeRefID,
            ast: ast,
            sema: sema,
            interner: ctx.interner,
            scope: ctx.scope,
            diagnostics: nil,
            inferenceContext: ctx,
            usageRange: range
        )
        guard let nominal = driver.helpers.nominalSymbol(of: resolved, types: sema.types) else {
            return nil
        }
        sema.bindings.bindIdentifier(id, symbol: nominal)
        sema.bindings.bindIdentifier(path.root, symbol: nominal)
        sema.bindings.bindExprType(path.root, type: resolved)
        sema.bindings.bindExprType(id, type: resolved)
        return resolved
    }

    private func planTypeQualifierPath(from calleeID: ExprID, arena: ASTArena) -> (typeRef: TypeRef, root: ExprID)? {
        var nodes: [TypeQualifierPathNode] = []
        var exprID = calleeID
        collect: while let expr = arena.expr(exprID) {
            switch expr {
            case let .nameRef(name, _):
                nodes.append(TypeQualifierPathNode(.name, name: name))
                break collect
            case let .memberCall(owner, name, typeArgs, args, _):
                nodes.append(TypeQualifierPathNode(
                    .member, name: name, typeArgs: typeArgs, hasValueArguments: !args.isEmpty,
                    marked: arena.isExplicitCall(exprID)
                ))
                exprID = owner
            case let .call(callee, typeArgs, args, _):
                nodes.append(TypeQualifierPathNode(
                    .call, typeArgs: typeArgs, hasValueArguments: !args.isEmpty,
                    marked: arena.isTypeQualifierCall(exprID)
                ))
                exprID = callee
            default:
                break collect
            }
        }
        nodes.reverse()

        let plan = requireLeanResult(LeanParser.runScan(
            TypeQualifierCallPathInput(steps: nodes.map(\.word))
        ))
        guard plan.accepted else { return nil }

        let boundaries = plan.segmentStarts.map { Int($0) } + [nodes.count]
        let segments = zip(boundaries, boundaries.dropFirst()).map { start, end in
            let name = requireLeanResult(nodes[start].name)
            let args = nodes[start ..< end].flatMap(\.typeArgs).map(TypeArgRef.invariant)
            return NamedTypeSegment(name: name, args: args)
        }
        let typeRef: TypeRef = if plan.isQualified {
            .qualifiedNamed(segments: segments, nullable: false)
        } else {
            .named(path: segments.map(\.name), args: requireLeanResult(segments.last).args, nullable: false)
        }
        return (typeRef, exprID)
    }
}
