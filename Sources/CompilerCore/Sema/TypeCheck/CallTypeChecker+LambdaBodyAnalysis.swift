private struct ImplicitItEncodedNode {
    let kind: LeanParser.ImplicitItExpressionKind
    let flags: UInt64
    let childIDs: [ExprID]
}

extension CallTypeChecker {
    func lambdaBodyUsesImplicitIt(
        _ lambdaExprID: ExprID,
        ctx: TypeInferenceContext
    ) -> Bool {
        guard case let .lambdaLiteral(_, body, _, _) = ctx.ast.arena.expr(lambdaExprID),
              let words = encodeImplicitItUsageGraph(root: body, ctx: ctx)
        else {
            return false
        }
        return requireLeanResult(LeanParser.implicitItUsage(words: words))
    }

    func lambdaBodyIsNullLiteral(
        _ lambdaExprID: ExprID,
        ctx: TypeInferenceContext
    ) -> Bool {
        guard case let .lambdaLiteral(_, body, _, _) = ctx.ast.arena.expr(lambdaExprID),
              case .nullLiteral = ctx.ast.arena.expr(body)
        else {
            return false
        }
        return true
    }
}

/// Encodes the expression graph once. The traversal order, cycle handling, and
/// nested-lambda shadowing decision live in the proved Lean implementation; this
/// serializer only exposes the AST shape and lexical `it` facts through the
/// typed bridge contract.
private func encodeImplicitItUsageGraph(root: ExprID, ctx: TypeInferenceContext) -> [UInt64]? {
    guard ctx.ast.arena.expr(root) != nil else { return nil }

    let itName = ctx.interner.intern("it")
    var indexByExpr: [ExprID: Int] = [root: 0]
    var pending: [ExprID] = [root]
    var nodes: [ImplicitItEncodedNode] = []
    var cursor = 0

    while cursor < pending.count {
        let exprID = pending[cursor]
        cursor += 1
        let node: ImplicitItEncodedNode
        if let expr = ctx.ast.arena.expr(exprID) {
            node = implicitItNodeShape(expr, itName: itName, ctx: ctx)
        } else {
            // A dangling child reference is a leaf in the original analysis.
            node = ImplicitItEncodedNode(kind: .nullLiteral, flags: 0, childIDs: [])
        }
        nodes.append(node)

        for child in node.childIDs where indexByExpr[child] == nil {
            indexByExpr[child] = pending.count
            pending.append(child)
        }
    }

    var words: [UInt64] = [UInt64(nodes.count)]
    for node in nodes {
        words.append(node.kind.rawValue)
        words.append(node.flags)
        words.append(UInt64(node.childIDs.count))
        for child in node.childIDs {
            guard let index = indexByExpr[child] else { return nil }
            words.append(UInt64(index))
        }
    }
    return words
}

private func implicitItNodeShape(
    _ expr: Expr,
    itName: InternedString,
    ctx: TypeInferenceContext
) -> ImplicitItEncodedNode {
    typealias Kind = LeanParser.ImplicitItExpressionKind

    func node(_ kind: Kind, _ children: [ExprID], flags: UInt64 = 0) -> ImplicitItEncodedNode {
        ImplicitItEncodedNode(kind: kind, flags: flags, childIDs: children)
    }

    switch expr {
    case let .nameRef(name, _):
        return node(.nameRef, [], flags: name == itName ? LeanParser.implicitItReferenceFlag : 0)
    case let .stringTemplate(parts, _):
        return node(.stringTemplate, parts.compactMap { part in
            if case let .expression(child) = part { return child }
            return nil
        })
    case let .forExpr(_, iterable, body, _, _):
        return node(.forExpr, [iterable, body])
    case let .whileExpr(condition, body, _, _):
        return node(.whileExpr, [condition, body])
    case let .doWhileExpr(body, condition, _, _):
        return node(.doWhileExpr, [body, condition])
    case let .localDecl(_, _, _, initializer, _, _, _):
        return node(.localDecl, initializer.map { [$0] } ?? [])
    case let .localAssign(_, value, _):
        return node(.localAssign, [value])
    case let .memberAssign(receiver, _, value, _):
        return node(.memberAssign, [receiver, value])
    case let .safeMemberAssign(receiver, _, value, _):
        return node(.safeMemberAssign, [receiver, value])
    case let .indexedAssign(receiver, indices, value, _):
        return node(.indexedAssign, [receiver] + indices + [value])
    case let .call(callee, _, args, _):
        return node(.call, [callee] + args.map(\.expr))
    case let .memberCall(receiver, _, _, args, _):
        return node(.memberCall, [receiver] + args.map(\.expr))
    case let .indexedAccess(receiver, indices, _):
        return node(.indexedAccess, [receiver] + indices)
    case let .binary(_, lhs, rhs, _):
        return node(.binary, [lhs, rhs])
    case let .whenExpr(subject, branches, elseExpr, _):
        var children = subject.map { [$0] } ?? []
        for branch in branches {
            children.append(contentsOf: branch.conditions)
            if let guardExpr = branch.guard_ { children.append(guardExpr) }
            children.append(branch.body)
        }
        if let elseExpr { children.append(elseExpr) }
        return node(.whenExpr, children)
    case let .returnExpr(value, _, _):
        return node(.returnExpr, value.map { [$0] } ?? [])
    case let .ifExpr(condition, thenExpr, elseExpr, _):
        return node(.ifExpr, [condition, thenExpr] + (elseExpr.map { [$0] } ?? []))
    case let .tryExpr(body, catchClauses, finallyExpr, _):
        return node(.tryExpr, [body] + catchClauses.map(\.body) + (finallyExpr.map { [$0] } ?? []))
    case let .unaryExpr(_, operand, _):
        return node(.unaryExpr, [operand])
    case let .isCheck(value, _, _, _):
        return node(.isCheck, [value])
    case let .asCast(value, _, _, _):
        return node(.asCast, [value])
    case let .nullAssert(operand, _):
        return node(.nullAssert, [operand])
    case let .safeMemberCall(receiver, _, _, args, _):
        return node(.safeMemberCall, [receiver] + args.map(\.expr))
    case let .compoundAssign(_, _, value, _):
        return node(.compoundAssign, [value])
    case let .indexedCompoundAssign(_, receiver, indices, value, _):
        return node(.indexedCompoundAssign, [receiver] + indices + [value])
    case let .memberCompoundAssign(_, receiver, _, value, _):
        return node(.memberCompoundAssign, [receiver, value])
    case let .throwExpr(value, _):
        return node(.throwExpr, [value])
    case let .lambdaLiteral(params, body, _, _):
        var flags: UInt64 = 0
        if params.isEmpty { flags |= LeanParser.implicitItLambdaImplicitFlag }
        if params.contains(itName) { flags |= LeanParser.implicitItLambdaExplicitItFlag }
        return node(.lambdaLiteral, [body], flags: flags)
    case let .objectLiteral(_, declID, _):
        return node(.objectLiteral, objectLiteralImplicitItRoots(declID: declID, ctx: ctx))
    case let .callableRef(receiver, _, _):
        return node(.callableRef, receiver.map { [$0] } ?? [])
    case .localFunDecl:
        return node(.localFunDecl, [])
    case let .localNominalDecl(declID, _):
        return node(.localNominalDecl, localNominalImplicitItRoots(declID: declID, ctx: ctx))
    case let .blockExpr(statements, trailingExpr, _):
        return node(.blockExpr, statements + (trailingExpr.map { [$0] } ?? []))
    case .superRef:
        return node(.superRef, [])
    case .thisRef:
        return node(.thisRef, [])
    case let .inExpr(lhs, rhs, _):
        return node(.inExpr, [lhs, rhs])
    case let .notInExpr(lhs, rhs, _):
        return node(.notInExpr, [lhs, rhs])
    case let .destructuringDecl(_, _, initializer, _):
        return node(.destructuringDecl, [initializer])
    case let .forDestructuringExpr(_, iterable, body, _, _):
        return node(.forDestructuringExpr, [iterable, body])
    case .breakExpr:
        return node(.breakExpr, [])
    case .continueExpr:
        return node(.continueExpr, [])
    case .intLiteral:
        return node(.intLiteral, [])
    case .longLiteral:
        return node(.longLiteral, [])
    case .uintLiteral:
        return node(.uintLiteral, [])
    case .ulongLiteral:
        return node(.ulongLiteral, [])
    case .floatLiteral:
        return node(.floatLiteral, [])
    case .doubleLiteral:
        return node(.doubleLiteral, [])
    case .charLiteral:
        return node(.charLiteral, [])
    case .nullLiteral:
        return node(.nullLiteral, [])
    case .boolLiteral:
        return node(.boolLiteral, [])
    case .stringLiteral:
        return node(.stringLiteral, [])
    }
}

private func objectLiteralImplicitItRoots(declID: DeclID?, ctx: TypeInferenceContext) -> [ExprID] {
    guard let declID,
          let decl = ctx.ast.arena.decl(declID),
          case let .objectDecl(objectDecl) = decl
    else {
        return []
    }
    return objectDecl.memberProperties.compactMap { propertyInitializer($0, ctx: ctx) }
}

private func localNominalImplicitItRoots(declID: DeclID, ctx: TypeInferenceContext) -> [ExprID] {
    guard let decl = ctx.ast.arena.decl(declID) else { return [] }
    switch decl {
    case let .objectDecl(objectDecl):
        return objectDecl.superTypeConstructorArgs.map(\.expr)
            + objectDecl.memberProperties.compactMap { propertyInitializer($0, ctx: ctx) }
    case let .classDecl(classDecl):
        return classDecl.superTypeEntries.flatMap(\.constructorArgs).map(\.expr)
            + classDecl.memberProperties.compactMap { propertyInitializer($0, ctx: ctx) }
    default:
        return []
    }
}

private func propertyInitializer(_ propertyID: DeclID, ctx: TypeInferenceContext) -> ExprID? {
    guard let property = ctx.ast.arena.decl(propertyID),
          case let .propertyDecl(propertyDecl) = property
    else {
        return nil
    }
    return propertyDecl.initializer
}
