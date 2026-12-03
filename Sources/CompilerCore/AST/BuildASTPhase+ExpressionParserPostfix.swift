
extension BuildASTPhase.ExpressionParser {
    private func calleeNameForImplicitLabel(_ exprID: ExprID) -> InternedString? {
        guard let expr = astArena.expr(exprID) else { return nil }
        switch expr {
        case let .nameRef(name, _):
            return name
        case let .memberCall(_, callee, _, _, _):
            return callee
        default:
            return nil
        }
    }

    private func parseLabeledTrailingLambda() -> ExprID? {
        guard let nameToken = current(),
              let name = labelNameFromToken(nameToken),
              let atToken = peek(1), atToken.kind == .symbol(.at),
              let braceToken = peek(2), braceToken.kind == .symbol(.lBrace)
        else {
            return nil
        }
        let savedIndex = index
        _ = consume()
        _ = consume()
        if let lambda = parseLambdaLiteral(label: name, start: nameToken.range.start) {
            return lambda
        }
        index = savedIndex
        return nil
    }

    private func parseTrailingLambda(implicitLabel: InternedString?) -> ExprID? {
        if matches(.symbol(.lBrace)) {
            return parseLambdaLiteral(label: implicitLabel)
        }
        return parseLabeledTrailingLambda()
    }

    func parseLambdaLiteralWithPostfixSuffixes(label: InternedString) -> ExprID? {
        let lambdaStartIndex = index
        guard let lambda = parseLambdaLiteral(label: label) else { return nil }
        return parsePostfixSuffixes(lambda, receiverStartIndex: lambdaStartIndex)
    }

    func parsePostfixOrPrimary() -> ExprID? {
        let receiverStartIndex = index
        if looksLikeFunctionTypeCallableReferenceReceiver(from: receiverStartIndex),
           let typeReceiver = tryParseCallableReferenceTypeReceiver(
            from: receiverStartIndex,
            functionTypeOnly: true
        ) {
            if let reference = parseCallableReference(
                receiver: typeReceiver.expr,
                receiverTypeRef: typeReceiver.typeRef,
                receiverTypeRange: typeReceiver.range
            ) {
                return parsePostfixSuffixes(reference, receiverStartIndex: receiverStartIndex)
            }
            index = receiverStartIndex
        }
        guard let expr = parsePrimary() else { return nil }
        return parsePostfixSuffixes(expr, receiverStartIndex: receiverStartIndex)
    }

    private func parsePostfixSuffixes(_ initialExpr: ExprID, receiverStartIndex: Int) -> ExprID {
        var expr = initialExpr
        while true {
            if matches(.symbol(.question)),
               let typeReceiver = tryParseCallableReferenceTypeReceiver(from: receiverStartIndex)
            {
                guard let reference = parseCallableReference(
                    receiver: typeReceiver.expr,
                    receiverTypeRef: typeReceiver.typeRef,
                    receiverTypeRange: typeReceiver.range
                ) else {
                    break
                }
                expr = reference
                continue
            }
            if matches(.symbol(.lessThan)) {
                if let typeReceiver = tryParseCallableReferenceTypeReceiver(from: receiverStartIndex) {
                    guard let reference = parseCallableReference(
                        receiver: typeReceiver.expr,
                        receiverTypeRef: typeReceiver.typeRef,
                        receiverTypeRange: typeReceiver.range
                    ) else {
                        break
                    }
                    expr = reference
                    continue
                }
                let savedIndex = index
                if let typeArgs = tryParseExplicitTypeArgs() {
                    if matches(.symbol(.lParen)) {
                        guard let open = consume() else { break }
                        var args = parseCallArguments(implicitLambdaLabel: calleeNameForImplicitLabel(expr))
                        let close = consumeCallArgumentsClose(open: open)
                        var callEndRange = close?.range ?? open.range
                        if let trailingLambda = parseTrailingLambda(implicitLabel: calleeNameForImplicitLabel(expr)) {
                            args.append(CallArgument(isTrailingLambda: true, expr: trailingLambda))
                            callEndRange = astArena.exprRange(trailingLambda) ?? callEndRange
                        }
                        let fallbackEnd = close?.range.end ?? open.range.end
                        let endRange = SourceRange(start: fallbackEnd, end: fallbackEnd)
                        let range = mergeRanges(astArena.exprRange(expr), callEndRange, fallback: endRange)
                        expr = astArena.appendExpr(.call(callee: expr, typeArgs: typeArgs, args: args, range: range))
                        continue
                    }
                    if let trailingStart = current(),
                       let trailingLambda = parseTrailingLambda(implicitLabel: calleeNameForImplicitLabel(expr))
                    {
                        let trailingRange = astArena.exprRange(trailingLambda) ?? trailingStart.range
                        let range = mergeRanges(astArena.exprRange(expr), trailingRange, fallback: trailingRange)
                        expr = astArena.appendExpr(.call(
                            callee: expr,
                            typeArgs: typeArgs,
                            args: [CallArgument(isTrailingLambda: true, expr: trailingLambda)],
                            range: range
                        ))
                        continue
                    }
                    if matches(.symbol(.dot)) {
                        // `expr<Args>.member` — a type-argument-bearing classifier
                        // qualifier such as `G<Int>.GI()`. Kotlin binds `<...>`
                        // to the receiver name before the `.`, so keep the type
                        // arguments on a marked `.call` (the same side-channel
                        // `callableRef` receivers use) and let Sema decide
                        // whether the callee chain is a type qualifier or a
                        // value expression.
                        let endToken = tokens[index - 1]
                        let range = mergeRanges(astArena.exprRange(expr), endToken.range, fallback: endToken.range)
                        let typeReceiver = astArena.appendExpr(.call(callee: expr, typeArgs: typeArgs, args: [], range: range))
                        astArena.markTypeQualifierCall(typeReceiver)
                        expr = typeReceiver
                        continue
                    }
                }
                index = savedIndex
            }

            if matches(.symbol(.lParen)) {
                if case .callableRef = astArena.expr(expr),
                   !astArena.isParenthesized(expr),
                   let lParenRange = current()?.range
                {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0002",
                        "This syntax is reserved for future use; to call a reference, enclose it in parentheses: (foo::bar)(args).",
                        range: lParenRange
                    )
                }
                guard let open = consume() else { break }
                var args = parseCallArguments(implicitLambdaLabel: calleeNameForImplicitLabel(expr))
                let close = consumeCallArgumentsClose(open: open)
                var callEndRange = close?.range ?? open.range
                if let trailingLambda = parseTrailingLambda(implicitLabel: calleeNameForImplicitLabel(expr)) {
                    args.append(CallArgument(isTrailingLambda: true, expr: trailingLambda))
                    callEndRange = astArena.exprRange(trailingLambda) ?? callEndRange
                }
                let fallbackEnd = close?.range.end ?? open.range.end
                let endRange = SourceRange(start: fallbackEnd, end: fallbackEnd)
                let range = mergeRanges(astArena.exprRange(expr), callEndRange, fallback: endRange)
                expr = astArena.appendExpr(.call(callee: expr, typeArgs: [], args: args, range: range))
                continue
            }

            if let trailingStart = current(),
               let trailingLambda = parseTrailingLambda(implicitLabel: calleeNameForImplicitLabel(expr))
            {
                let trailingRange = astArena.exprRange(trailingLambda) ?? trailingStart.range
                let range = mergeRanges(astArena.exprRange(expr), trailingRange, fallback: trailingRange)
                expr = astArena.appendExpr(.call(
                    callee: expr,
                    typeArgs: [],
                    args: [CallArgument(isTrailingLambda: true, expr: trailingLambda)],
                    range: range
                ))
                continue
            }

            if matches(.symbol(.lBracket)),
               let indexedExpr = tryParseIndexedAccess(receiver: expr)
            {
                expr = indexedExpr
                continue
            }

            if matches(.symbol(.plusPlus)) || matches(.symbol(.minusMinus)) {
                guard let mutation = tryParseIncrementDecrement(operand: expr) else {
                    break
                }
                expr = mutation
                continue
            }

            if matches(.symbol(.bangBang)) {
                guard let bangBang = consume() else { break }
                let range = mergeRanges(astArena.exprRange(expr), bangBang.range, fallback: bangBang.range)
                expr = astArena.appendExpr(.nullAssert(expr: expr, range: range))
                continue
            }

            if matches(.symbol(.doubleColon)) {
                guard let reference = parseCallableReference(receiver: expr) else {
                    break
                }
                expr = reference
                continue
            }

            let isSafeDot = matches(.symbol(.questionDot))
            let isDot = isSafeDot || matches(.symbol(.dot))
            guard isDot else {
                break
            }
            if !isSafeDot, peek(1)?.kind == .symbol(.lParen) {
                let savedIndex = index
                guard let dotToken = consume(),
                      consumeIf(.symbol(.lParen)) != nil,
                      let callee = parseExpression(minPrecedence: 0),
                      let calleeClose = consumeIf(.symbol(.rParen))
                else {
                    index = savedIndex
                    break
                }

                // `receiver.(expression)(args)` invokes a receiver-function
                // value. Keep the expression as the callee and put the
                // explicit receiver first among its arguments; call lowering
                // evaluates the callee before arguments, matching Kotlin's
                // specified side-effect order.
                var args = [CallArgument(expr: expr)]
                var callEndRange = calleeClose.range
                if matches(.symbol(.lParen)), let open = consume() {
                    args.append(contentsOf: parseCallArguments(implicitLambdaLabel: calleeNameForImplicitLabel(callee)))
                    let close = consumeCallArgumentsClose(open: open)
                    callEndRange = close?.range ?? open.range
                    if let trailingLambda = parseTrailingLambda(implicitLabel: calleeNameForImplicitLabel(callee)) {
                        args.append(CallArgument(isTrailingLambda: true, expr: trailingLambda))
                        callEndRange = astArena.exprRange(trailingLambda) ?? callEndRange
                    }
                } else if let trailingStart = current(),
                          let trailingLambda = parseTrailingLambda(implicitLabel: calleeNameForImplicitLabel(callee))
                {
                    args.append(CallArgument(isTrailingLambda: true, expr: trailingLambda))
                    callEndRange = astArena.exprRange(trailingLambda) ?? trailingStart.range
                } else {
                    index = savedIndex
                    break
                }

                let range = mergeRanges(astArena.exprRange(expr), callEndRange, fallback: dotToken.range)
                let call = astArena.appendExpr(.call(callee: callee, typeArgs: [], args: args, range: range))
                astArena.markReceiverExpressionArgsCall(call)
                expr = call
                continue
            }
            guard let dotToken = consume() else { break }
            guard let memberToken = current(), let memberName = tokenText(memberToken) else {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0023",
                    "Expecting member name after '.'.",
                    range: dotToken.range
                )
                break
            }
            _ = consume()
            var args: [CallArgument] = []
            var typeArgs: [TypeRefID] = []
            var memberEndRange = memberToken.range
            var hasExplicitCall = false
            if matches(.symbol(.lessThan)) {
                if let typeReceiver = tryParseCallableReferenceTypeReceiver(from: receiverStartIndex) {
                    guard let reference = parseCallableReference(
                        receiver: typeReceiver.expr,
                        receiverTypeRef: typeReceiver.typeRef,
                        receiverTypeRange: typeReceiver.range
                    ) else {
                        break
                    }
                    expr = reference
                    continue
                }
                let savedIndex = index
                if let ta = tryParseExplicitTypeArgs() {
                    typeArgs = ta
                } else {
                    index = savedIndex
                }
            }
            if matches(.symbol(.lParen)),
               let open = consume()
            {
                hasExplicitCall = true
                args = parseCallArguments(implicitLambdaLabel: memberName)
                let close = consumeCallArgumentsClose(open: open)
                memberEndRange = close?.range ?? open.range
            }
            if let trailingLambda = parseTrailingLambda(implicitLabel: memberName) {
                args.append(CallArgument(isTrailingLambda: true, expr: trailingLambda))
                memberEndRange = astArena.exprRange(trailingLambda) ?? memberEndRange
            }
            let range = mergeRanges(astArena.exprRange(expr), memberEndRange, fallback: dotToken.range)
            if isSafeDot {
                let memberCall = astArena.appendExpr(.safeMemberCall(
                    receiver: expr,
                    callee: memberName,
                    typeArgs: typeArgs,
                    args: args,
                    range: range
                ))
                if hasExplicitCall {
                    astArena.markExplicitCall(memberCall)
                }
                expr = memberCall
            } else {
                let memberCall = astArena.appendExpr(.memberCall(
                    receiver: expr,
                    callee: memberName,
                    typeArgs: typeArgs,
                    args: args,
                    range: range
                ))
                if hasExplicitCall {
                    astArena.markExplicitCall(memberCall)
                }
                expr = memberCall
            }
        }
        return expr
    }

    private func tryParseIndexedAccess(receiver: ExprID) -> ExprID? {
        guard let open = consume() else { return nil }
        var indices: [ExprID] = []
        var stage = LeanIndexedAccessStage.start
        var parseSucceeded = false
        var close: Token?

        while stage != .done {
            guard let (action, nextStage) = LeanParser.indexedAccessStep(
                stage: stage,
                atClose: matches(.symbol(.rBracket)),
                atComma: matches(.symbol(.comma)),
                parseSucceeded: parseSucceeded,
                hasIndices: !indices.isEmpty,
                diagnostics: diagnostics,
                range: current()?.range ?? open.range
            ) else { return nil }
            stage = nextStage
            switch action {
            case .parseExpression:
                if let indexExpr = parseExpression(minPrecedence: 0) {
                    indices.append(indexExpr)
                    parseSucceeded = true
                } else {
                    parseSucceeded = false
                }
            case .consumeComma:
                _ = consume()
                parseSucceeded = false
            case .finish:
                close = consumeIf(.symbol(.rBracket))
            case .accept:
                let fallbackEnd = close?.range.end ?? open.range.end
                let fallbackRange = SourceRange(start: fallbackEnd, end: fallbackEnd)
                let range = mergeRanges(astArena.exprRange(receiver), close?.range ?? fallbackRange, fallback: open.range)
                return astArena.appendExpr(.indexedAccess(receiver: receiver, indices: indices, range: range))
            case .reject, .invalid:
                return nil
            }
        }
        return nil
    }

    func parseCallArguments(implicitLambdaLabel: InternedString? = nil) -> [CallArgument] {
        guard LeanParser.callArgumentListAction(current(), diagnostics: diagnostics) == .parseArgument else {
            return []
        }
        var args: [CallArgument] = []
        while true {
            let argumentStart = index
            let diagnosticsBefore = diagnostics?.diagnostics.count ?? 0
            let argument = parseCallArgument(implicitLambdaLabel: implicitLambdaLabel)
            if let argument { args.append(argument) }
            let next = current()
            let action = LeanParser.callArgumentListAction(
                next, parsed: argument != nil, advanced: index > argumentStart,
                diagnosed: argument == nil && (diagnostics?.diagnostics.count ?? 0) != diagnosticsBefore,
                diagnostics: diagnostics
            )
            switch action {
            case .reportEmptyAndContinue, .reportEmptyAndStop:
                diagnostics?.error("KSWIFTK-PARSE-0022", "Expected an argument.", range: next?.range)
                if action == .reportEmptyAndStop { return args }
            case .reportSeparator:
                diagnostics?.error("KSWIFTK-PARSE-0015", "Expected ',' or ')' after call argument.", range: next?.range)
                return args
            case .stop, .parseArgument:
                return args
            case .consumeComma:
                break
            }
            _ = consume()
        }
    }

    func consumeCallArgumentsClose(open: Token) -> Token? {
        switch LeanParser.callArgumentsCloseAction(current(), diagnostics: diagnostics) {
        case .consumeOne:
            return consume()
        case .reportAtOpeningParen:
            diagnostics?.error(
                "KSWIFTK-PARSE-0015",
                "Expected ',' or ')' after call argument.",
                range: open.range
            )
            return nil
        case .retain:
            return nil
        }
    }

    func parseCallArgument(implicitLambdaLabel: InternedString? = nil) -> CallArgument? {
        guard current() != nil else {
            _ = parseExpression(minPrecedence: 0)
            return nil
        }
        guard let prefix = LeanParser.scanCallArgumentPrefix(tokens[index...], diagnostics: diagnostics) else {
            return nil
        }
        let label = prefix.labelIndex.flatMap { tokenText(tokens[$0]) }
        index = prefix.expressionStart

        let expr: ExprID?
        let expressionStart = index
        func finishLambda(_ lambda: ExprID) -> ExprID {
            parseInfixOperators(
                lhs: parsePostfixSuffixes(lambda, receiverStartIndex: expressionStart),
                minPrecedence: 0
            )
        }

        switch LeanParser.callArgumentExpressionStart(current(), next: peek(1), diagnostics: diagnostics) {
        case .lambda:
            expr = parseLambdaLiteral(label: implicitLambdaLabel).map(finishLambda)
        case .parenthesizedLambda:
            _ = consume()
            let lambda = parseLambdaLiteral(label: implicitLambdaLabel)
            if let fallback = LeanParser.parenthesizedLambdaFallback(
                current(), start: expressionStart, parsed: lambda != nil, diagnostics: diagnostics
            ) {
                index = fallback
                expr = parseExpression(minPrecedence: 0)
            } else {
                _ = consume()
                expr = lambda.map(finishLambda)
            }
        case .expression:
            expr = parseExpression(minPrecedence: 0)
        }
        guard let expr else {
            return nil
        }
        return CallArgument(label: label, isSpread: prefix.isSpread, expr: expr)
    }

    func isPostfixSuffixStart(_ kind: TokenKind) -> Bool {
        switch kind {
        case .symbol(.lParen), .symbol(.lBrace), .symbol(.lBracket),
             .symbol(.plusPlus), .symbol(.minusMinus), .symbol(.bangBang),
             .symbol(.doubleColon), .symbol(.dot), .symbol(.questionDot),
             .symbol(.lessThan):
            true
        default:
            false
        }
    }

    /// In Kotlin a `name@` label is a unary prefix on the whole postfix-unary
    /// expression, so `foo@{ ... }()` labels the invocation rather than the
    /// lambda literal. `return@foo` inside such a lambda resolves to a label
    /// that does not denote a function (kotlinc rejects it).
    func labeledLambdaBindsToPostfixExpression() -> Bool {
        var depth = 0
        var scan = index
        while scan < tokens.endIndex {
            switch tokens[scan].kind {
            case .symbol(.lBrace):
                depth += 1
            case .symbol(.rBrace):
                depth -= 1
            default:
                break
            }
            if depth == 0 {
                let next = scan + 1
                return next < tokens.endIndex && isPostfixSuffixStart(tokens[next].kind)
            }
            scan += 1
        }
        return false
    }
}
