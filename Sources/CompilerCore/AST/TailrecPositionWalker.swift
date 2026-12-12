enum TailrecPositionWalker {
    private enum ChildRole: UInt8 {
        case operand = 0
        case result = 1
        case returnValue = 2
        case labeledReturnValue = 3
        case nestedBody = 4
        case tryBody = 5
    }

    static func visit(
        _ id: ExprID,
        in arena: ASTArena,
        isValuePosition: Bool,
        includeLabeledReturns: Bool = false,
        inlineLambdaArguments: Set<ExprID> = [],
        nestedScope: Bool = false,
        inTryRegion: Bool = false,
        onCandidate: (ExprID) -> Void,
        onSelfCall: ((ExprID, Bool) -> Void)? = nil
    ) {
        guard let node = arena.expr(id) else { return }
        func child(_ id: ExprID, role: ChildRole = .operand) {
            let state = requireLeanResult(LeanParser.bindings?.scalars.tailrecPositionStep.call(TailrecPositionStepInput(
                role: role.rawValue,
                resultPosition: isValuePosition ? 1 : 0,
                nested: nestedScope ? 1 : 0,
                inTry: inTryRegion ? 1 : 0,
                includeLabeledReturns: includeLabeledReturns ? 1 : 0
            )))
            visit(id, in: arena, isValuePosition: state.resultPosition != 0,
                  includeLabeledReturns: includeLabeledReturns,
                  inlineLambdaArguments: inlineLambdaArguments,
                  nestedScope: state.nested != 0,
                  inTryRegion: state.inTry != 0,
                  onCandidate: onCandidate,
                  onSelfCall: onSelfCall)
        }
        func bodyExprs(_ body: FunctionBody) -> [ExprID] {
            switch body {
            case .unit:
                return []
            case let .expr(exprID, _):
                return [exprID]
            case let .block(exprIDs, _):
                return exprIDs
            }
        }
        func memberFunBodies(_ declID: DeclID?) -> [FunctionBody] {
            guard let declID else { return [] }
            let memberFunctions: [DeclID]
            switch arena.decl(declID) {
            case let .classDecl(decl):
                memberFunctions = decl.memberFunctions
                    + decl.enumEntries.flatMap(\.memberFunctions)
            case let .objectDecl(decl):
                memberFunctions = decl.memberFunctions
            default:
                return []
            }
            return memberFunctions.compactMap { memberID in
                guard case let .funDecl(fun) = arena.decl(memberID) else { return nil }
                return fun.body
            }
        }
        switch node {
        case let .returnExpr(value, label, _):
            if let value {
                child(value, role: label == nil ? .returnValue : .labeledReturnValue)
            }
        case let .call(callee, _, args, _):
            if isValuePosition {
                onCandidate(id)
            } else {
                onSelfCall?(id, inTryRegion)
            }
            child(callee)
            for argument in args {
                if inlineLambdaArguments.contains(argument.expr),
                   case let .lambdaLiteral(_, body, _, _)? = arena.expr(argument.expr)
                {
                    child(body)
                } else {
                    child(argument.expr)
                }
            }
        case let .memberCall(receiver, _, _, args, _), let .safeMemberCall(receiver, _, _, args, _):
            if isValuePosition {
                onCandidate(id)
            } else {
                onSelfCall?(id, inTryRegion)
            }
            child(receiver)
            for argument in args {
                if inlineLambdaArguments.contains(argument.expr),
                   case let .lambdaLiteral(_, body, _, _)? = arena.expr(argument.expr)
                {
                    child(body)
                } else {
                    child(argument.expr)
                }
            }
        case let .ifExpr(condition, yes, no, _):
            child(condition)
            child(yes, role: .result)
            if let no { child(no, role: .result) }
        case let .whenExpr(subject, branches, fallback, _):
            if let subject { child(subject) }
            for branch in branches {
                for condition in branch.conditions { child(condition) }
                if let guard_ = branch.guard_ { child(guard_) }
                child(branch.body, role: .result)
            }
            if let fallback { child(fallback, role: .result) }
        case let .blockExpr(statements, trailing, _):
            for statement in statements { child(statement) }
            if let trailing { child(trailing, role: .result) }
        case let .binary(op, lhs, rhs, _):
            child(lhs)
            child(rhs, role: op == .elvis ? .result : .operand)
        case let .whileExpr(condition, body, _, _), let .doWhileExpr(body, condition, _, _):
            child(condition)
            child(body)
        case let .forExpr(_, iterable, body, _, _), let .forDestructuringExpr(_, iterable, body, _, _):
            child(iterable)
            child(body)
        case let .localDecl(_, _, _, initializer, _, _, _):
            if let initializer { child(initializer) }
        case let .destructuringDecl(_, _, initializer, _):
            child(initializer)
        case let .localAssign(_, value, _), let .compoundAssign(_, _, value, _),
             let .throwExpr(value, _), let .unaryExpr(_, value, _),
             let .isCheck(value, _, _, _), let .asCast(value, _, _, _), let .nullAssert(value, _):
            child(value)
        case let .memberAssign(receiver, _, value, _), let .safeMemberAssign(receiver, _, value, _),
             let .memberCompoundAssign(_, receiver, _, value, _):
            child(receiver)
            child(value)
        case let .indexedAssign(receiver, indices, value, _),
             let .indexedCompoundAssign(_, receiver, indices, value, _):
            child(receiver)
            for index in indices { child(index) }
            child(value)
        case let .indexedAccess(receiver, indices, _):
            child(receiver)
            for index in indices { child(index) }
        case let .inExpr(lhs, rhs, _), let .notInExpr(lhs, rhs, _):
            child(lhs)
            child(rhs)
        case let .stringTemplate(parts, _):
            for part in parts {
                if case let .expression(value) = part { child(value) }
            }
        case let .callableRef(receiver, _, _):
            if let receiver { child(receiver) }
        case let .lambdaLiteral(_, body, _, _):
            child(body, role: .nestedBody)
        case let .localFunDecl(_, _, _, _, body, _, _, _, _):
            for exprID in bodyExprs(body) { child(exprID, role: .nestedBody) }
        case let .localNominalDecl(declID, _):
            for body in memberFunBodies(declID) {
                for exprID in bodyExprs(body) { child(exprID, role: .nestedBody) }
            }
        case let .objectLiteral(_, declID, _):
            for body in memberFunBodies(declID) {
                for exprID in bodyExprs(body) { child(exprID, role: .nestedBody) }
            }
        case let .tryExpr(body, catchClauses, finallyExpr, _):
            child(body, role: .tryBody)
            for clause in catchClauses { child(clause.body, role: .tryBody) }
            if let finallyExpr { child(finallyExpr, role: .tryBody) }
        case .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .floatLiteral, .doubleLiteral,
             .charLiteral, .nullLiteral, .boolLiteral, .stringLiteral, .nameRef,
             .breakExpr, .continueExpr, .superRef, .thisRef:
            break
        }
    }
}
