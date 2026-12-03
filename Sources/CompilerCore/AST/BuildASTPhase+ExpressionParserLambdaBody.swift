
extension BuildASTPhase.ExpressionParser {
    func parseLambdaBody(
        bodySlice: ArraySlice<Token>,
        fallbackStart: SourceLocation
    ) -> ExprID {
        if let blockExpr = parseLambdaBodyAsBlockExpression(
            bodySlice: bodySlice,
            fallbackStart: fallbackStart
        ) {
            return blockExpr
        }

        if let parsedExpr = BuildASTPhase.ExpressionParser(
            tokens: bodySlice,
            interner: interner,
            astArena: astArena,
            diagnostics: diagnostics
        ).parse() {
            return parsedExpr
        }

        return astArena.appendExpr(.blockExpr(
            statements: [],
            trailingExpr: nil,
            range: lambdaBodyRange(bodySlice: bodySlice, fallbackStart: fallbackStart)
        ))
    }

    private func parseLambdaBodyAsBlockExpression(
        bodySlice: ArraySlice<Token>,
        fallbackStart: SourceLocation
    ) -> ExprID? {
        let bodyTokens = Array(bodySlice)
        let ranges = splitBlockTokensIntoStatementRanges(bodyTokens)
        let diagnosticsCheckpoint = diagnostics?.checkpoint()
        func rollbackSpeculativeDiagnostics() {
            if let diagnosticsCheckpoint {
                diagnostics?.rollback(to: diagnosticsCheckpoint)
            }
        }
        let parsedStatements = parseLambdaBodyStatements(ranges: ranges, tokens: bodyTokens)
        var statements = parsedStatements.statements

        let hasStatementOnlyBody = statements.contains { statementID in
            if astArena.isCallResultCompoundAssignmentBlock(statementID) {
                return true
            }
            guard let statement = astArena.expr(statementID) else { return false }
            switch statement {
            case .localDecl, .localAssign, .memberAssign, .safeMemberAssign, .indexedAssign,
                 .compoundAssign, .indexedCompoundAssign, .memberCompoundAssign,
                 .localFunDecl, .localNominalDecl:
                return true
            default:
                return false
            }
        }
        let firstPlainExpression = statements.first.map {
            parsedStatements.plainExpressionParses.contains($0)
        } ?? false
        guard let action = LeanParser.lambdaBodyBlockAction(
            rangeCount: ranges.count,
            statementCount: statements.count,
            hasStatementOnlyBody: hasStatementOnlyBody,
            firstRangeAtZero: ranges.first?.0 == 0,
            firstPlainExpression: firstPlainExpression,
            diagnostics: diagnostics,
            fallbackRange: bodySlice.first?.range
        ) else { return nil }
        switch action {
        case .rejectWithoutRollback:
            return nil
        case .rollbackAndReject:
            rollbackSpeculativeDiagnostics()
            return nil
        case .adoptExpression:
            // The statement probe already ran the same ExpressionParser the
            // expression fallback in `parseLambdaBody` would run on these
            // tokens. Reuse that parse: reparsing the body doubled the work
            // at every lambda nesting level, so deeply nested lambda bodies
            // (e.g. arity-N `curried()` chains) compiled in exponential time.
            return statements[0]
        case .adoptBlock:
            let trailingExpr = lambdaTrailingExpression(from: &statements)
            return astArena.appendExpr(.blockExpr(
                statements: statements,
                trailingExpr: trailingExpr,
                range: lambdaBodyRange(bodySlice: bodySlice, fallbackStart: fallbackStart)
            ))
        }
    }

    private func parseLambdaBodyStatements(
        ranges: [(Int, Int)],
        tokens: [Token]
    ) -> (statements: [ExprID], plainExpressionParses: Set<ExprID>) {
        var statements: [ExprID] = []
        var plainExpressionParses: Set<ExprID> = []
        for (rangeIndex, (start, end)) in ranges.enumerated() {
            let group = ArraySlice(tokens[start ..< end])
            guard !group.isEmpty else {
                continue
            }
            if rangeIndex == ranges.count - 1,
               let prefixExpr = parseTrailingPrefixMutation(group)
            {
                statements.append(prefixExpr)
            } else if rangeIndex == ranges.count - 1,
               let postfixExpr = parseTrailingPostfixMutation(group)
            {
                statements.append(postfixExpr)
            } else if let statement = parseLambdaBodyStatement(from: group) {
                BuildASTPhase(diagnostics: diagnostics).validateLocalFunctionSeparator(
                    after: statement.expr, in: tokens, astArena: astArena
                )
                statements.append(statement.expr)
                if statement.isPlainExpressionParse {
                    plainExpressionParses.insert(statement.expr)
                }
            }
        }
        return (statements, plainExpressionParses)
    }

    private func parseLambdaBodyStatement(
        from group: ArraySlice<Token>
    ) -> (expr: ExprID, isPlainExpressionParse: Bool)? {
        let phase = BuildASTPhase(diagnostics: diagnostics)
        // Every probe is speculative, matching parseStatementGroup and
        // parseBlockExpression. Lean supplies the probe order and rollback plan;
        // Swift still performs the parses and owns checkpoint restoration.
        let speculationCheckpoint = diagnostics?.checkpoint()
        func undoFailedSpeculation() {
            if let speculationCheckpoint {
                diagnostics?.rollback(to: speculationCheckpoint)
            }
        }
        let startsValVar = group.first?.kind == .keyword(.val) || group.first?.kind == .keyword(.var)
        guard let plan = LeanParser.lambdaBodyStatementProbePlan(
            startsValVar: startsValVar,
            diagnostics: diagnostics,
            fallbackRange: group.first?.range
        ) else { return nil }
        for step in plan {
            if step.rollbackBeforeProbe {
                undoFailedSpeculation()
            }
            if step.requiresDiagnosticsChanged,
               diagnostics?.checkpoint() == speculationCheckpoint
            {
                continue
            }
            let parsed: ExprID?
            switch step.probe {
            case .localFun:
                parsed = phase.parseLocalFunDeclExpr(
                    from: Array(group),
                    interner: interner, astArena: astArena
                )
            case .localDecl:
                parsed = parseLocalDeclFromSlice(group)
            case .valVarRecovery:
                parsed = parseIncompleteValVarLambdaStatement(from: group)
            case .localAssign:
                parsed = parseLocalAssignFromSlice(group)
            case .nominalDecl:
                parsed = BuildASTPhase.parseLocalNominalDeclExpr(
                    from: Array(group), interner: interner, astArena: astArena, diagnostics: diagnostics
                )
            case .expression:
                parsed = BuildASTPhase.ExpressionParser(
                    tokens: group,
                    interner: interner,
                    astArena: astArena,
                    diagnostics: diagnostics
                ).parse()
            }
            if let parsed {
                return (parsed, step.isPlainExpressionParse)
            }
            if step.rejectOnFailure {
                undoFailedSpeculation()
                return nil
            }
        }
        return nil
    }

    private func parseIncompleteValVarLambdaStatement(from group: ArraySlice<Token>) -> ExprID? {
        guard let first = group.first,
              first.kind == .keyword(.val) || first.kind == .keyword(.var),
              let nameToken = group.dropFirst().first(where: {
                  TypeRefParserCore.isDeclarationNameToken($0.kind)
              }),
              let name = tokenText(nameToken)
        else { return nil }
        return astArena.appendExpr(.localDecl(
            name: name,
            isMutable: first.kind == .keyword(.var),
            typeAnnotation: nil,
            initializer: nil,
            isDelegated: false,
            isLateinit: false,
            range: SourceRange(start: first.range.start, end: group.last?.range.end ?? first.range.end)
        ))
    }

    private func parseTrailingPrefixMutation(_ tokens: ArraySlice<Token>) -> ExprID? {
        var expressionTokens = Array(tokens)
        while expressionTokens.last?.kind == .symbol(.semicolon) {
            expressionTokens.removeLast()
        }
        guard let firstToken = expressionTokens.first,
              firstToken.kind == .symbol(.plusPlus) || firstToken.kind == .symbol(.minusMinus)
        else {
            return nil
        }

        let diagnosticsCheckpoint = diagnostics?.checkpoint()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: expressionTokens,
            interner: interner,
            astArena: astArena,
            diagnostics: diagnostics
        )
        guard let expression = parser.parse(),
              parser.index == parser.tokens.endIndex,
              !parser.hasIncompleteExpression,
              case let .blockExpr(statements, trailingExpr, _) = astArena.expr(expression),
              let trailingExpr,
              case .indexedAccess = astArena.expr(trailingExpr),
              let mutation = statements.last,
              case let .indexedAssign(_, _, valueExpr, _) = astArena.expr(mutation),
              case let .memberCall(_, callee, typeArgs, args, _) = astArena.expr(valueExpr),
              typeArgs.isEmpty,
              args.isEmpty,
              astArena.isExplicitCall(valueExpr)
        else {
            if let diagnosticsCheckpoint {
                diagnostics?.rollback(to: diagnosticsCheckpoint)
            }
            return nil
        }

        let name = interner.resolve(callee)
        guard name == "inc" || name == "dec" else {
            if let diagnosticsCheckpoint {
                diagnostics?.rollback(to: diagnosticsCheckpoint)
            }
            return nil
        }
        return expression
    }

    private func lambdaTrailingExpression(from statements: inout [ExprID]) -> ExprID? {
        guard let lastID = statements.last, let lastExpr = astArena.expr(lastID) else {
            return nil
        }

        switch lastExpr {
        case .localDecl, .localAssign, .memberAssign, .safeMemberAssign, .indexedAssign,
             .compoundAssign, .indexedCompoundAssign, .memberCompoundAssign,
             .localFunDecl, .localNominalDecl:
            return nil
        default:
            if astArena.isCallResultCompoundAssignmentBlock(lastID) {
                return nil
            }
            _ = statements.popLast()
            return lastID
        }
    }

    private func lambdaBodyRange(
        bodySlice: ArraySlice<Token>,
        fallbackStart: SourceLocation
    ) -> SourceRange {
        if let firstToken = bodySlice.first, let lastToken = bodySlice.last {
            return SourceRange(start: firstToken.range.start, end: lastToken.range.end)
        }
        return SourceRange(start: fallbackStart, end: fallbackStart)
    }
}
