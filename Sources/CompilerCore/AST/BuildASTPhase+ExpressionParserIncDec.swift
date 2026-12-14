extension BuildASTPhase.ExpressionParser {
    func tryParseIncrementDecrement(operand: ExprID) -> ExprID? {
        guard let opToken = current(), let op = compoundAssignOp(for: opToken.kind) else {
            return nil
        }
        guard let desugared = desugarIncrementDecrement(
            operand: operand,
            op: op,
            opRange: opToken.range,
            isPrefix: false
        ) else {
            return nil
        }
        _ = consume()
        return desugared
    }

    func tryParsePrefixIncrementDecrement() -> ExprID? {
        guard let opToken = current(), let op = compoundAssignOp(for: opToken.kind) else {
            return nil
        }
        let savedIndex = index
        _ = consume()
        guard let operand = parsePrefixUnary(),
              let desugared = desugarIncrementDecrement(
                  operand: operand,
                  op: op,
                  opRange: opToken.range,
                  isPrefix: true
              )
        else {
            index = savedIndex
            return nil
        }
        return desugared
    }

    private func compoundAssignOp(for kind: TokenKind) -> CompoundAssignOp? {
        switch kind {
        case .symbol(.plusPlus): .plusAssign
        case .symbol(.minusMinus): .minusAssign
        default: nil
        }
    }

    private func desugarIncrementDecrement(
        operand: ExprID,
        op: CompoundAssignOp,
        opRange: SourceRange,
        isPrefix: Bool
    ) -> ExprID? {
        guard let operandExpr = astArena.expr(operand) else { return nil }
        let operandRange = astArena.exprRange(operand) ?? opRange
        let annotations = astArena.expressionAnnotations(for: operand)
        let range = SourceRange(
            start: isPrefix ? opRange.start : operandRange.start,
            end: isPrefix ? operandRange.end : opRange.end
        )

        func plan(_ target: LeanIncrementDecrementDesugaring.Target) -> LeanIncrementDecrementDesugaring.Plan? {
            LeanIncrementDecrementDesugaring.plan(
                target: target, isPrefix: isPrefix, diagnostics: diagnostics, range: range
            )
        }

        let order: LeanIncrementDecrementDesugaring.EvaluationOrder
        let readExpr: ExprID
        let assignExpr: ExprID
        var statements: [ExprID] = []
        switch operandExpr {
        case let .nameRef(name, _):
            guard let plan = plan(.name) else { return nil }
            order = plan.order
            readExpr = astArena.appendExpr(.nameRef(name, operandRange))
            let one = astArena.appendExpr(.intLiteral(1, opRange))
            assignExpr = astArena.appendExpr(.compoundAssign(
                op: op,
                name: name,
                value: one,
                range: operandRange
            ))

        case let .memberCall(receiver, callee, typeArgs, args, _)
            where typeArgs.isEmpty && args.isEmpty && !astArena.isExplicitCall(operand):
            guard let plan = plan(.member) else { return nil }
            order = plan.order
            let receiverRef = incDecReference(
                to: receiver,
                capture: plan.captures[0],
                fallbackRange: operandRange,
                tempName: { interner.intern("$incdec$receiver$\(nextIncDecTempID())") },
                statements: &statements
            )
            let cachedReceiver = receiverRef()
            readExpr = astArena.appendExpr(.memberCall(
                receiver: cachedReceiver,
                callee: callee,
                typeArgs: [],
                args: [],
                range: operandRange
            ))
            let one = astArena.appendExpr(.intLiteral(1, opRange))
            assignExpr = astArena.appendExpr(.memberCompoundAssign(
                op: op,
                receiver: cachedReceiver,
                callee: callee,
                value: one,
                range: operandRange
            ))

        case let .indexedAccess(receiver, indices, _):
            return desugarIndexedIncrementDecrement(
                receiver: receiver, indices: indices, op: op,
                operandRange: operandRange, range: range, isPrefix: isPrefix,
                annotations: annotations
            )

        default:
            return nil
        }

        if !annotations.isEmpty {
            astArena.prependExpressionAnnotations(annotations, for: readExpr)
        }

        let tempName = makeTempName(range)
        let tempDecl = astArena.appendExpr(.localDecl(
            name: tempName,
            isMutable: false,
            typeAnnotation: nil,
            initializer: readExpr,
            range: operandRange
        ))
        let tempRef = astArena.appendExpr(.nameRef(tempName, operandRange))
        if order == .assignThenSave {
            // A bare trailing read can alias the variable's storage and observe a later mutation.
            astArena.markIncrementDecrement(assignExpr, cachedValue: readExpr, returnsValue: true)
            statements += [assignExpr, tempDecl]
        } else {
            astArena.markIncrementDecrement(assignExpr, cachedValue: tempRef)
            statements += [tempDecl, assignExpr]
        }
        return astArena.appendExpr(.blockExpr(statements: statements, trailingExpr: tempRef, range: range))
    }

    private func desugarIndexedIncrementDecrement(
        receiver: ExprID,
        indices: [ExprID],
        op: CompoundAssignOp,
        operandRange: SourceRange,
        range: SourceRange,
        isPrefix: Bool,
        annotations: [AnnotationNode]
    ) -> ExprID? {
        let components = [receiver] + indices
        let kinds: [LeanIncrementDecrementDesugaring.Component] = components.map { component in
            switch astArena.expr(component) {
            case .nameRef?: .name
            case .thisRef?: .thisReference
            case .intLiteral?: .integerLiteral
            default: .expression
            }
        }
        guard let plan = LeanIncrementDecrementDesugaring.plan(
            target: .indexed, isPrefix: isPrefix, components: kinds, diagnostics: diagnostics, range: range
        ) else { return nil }

        var statements: [ExprID] = []
        let references = zip(components, plan.captures).map { component, capture in
            incDecReference(
                to: component,
                capture: capture,
                fallbackRange: range,
                tempName: { makeTempName(range) },
                statements: &statements
            )
        }
        let receiverRef = references[0]
        let indexRefs = references.dropFirst()
        let read = {
            let expression = self.astArena.appendExpr(.indexedAccess(
                receiver: receiverRef(), indices: indexRefs.map { $0() }, range: operandRange
            ))
            if !annotations.isEmpty {
                self.astArena.prependExpressionAnnotations(annotations, for: expression)
            }
            return expression
        }
        let operatorName = interner.intern(op == .plusAssign ? "inc" : "dec")
        let applyOperator = { (operand: ExprID) in
            // The synthesized `inc()` / `dec()` call is an explicit invocation:
            // without the marker, zero-argument member syntax is checked as a
            // property access and rejected with SEMA-0309 ("inc() expected").
            let call = self.astArena.appendExpr(.memberCall(
                receiver: operand, callee: operatorName, typeArgs: [], args: [], range: range
            ))
            self.astArena.markExplicitCall(call)
            return call
        }

        if plan.order == .assignThenRead {
            statements.append(astArena.appendExpr(.indexedAssign(
                receiver: receiverRef(), indices: indexRefs.map { $0() },
                value: applyOperator(read()), range: range
            )))
            return astArena.appendExpr(.blockExpr(
                statements: statements,
                trailingExpr: read(),
                range: range
            ))
        }
        let resultName = makeTempName(range)
        let resultRef = { self.astArena.appendExpr(.nameRef(resultName, operandRange)) }
        statements.append(astArena.appendExpr(.localDecl(
            name: resultName, isMutable: false, typeAnnotation: nil,
            initializer: read(), range: operandRange
        )))
        statements.append(astArena.appendExpr(.indexedAssign(
            receiver: receiverRef(), indices: indexRefs.map { $0() },
            value: applyOperator(resultRef()), range: range
        )))
        return astArena.appendExpr(.blockExpr(
            statements: statements,
            trailingExpr: resultRef(),
            range: range
        ))
    }

    private func incDecReference(
        to operand: ExprID,
        capture: Bool,
        fallbackRange: SourceRange,
        tempName: () -> InternedString,
        statements: inout [ExprID]
    ) -> () -> ExprID {
        if !capture, let expression = astArena.expr(operand) {
            let annotations = astArena.expressionAnnotations(for: operand)
            return {
                let copy = self.astArena.appendExpr(expression)
                if !annotations.isEmpty {
                    self.astArena.prependExpressionAnnotations(annotations, for: copy)
                }
                return copy
            }
        }
        let range = astArena.exprRange(operand) ?? fallbackRange
        let name = tempName()
        statements.append(astArena.appendExpr(.localDecl(
            name: name, isMutable: false, typeAnnotation: nil, initializer: operand, range: range
        )))
        return { self.astArena.appendExpr(.nameRef(name, range)) }
    }

    private func makeTempName(_ range: SourceRange) -> InternedString {
        interner.intern("$incdec$\(range.start.offset)$\(nextIncDecTempID())")
    }
}
