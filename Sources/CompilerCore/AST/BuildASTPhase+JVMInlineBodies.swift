struct JVMInlineBodySyntax {
    let arena: SyntaxArena
    let block: NodeID
}

extension BuildASTPhase {
    func deferredJVMInlineBody(
        for function: FunDecl, from node: NodeID, in cst: SyntaxArena, interner: StringInterner
    ) -> JVMInlineBodySyntax? {
        let children = cst.children(of: node)
        let hasDirectAssignment = children.contains { child in
            guard case let .token(id) = child else { return false }
            return cst.token(id)?.kind == .symbol(.assign)
        }
        guard LeanParser.canScanDeferredJVMInlineBody(for: function, hasDirectAssignment: hasDirectAssignment),
              let block = children.lazy.compactMap({ child -> NodeID? in
                  guard case let .node(id) = child, cst.node(id).kind == .block else { return nil }
                  return id
              }).first
        else { return nil }

        let statements = collectBlockStatementGroups(from: block, in: cst)
        guard LeanParser.canDeferJVMInlineBody(statements, interner: interner) else { return nil }
        return JVMInlineBodySyntax(arena: cst, block: block)
    }
}

extension FunDecl {
    func replacingBody(_ body: FunctionBody) -> FunDecl {
        FunDecl(
            range: range, name: name, modifiers: modifiers, annotations: annotations,
            typeParams: typeParams, whereClauseRange: whereClauseRange, receiverType: receiverType,
            contextReceivers: contextReceivers, valueParams: valueParams, returnType: returnType,
            body: body, isSuspend: isSuspend, isInline: isInline, isTailrec: isTailrec,
            isScriptEntryPoint: isScriptEntryPoint, overrideKeywordRange: overrideKeywordRange,
            declarationKeywordRange: declarationKeywordRange
        )
    }
}
