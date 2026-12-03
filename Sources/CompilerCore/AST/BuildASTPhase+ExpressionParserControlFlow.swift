
extension BuildASTPhase.ExpressionParser {
    @discardableResult
    private func diagnoseAssignmentOperatorAfterExpression() -> Bool {
        guard let token = current() else { return false }
        switch token.kind {
        case .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign),
             .symbol(.starAssign), .symbol(.slashAssign), .symbol(.percentAssign):
            diagnostics?.error(
                "KSWIFTK-PARSE-0018",
                "Unexpected token after expression.",
                range: token.range
            )
            return true
        default:
            return false
        }
    }

    private func parseRequiredControlFlowCondition() -> ExprID? {
        if let token = current(), token.kind == .symbol(.rParen) {
            diagnostics?.error("KSWIFTK-PARSE-0001", "Expected expression.", range: token.range)
            return astArena.appendExpr(.boolLiteral(false, token.range))
        }
        return parseExpression(minPrecedence: 0)
    }

    private func recordStrayElseIfPresent() {
        if matches(.keyword(.else)) {
            strayElseToken = current()
        } else if matches(.symbol(.semicolon)), peek(1)?.kind == .keyword(.else) {
            strayElseToken = peek(1)
        }
    }

    private func parseControlFlowBodyExpression() -> ExprID? {
        if let token = current(), token.kind == .symbol(.semicolon) {
            _ = consume()
            return astArena.appendExpr(
                .blockExpr(statements: [], trailingExpr: nil, range: token.range)
            )
        }
        if matches(.symbol(.lBrace)) {
            if braceGroupStartsLambdaLiteral(), let lambda = parseLambdaLiteral() {
                return lambda
            }
            return parseBlockExpression()
        }
        let startIndex = index
        if startIndex < tokens.endIndex {
            let remaining = Array(tokens[startIndex ..< tokens.endIndex])
            let statementRanges = splitBlockTokensIntoStatementRanges(remaining)
            if let (statementStart, statementEnd) = statementRanges.first,
               statementStart == 0,
               statementEnd > statementStart
            {
                let bodyEnd = controlFlowStatementEnd(in: remaining, before: statementEnd)
                let bodySlice = remaining[statementStart ..< bodyEnd]
                let speculationCheckpoint = diagnostics?.checkpoint()
                func undoFailedSpeculation() {
                    if let speculationCheckpoint {
                        diagnostics?.rollback(to: speculationCheckpoint)
                    }
                }
                if let localDecl = parseLocalDeclFromSlice(bodySlice[...]) {
                    index = startIndex + bodyEnd
                    return localDecl
                }
                undoFailedSpeculation()
                if let localAssign = parseLocalAssignFromSlice(bodySlice[...], requiresCompleteExpressions: true) {
                    index = startIndex + bodyEnd
                    return localAssign
                }
                undoFailedSpeculation()
            }
        }
        if matches(.symbol(.at)) {
            guard let operand = parseAnnotatedExpression({
                if self.matches(.symbol(.lBrace)) {
                    return self.parseControlFlowBodyExpression()
                }
                return self.parsePrefixUnary()
            }) else { return nil }
            return parseInfixOperators(lhs: operand, minPrecedence: 0)
        }
        return parseExpression(minPrecedence: 0)
    }

    /// A single assignment body must leave its enclosing `else` for the if
    /// parser. Statement splitting deliberately keeps if/else on one line;
    /// consuming that whole slice here would silently discard the else body.
    private func controlFlowStatementEnd(in tokens: [Token], before end: Int) -> Int {
        var depth = BuildASTPhase.BracketDepth()
        var nestedIfs = 0
        for offset in 0 ..< end {
            let token = tokens[offset]
            if depth.isAtTopLevel, depth.template == 0 {
                if token.kind == .keyword(.if) {
                    nestedIfs += 1
                } else if token.kind == .keyword(.else) {
                    if nestedIfs == 0 { return offset }
                    nestedIfs -= 1
                }
            }
            if token.kind != .symbol(.lessThan), token.kind != .symbol(.greaterThan) {
                depth.track(token.kind)
            }
        }
        return end
    }

    func parseWhenExpression() -> ExprID? {
        guard let whenToken = consume() else {
            return nil
        }
        var subject: ExprID?
        var subjectVarName: InternedString?
        var subjectTypeRef: TypeRefID?
        var headerMalformed = false
        if matches(.symbol(.lParen)) {
            _ = consume()
            if matches(.keyword(.val)),
               let identToken = peek(1),
               let varName = whenSubjectVariableName(from: identToken)
            {
                subjectVarName = varName
                _ = consume()
                _ = consume()
                if let colon = consumeIf(.symbol(.colon)) {
                    guard let typeRef = parseTypeReference(colon.range, allowFunctionType: true) else {
                        return nil
                    }
                    subjectTypeRef = typeRef
                }
                guard consumeIf(.symbol(.assign)) != nil else {
                    if let token = current() {
                        diagnostics?.error(
                            "KSWIFTK-PARSE-0010",
                            "Expected '=' after 'when' subject variable.",
                            range: token.range
                        )
                    }
                    return nil
                }
            }
            if matches(.symbol(.rParen)) {
                if let token = current() {
                    diagnostics?.error("KSWIFTK-PARSE-0001", "Expected expression.", range: token.range)
                    headerMalformed = true
                }
            } else {
                subject = parseExpression(minPrecedence: 0)
                if subject != nil {
                    headerMalformed = diagnoseAssignmentOperatorAfterExpression()
                } else if let token = current() {
                    diagnostics?.error("KSWIFTK-PARSE-0001", "Expected expression.", range: token.range)
                    headerMalformed = true
                }
            }
            _ = consumeIf(.symbol(.rParen))
        }
        guard consumeIf(.symbol(.lBrace)) != nil else {
            if !headerMalformed {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0010",
                    "Expected '{' after 'when'.",
                    range: current()?.range ?? whenToken.range
                )
            }
            return nil
        }

        var branches: [WhenBranch] = []
        var elseExpr: ExprID?
        var hasSeenElseBranch = false
        var hasReportedElseBranchPosition = false
        var end = whenToken.range.end

        while let token = current() {
            let loopStart = index
            if token.kind == .symbol(.rBrace) {
                end = token.range.end
                _ = consume()
                break
            }

            if hasSeenElseBranch, !hasReportedElseBranchPosition {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0027",
                    "The 'else' branch must be the last branch in a 'when' expression.",
                    range: token.range
                )
                hasReportedElseBranchPosition = true
            }

            let branchStart = token.range.start
            var conditions: [ExprID] = []
            var isElseBranch = false
            if token.kind == .keyword(.else) {
                _ = consume()
                isElseBranch = true
            } else {
                if matches(.symbol(.arrow)) {
                    diagnostics?.error("KSWIFTK-PARSE-0011", "Expected when branch condition.", range: token.range)
                }
                let firstCond = parseWhenBranchCondition(subject: subject)
                diagnoseAssignmentOperatorAfterExpression()
                if let firstCond {
                    conditions.append(firstCond)
                }
                while matches(.symbol(.comma)) {
                    _ = consume()
                    if matches(.symbol(.arrow)) {
                        break
                    }
                    let nextCond = parseWhenBranchCondition(subject: subject)
                    diagnoseAssignmentOperatorAfterExpression()
                    guard let nextCond else {
                        break
                    }
                    conditions.append(nextCond)
                }
            }

            var guardExpr: ExprID?
            if isElseBranch {
                if matches(.keyword(.if)) {
                    _ = consume()
                    guardExpr = parseExpression(minPrecedence: 0)
                    diagnoseAssignmentOperatorAfterExpression()
                    isElseBranch = false
                } else {
                    hasSeenElseBranch = true
                }
            } else if !conditions.isEmpty, matches(.keyword(.if)) {
                _ = consume()
                guardExpr = parseExpression(minPrecedence: 0)
                diagnoseAssignmentOperatorAfterExpression()
            }

            _ = consumeIf(.symbol(.arrow))
            let body = parseWhenBranchBodyExpression()
            while matches(.symbol(.semicolon)) || matches(.symbol(.comma)) {
                _ = consume()
            }

            if let body {
                let branchRange = SourceRange(start: branchStart, end: astArena.exprRange(body)?.end ?? branchStart)
                let branch = WhenBranch(conditions: conditions, guard: guardExpr, body: body, range: branchRange)
                if isElseBranch {
                    elseExpr = body
                } else if !conditions.isEmpty || guardExpr != nil {
                    branches.append(branch)
                }
                end = branchRange.end
            }

            if index == loopStart {
                _ = consume()
            }
        }

        let range = SourceRange(start: whenToken.range.start, end: end)
        let whenExprID = astArena.appendExpr(.whenExpr(subject: subject, branches: branches, elseExpr: elseExpr, range: range))
        if let subjectVarName {
            astArena.setWhenSubjectVarName(subjectVarName, for: whenExprID)
        }
        if let subjectTypeRef {
            astArena.setWhenSubjectTypeRef(subjectTypeRef, for: whenExprID)
        }
        return whenExprID
    }

    private func whenSubjectVariableName(from token: Token) -> InternedString? {
        switch token.kind {
        case .identifier, .backtickedIdentifier, .softKeyword:
            return tokenText(token)
        case let .keyword(keyword) where KotlinParser.isDeclarationModifierKeyword(keyword):
            return tokenText(token)
        default:
            return nil
        }
    }

    private func parseWhenBranchCondition(subject: ExprID?) -> ExprID? {
        if let subject,
           let token = current()
        {
            if token.kind == .keyword(.is) {
                _ = consume()
                guard let typeRef = parseTypeReference(token.range, allowFunctionType: true) else {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0005",
                        "Expected type after 'is'.",
                        range: current()?.range ?? token.range
                    )
                    return nil
                }
                let conditionRange = mergeRanges(astArena.exprRange(subject), nil, fallback: token.range)
                return astArena.appendExpr(.isCheck(expr: subject, type: typeRef, negated: false, range: conditionRange))
            }
            if token.kind == .symbol(.bang),
               let isToken = peek(1),
               isToken.kind == .keyword(.is)
            {
                _ = consume()
                _ = consume()
                guard let typeRef = parseTypeReference(token.range, allowFunctionType: true) else {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0005",
                        "Expected type after 'is'.",
                        range: current()?.range ?? token.range
                    )
                    return nil
                }
                let conditionRange = mergeRanges(astArena.exprRange(subject), nil, fallback: token.range)
                return astArena.appendExpr(.isCheck(expr: subject, type: typeRef, negated: true, range: conditionRange))
            }
            let negatedIn: Bool? = if token.kind == .keyword(.in) {
                false
            } else if token.kind == .symbol(.bang), let inToken = peek(1), inToken.kind == .keyword(.in) {
                true
            } else {
                nil
            }
            if let negatedIn {
                _ = consume()
                if negatedIn { _ = consume() }
                guard let rangeExpr = parseExpression(minPrecedence: 0) else {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0001",
                        "Expected expression after 'in'.",
                        range: current()?.range ?? token.range
                    )
                    return nil
                }
                let conditionRange = mergeRanges(
                    astArena.exprRange(subject), astArena.exprRange(rangeExpr), fallback: token.range
                )
                return astArena.appendExpr(
                    negatedIn
                        ? .notInExpr(lhs: subject, rhs: rangeExpr, range: conditionRange)
                        : .inExpr(lhs: subject, rhs: rangeExpr, range: conditionRange)
                )
            }
        }
        return parseExpression(minPrecedence: 0)
    }

    private func parseWhenBranchBodyExpression() -> ExprID? {
        let startIndex = index
        guard startIndex < tokens.endIndex else {
            return nil
        }

        let endIndex = findWhenBranchBodyEnd(startIndex: startIndex)
        guard endIndex > startIndex else {
            return nil
        }

        let branchTokens = tokens[startIndex ..< endIndex]
        let parser = BuildASTPhase.ExpressionParser(
            tokens: branchTokens,
            interner: interner,
            astArena: astArena,
            diagnostics: diagnostics
        )
        // A bare (non-block) branch body may be an assignment
        // (`1 -> x = 10`, `1 -> counter += 1`, `1 -> arr[i] = v`), which is a
        // statement form the generic expression parser below doesn't know —
        // it only consumes the assignment's target and stops at `=`. The
        // leftover `=` is therefore expected here, not a stray token.
        parser.reportsTrailingAssignmentOperator = false
        parser.allowsTrailingWhenBranchElse = true
        var body: ExprID?
        if branchTokens.first?.kind == .symbol(.at) || branchTokens.first?.kind == .symbol(.lBrace) {
            body = parser.parseControlFlowBodyExpression()
        } else {
            body = parser.parse()
        }
        var consumedCount = parser.index - parser.tokens.startIndex
        let nextTokenIsAssignment = parser.index < tokens.endIndex
            && isWhenBranchAssignmentOperator(tokens[parser.index].kind)
        if body == nil || (consumedCount < branchTokens.count && nextTokenIsAssignment) {
            if let assignBody = parseWhenBranchAssignmentBody(branchTokens) {
                body = assignBody.expr
                consumedCount = whenBranchBodyConsumedCount(
                    startIndex: startIndex,
                    endIndex: endIndex,
                    bodyEndOffset: assignBody.endOffset
                )
            }
        }
        guard let body else {
            return nil
        }

        if consumedCount > 0 {
            index = startIndex + consumedCount
        }
        return body
    }

    private func parseWhenBranchAssignmentBody(_ branchTokens: ArraySlice<Token>) -> (expr: ExprID, endOffset: Int)? {
        // The assignment AST's source range can end before the value's last
        // token (a parenthesized cast like `(a as Int)` ranges only to `a`), so
        // track the end offset of the rightmost token any nested expression
        // parse actually consumed. The value parse is the rightmost one, and
        // capturing it here avoids re-parsing the branch.
        var bodyEndOffset = 0
        let context = BuildASTPhase.LocalStatementCoreContext(
            interner: interner,
            astArena: astArena,
            parseExpression: { subTokens in
                let parser = BuildASTPhase.ExpressionParser(
                    tokens: subTokens,
                    interner: self.interner,
                    astArena: self.astArena,
                    diagnostics: self.diagnostics
                )
                parser.allowsTrailingWhenBranchElse = true
                let expr = parser.parse()
                if expr != nil, parser.index > subTokens.startIndex {
                    let end = subTokens[parser.index - 1].range.end.offset
                    bodyEndOffset = max(bodyEndOffset, end)
                }
                return expr
            },
            parseTypeReference: { _ in nil },
            resolveDeclarationName: { _, _ in nil },
            diagnostics: self.diagnostics
        )
        guard let expr = BuildASTPhase.LocalStatementCore.parseLocalAssignment(
            from: branchTokens,
            context: context,
            options: .blockExpression
        ) else {
            return nil
        }
        if bodyEndOffset == 0, let rangeEnd = astArena.exprRange(expr)?.end.offset {
            bodyEndOffset = rangeEnd
        }
        return (expr, bodyEndOffset)
    }

    private func isWhenBranchAssignmentOperator(_ kind: TokenKind) -> Bool {
        switch kind {
        case .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign),
             .symbol(.starAssign), .symbol(.slashAssign), .symbol(.percentAssign):
            return true
        default:
            return false
        }
    }

    private func whenBranchBodyConsumedCount(startIndex: Int, endIndex: Int, bodyEndOffset: Int) -> Int {
        var scan = startIndex
        var depth = BuildASTPhase.BracketDepth()
        while scan < endIndex {
            let token = tokens[scan]
            if token.range.start.offset >= bodyEndOffset {
                // Past the value's last token, only closing delimiters that
                // balance brackets opened inside the body (the `)` in
                // `x = (20)`) belong to it. Anything else means the body
                // expression ended earlier and must not be swallowed.
                guard !depth.isBracketBraceParenTopLevel, isWhenBranchClosingDelimiter(token.kind) else {
                    break
                }
            }
            depth.track(token.kind)
            scan += 1
        }
        return scan - startIndex
    }

    private func isWhenBranchClosingDelimiter(_ kind: TokenKind) -> Bool {
        switch kind {
        case .symbol(.rParen), .symbol(.rBracket), .symbol(.rBrace):
            return true
        default:
            return false
        }
    }

    func findWhenBranchBodyEnd(startIndex: Int) -> Int {
        guard startIndex < tokens.endIndex else { return startIndex }
        let suffix = Array(tokens[startIndex ..< tokens.endIndex])
        var input: [UInt64] = [UInt64(suffix.count)]
        input.append(contentsOf: suffix.map { whenBranchBodyEndTokenWord($0) })
        if let endOffset = LeanParser.whenBranchBodyEnd(input), endOffset <= UInt64(suffix.count) {
            return startIndex + Int(endOffset)
        }
        return legacyFindWhenBranchBodyEnd(startIndex: startIndex)
    }

    private func whenBranchBodyEndSetBit(_ bit: Int, when value: Bool, into bits: inout UInt64) {
        if value { bits |= UInt64(1) << UInt64(bit) }
    }

    private func whenBranchBodyEndTokenWord(_ token: Token) -> UInt64 {
        var bits: UInt64 = 0
        func set(_ bit: Int, _ value: Bool) {
            whenBranchBodyEndSetBit(bit, when: value, into: &bits)
        }

        switch token.kind {
        case .symbol(.lParen): set(0, true)
        case .symbol(.rParen): set(1, true)
        case .symbol(.lBracket): set(2, true)
        case .symbol(.rBracket): set(3, true)
        case .symbol(.lBrace): set(4, true)
        case .symbol(.rBrace): set(5, true)
        case .templateExprStart: set(6, true)
        case .templateExprEnd: set(7, true)
        default: break
        }

        switch token.kind {
        case .symbol(.semicolon): set(8, true)
        case .symbol(.arrow): set(9, true)
        case .symbol(.comma): set(10, true)
        case .symbol(.lessThan): set(11, true)
        case .symbol(.greaterThan): set(12, true)
        case .symbol(.dot): set(13, true)
        case .symbol(.questionDot): set(14, true)
        case .symbol(.doubleColon): set(15, true)
        case .symbol(.bang): set(16, true)
        case .symbol(.bangBang): set(17, true)
        case .symbol(.question): set(18, true)
        case .symbol(.questionQuestion): set(19, true)
        case .symbol(.questionColon): set(20, true)
        case .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign),
             .symbol(.starAssign), .symbol(.slashAssign), .symbol(.percentAssign):
            set(21, true)
        case .symbol(.plus): set(22, true)
        case .symbol(.minus): set(23, true)
        case .symbol(.star): set(24, true)
        case .symbol(.slash): set(25, true)
        case .symbol(.percent): set(26, true)
        default: break
        }

        switch token.kind {
        case .symbol(.plus), .symbol(.minus), .symbol(.star), .symbol(.slash),
             .symbol(.percent), .symbol(.equalEqual), .symbol(.bangEqual),
             .symbol(.tripleEqual), .symbol(.notTripleEqual),
             .symbol(.lessThan), .symbol(.lessOrEqual), .symbol(.greaterThan),
             .symbol(.greaterOrEqual), .symbol(.ampAmp), .symbol(.barBar),
             .symbol(.questionColon), .symbol(.dotDot), .symbol(.dotDotLt):
            set(27, true)
        default: break
        }

        switch token.kind {
        case .symbol(.plus), .symbol(.minus), .symbol(.star), .symbol(.slash), .symbol(.percent),
             .symbol(.ampAmp), .symbol(.barBar),
             .symbol(.equalEqual), .symbol(.bangEqual), .symbol(.tripleEqual), .symbol(.notTripleEqual),
             .symbol(.lessThan), .symbol(.lessOrEqual), .symbol(.greaterOrEqual),
             .symbol(.questionColon), .symbol(.dotDot), .symbol(.dotDotLt),
             .symbol(.dot), .symbol(.questionDot), .symbol(.bang), .symbol(.doubleColon),
             .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign), .symbol(.starAssign),
             .symbol(.slashAssign), .symbol(.percentAssign),
             .symbol(.comma), .symbol(.colon), .symbol(.arrow),
             .symbol(.lParen), .symbol(.lBracket), .symbol(.lBrace):
            set(28, true)
        default: break
        }

        switch token.kind {
        case .identifier, .symbol(.dot), .symbol(.questionDot), .symbol(.doubleColon), .symbol(.question):
            set(29, true)
        default: break
        }

        switch token.kind {
        case .keyword(.else): set(30, true)
        case .keyword(.if): set(31, true)
        case .keyword(.is): set(32, true)
        case .keyword(.in): set(33, true)
        case .keyword(.as): set(34, true)
        default: break
        }

        if case let .identifier(name) = token.kind {
            set(35, true)
            let resolved = interner.resolve(name)
            set(36, resolved == "downTo" || resolved == "step")
        }
        set(38, hasLeadingNewline(token))


        switch token.kind {
        case .identifier, .backtickedIdentifier,
             .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .floatLiteral, .doubleLiteral,
             .charLiteral, .stringQuote, .rawStringQuote, .multiDollarStringQuote,
             .multiDollarRawStringQuote, .softKeyword:
            set(44, true)
        default: break
        }

        switch token.kind {
        case .keyword(.true), .keyword(.false), .keyword(.null),
             .keyword(.if), .keyword(.when), .keyword(.try), .keyword(.throw), .keyword(.return),
             .keyword(.for), .keyword(.while), .keyword(.do),
             .keyword(.super), .keyword(.this), .keyword(.object):
            set(45, true)
        case let .keyword(keyword):
            set(46, KotlinParser.isDeclarationModifierKeyword(keyword))
        default: break
        }

        switch token.kind {
        case .symbol(.plusPlus): set(39, true)
        case .symbol(.minusMinus): set(40, true)
        case .symbol(.at): set(41, true)
        case .symbol(.hash): set(42, true)
        default: break
        }

        switch token.kind {
        case .symbol(.comma), .symbol(.arrow),
             .symbol(.lParen), .symbol(.lBracket), .symbol(.lBrace),
             .symbol(.dot), .symbol(.questionDot), .symbol(.doubleColon),
             .symbol(.bang), .symbol(.bangBang), .symbol(.question),
             .symbol(.questionQuestion), .symbol(.questionColon),
             .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign),
             .symbol(.starAssign), .symbol(.slashAssign), .symbol(.percentAssign),
             .symbol(.plus), .symbol(.minus), .symbol(.star), .symbol(.slash),
             .symbol(.percent), .symbol(.equalEqual), .symbol(.bangEqual),
             .symbol(.tripleEqual), .symbol(.notTripleEqual),
             .symbol(.lessThan), .symbol(.lessOrEqual),
             .symbol(.greaterThan), .symbol(.greaterOrEqual),
             .symbol(.ampAmp), .symbol(.barBar),
             .symbol(.dotDot), .symbol(.dotDotLt),
             .symbol(.colon), .symbol(.at), .symbol(.hash),
             .keyword(.is), .keyword(.in), .keyword(.as), .keyword(.else):
            set(43, true)
        default: break
        }

        return bits
    }

    func legacyFindWhenBranchBodyEnd(startIndex: Int) -> Int {
        var scan = startIndex
        var parenDepth = 0
        var bracketDepth = 0
        var braceDepth = 0

        while scan < tokens.endIndex {
            let token = tokens[scan]
            if parenDepth == 0, bracketDepth == 0, braceDepth == 0 {
                if token.kind == .symbol(.semicolon) || token.kind == .symbol(.rBrace) {
                    return scan
                }
                if scan > startIndex,
                   hasLeadingNewline(token),
                   whenBranchBodyTokenCanEndExpression(at: tokens.index(before: scan), bodyStart: startIndex),
                   startsWhenBranchHeader(at: scan)
                {
                    return scan
                }
            }

            switch token.kind {
            case .symbol(.lParen):
                parenDepth += 1
            case .symbol(.rParen):
                parenDepth = max(0, parenDepth - 1)
            case .symbol(.lBracket):
                bracketDepth += 1
            case .symbol(.rBracket):
                bracketDepth = max(0, bracketDepth - 1)
            case .symbol(.lBrace):
                braceDepth += 1
            case .symbol(.rBrace):
                braceDepth = max(0, braceDepth - 1)
            default:
                break
            }

            scan += 1
        }

        return scan
    }

    private func whenBranchBodyTokenCanEndExpression(at index: Int, bodyStart: Int) -> Bool {
        let token = tokens[index]
        switch token.kind {
        case .symbol(.bangBang), .symbol(.plusPlus), .symbol(.minusMinus):
            return true
        case .symbol(.greaterThan):
            return isClosingTypeArgument(at: index, bodyStart: bodyStart)
        case .symbol(.plus), .symbol(.minus), .symbol(.star), .symbol(.slash), .symbol(.percent),
             .symbol(.ampAmp), .symbol(.barBar),
             .symbol(.equalEqual), .symbol(.bangEqual), .symbol(.tripleEqual), .symbol(.notTripleEqual),
             .symbol(.lessThan), .symbol(.lessOrEqual), .symbol(.greaterOrEqual),
             .symbol(.questionColon), .symbol(.dotDot), .symbol(.dotDotLt),
             .symbol(.dot), .symbol(.questionDot), .symbol(.bang), .symbol(.doubleColon),
             .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign), .symbol(.starAssign),
             .symbol(.slashAssign), .symbol(.percentAssign),
             .symbol(.comma), .symbol(.colon), .symbol(.arrow),
             .symbol(.lParen), .symbol(.lBracket), .symbol(.lBrace):
            return false
        case .keyword(.is), .keyword(.as), .keyword(.in), .keyword(.else):
            return false
        case let .identifier(name):
            let resolved = interner.resolve(name)
            if resolved == "downTo" || resolved == "step" {
                return whenBranchBodyDownToOrStepCanEnd(at: index, bodyStart: bodyStart)
            }
            return true
        default:
            return true
        }
    }

    /// `downTo`/`step` are parsed as binary operators when they follow an
    /// expression. Resolve a run of them iteratively so untrusted sources with
    /// long runs cannot exhaust the stack before the expression parser's own
    /// depth limit applies.
    private func whenBranchBodyDownToOrStepCanEnd(at index: Int, bodyStart: Int) -> Bool {
        var cursor = index
        var operatorCount = 0
        var reachedBodyStart = false
        while cursor >= bodyStart {
            guard case let .identifier(name) = tokens[cursor].kind else { break }
            let resolved = interner.resolve(name)
            guard resolved == "downTo" || resolved == "step" else { break }
            operatorCount += 1
            if cursor == bodyStart {
                reachedBodyStart = true
                break
            }
            cursor = tokens.index(before: cursor)
        }
        let baseCanEnd: Bool
        if reachedBodyStart {
            baseCanEnd = false
        } else {
            baseCanEnd = whenBranchBodyTokenCanEndExpression(at: cursor, bodyStart: bodyStart)
        }
        return operatorCount % 2 == 1 ? !baseCanEnd : baseCanEnd
    }

    private func isClosingTypeArgument(at index: Int, bodyStart: Int) -> Bool {
        var angleDepth = 1
        var parenDepth = 0
        var bracketDepth = 0
        var braceDepth = 0
        var openIndex: Int?
        var cursor = tokens.index(before: index)
        scan: while cursor >= bodyStart {
            let kind = tokens[cursor].kind
            switch kind {
            case .symbol(.rParen): parenDepth += 1
            case .symbol(.lParen):
                if parenDepth > 0 { parenDepth -= 1 }
            case .symbol(.rBracket): bracketDepth += 1
            case .symbol(.lBracket):
                if bracketDepth > 0 { bracketDepth -= 1 }
            case .symbol(.rBrace): braceDepth += 1
            case .symbol(.lBrace):
                if braceDepth > 0 { braceDepth -= 1 }
            default:
                break
            }
            if parenDepth == 0 && bracketDepth == 0 && braceDepth == 0 {
                if kind == .symbol(.greaterThan) {
                    angleDepth += 1
                } else if kind == .symbol(.lessThan) {
                    angleDepth -= 1
                    if angleDepth == 0 {
                        openIndex = cursor
                        break scan
                    }
                }
            }
            if cursor == bodyStart { break }
            cursor = tokens.index(before: cursor)
        }
        guard let open = openIndex else { return false }
        return typeArgumentListHasCastOrCheck(before: open, bodyStart: bodyStart)
    }

    private func typeArgumentListHasCastOrCheck(before openIndex: Int, bodyStart: Int) -> Bool {
        var cursor = tokens.index(before: openIndex)
        guard cursor >= bodyStart else { return false }
        guard case .identifier(_) = tokens[cursor].kind else { return false }
        while cursor > bodyStart {
            let kind = tokens[cursor].kind
            let isTypeNamePart: Bool
            switch kind {
            case .identifier(_), .symbol(.dot), .symbol(.questionDot),
                 .symbol(.doubleColon), .symbol(.question):
                isTypeNamePart = true
            default:
                isTypeNamePart = false
            }
            if !isTypeNamePart {
                if kind == .keyword(.as) || kind == .keyword(.is) {
                    return true
                }
                if kind == .symbol(.question) {
                    let before = tokens.index(before: cursor)
                    return before >= bodyStart && tokens[before].kind == .keyword(.as)
                }
                return false
            }
            cursor = tokens.index(before: cursor)
        }
        return false
    }

    private func whenBranchHeaderTokenWord(_ token: Token) -> UInt64 {
        var word: UInt64 = 0
        func set(_ bit: Int) { word |= UInt64(1) << UInt64(bit) }
        switch token.kind {
        case .symbol(.lParen): set(0)
        case .symbol(.rParen): set(1)
        case .symbol(.lBracket): set(2)
        case .symbol(.rBracket): set(3)
        case .symbol(.lBrace): set(4)
        case .symbol(.rBrace): set(5)
        case .templateExprStart: set(6)
        case .templateExprEnd: set(7)
        case .symbol(.semicolon): set(8)
        case .symbol(.arrow): set(9)
        case .symbol(.comma): set(10)
        case .symbol(.dot): set(11)
        case .symbol(.questionDot): set(12)
        case .symbol(.doubleColon): set(13)
        case .symbol(.bang): set(14)
        case .symbol(.bangBang): set(15)
        case .symbol(.question): set(16)
        case .symbol(.questionQuestion): set(17)
        case .symbol(.questionColon): set(18)
        case .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign),
             .symbol(.starAssign), .symbol(.slashAssign), .symbol(.percentAssign):
            set(19)
        case .symbol(.plus), .symbol(.minus), .symbol(.star), .symbol(.slash), .symbol(.percent):
            set(20)
        case .symbol(.equalEqual), .symbol(.bangEqual), .symbol(.tripleEqual), .symbol(.notTripleEqual):
            set(21)
        case .symbol(.lessThan): set(22)
        case .symbol(.lessOrEqual): set(23)
        case .symbol(.greaterThan): set(24)
        case .symbol(.greaterOrEqual): set(25)
        case .symbol(.ampAmp), .symbol(.barBar): set(26)
        case .symbol(.dotDot), .symbol(.dotDotLt): set(27)
        case .symbol(.colon): set(28)
        case .symbol(.at): set(29)
        case .symbol(.hash): set(30)
        case .keyword(.is): set(31)
        case .keyword(.in): set(32)
        case .keyword(.as): set(33)
        case .keyword(.else): set(34)
        case .keyword(.if): set(35)
        case let .identifier(name):
            set(36)
            let resolved = interner.resolve(name)
            if resolved == "downTo" || resolved == "step" { set(37) }
        default:
            break
        }
        if canStartExpression(token) { set(38) }
        if hasLeadingNewline(token) { set(39) }
        return word
    }

    private func startsWhenBranchHeader(at startIndex: Int) -> Bool {
        let words = (startIndex..<tokens.endIndex).map { whenBranchHeaderTokenWord(tokens[$0]) }
        var input = [UInt64(UInt64(words.count))]
        input.append(contentsOf: words)
        if let accepted = LeanParser.whenBranchHeader(input) {
            return accepted
        }
        return legacyStartsWhenBranchHeader(at: startIndex)
    }

    private func legacyStartsWhenBranchHeader(at startIndex: Int) -> Bool {
        guard startIndex < tokens.endIndex else {
            return false
        }

        if tokens[startIndex].kind == .keyword(.else) {
            guard startIndex + 1 < tokens.endIndex else {
                return false
            }
            switch tokens[startIndex + 1].kind {
            case .symbol(.arrow):
                return true
            case .keyword(.if):
                // Kotlin 2.1: `else if <guard> ->` is a fallible catch-all
                // entry rather than the final else — and `else\nif` splits
                // the same way. It is only a header when a `->` actually
                // terminates the guard; otherwise the `else` may belong to
                // an if expression inside the previous body
                // (`1 -> if (a) b\nelse if (c) d else e`).
                return guardedElseReachesArrow(from: startIndex + 2)
            default:
                return false
            }
        }

        // A line-leading token that cannot begin a branch condition —
        // `?:`/`&&`/`||`/comparisons/`.`/`?.`/`as` and the other binary or
        // postfix operators — continues the previous branch's body
        // expression rather than opening a new entry, so it must not be
        // scanned for a `->` (KUU-4186).
        let firstKind = tokens[startIndex].kind
        guard firstKind == .keyword(.is) || firstKind == .keyword(.in)
            || firstKind == .symbol(.at) || canStartExpression(tokens[startIndex])
        else {
            return false
        }

        var scan = startIndex
        var parenDepth = 0
        var bracketDepth = 0
        var braceDepth = 0
        var templateDepth = 0
        var sawToken = false
        var sawIfKeyword = false

        while scan < tokens.endIndex {
            let token = tokens[scan]

            if parenDepth == 0, bracketDepth == 0, braceDepth == 0, templateDepth == 0 {
                // A guard `if` — and the expression it introduces — may span
                // newlines (`cond\nif g ->`, `cond if\ng ->`). The condition
                // list itself may also span lines everywhere the entry parser
                // joins them: after a comma (`is A,\nis B ->`), around
                // separators on their own line (`is A\n, is B ->`,
                // `is A\n-> b`), or inside a condition expression the
                // infix/postfix grammar continues (`2 +\n3 ->`,
                // `x\n.plus(y) ->`, `x\nis T ->`). Only a newline-leading
                // token that cannot sit in any of those positions disqualifies
                // the candidate header (KUU-4096).
                if scan > startIndex,
                   hasLeadingNewline(token),
                   !sawIfKeyword, token.kind != .keyword(.if),
                   !whenHeaderContinuesAcrossLineBreak(at: scan)
                {
                    return false
                }

                if token.kind == .symbol(.arrow) {
                    return sawToken
                }
                if token.kind == .symbol(.semicolon) || token.kind == .symbol(.rBrace) {
                    return false
                }
                if token.kind == .keyword(.if) {
                    sawIfKeyword = true
                }
            }

            switch token.kind {
            case .symbol(.lParen):
                parenDepth += 1
            case .symbol(.rParen):
                parenDepth = max(0, parenDepth - 1)
            case .symbol(.lBracket):
                bracketDepth += 1
            case .symbol(.rBracket):
                bracketDepth = max(0, bracketDepth - 1)
            case .symbol(.lBrace):
                braceDepth += 1
            case .symbol(.rBrace):
                braceDepth = max(0, braceDepth - 1)
            case .templateExprStart:
                templateDepth += 1
            case .templateExprEnd:
                templateDepth = max(0, templateDepth - 1)
            default:
                break
            }

            sawToken = true
            scan += 1
        }

        return false
    }

    private func guardedElseReachesArrow(from startIndex: Int) -> Bool {
        var scan = startIndex
        var parenDepth = 0
        var bracketDepth = 0
        var braceDepth = 0
        var templateDepth = 0
        while scan < tokens.endIndex {
            let token = tokens[scan]
            if parenDepth == 0, bracketDepth == 0, braceDepth == 0, templateDepth == 0 {
                switch token.kind {
                case .symbol(.arrow):
                    return true
                case .keyword(.else), .symbol(.semicolon), .symbol(.rBrace):
                    return false
                default:
                    break
                }
            }
            switch token.kind {
            case .symbol(.lParen):
                parenDepth += 1
            case .symbol(.rParen):
                if parenDepth == 0 { return false }
                parenDepth -= 1
            case .symbol(.lBracket):
                bracketDepth += 1
            case .symbol(.rBracket):
                if bracketDepth == 0 { return false }
                bracketDepth -= 1
            case .symbol(.lBrace):
                braceDepth += 1
            case .symbol(.rBrace):
                if braceDepth == 0 { return false }
                braceDepth -= 1
            case .templateExprStart:
                templateDepth += 1
            case .templateExprEnd:
                templateDepth = max(0, templateDepth - 1)
            default:
                break
            }
            scan += 1
        }
        return false
    }

    private func hasLeadingNewline(_ token: Token) -> Bool {
        token.leadingTrivia.contains { piece in
            if case .newline = piece {
                return true
            }
            return false
        }
    }

    private func whenHeaderContinuesAcrossLineBreak(at index: Int) -> Bool {
        let token = tokens[index]
        let previous = tokens[tokens.index(before: index)]
        if !whenHeaderTokenCanEndCondition(previous) {
            return true
        }
        switch token.kind {
        case .symbol(.comma), .symbol(.arrow),
             .symbol(.dot), .symbol(.questionDot), .symbol(.bangBang),
             .symbol(.lParen), .symbol(.lBracket), .symbol(.lBrace),
             .keyword(.is), .keyword(.in), .keyword(.as):
            return true
        case .symbol(.bang):
            let next = tokens.index(after: index)
            guard next < tokens.endIndex else {
                return false
            }
            return tokens[next].kind == .keyword(.is) || tokens[next].kind == .keyword(.in)
        default:
            return whenHeaderInfixOperator(token)
        }
    }

    private func whenHeaderTokenCanEndCondition(_ token: Token) -> Bool {
        switch token.kind {
        case .symbol(.comma), .symbol(.arrow),
             .symbol(.lParen), .symbol(.lBracket), .symbol(.lBrace),
             .symbol(.dot), .symbol(.questionDot), .symbol(.doubleColon),
             .symbol(.bang), .symbol(.bangBang), .symbol(.question),
             .symbol(.questionQuestion), .symbol(.questionColon),
             .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign),
             .symbol(.starAssign), .symbol(.slashAssign), .symbol(.percentAssign),
             .symbol(.plus), .symbol(.minus), .symbol(.star), .symbol(.slash),
             .symbol(.percent), .symbol(.equalEqual), .symbol(.bangEqual),
             .symbol(.tripleEqual), .symbol(.notTripleEqual),
             .symbol(.lessThan), .symbol(.lessOrEqual),
             .symbol(.greaterThan), .symbol(.greaterOrEqual),
             .symbol(.ampAmp), .symbol(.barBar),
             .symbol(.dotDot), .symbol(.dotDotLt),
             .symbol(.colon), .symbol(.at), .symbol(.hash),
             .keyword(.is), .keyword(.in), .keyword(.as), .keyword(.else):
            return false
        default:
            return true
        }
    }

    /// Binary operators that continue a condition expression across a line
    /// break, mirroring `tryParseBinaryOp`/`tryParseIsCheck`/`tryParseInCheck`/
    /// `tryParseAsCast`, none of which consult leading trivia. Infix
    /// identifiers deliberately stay out: `tryParseInfixCall` rejects a
    /// newline-leading callee (`newlineBeforeInfixContinuesExpression`), so
    /// `a\nfoo b` remains two entries rather than `a foo b`.
    private func whenHeaderInfixOperator(_ token: Token) -> Bool {
        switch token.kind {
        case .symbol(.plus), .symbol(.minus), .symbol(.star), .symbol(.slash),
             .symbol(.percent), .symbol(.equalEqual), .symbol(.bangEqual),
             .symbol(.tripleEqual), .symbol(.notTripleEqual),
             .symbol(.lessThan), .symbol(.lessOrEqual),
             .symbol(.greaterThan), .symbol(.greaterOrEqual),
             .symbol(.ampAmp), .symbol(.barBar),
             .symbol(.questionColon), .symbol(.dotDot), .symbol(.dotDotLt):
            return true
        case let .identifier(name):
            // `tryParseBinaryOp` maps `downTo`/`step` identifiers to real
            // operators, which do not check trivia — `a\ndownTo b` parses as
            // one continued expression.
            let resolved = interner.resolve(name)
            return resolved == "downTo" || resolved == "step"
        default:
            return false
        }
    }

    func parseReturnExpression() -> ExprID? {
        guard let returnToken = consume() else {
            return nil
        }

        var label: InternedString?
        var end = returnToken.range.end
        if let atToken = current(), atToken.kind == .symbol(.at),
           let labelToken = peek(1),
           let labelName = labelNameFromToken(labelToken)
        {
            _ = consume()
            _ = consume()
            label = labelName
            end = labelToken.range.end
        }

        let value = matches(.keyword(.else)) ? nil : parseExpression(minPrecedence: 0)
        if let value, let valueEnd = astArena.exprRange(value)?.end {
            end = valueEnd
        }
        let range = SourceRange(start: returnToken.range.start, end: end)
        return astArena.appendExpr(.returnExpr(value: value, label: label, range: range))
    }

    func parseThrowExpression() -> ExprID? {
        guard let throwToken = consume() else {
            return nil
        }
        guard let value = parseExpression(minPrecedence: 0) else {
            diagnostics?.error("KSWIFTK-PARSE-0001", "Expected expression.", range: throwToken.range)
            return nil
        }
        let end = astArena.exprRange(value)?.end ?? throwToken.range.end
        let range = SourceRange(start: throwToken.range.start, end: end)
        return astArena.appendExpr(.throwExpr(value: value, range: range))
    }

    func parseForExpression(label: InternedString? = nil, start: SourceLocation? = nil) -> ExprID? {
        guard let forToken = consume() else {
            return nil
        }
        guard consumeIf(.symbol(.lParen)) != nil else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected parenthesized loop header after 'for'.",
                range: current()?.range ?? forToken.range
            )
            return nil
        }

        if matches(.symbol(.lParen)) || matches(.symbol(.lBracket)) {
            let savedIndex = index
            let syntax: ForDestructuringSyntax = matches(.symbol(.lBracket)) ? .squareBrackets : .parentheses
            let closingKind: TokenKind = syntax == .squareBrackets
                ? .symbol(.rBracket)
                : .symbol(.rParen)
            _ = consume()

            var destructuringNames: [InternedString?] = []
            var destructuringProperties: [InternedString?] = []
            var destructuringMutableFlags: [Bool] = []
            var entryTypeRefs: [Int: TypeRefID] = [:]
            var declaringEntryCount = 0
            var foundClosingDelimiter = false
            while let token = current() {
                if token.kind == closingKind {
                    _ = consume()
                    foundClosingDelimiter = true
                    break
                }
                if token.kind == .symbol(.comma) {
                    _ = consume()
                    continue
                }
                // Kotlin 2.4 full-form name-based destructuring prefixes each
                // entry with `val` (`for ((val value) in it)`). `val` is not a
                // label name, so `tokenText` below would silently skip it and
                // flatten the entry to a bare positional name. Record the
                // marker so Sema can tell the full form (name-based) from the
                // bare short form (positional). `var` stays unmarked: kotlinc
                // rejects it in for-headers outright, and swallowing it keeps
                // the historical positional behavior of `for ((var i, ...)`
                // instead of regressing it into a name-lookup error.
                var entryDeclared = false
                if token.kind == .keyword(.val) {
                    entryDeclared = true
                    _ = consume()
                    guard let head = current(),
                          head.kind != closingKind,
                          head.kind != .symbol(.comma)
                    else {
                        continue
                    }
                }
                if let nameToken = current(), let name = tokenText(nameToken) {
                    // Only a bare `_` skips the entry; a backticked `` `_` `` is
                    // a real variable named `_` that the loop body can use.
                    if case .identifier = nameToken.kind, interner.resolve(name) == "_" {
                        destructuringNames.append(nil)
                    } else {
                        destructuringNames.append(name)
                    }
                    _ = consume()
                    var property: InternedString?
                    if consumeIf(.symbol(.assign)) != nil,
                       let propertyToken = current(),
                       let propertyName = tokenText(propertyToken)
                    {
                        if case .identifier = propertyToken.kind,
                           interner.resolve(propertyName) == "_"
                        {
                            property = nil
                        } else {
                            property = propertyName
                        }
                        _ = consume()
                    }
                    destructuringProperties.append(property)
                    destructuringMutableFlags.append(false)
                    if entryDeclared {
                        declaringEntryCount += 1
                    }
                    if let colon = consumeIf(.symbol(.colon)) {
                        if let typeRef = parseTypeReference(colon.range, allowFunctionType: true) {
                            entryTypeRefs[destructuringNames.count - 1] = typeRef
                        } else {
                            diagnostics?.error(
                                "KSWIFTK-PARSE-0020",
                                "Expected type after ':'.",
                                range: current()?.range ?? colon.range
                            )
                        }
                    }
                } else {
                    _ = consume()
                }
            }

            if foundClosingDelimiter, !destructuringNames.isEmpty {
                guard consumeIf(.keyword(.in)) != nil else {
                    index = savedIndex
                    return parseForExpressionFallback(forToken: forToken, label: label, start: start)
                }
                guard let iterable = parseExpression(minPrecedence: 0) else {
                    index = savedIndex
                    return parseForExpressionFallback(forToken: forToken, label: label, start: start)
                }
                diagnoseAssignmentOperatorAfterExpression()
                if consumeIf(.symbol(.rParen)) == nil {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0004",
                        "Expected ')' after 'for' loop header.",
                        range: current()?.range ?? forToken.range
                    )
                }
                guard let body = parseControlFlowBodyExpression() else {
                    index = savedIndex
                    return parseForExpressionFallback(forToken: forToken, label: label, start: start)
                }
                let end = astArena.exprRange(body)?.end ?? forToken.range.end
                let range = SourceRange(start: start ?? forToken.range.start, end: end)
                let exprID = astArena.appendExpr(.forDestructuringExpr(
                    names: destructuringNames,
                    iterable: iterable,
                    body: body,
                    syntax: syntax,
                    range: range
                ))
                if declaringEntryCount > 0, declaringEntryCount != destructuringNames.count {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0029",
                        "Expecting 'val' keyword in destructuring declaration.",
                        range: forToken.range
                    )
                }
                astArena.setDestructuringDeclLayout(
                    DestructuringDeclLayout(
                        syntax: syntax,
                        properties: destructuringProperties,
                        mutableFlags: declaringEntryCount > 0 ? destructuringMutableFlags : [],
                        entryTypeRefs: entryTypeRefs
                    ),
                    for: exprID
                )
                if let label {
                    astArena.setLoopLabel(label, for: exprID)
                }
                return exprID
            } else {
                index = savedIndex
            }
        }

        return parseForExpressionFallback(forToken: forToken, label: label, start: start)
    }

    private func forHeaderTokenWord(_ token: Token) -> UInt64 {
        switch token.kind {
        case .keyword(.in): return 1 << 0
        case .symbol(.lParen): return 1 << 1
        case .symbol(.rParen): return 1 << 2
        case .symbol(.lBracket): return 1 << 3
        case .symbol(.rBracket): return 1 << 4
        case .symbol(.lessThan): return 1 << 5
        case .symbol(.greaterThan): return 1 << 6
        case .symbol(.greaterOrEqual): return 1 << 7
        case .symbol(.comma): return 1 << 8
        default: return 0
        }
    }

    private func scanForHeaderBoundaryFromCurrent() -> ForHeaderBoundaryScan? {
        var words: [UInt64] = []
        var cursor = index
        while cursor < tokens.endIndex {
            words.append(forHeaderTokenWord(tokens[cursor]))
            cursor += 1
        }
        return LeanParser.forHeaderBoundary([UInt64(words.count)] + words)
    }

    private func consumeForHeaderTokens(count: Int) -> [Token] {
        var consumedTokens: [Token] = []
        for _ in 0..<max(0, count) {
            guard let token = current() else { break }
            consumedTokens.append(token)
            _ = consume()
        }
        return consumedTokens
    }

    private func legacyConsumeForHeaderTypeTokens() -> [Token] {
        var typeTokens: [Token] = []
        var typeDepth = 0
        while let typeToken = current() {
            if typeToken.kind == .keyword(.in) { break }
            if typeToken.kind == .symbol(.rParen), typeDepth == 0 { break }
            if typeToken.kind == .symbol(.comma), typeDepth == 0 { break }
            switch typeToken.kind {
            case .symbol(.lParen), .symbol(.lBracket), .symbol(.lessThan):
                typeDepth += 1
            case .symbol(.rParen), .symbol(.rBracket), .symbol(.greaterThan), .symbol(.greaterOrEqual):
                typeDepth -= 1
            default:
                break
            }
            typeTokens.append(typeToken)
            _ = consume()
        }
        return typeTokens
    }

    private func legacyConsumeForHeaderRemainder() {
        var groupDepth = 0
        while let token = current() {
            if token.kind == .keyword(.in) { break }
            if token.kind == .symbol(.rParen), groupDepth == 0 { break }
            switch token.kind {
            case .symbol(.lParen), .symbol(.lBracket), .symbol(.lessThan):
                groupDepth += 1
            case .symbol(.rParen), .symbol(.rBracket), .symbol(.greaterThan), .symbol(.greaterOrEqual):
                groupDepth -= 1
            case .symbol(.comma) where groupDepth == 0:
                diagnostics?.error(
                    "KSWIFTK-PARSE-0004",
                    "Unexpected ',' in 'for' loop header.",
                    range: token.range
                )
            default:
                break
            }
            _ = consume()
        }
    }

    private func parseForExpressionFallback(forToken: Token, label: InternedString? = nil, start: SourceLocation? = nil) -> ExprID? {
        var loopVariableAnnotations: [AnnotationNode] = []
        while let annotationToken = current(), annotationToken.kind == .symbol(.at) {
            let remaining = Array(tokens[index...])
            guard let parsed = AnnotationParsingSupport.parseAnnotation(
                from: remaining, start: 0, interner: interner, allowUseSiteTarget: false
            ), parsed.nextIndex > 0 else {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0001",
                    "Expected annotation name after '@'.",
                    range: annotationToken.range
                )
                break
            }
            if let range = parsed.invalidUseSiteTargetRange {
                diagnostics?.error(
                    "KSWIFTK-PARSE-ANNOTATION-TARGET",
                    "Use-site targets are not allowed on for-loop variable annotations.",
                    range: range
                )
            }
            loopVariableAnnotations.append(parsed.annotation)
            index += parsed.nextIndex
        }

        var loopVariable: InternedString?
        var loopVariableTypeRef: TypeRefID?
        if let token = current(),
           token.kind != .keyword(.in),
           let name = tokenText(token)
        {
            loopVariable = name
            _ = consume()
            if consumeIf(.symbol(.colon)) != nil {
                if let following = current(),
                   following.kind == .keyword(.in) || following.kind == .symbol(.rParen)
                {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0020",
                        "Expected type after ':'.",
                        range: following.range
                    )
                } else {
                    let typeTokens: [Token]
                    if let scan = scanForHeaderBoundaryFromCurrent() {
                        let firstComma = scan.commaOffsets.first ?? scan.stopOffset
                        typeTokens = consumeForHeaderTokens(count: min(scan.stopOffset, firstComma))
                    } else {
                        typeTokens = legacyConsumeForHeaderTypeTokens()
                    }
                    if !typeTokens.isEmpty,
                       let parsed = TypeRefParserCore.parseTypeRefPrefix(
                           typeTokens[...],
                           interner: interner,
                           astArena: astArena,
                           options: .declaration,
                           diagnostics: diagnostics,
                           recursionDepth: recursionDepth
                       )
                    {
                        loopVariableTypeRef = parsed.ref
                    }
                }
            }
        }

        if let scan = scanForHeaderBoundaryFromCurrent() {
            for commaOffset in scan.commaOffsets {
                let commaIndex = index + commaOffset
                guard commaIndex >= tokens.startIndex, commaIndex < tokens.endIndex else { continue }
                diagnostics?.error(
                    "KSWIFTK-PARSE-0004",
                    "Unexpected ',' in 'for' loop header.",
                    range: tokens[commaIndex].range
                )
            }
            _ = consumeForHeaderTokens(count: scan.stopOffset)
        } else {
            legacyConsumeForHeaderRemainder()
        }
        if consumeIf(.keyword(.in)) == nil {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected 'in' in 'for' loop header.",
                range: current()?.range ?? forToken.range
            )
            return nil
        }

        guard let iterable = parseExpression(minPrecedence: 0) else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0001",
                "Expected expression.",
                range: current()?.range ?? forToken.range
            )
            return nil
        }
        // The iterable is an expression: `for (i in x = 1..3)` must not
        // silently drop the assignment and iterate the bare `x`.
        diagnoseAssignmentOperatorAfterExpression()
        if consumeIf(.symbol(.rParen)) == nil {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected ')' after 'for' loop header.",
                range: current()?.range ?? forToken.range
            )
        }

        guard let body = parseControlFlowBodyExpression() else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected loop body after 'for' header.",
                range: current()?.range ?? forToken.range
            )
            return nil
        }
        recordStrayElseIfPresent()
        let end = astArena.exprRange(body)?.end ?? forToken.range.end
        let range = SourceRange(start: start ?? forToken.range.start, end: end)
        let exprID = astArena.appendExpr(.forExpr(loopVariable: loopVariable, iterable: iterable, body: body, label: label, range: range))
        if !loopVariableAnnotations.isEmpty {
            astArena.prependExpressionAnnotations(loopVariableAnnotations, for: exprID)
        }
        if let loopVariableTypeRef {
            astArena.setForVariableTypeRef(loopVariableTypeRef, for: exprID)
        }
        return exprID
    }

    func parseWhileExpression(label: InternedString? = nil, start: SourceLocation? = nil) -> ExprID? {
        guard let whileToken = consume() else {
            return nil
        }
        guard consumeIf(.symbol(.lParen)) != nil else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected parenthesized condition after 'while'.",
                range: current()?.range ?? whileToken.range
            )
            return nil
        }
        guard let condition = parseRequiredControlFlowCondition() else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0001",
                "Expected expression.",
                range: current()?.range ?? whileToken.range
            )
            return nil
        }
        diagnoseAssignmentOperatorAfterExpression()
        if consumeIf(.symbol(.rParen)) == nil {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected ')' after 'while' condition.",
                range: current()?.range ?? whileToken.range
            )
        }
        guard let body = parseControlFlowBodyExpression() else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected loop body after 'while' condition.",
                range: current()?.range ?? whileToken.range
            )
            return nil
        }
        recordStrayElseIfPresent()
        let end = astArena.exprRange(body)?.end ?? whileToken.range.end
        let range = SourceRange(start: start ?? whileToken.range.start, end: end)
        return astArena.appendExpr(.whileExpr(condition: condition, body: body, label: label, range: range))
    }

    func parseDoWhileExpression(label: InternedString? = nil, start: SourceLocation? = nil) -> ExprID? {
        guard let doToken = consume() else {
            return nil
        }
        let bodyStartIndex = index
        let bodyStartsWithBrace = matches(.symbol(.lBrace))

        // In `do while (condition);`, the condition keyword immediately
        // follows `do`; parsing it as a nested while expression would lose
        // the do-while loop and skip its condition entirely.
        var body: ExprID?
        if matches(.keyword(.while)) {
            let emptyRange = SourceRange(start: doToken.range.end, end: doToken.range.end)
            body = astArena.appendExpr(.blockExpr(statements: [], trailingExpr: nil, range: emptyRange))
        } else {
            body = parseControlFlowBodyExpression()
        }

        if !matches(.keyword(.while)),
           let whileIndex = findDoWhileConditionKeyword(startingAt: bodyStartIndex),
           bodyStartIndex < whileIndex
        {
            let bodyTokens = tokens[bodyStartIndex ..< whileIndex]
            if let reparsedBody = parseDoWhileBodyExpression(from: bodyTokens) {
                body = reparsedBody
                index = whileIndex
            }
        }

        // A braced body already has the correct block/lambda structure from
        // parseControlFlowBodyExpression. Reparsing it recursively duplicates
        // every nested do-while body and makes deeply nested input exponential.
        if !bodyStartsWithBrace, body != nil, bodyStartIndex < index {
            let consumedBodyTokens = tokens[bodyStartIndex ..< index]
            if let normalizedBody = parseDoWhileBodyExpression(from: consumedBodyTokens) {
                body = normalizedBody
            }
        }

        guard let body else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected 'do' block body.",
                range: current()?.range ?? doToken.range
            )
            return nil
        }
        guard matches(.keyword(.while)) else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected 'while' after 'do' block.",
                range: current()?.range ?? doToken.range
            )
            return nil
        }
        _ = consume()
        guard consumeIf(.symbol(.lParen)) != nil else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected parenthesized condition after 'while'.",
                range: current()?.range ?? doToken.range
            )
            return nil
        }
        guard let condition = parseRequiredControlFlowCondition() else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0001",
                "Expected expression.",
                range: current()?.range ?? doToken.range
            )
            return nil
        }
        diagnoseAssignmentOperatorAfterExpression()
        if consumeIf(.symbol(.rParen)) == nil {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected ')' after 'while' condition.",
                range: current()?.range ?? doToken.range
            )
        }
        recordStrayElseIfPresent()
        let end = astArena.exprRange(condition)?.end ?? astArena.exprRange(body)?.end ?? doToken.range.end
        let range = SourceRange(start: start ?? doToken.range.start, end: end)
        return astArena.appendExpr(.doWhileExpr(body: body, condition: condition, label: label, range: range))
    }

    private func parseDoWhileBodyExpression(from bodyTokens: ArraySlice<Token>) -> ExprID? {
        if let first = bodyTokens.first, first.kind == .symbol(.lBrace) {
            return BuildASTPhase.ExpressionParser(
                tokens: bodyTokens, interner: interner, astArena: astArena,
                diagnostics: diagnostics
            ).parseBlockExpression()
        }
        let sanitized = bodyTokens.filter { $0.kind != .symbol(.semicolon) }
        guard !sanitized.isEmpty else {
            return nil
        }
        if let localDecl = parseLocalDeclFromSlice(sanitized[...]) {
            return localDecl
        }
        if let localAssign = parseLocalAssignFromSlice(sanitized[...]) {
            return localAssign
        }
        return BuildASTPhase.ExpressionParser(
            tokens: sanitized[...], interner: interner, astArena: astArena,
            diagnostics: diagnostics
        ).parse()
    }

    private func leanFindDoWhileConditionKeyword(startingAt startIndex: Int) -> Int?? {
        guard tokens.count <= 4096, startIndex >= 0 else { return nil }
        let count = tokens.count
        var input: [UInt64] = [UInt64(count), UInt64(startIndex)]
        input.reserveCapacity(count + 2)
        for token in tokens {
            input.append(UInt64(doWhileScanClass(of: token.kind)))
        }
        guard let encoded = LeanParser.doWhileScan(input) else { return nil }
        if encoded == 0 { return .some(nil) }
        let index = Int(encoded) - 1
        guard index >= 0, index < count else { return nil }
        return .some(index)
    }

    private func doWhileScanClass(of kind: TokenKind) -> Int {
        switch kind {
        case .keyword(.while): return 1
        case .symbol(.lessThan): return 2
        case .symbol(.greaterThan): return 3
        case .symbol(.lParen): return 4
        case .symbol(.rParen): return 5
        case .symbol(.lBracket): return 6
        case .symbol(.rBracket): return 7
        case .symbol(.lBrace): return 8
        case .symbol(.rBrace): return 9
        case .templateExprStart: return 10
        case .templateExprEnd: return 11
        default: return 0
        }
    }

    private func findDoWhileConditionKeyword(startingAt startIndex: Int) -> Int? {
        if let leanResult = leanFindDoWhileConditionKeyword(startingAt: startIndex) {
            return leanResult
        }
        var scan = startIndex
        var depth = BuildASTPhase.BracketDepth()
        var sawBodyToken = false
        while scan < tokens.endIndex {
            let token = tokens[scan]
            if token.kind == .keyword(.while), depth.isAtTopLevel, depth.template == 0, sawBodyToken {
                return scan
            }
            depth.track(token.kind)
            sawBodyToken = true
            scan += 1
        }
        return nil
    }

    func parseIfExpression() -> ExprID? {
        guard let ifToken = consume() else {
            return nil
        }
        guard consumeIf(.symbol(.lParen)) != nil else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected parenthesized condition after 'if'.",
                range: current()?.range ?? ifToken.range
            )
            return nil
        }
        guard let condition = parseRequiredControlFlowCondition() else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0001",
                "Expected expression.",
                range: current()?.range ?? ifToken.range
            )
            return nil
        }
        diagnoseAssignmentOperatorAfterExpression()
        if consumeIf(.symbol(.rParen)) == nil {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected ')' after 'if' condition.",
                range: current()?.range ?? ifToken.range
            )
        }

        guard let thenExpr = parseControlFlowBodyExpression() else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected then branch after 'if' condition.",
                range: current()?.range ?? ifToken.range
            )
            return nil
        }

        var elseExpr: ExprID?
        if matches(.symbol(.semicolon)), peek(1)?.kind == .keyword(.else) {
            _ = consume()
        }
        if matches(.keyword(.else)) {
            strayElseToken = nil
            let elseToken = consume()!
            elseExpr = parseControlFlowBodyExpression()
            if elseExpr == nil {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0004",
                    "Expected branch after 'else'.",
                    range: current()?.range ?? elseToken.range
                )
            }
        }
        recordStrayElseIfPresent()

        let end = elseExpr
            .flatMap { astArena.exprRange($0)?.end }
            ?? astArena.exprRange(thenExpr)?.end
            ?? ifToken.range.end
        let range = SourceRange(start: ifToken.range.start, end: end)
        return astArena.appendExpr(.ifExpr(condition: condition, thenExpr: thenExpr, elseExpr: elseExpr, range: range))
    }

    private func classifyTryHandlerToken(_ kind: TokenKind?) -> UInt64 {
        guard let kind else { return 0 }
        switch kind {
        case .keyword(.catch): return 1
        case .keyword(.finally): return 2
        case .symbol(.at): return 3
        default: return 0
        }
    }

    /// Lean-decided handler acceptance: a `catch`/`finally` keyword starts a
    /// handler only when the following token is not `@`. Falls back to the
    /// inline condition when the Lean runtime is unavailable.
    private func tryHandlerAccepts() -> Bool {
        let cur = classifyTryHandlerToken(current()?.kind)
        let next = classifyTryHandlerToken(peek(1)?.kind)
        if let outcome = LeanParser.tryHandlerDecide(current: cur, next: next) {
            return outcome.accepts
        }
        return (cur == 1 || cur == 2) && next != 3
    }

    func parseTryExpression() -> ExprID? {
        guard let tryToken = consume() else {
            return nil
        }
        guard let bodyExpr = parseControlFlowBodyExpression() else {
            return nil
        }

        let nextIsHandler = tryHandlerAccepts()
        if !nextIsHandler {
            diagnostics?.error(
                "KSWIFTK-PARSE-0016",
                "Expected 'catch' or 'finally' after 'try' block.",
                range: tryToken.range
            )
        }

        var catchClauses: [CatchClause] = []
        while matches(.keyword(.catch)), tryHandlerAccepts() {
            let catchToken = consume()!
            let (paramName, paramType) = parseCatchParameter()
            if let catchExpr = parseControlFlowBodyExpression() {
                let clauseEnd = astArena.exprRange(catchExpr)?.end ?? catchToken.range.end
                let clauseRange = SourceRange(start: catchToken.range.start, end: clauseEnd)
                catchClauses.append(CatchClause(paramName: paramName, paramType: paramType, body: catchExpr, range: clauseRange))
            } else {
                break
            }
        }

        var finallyExpr: ExprID?
        if matches(.keyword(.finally)), tryHandlerAccepts() {
            _ = consume()
            finallyExpr = parseControlFlowBodyExpression()
        }

        let tailEnd = finallyExpr
            .flatMap { astArena.exprRange($0)?.end }
            ?? catchClauses.last.flatMap { astArena.exprRange($0.body)?.end }
            ?? astArena.exprRange(bodyExpr)?.end
            ?? tryToken.range.end
        let range = SourceRange(start: tryToken.range.start, end: tailEnd)
        return astArena.appendExpr(.tryExpr(body: bodyExpr, catchClauses: catchClauses, finallyExpr: finallyExpr, range: range))
    }

    private func classifyCatchParamToken(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lParen): return 1
        case .symbol(.rParen): return 2
        case .symbol(.at): return 3
        case .symbol(.colon): return 4
        case .identifier: return 5
        default: return 0
        }
    }

    func parseCatchParameter() -> (paramName: InternedString?, paramType: TypeRefID?) {
        if let lean = leanParseCatchParameter() {
            return lean
        }
        return parseCatchParameterFallback()
    }

    /// Lean-driven implementation: the annotation loop and type parse run for
    /// real (their results feed the oracle bits), while the boundary decisions
    /// — which diagnostics fire and how far the closing-paren skip consumes —
    /// come from the Lean scan.
    private func leanParseCatchParameter() -> (paramName: InternedString?, paramType: TypeRefID?)? {
        let scanCap = 4096
        let startIndex = index
        guard matches(.symbol(.lParen)) else {
            // Encode just the current token so the scan reproduces the
            // missing-paren decision (or confirms there is nothing to do).
            guard let outcome = runCatchParameterScan(startIndex: startIndex, annotationWidth: 0, typeWidth: 0) else {
                return nil
            }
            if outcome.hasOpenParen {
                // Unreachable when the Lean scan agrees with the host check.
                return nil
            }
            let fallback = index > tokens.startIndex ? tokens[index - 1].range : tokens.first?.range
            guard let range = current()?.range ?? fallback else {
                return (nil, nil)
            }
            if outcome.diagDeclare {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0028",
                    "Expected exception variable declaration after 'catch'.",
                    range: range
                )
            }
            return (nil, nil)
        }

        let lParenToken = consume()!
        var annotationWidth = 0
        while matches(.symbol(.at)) {
            let remaining = Array(tokens[index...])
            guard let parsed = AnnotationParsingSupport.parseAnnotation(
                from: remaining, start: 0, interner: interner, allowUseSiteTarget: false
            ), parsed.nextIndex > 0 else {
                break
            }
            index += parsed.nextIndex
            annotationWidth += parsed.nextIndex
        }

        var paramName: InternedString?
        var paramType: TypeRefID?
        var typeWidth = 0
        var nameConsumed = false
        var colonConsumed = false
        if case let .identifier(name) = current()?.kind {
            paramName = name
            _ = consume()
            nameConsumed = true
            if matches(.symbol(.colon)) {
                let colonToken = consume()!
                colonConsumed = true
                let typeStart = index
                paramType = parseTypeReference(colonToken.range)
                typeWidth = index - typeStart
                _ = colonToken
            }
        }

        guard let outcome = runCatchParameterScan(
            startIndex: startIndex, annotationWidth: annotationWidth, typeWidth: typeWidth,
            typeSuccess: paramType != nil
        ) else {
            return nil
        }
        // The scan's structural decisions must agree with what the host just
        // consumed; a disagreement means the encoding is off — fall back.
        guard outcome.namePresent == nameConsumed, outcome.colonPresent == colonConsumed else {
            return nil
        }

        if outcome.diagDeclare {
            diagnostics?.error(
                "KSWIFTK-PARSE-0028",
                "Expected exception variable declaration.",
                range: current()?.range ?? lParenToken.range
            )
        }
        if outcome.diagExpectColon {
            diagnostics?.error(
                "KSWIFTK-PARSE-0028",
                "Expected ':' and exception type after catch parameter name.",
                range: current()?.range ?? lParenToken.range
            )
        }
        if outcome.diagExpectType {
            let typeDiagRange = current()?.range ?? tokens[min(startIndex + 2, tokens.endIndex - 1)].range
            diagnostics?.error(
                "KSWIFTK-PARSE-0020",
                "Expected type after ':'.",
                range: typeDiagRange
            )
        }
        if outcome.diagExpectClose {
            diagnostics?.error(
                "KSWIFTK-PARSE-0028",
                "Expected ')' after catch parameter.",
                range: current()?.range ?? lParenToken.range
            )
        }
        index = startIndex + outcome.consumed
        return (paramName, paramType)
    }

    private func runCatchParameterScan(
        startIndex: Int, annotationWidth: Int, typeWidth: Int, typeSuccess: Bool = false
    ) -> CatchParameterOutcome? {
        let scanCap = 4096
        let remaining = tokens.endIndex - startIndex
        guard remaining >= 0, remaining <= scanCap else { return nil }
        var input: [UInt64] = [UInt64(remaining), UInt64(annotationWidth), UInt64(typeWidth), typeSuccess ? 1 : 0]
        input.reserveCapacity(3 + remaining)
        for i in startIndex ..< tokens.endIndex {
            input.append(classifyCatchParamToken(tokens[i].kind))
        }
        return LeanParser.catchParameterScan(input)
    }

    private func parseCatchParameterFallback() -> (paramName: InternedString?, paramType: TypeRefID?) {
        guard matches(.symbol(.lParen)) else {
            let fallback = index > tokens.startIndex ? tokens[index - 1].range : tokens.first?.range
            guard let range = current()?.range ?? fallback else {
                return (nil, nil)
            }
            diagnostics?.error(
                "KSWIFTK-PARSE-0028",
                "Expected exception variable declaration after 'catch'.",
                range: range
            )
            return (nil, nil)
        }
        let lParen = consume()!
        while matches(.symbol(.at)) {
            let remaining = Array(tokens[index...])
            guard let parsed = AnnotationParsingSupport.parseAnnotation(
                from: remaining, start: 0, interner: interner, allowUseSiteTarget: false
            ), parsed.nextIndex > 0 else {
                break
            }
            index += parsed.nextIndex
        }
        var paramName: InternedString?
        var paramType: TypeRefID?
        if case let .identifier(name) = current()?.kind {
            paramName = name
            _ = consume()
            if matches(.symbol(.colon)) {
                let colonToken = consume()!
                paramType = parseTypeReference(colonToken.range)
                if paramType == nil {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0020",
                        "Expected type after ':'.",
                        range: current()?.range ?? colonToken.range
                    )
                }
            } else {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0028",
                    "Expected ':' and exception type after catch parameter name.",
                    range: current()?.range ?? lParen.range
                )
            }
        } else {
            diagnostics?.error(
                "KSWIFTK-PARSE-0028",
                "Expected exception variable declaration.",
                range: current()?.range ?? lParen.range
            )
        }
        if !matches(.symbol(.rParen)) {
            diagnostics?.error(
                "KSWIFTK-PARSE-0028",
                "Expected ')' after catch parameter.",
                range: current()?.range ?? lParen.range
            )
        }
        var depth = 1
        while let token = current(), depth > 0 {
            _ = consume()
            switch token.kind {
            case .symbol(.lParen):
                depth += 1
            case .symbol(.rParen):
                depth -= 1
            default:
                continue
            }
        }
        return (paramName, paramType)
    }
}
