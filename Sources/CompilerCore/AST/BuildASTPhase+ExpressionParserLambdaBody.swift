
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
        let firstStatementPlain = statements.first.map { parsedStatements.plainExpressionParses.contains($0) } ?? false
        guard let plan = LeanParser.lambdaBodyPlan(
            rangesEmpty: ranges.isEmpty,
            statementsEmpty: statements.isEmpty,
            hasStatementOnlyBody: hasStatementOnlyBody,
            singleRangeAtZero: ranges.count == 1 && ranges[0].0 == 0,
            firstStatementPlain: firstStatementPlain
        ) else {
            rollbackSpeculativeDiagnostics()
            LeanParser.reportUnavailable(diagnostics, at: bodySlice.first?.range)
            return nil
        }

        switch plan {
        case .rejectEmptyRanges:
            return nil
        case .rollbackAndRejectEmptyStatements, .rollbackAndRejectSingleExpression:
            rollbackSpeculativeDiagnostics()
            return nil
        case .reuseSingleExpression:
            // The statement probe already ran the same ExpressionParser the
            // expression fallback in `parseLambdaBody` would run on these
            // tokens. Reuse that parse: reparsing the body doubled the work
            // at every lambda nesting level, so deeply nested lambda bodies
            // (e.g. arity-N `curried()` chains) compiled in exponential time.
            guard let statement = statements.first,
                  parsedStatements.plainExpressionParses.contains(statement)
            else {
                rollbackSpeculativeDiagnostics()
                LeanParser.reportUnavailable(diagnostics, at: bodySlice.first?.range)
                return nil
            }
            return statement
        case .emitBlock:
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
        // Every probe is speculative. Lean chooses the probe order, the winner,
        // and whether a failed probe rolls diagnostics back; Swift only runs
        // the requested parse and stores its result.
        let speculationCheckpoint = diagnostics?.checkpoint()
        let first = group.first
        let leadingValVar = first?.kind == .keyword(.val) || first?.kind == .keyword(.var)
        let recoveryNameToken = leadingValVar ? group.dropFirst().first(where: {
            TypeRefParserCore.isDeclarationNameToken($0.kind)
        }) : nil
        let recoveryName = recoveryNameToken.flatMap(tokenText)
        var localDeclDiagnosticsChanged = false
        var stage = LeanLambdaBodyStatementStage.start
        var attemptSucceeded = false
        var localFun: ExprID?
        var localDecl: ExprID?
        var localAssign: ExprID?
        var nominalDecl: ExprID?
        var expression: ExprID?

        while stage != .done {
            guard let (action, nextStage) = LeanParser.lambdaBodyStatementStep(
                stage: stage,
                attemptSucceeded: attemptSucceeded,
                leadingValVar: leadingValVar,
                recoveryNameAvailable: recoveryName != nil,
                localDeclDiagnosticsChanged: localDeclDiagnosticsChanged
            ) else {
                LeanParser.reportUnavailable(diagnostics, at: group.first?.range)
                return nil
            }
            stage = nextStage

            switch action {
            case .invalid:
                LeanParser.reportUnavailable(diagnostics, at: group.first?.range)
                return nil
            case .attemptLocalFun:
                localFun = phase.parseLocalFunDeclExpr(
                    from: Array(group),
                    interner: interner, astArena: astArena
                )
                attemptSucceeded = localFun != nil
            case .attemptLocalDecl:
                localDecl = parseLocalDeclFromSlice(group)
                attemptSucceeded = localDecl != nil
                localDeclDiagnosticsChanged = diagnostics?.checkpoint() != speculationCheckpoint
            case .attemptLocalAssign:
                localAssign = parseLocalAssignFromSlice(group)
                attemptSucceeded = localAssign != nil
            case .attemptNominalDecl:
                nominalDecl = BuildASTPhase.parseLocalNominalDeclExpr(
                    from: Array(group), interner: interner, astArena: astArena, diagnostics: diagnostics
                )
                attemptSucceeded = nominalDecl != nil
            case .attemptExpression:
                expression = BuildASTPhase.ExpressionParser(
                    tokens: group,
                    interner: interner,
                    astArena: astArena,
                    diagnostics: diagnostics
                ).parse()
                attemptSucceeded = expression != nil
            case .rollback:
                if let speculationCheckpoint {
                    diagnostics?.rollback(to: speculationCheckpoint)
                }
                attemptSucceeded = false
            case .acceptLocalFun:
                guard let localFun else { return nil }
                return (localFun, false)
            case .acceptLocalDecl:
                guard let localDecl else { return nil }
                return (localDecl, false)
            case .acceptValVarRecovery:
                guard let first, let recoveryName else { return nil }
                return (astArena.appendExpr(.localDecl(
                    name: recoveryName,
                    isMutable: first.kind == .keyword(.var),
                    typeAnnotation: nil,
                    initializer: nil,
                    isDelegated: false,
                    isLateinit: false,
                    range: SourceRange(start: first.range.start, end: group.last?.range.end ?? first.range.end)
                )), false)
            case .acceptLocalAssign:
                guard let localAssign else { return nil }
                return (localAssign, false)
            case .acceptNominalDecl:
                guard let nominalDecl else { return nil }
                return (nominalDecl, false)
            case .acceptExpression:
                guard let expression else { return nil }
                return (expression, true)
            case .fail:
                return nil
            }
        }
        return nil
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
