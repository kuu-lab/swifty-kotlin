extension KotlinParser {
    private func continuesNullableReference(_ token: Token, offset: Int = 0) -> Bool {
        guard token.kind == .symbol(.doubleColon) else { return false }
        let position = stream.index + offset
        return TypeRefParserCore.endsWithNullableReceiver(stream.tokens[..<position])
    }

    func parseBlock(isClassBody: Bool = false) -> NodeID {
        guard enterNesting() else {
            return recoverFromNestingLimit(inBlock: true, kind: .block)
        }
        defer { leaveNesting() }

        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        guard consumeIfSymbol(.lBrace, into: &children, range: &range) else {
            return arena.appendNode(kind: .block, range: range.value ?? invalidRange, children)
        }

        var atBlockStart = true
        var closed = false
        block: while let dispatch = LeanParser.blockDispatch(self, isClassBody: isClassBody, atBlockStart: atBlockStart) {
            switch dispatch {
            case .eof:
                break block
            case .close:
                _ = consumeToken(into: &children, range: &range)
                closed = true
                break block
            case .statement:
                children.append(.node(parseStatement(inBlock: true)))
            case .constructor:
                children.append(.node(parseConstructorDeclaration()))
            case .declaration:
                children.append(.node(parseDeclaration(isLocal: !isClassBody)))
            case .recover:
                guard let plan = LeanParser.blockRecovery(self) else { break block }
                consumeSkippedTokens(plan.skippedCount, into: &children, range: &range)
                if plan.forceAdvance {
                    _ = consumeToken(into: &children, range: &range)
                }
            }
            atBlockStart = false
        }

        if !closed {
            if let lastConsumedToken {
                range.append(lastConsumedToken.range)
            }
            reportUnclosedBlock(lastRange: range.value)
        }
        return arena.appendNode(kind: .block, range: range.value ?? invalidRange, children)
    }

    func reportUnclosedBlock(lastRange: SourceRange?) {
        diagnostics.error(
            "KSWIFTK-PARSE-0026",
            "Expected '}' to close block.",
            range: lastRange.map { SourceRange(start: $0.end, end: $0.end) } ?? invalidRange
        )
    }

    func parseStatement(inBlock: Bool) -> NodeID {
        guard enterNesting() else {
            return recoverFromNestingLimit(inBlock: inBlock)
        }
        defer { leaveNesting() }

        if LeanParser.isLoopStart(self, kind: stream.peek().kind) {
            return parseLoopStatement(inBlock: inBlock)
        }

        switch stream.peek().kind {
        case .keyword(.if):
            return parseIfStatement(inBlock: inBlock)
        case .keyword(.when):
            return parseWhenStatement(inBlock: inBlock)
        case .keyword(.try):
            return parseTryStatement(inBlock: inBlock)
        default:
            break
        }

        let leadingKind = classifyStatementLeadingToken(stream.peek())
        let isInitializerBlock = inBlock
            && stream.peek().kind == .softKeyword(.`init`)
            && stream.peek(1).kind == .symbol(.lBrace)

        let startCount = stream.index
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        var depth = BracketDepth()
        // Whether this statement's own flat tokens (not a nested block's) have
        // included an `if` or `try` keyword. A newline-leading `else` /
        // `catch` / `finally` only continues *this* statement when one did —
        // otherwise it is indistinguishable from the start of an unrelated
        // construct that merely follows on the next line (most notably a
        // subject-less `when`'s next branch: `x > 0 -> 1` has no `if`/`try`,
        // so its own trailing `else ->` must end this statement, not extend
        // it, matching `return if (a) b\nelse c`, which does have one).
        var sawIfOrTryKeyword = false

        while !stream.atEOF() {
            let token = stream.peek()
            if inBlock,
               !children.isEmpty,
               depth.paren == 0,
               depth.bracket == 0,
               depth.template == 0,
               hasLeadingNewline(token), !continuesNullableReference(token),
               LeanParser.shouldSplitStatementOnNewline(token, diagnostics: diagnostics)
            {
                let checksContinuation = switch token.kind {
                case .symbol:
                    true
                case .keyword(.catch), .keyword(.finally):
                    !isLabelStart && Self.endsWithOpenTryBlock(flattenedTokens(children))
                default:
                    sawIfOrTryKeyword && !isLabelStart
                }
                if !(checksContinuation && LeanParser.continuesExpressionBeforeNewline(token, diagnostics: diagnostics)),
                   !endsWithPendingInfixOperator(children),
                   !endsWithControlFlowCondition(children),
                   !(consumedTokensEndWithContextClause(children) && isAnonymousFunctionExpressionStart())
                {
                    break
                }
            }
            // An `if`/`try` inside a `${ ... }` template arms `else`-like
            // continuations only for the template's own expression, never
            // for the statement that follows the closing `}`.
            if depth.template == 0 {
                if case .keyword(.if) = token.kind {
                    sawIfOrTryKeyword = true
                } else if case .keyword(.try) = token.kind {
                    sawIfOrTryKeyword = true
                }
            }
            let closesTopLevelExpressionBrace: Bool = if case .symbol(.rBrace) = token.kind {
                !inBlock && depth.brace > 0
            } else {
                false
            }
            if depth.template == 0,
               shouldStopStatementBefore(token, inBlock: inBlock), !closesTopLevelExpressionBrace {
                break
            }
            if token.kind == .keyword(.do) {
                Self.validateEmptyDoWhile(bodyStart: stream.peek(1), afterCondition: nil, diagnostics: diagnostics)
            }
            if case .symbol(.lBrace) = token.kind, inBlock {
                let blockID = LeanParser.consumedTokensEndWithWhenSubject(self, children: children)
                    ? parseWhenBody(inBlock: inBlock)
                    : parseBlock()
                children.append(.node(blockID))
                range.append(arena.node(blockID).range)
                if isInitializerBlock {
                    if case .symbol(.semicolon) = stream.peek().kind {
                        _ = consumeToken(into: &children, range: &range)
                    }
                    break
                }
                continue
            }

            _ = consumeToken(into: &children, range: &range)
            depth.track(token.kind)
            if case .symbol(.semicolon) = token.kind {
                break
            }
            if !inBlock, depth.template == 0, hasLeadingNewline(stream.peek()) {
                break
            }
        }

        if stream.index == startCount, !shouldStopStatementBefore(stream.peek(), inBlock: inBlock) {
            _ = consumeToken(into: &children, range: &range)
        }

        let nodeKind = resolveStatementKind(leadingKind, children: children)

        return arena.appendNode(
            kind: nodeKind,
            range: range.value ?? invalidRange, children
        )
    }

    func parseIfStatement(inBlock: Bool) -> NodeID {
        guard enterNesting() else {
            return recoverFromNestingLimit(inBlock: inBlock)
        }
        defer { leaveNesting() }

        var children: [SyntaxChild] = []
        var range = RangeAccumulator()

        _ = consumeToken(into: &children, range: &range)

        if case .symbol(.lParen) = stream.peek().kind {
            let conditionGroup = parseBalancedGroup(opening: .lParen, closing: .rParen)
            children.append(.node(conditionGroup))
            range.append(arena.node(conditionGroup).range)
        } else {
            diagnostics.error(
                "KSWIFTK-PARSE-0004",
                "Expected parenthesized condition after 'if'.",
                range: stream.peek().rangeIfAvailable
            )
        }

        let thenBranchStart = stream.index
        appendBranchBody(inBlock: inBlock, into: &children, range: &range, stopBeforeElse: true)
        if stream.index == thenBranchStart {
            diagnostics.error(
                "KSWIFTK-PARSE-0004",
                "Expected then branch after 'if' condition.",
                range: stream.peek().rangeIfAvailable
            )
        }

        if case .keyword(.else) = stream.peek().kind {
            _ = consumeToken(into: &children, range: &range)
            let elseBranchStart = stream.index
            appendBranchBody(inBlock: inBlock, into: &children, range: &range, stopBeforeElse: false)
            if stream.index == elseBranchStart {
                diagnostics.error(
                    "KSWIFTK-PARSE-0004",
                    "Expected branch after 'else'.",
                    range: stream.peek().rangeIfAvailable
                )
            }
        }

        return arena.appendNode(kind: .ifExpr, range: range.value ?? invalidRange, children)
    }

    func parseWhenStatement(inBlock: Bool) -> NodeID {
        guard enterNesting() else {
            return recoverFromNestingLimit(inBlock: inBlock)
        }
        defer { leaveNesting() }

        var children: [SyntaxChild] = []
        var range = RangeAccumulator()

        _ = consumeToken(into: &children, range: &range)

        let hasSubject = stream.peek().kind == .symbol(.lParen)
        var subjectCompleted = true
        if hasSubject {
            let (subjectGroup, completed) = parseBalancedGroupWithCompletion(
                opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true
            )
            children.append(.node(subjectGroup))
            range.append(arena.node(subjectGroup).range)
            subjectCompleted = completed
        }

        if case .symbol(.lBrace) = stream.peek().kind {
            let body = parseWhenBody(inBlock: inBlock)
            children.append(.node(body))
            range.append(arena.node(body).range)
        } else if subjectCompleted {
            let next = stream.peek()
            if next.kind == .eof || (inBlock && next.kind == .symbol(.rBrace)) {
                diagnostics.error(
                    "KSWIFTK-PARSE-0004",
                    "Expected '{' to start 'when' body.",
                    range: next.rangeIfAvailable
                )
            }
        }

        return arena.appendNode(kind: .whenExpr, range: range.value ?? invalidRange, children)
    }

    func parseTryStatement(inBlock: Bool) -> NodeID {
        guard enterNesting() else {
            return recoverFromNestingLimit(inBlock: inBlock)
        }
        defer { leaveNesting() }

        var children: [SyntaxChild] = []
        var range = RangeAccumulator()

        let tryToken = consumeToken(into: &children, range: &range)

        appendTryBody(inBlock: inBlock, into: &children, range: &range)

        let nextIsHandler = !isLabelStart
            && (stream.peek().kind == .keyword(.catch) || stream.peek().kind == .keyword(.finally))
        if !nextIsHandler {
            diagnostics.error(
                "KSWIFTK-PARSE-0016",
                "Expected 'catch' or 'finally' after 'try' block.",
                range: tryToken.range
            )
        }

        while case .keyword(.catch) = stream.peek().kind, !isLabelStart {
            _ = consumeToken(into: &children, range: &range)
            if case .symbol(.lParen) = stream.peek().kind {
                let paramGroup = parseBalancedGroup(opening: .lParen, closing: .rParen)
                children.append(.node(paramGroup))
                range.append(arena.node(paramGroup).range)
            }
            appendTryBody(inBlock: inBlock, into: &children, range: &range)
        }

        if case .keyword(.finally) = stream.peek().kind, !isLabelStart {
            _ = consumeToken(into: &children, range: &range)
            appendTryBody(inBlock: inBlock, into: &children, range: &range)
        }

        return arena.appendNode(kind: .tryExpr, range: range.value ?? invalidRange, children)
    }

    func appendBranchBody(
        inBlock: Bool,
        into children: inout [SyntaxChild],
        range: inout RangeAccumulator,
        stopBeforeElse: Bool
    ) {
        appendControlFlowBody(
            inBlock: inBlock,
            into: &children,
            range: &range,
            stopBeforeElse: stopBeforeElse,
            stopBeforeCatchFinally: false,
            stopBeforeTopLevelComma: false
        )
    }

    func appendTryBody(
        inBlock: Bool,
        into children: inout [SyntaxChild],
        range: inout RangeAccumulator
    ) {
        let bodyStart = stream.peek()
        if bodyStart.kind != .symbol(.lBrace) {
            diagnostics.error(
                "KSWIFTK-PARSE-0004",
                "Expected a block body for 'try', 'catch', or 'finally'.",
                range: bodyStart.rangeIfAvailable
            )
        }
        appendControlFlowBody(
            inBlock: inBlock,
            into: &children,
            range: &range,
            stopBeforeElse: false,
            stopBeforeCatchFinally: true,
            stopBeforeTopLevelComma: false
        )
    }

    private func appendControlFlowBody(
        inBlock: Bool,
        into children: inout [SyntaxChild],
        range: inout RangeAccumulator,
        stopBeforeElse: Bool,
        stopBeforeCatchFinally: Bool,
        stopBeforeTopLevelComma: Bool
    ) {
        let node: NodeID
        switch LeanParser.controlFlowBodyDispatch(stream.peek(), diagnostics: diagnostics) {
        case .block:
            node = parseBlock()
        case .ifStatement:
            node = parseIfStatement(inBlock: inBlock)
        case .whenStatement:
            node = parseWhenStatement(inBlock: inBlock)
        case .tryStatement:
            node = parseTryStatement(inBlock: inBlock)
        case .loop:
            node = parseLoopStatement(inBlock: inBlock)
        case .inlineBody:
            consumeInlineBody(
                inBlock: inBlock,
                into: &children,
                range: &range,
                stopBeforeElse: stopBeforeElse,
                stopBeforeCatchFinally: stopBeforeCatchFinally,
                stopBeforeTopLevelComma: stopBeforeTopLevelComma
            )
            return
        }
        children.append(.node(node))
        range.append(arena.node(node).range)
    }

    private func inlineBodyScanClassBits(of kind: TokenKind) -> Int {
        switch kind {
        case .symbol(.lParen): return 1
        case .symbol(.rParen): return 2
        case .symbol(.lBracket): return 3
        case .symbol(.rBracket): return 4
        case .symbol(.lBrace): return 5
        case .symbol(.rBrace): return 6
        case .templateExprStart: return 7
        case .templateExprEnd: return 8
        default: return 0
        }
    }

    /// Precomputes the scan window and asks Lean how many tokens the inline
    /// body consumes. Returns `nil` when the scan is unavailable or when the
    /// consumed region contains features that make the precomputed oracle
    /// bits inexact — top-level `{` blocks (their tokens are not flat
    /// children), `context`/`when` keywords (suffix-oracle triggers) — in
    /// which case the caller falls back to the original loop, so behavior is
    /// unchanged either way.
    private func leanInlineBodyScanCount(
        inBlock: Bool,
        stopBeforeElse: Bool,
        stopBeforeCatchFinally: Bool,
        stopBeforeTopLevelComma: Bool
    ) -> Int? {
        let cap = 4096
        var flags: UInt64 = 0
        if inBlock { flags |= 1 }
        if stopBeforeElse { flags |= 2 }
        if stopBeforeCatchFinally { flags |= 4 }
        if stopBeforeTopLevelComma { flags |= 8 }
        var words: [UInt64] = []
        var flatTokens: [Token] = []
        var count = 0
        var window = 16
        var depth = BracketDepth()
        var stoppedAtUnsupportedToken = false
        var typeArgumentsEnd = 0

        func scanPrefix() -> Int? {
            guard let consumed = LeanParser.inlineBodyScan(words: words, flags: flags), consumed <= UInt64(count) else { return nil }
            return Int(consumed)
        }

        while count < cap {
            let token = stream.peek(count)
            if token.kind == .eof { break }
            // A full CST scan is needed if one of these tokens is consumed.
            // An earlier boundary wholly inside the prefix is still exact.
            if (inBlock && depth.isTopLevel && token.kind == .symbol(.lBrace))
                || token.kind == .keyword(.when) || token.kind == .softKeyword(.context)
            {
                stoppedAtUnsupportedToken = true
                break
            }

            var word = inlineBodyScanClassBits(of: token.kind)
            switch token.kind {
            case .keyword(.else): word |= 16
            case .keyword(.catch), .keyword(.finally): word |= 32
            default: break
            }
            if stopBeforeTopLevelComma {
                typeArgumentsEnd = max(typeArgumentsEnd, endOfTypeArguments(afterNameAt: stream.index + count))
            }
            if token.kind == .symbol(.comma), stream.index + count >= typeArgumentsEnd { word |= 64 }
            if token.kind == .symbol(.semicolon) { word |= 128 }
            let leadingNewline = hasLeadingNewline(token)
            if leadingNewline { word |= 512 }

            // Lean only reads these boundary facts outside delimiter/template
            // groups. The local depth mirrors ibsCls/IBSState.track; it does not
            // make any statement-boundary decisions.
            if depth.isTopLevel && depth.template == 0 {
                if LeanParser.shouldStopStatementBefore(
                    token, inBlock: inBlock, hasLeadingNewline: leadingNewline, diagnostics: diagnostics
                ), !token.kind.isLabelName || !LeanParser.isLabelStart(self, atOffset: count) {
                    word |= 256
                }
                if leadingNewline && count > 0 {
                    if continuesNullableReference(token, offset: count) {
                        if !inBlock { word |= 2048 }
                    } else if inBlock {
                        if LeanParser.shouldSplitStatementOnNewline(token, diagnostics: diagnostics) {
                            word |= 1024
                        }
                    } else if case .symbol = token.kind,
                              LeanParser.continuesExpressionBeforeNewline(token, diagnostics: diagnostics)
                    {
                        word |= 2048
                    } else if Self.endsWithPendingInfixOperator(flatTokens, diagnostics: diagnostics) {
                        word |= 16384
                    }
                }
            }
            // The context-clause bit is unset on this fast path; anonymous
            // function-start is therefore never consulted by the Lean scan.
            flatTokens.append(token)
            depth.track(token.kind)
            words.append(UInt64(word))
            count += 1

            // A strict stop is independent of any token beyond this window.
            // Consuming the whole prefix is inconclusive: the last token
            // may have stopped only because the supplied input ended.
            if count == window {
                guard let consumed = scanPrefix() else { return nil }
                if consumed < count { return consumed }
                window *= 2
            }
        }
        guard count < cap, let consumed = scanPrefix() else { return nil }
        return stoppedAtUnsupportedToken && consumed == count ? nil : consumed
    }

    private func endOfTypeArguments(afterNameAt index: Int) -> Int {
        guard index + 1 < stream.tokens.count, stream.tokens[index + 1].kind == .symbol(.lessThan) else {
            return 0
        }
        switch stream.tokens[index].kind {
        case .identifier, .backtickedIdentifier, .softKeyword: break
        default: return 0
        }
        var options = TypeRefParserCore.Options.expressionInline
        options.allowFunctionType = true
        guard let type = TypeRefParserCore.parseTypeRefPrefix(
            stream.tokens[index...], interner: interner, astArena: ASTArena(), options: options
        ), type.consumed > 1 else {
            return 0
        }
        return index + type.consumed
    }

    func consumeInlineBody(
        inBlock: Bool,
        into children: inout [SyntaxChild],
        range: inout RangeAccumulator,
        stopBeforeElse: Bool,
        stopBeforeCatchFinally: Bool,
        stopBeforeTopLevelComma: Bool
    ) {
        if let leanConsumed = leanInlineBodyScanCount(
            inBlock: inBlock,
            stopBeforeElse: stopBeforeElse,
            stopBeforeCatchFinally: stopBeforeCatchFinally,
            stopBeforeTopLevelComma: stopBeforeTopLevelComma
        ) {
            var consumedCount = 0
            while consumedCount < leanConsumed, !stream.atEOF() {
                _ = consumeToken(into: &children, range: &range)
                consumedCount += 1
            }
            return
        }
        var depth = BracketDepth()
        let startChildCount = children.count
        var typeArgumentsEnd = 0
        while !stream.atEOF() {
            let token = stream.peek()
            let atTopLevel = depth.isTopLevel
            // `atBodyBoundary` is the top level *outside* any `${ ... }`
            // template: `else`/`catch`/`finally`/`,`/newline inside a template
            // belong to the template's own expression and never end this body.
            let atBodyBoundary = atTopLevel && depth.template == 0
            if atBodyBoundary, shouldStopStatementBefore(token, inBlock: inBlock) { break }
            if stopBeforeElse, atBodyBoundary,
               token.kind == .keyword(.else) { break }
            if stopBeforeTopLevelComma {
                typeArgumentsEnd = max(typeArgumentsEnd, endOfTypeArguments(afterNameAt: stream.index))
            }
            if stopBeforeTopLevelComma, atBodyBoundary, stream.index >= typeArgumentsEnd,
               token.kind == .symbol(.comma) { break }
            if stopBeforeCatchFinally, atBodyBoundary {
                if case .keyword(.catch) = token.kind { break }
                if case .keyword(.finally) = token.kind { break }
            }
            if inBlock,
               children.count > startChildCount,
               atBodyBoundary,
               hasLeadingNewline(token), !continuesNullableReference(token),
               LeanParser.shouldSplitStatementOnNewline(token, diagnostics: diagnostics),
               !(consumedTokensEndWithContextClause(children) && isAnonymousFunctionExpressionStart())
            {
                break
            }

            if case .symbol(.lBrace) = token.kind, inBlock, atTopLevel {
                let block = LeanParser.consumedTokensEndWithWhenSubject(self, children: children)
                    ? parseWhenBody(inBlock: inBlock)
                    : parseBlock()
                children.append(.node(block))
                range.append(arena.node(block).range)
                continue
            }

            _ = consumeToken(into: &children, range: &range)
            depth.track(token.kind)
            // Outside a block, braces are consumed flat, so a `;` inside a
            // lambda body (`0 -> run { a(); b }`) must not end the entry.
            if token.kind == .symbol(.semicolon), atBodyBoundary { return }
            if !inBlock, hasLeadingNewline(stream.peek()) {
                let stillGrouped = !depth.isTopLevel || depth.template > 0
                if stillGrouped {
                    continue
                }
                // Only symbol continuations here: a newline-leading `else` /
                // `catch` / `finally` belongs to the enclosing control-flow
                // statement, which consumes it itself.
                let next = stream.peek()
                if case .symbol = next.kind,
                   continuesNullableReference(next) || LeanParser.continuesExpressionBeforeNewline(next, diagnostics: diagnostics)
                {
                    continue
                }
                if endsWithPendingInfixOperator(children) {
                    continue
                }
                break
            }
        }
    }

    private func parseWhenBody(inBlock: Bool) -> NodeID {
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        guard consumeIfSymbol(.lBrace, into: &children, range: &range) else {
            return arena.appendNode(kind: .block, range: range.value ?? invalidRange, children)
        }

        var closed = false
        while !stream.atEOF() {
            let token = stream.peek()
            if case .symbol(.rBrace) = token.kind {
                _ = consumeToken(into: &children, range: &range)
                closed = true
                break
            }
            if token.kind == .symbol(.semicolon) || token.kind == .symbol(.comma) {
                _ = consumeToken(into: &children, range: &range)
                continue
            }

            let entry = parseWhenEntry(inBlock: inBlock)
            children.append(.node(entry))
            range.append(arena.node(entry).range)

            while stream.peek().kind == .symbol(.semicolon) || stream.peek().kind == .symbol(.comma) {
                _ = consumeToken(into: &children, range: &range)
            }
        }

        if !closed {
            reportUnclosedBlock(lastRange: lastConsumedToken?.range ?? range.value)
        }
        return arena.appendNode(kind: .block, range: range.value ?? invalidRange, children)
    }

    private func parseWhenEntry(inBlock: Bool) -> NodeID {
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()

        if stream.peek().kind == .keyword(.else) {
            _ = consumeToken(into: &children, range: &range)
            // Kotlin 2.1 when guards: `else if <guard> ->` is a fallible
            // catch-all branch, not the final else — parse the guard like a
            // branch condition so the `->` terminates the entry normally.
            if stream.peek().kind == .keyword(.if) {
                let guardCondition = parseWhenConditionList()
                children.append(.node(guardCondition))
                range.append(arena.node(guardCondition).range)
            }
        } else {
            let conditionList = parseWhenConditionList()
            children.append(.node(conditionList))
            range.append(arena.node(conditionList).range)
        }

        let hasArrow = stream.peek().kind == .symbol(.arrow)
        consumeIf(
            expected: .symbol(.arrow),
            into: &children,
            range: &range,
            code: "KSWIFTK-PARSE-0010"
        )

        let bodyStart = stream.peek()
        if hasArrow, bodyStart.kind == .symbol(.rBrace) || bodyStart.kind == .eof {
            diagnostics.error(
                "KSWIFTK-PARSE-0004",
                "Expected branch body after '->'.",
                range: bodyStart.rangeIfAvailable
            )
        }
        appendControlFlowBody(
            inBlock: inBlock,
            into: &children,
            range: &range,
            stopBeforeElse: false,
            stopBeforeCatchFinally: false,
            stopBeforeTopLevelComma: true
        )

        return arena.appendNode(kind: .whenEntry, range: range.value ?? invalidRange, children)
    }

    private func parseWhenConditionList() -> NodeID {
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()

        while !stream.atEOF() {
            let token = stream.peek()
            if token.kind == .symbol(.arrow) || token.kind == .symbol(.rBrace) {
                break
            }

            let condition = parseWhenCondition()
            children.append(.node(condition))
            range.append(arena.node(condition).range)

            if stream.peek().kind == .symbol(.comma) {
                _ = consumeToken(into: &children, range: &range)
                if stream.peek().kind == .symbol(.arrow) {
                    break
                }
                continue
            }
            break
        }

        return arena.appendNode(kind: .whenConditionList, range: range.value ?? zeroWidthRange(at: stream.peek()), children)
    }

    private func consumedTokensEndWithContextClause(_ children: [SyntaxChild]) -> Bool {
        LeanParser.consumedTokensEndWithContextClause(self, children: children)
    }

    private func parseWhenCondition() -> NodeID {
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        var depth = BracketDepth()

        while !stream.atEOF() {
            let token = stream.peek()
            if depth.paren == 0, depth.bracket == 0, depth.brace == 0, depth.template == 0 {
                if token.kind == .symbol(.comma) || token.kind == .symbol(.arrow) || token.kind == .symbol(.rBrace) {
                    break
                }
                // A leading-newline `if` continues the condition as a Kotlin
                // 2.1 branch guard (`is T\nif cond ->`), as does the guard
                // operand after `if` itself (`is T if\ncond ->`) or a pending
                // infix operator (`cond if a &&\nb ->`). A token that can only
                // continue the condition expression — `.`/`?.`/`!!`, `is`/`in`/
                // `as`, `!is`/`!in`, `?:`/`&&`/`||` — also keeps the entry
                // going (`x\n.isEmpty ->`, `a &&\nb ->`); only a token that
                // could start a fresh entry ends the condition here.
                if hasLeadingNewline(token), !children.isEmpty,
                   token.kind != .keyword(.if),
                   lastConsumedToken?.kind != .keyword(.if),
                   !endsWithPendingInfixOperator(children),
                   !LeanParser.whenConditionContinuesAfterLineBreak(self)
                {
                    break
                }
            }

            _ = consumeToken(into: &children, range: &range)
            depth.track(token.kind)
        }

        if children.isEmpty {
            insertMissingToken(
                expected: .identifier(.invalid),
                into: &children,
                range: &range,
                code: "KSWIFTK-PARSE-0011",
                message: "Expected when branch condition."
            )
        }

        return arena.appendNode(kind: .whenCondition, range: range.value ?? invalidRange, children)
    }

    func classifyStatementLeadingToken(_ token: Token) -> SyntaxKind {
        switch token.kind {
        case .keyword(.if):
            .ifExpr
        case .keyword(.when):
            .whenExpr
        case .keyword(.try):
            .tryExpr
        case .identifier, .backtickedIdentifier, .softKeyword:
            .callExpr
        default:
            .statement
        }
    }

    private func leanResolveStatementKind(_ candidate: SyntaxKind, children: [SyntaxChild]) -> SyntaxKind? {
        let leadClass: UInt64
        switch candidate {
        case .ifExpr: leadClass = 1
        case .whenExpr: leadClass = 2
        case .tryExpr: leadClass = 3
        case .callExpr: leadClass = 4
        default: leadClass = 0
        }
        var words: [UInt64] = []
        words.reserveCapacity(children.count)
        for child in children {
            var bits: UInt64 = 0
            if case let .node(childID) = child, arena.node(childID).kind == .block {
                bits |= 1
            }
            if case let .token(tokenID) = child,
               let token = arena.token(tokenID),
               token.kind == .symbol(.lParen)
            {
                bits |= 2
            }
            words.append(bits)
        }
        guard let encoded = LeanParser.statementKind(leadClass: leadClass, children: words) else { return nil }
        switch encoded {
        case 0: return .statement
        case 1: return .ifExpr
        case 2: return .whenExpr
        case 3: return .tryExpr
        case 4: return .callExpr
        default: return nil
        }
    }

    func resolveStatementKind(_ candidate: SyntaxKind, children: [SyntaxChild]) -> SyntaxKind {
        guard let kind = leanResolveStatementKind(candidate, children: children) else {
            reportUnavailableLeanParser()
            return .statement
        }
        return kind
    }

    static func validateEmptyDoWhile(bodyStart: Token, afterCondition: Token?, diagnostics: DiagnosticEngine?) {
        if bodyStart.kind == .symbol(.semicolon) {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Expected 'while' immediately after 'do' for an empty loop body.",
                range: bodyStart.range
            )
        } else if bodyStart.kind == .keyword(.while), let next = afterCondition,
                  next.kind == .keyword(.while), !next.leadingTrivia.contains(.newline)
        {
            diagnostics?.error(
                "KSWIFTK-PARSE-0004",
                "Separate the following 'while' statement with a semicolon or newline.",
                range: next.range
            )
        }
    }

    func parseLoopStatement(inBlock: Bool) -> NodeID {
        guard enterNesting() else {
            return recoverFromNestingLimit(inBlock: inBlock)
        }
        defer { leaveNesting() }

        _ = inBlock
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()

        let loopToken = consumeToken(into: &children, range: &range)

        switch loopToken.kind {
        case .keyword(.for), .keyword(.while):
            if case .symbol(.lParen) = stream.peek().kind {
                if case .keyword(.for) = loopToken.kind {
                    let modifier = stream.peek(1)
                    if modifier.kind == .keyword(.val) || modifier.kind == .keyword(.var) {
                        diagnostics.error(
                            "KSWIFTK-PARSE-0021",
                            "A for-loop variable cannot be declared with 'val' or 'var'.",
                            range: modifier.range
                        )
                    }
                }
                let (header, complete) = parseBalancedGroupWithCompletion(opening: .lParen, closing: .rParen)
                children.append(.node(header))
                range.append(arena.node(header).range)
                if complete, loopToken.kind == .keyword(.while) {
                    arena.loops.whileHeaderEnds.insert(arena.node(header).range.end)
                }
            }
            appendLoopBody(into: &children, range: &range)

        case .keyword(.do):
            // An unbraced nested control statement can own the first while
            // returned by the flat body scan. Leave that pair unresolved.
            let ownsCondition: Bool = switch stream.peek().kind {
            case .keyword(.do), .keyword(.if), .keyword(.for), .symbol(.at): false
            default: !(stream.peek().kind.isLabelName && stream.peek(1).kind == .symbol(.at))
            }
            let bodyStart = stream.peek()
            appendDoWhileBody(into: &children, range: &range)
            if case .keyword(.while) = stream.peek().kind {
                let keyword = consumeToken(into: &children, range: &range)
                if case .symbol(.lParen) = stream.peek().kind {
                    let (condition, complete) = parseBalancedGroupWithCompletion(opening: .lParen, closing: .rParen)
                    if complete, ownsCondition {
                        arena.loops.conditionByDo[loopToken.range.start] = keyword.range.start
                    }
                    children.append(.node(condition))
                    range.append(arena.node(condition).range)
                    Self.validateEmptyDoWhile(bodyStart: bodyStart, afterCondition: stream.peek(), diagnostics: diagnostics)
                }
            }

        default:
            break
        }

        return arena.appendNode(kind: .loopStmt, range: range.value ?? invalidRange, children)
    }

    func appendLoopBody(into children: inout [SyntaxChild], range: inout RangeAccumulator) {
        if case .symbol(.lBrace) = stream.peek().kind {
            let block = parseBlock()
            children.append(.node(block))
            range.append(arena.node(block).range)
            return
        }
        let before = stream.index
        let body = parseStatement(inBlock: true)
        children.append(.node(body))
        if stream.index == before, stream.atEOF() || stream.peek().kind == .symbol(.rBrace) {
            // The empty statement consumed nothing; keep the enclosing delimiter and loop header range.
            return
        }
        range.append(arena.node(body).range)
        if stream.index == before, !stream.atEOF() {
            _ = consumeToken(into: &children, range: &range)
        }
    }

    func appendDoWhileBody(into children: inout [SyntaxChild], range: inout RangeAccumulator) {
        if case .keyword(.while) = stream.peek().kind { return }
        if case .symbol(.lBrace) = stream.peek().kind {
            let block = parseBlock()
            children.append(.node(block))
            range.append(arena.node(block).range)
            return
        }

        var bodyChildren: [SyntaxChild] = []
        var bodyRange = RangeAccumulator()
        guard let consumed = leanDoBodyScanCount() else {
            reportUnavailableLeanParser()
            return
        }
        for _ in 0 ..< consumed {
            _ = consumeToken(into: &bodyChildren, range: &bodyRange)
        }

        if bodyChildren.isEmpty {
            let before = stream.index
            let body = parseStatement(inBlock: true)
            children.append(.node(body))
            if stream.index == before, stream.atEOF() || stream.peek().kind == .symbol(.rBrace) {
                return
            }
            range.append(arena.node(body).range)
            if stream.index == before, !stream.atEOF() {
                _ = consumeToken(into: &children, range: &range)
            }
            return
        }

        let bodyNode = arena.appendNode(
            kind: .statement,
            range: bodyRange.value ?? invalidRange,
            bodyChildren
        )
        children.append(.node(bodyNode))
        range.append(arena.node(bodyNode).range)
    }

    private func doBodyScanClassBits(of kind: TokenKind) -> Int {
        switch kind {
        case .keyword(.while): return 8
        case .symbol(.semicolon): return 16
        case .symbol(.lParen): return 1
        case .symbol(.rParen): return 2
        case .symbol(.lBracket): return 3
        case .symbol(.rBracket): return 4
        case .symbol(.lBrace): return 5
        case .symbol(.rBrace): return 6
        default: return 0
        }
    }

    private func leanDoBodyScanCount() -> Int? {
        var window = 64
        var words: [UInt64] = []
        var count = 0
        while true {
            let token = stream.peek(count)
            if token.kind == .eof { break }
            var word = doBodyScanClassBits(of: token.kind)
            let leadingNewline = hasLeadingNewline(token)
            guard let facts = LeanParser.doBodyTokenFacts(
                token, next: stream.peek(count + 1), hasLeadingNewline: leadingNewline
            ) else { return nil }
            if facts.stops { word |= 32 }
            if leadingNewline { word |= 64 }
            if facts.splits { word |= 128 }
            words.append(UInt64(word))
            count += 1
            if count == window {
                guard let consumed = LeanParser.doBodyScan(tokens: words), consumed <= UInt64(count) else { return nil }
                if consumed < UInt64(count) { return Int(consumed) }
                window *= 2
            }
        }
        guard let consumed = LeanParser.doBodyScan(tokens: words), consumed <= UInt64(count) else { return nil }
        return Int(consumed)
    }

    func isAnonymousFunctionExpressionStart(at offset: Int = 0) -> Bool {
        LeanParser.isAnonymousFunctionExpressionStart(self, at: offset)
    }

    enum DeclarationPrefixVerdict: Equatable {
        case declaration
        case notDeclaration
        case overBudget
    }

    func declarationPrefixVerdict(at offset: Int) -> DeclarationPrefixVerdict {
        LeanParser.declarationPrefixVerdict(self, at: offset)
    }

    func startsGenuineDeclaration(at offset: Int) -> Bool {
        declarationPrefixVerdict(at: offset) != .notDeclaration
    }

    static let declarationLookaheadWorkLimit = 4096

    func reportDeclarationLookaheadBudget(at offset: Int) {
        diagnostics.error(
            "KSWIFTK-PARSE-0007",
            "Declaration prefix exceeds the parser lookahead limit; recovering at this boundary.",
            range: stream.peek(offset).rangeIfAvailable
        )
    }

    func offsetPastTypeArguments(from offset: Int) -> Int {
        LeanParser.offsetPastTypeArguments(self, from: offset)
    }

    private func tailScanSetBit(_ bit: Int, when value: Bool, into bits: inout UInt64) {
        if value { bits |= UInt64(1) << UInt64(bit) }
    }

    private func tailScanTokenBits(_ token: Token) -> UInt64 {
        var bits: UInt64 = 0
        tailScanSetBit(0, when: token.kind == .symbol(.at), into: &bits)
        tailScanSetBit(1, when: token.kind == .symbol(.assign), into: &bits)
        tailScanSetBit(2, when: token.kind == .symbol(.colon), into: &bits)
        tailScanSetBit(3, when: token.kind == .softKeyword(.by), into: &bits)
        tailScanSetBit(4, when: token.kind == .keyword(.this), into: &bits)
        tailScanSetBit(5, when: token.kind == .keyword(.companion), into: &bits)
        tailScanSetBit(6, when: token.kind == .keyword(.object), into: &bits)
        tailScanSetBit(7, when: token.kind == .symbol(.lBrace), into: &bits)
        tailScanSetBit(8, when: token.kind == .symbol(.semicolon), into: &bits)
        tailScanSetBit(9, when: token.kind == .softKeyword(.where), into: &bits)
        tailScanSetBit(10, when: hasLeadingNewline(token), into: &bits)
        tailScanSetBit(11, when: token.kind == .symbol(.dot), into: &bits)
        tailScanSetBit(12, when: token.kind == .symbol(.questionDot), into: &bits)
        tailScanSetBit(13, when: token.kind == .keyword(.try), into: &bits)
        tailScanSetBit(14, when: token.kind == .eof, into: &bits)
        return bits
    }

    private func tailScanAction(_ input: TailScanInput) -> LeanBindings.PTSAction {
        if let decoded = LeanParser.tailScanDecision(input) {
            return decoded
        }
        reportUnavailableLeanParser()
        return .break
    }

    func parseTail(
        inBlock: Bool, into children: inout [SyntaxChild], range: inout RangeAccumulator,
        allowsDeclarationAssignment: Bool = false,
        allowsClassHeaderColon: Bool = false,
        allowsClassDelegation: Bool = false,
        allowsWhereClauseContinuation: Bool = false,
        allowsFunctionWhereClause: Bool = false,
        allowsPropertyDelegation: Bool = false,
        allowsDeclaredTypeColon: Bool = false,
        stopsAtFunctionDelegation: Bool = false,
        isClassBody: Bool = false
    ) {
        var progress = false
        var sawAssignment = false
        var sawSupertypeColon = false
        var sawByKeyword = false
        var sawTryKeyword = false
        var functionTypeNameAfterAnnotation = false
        var delegateBraceTracker = DelegateExpressionBraceTracker()
        var depth = BracketDepth()

        func packedState(
            atTopLevel: Bool,
            postConsumeStillGrouped: Bool = false,
            annotationComplete: Bool = false
        ) -> UInt64 {
            var state: UInt64 = 0
            tailScanSetBit(0, when: inBlock, into: &state)
            tailScanSetBit(1, when: allowsDeclarationAssignment, into: &state)
            tailScanSetBit(2, when: allowsClassHeaderColon, into: &state)
            tailScanSetBit(3, when: allowsClassDelegation, into: &state)
            tailScanSetBit(4, when: allowsWhereClauseContinuation, into: &state)
            tailScanSetBit(5, when: allowsFunctionWhereClause, into: &state)
            tailScanSetBit(6, when: allowsPropertyDelegation, into: &state)
            tailScanSetBit(7, when: allowsDeclaredTypeColon, into: &state)
            tailScanSetBit(8, when: stopsAtFunctionDelegation, into: &state)
            tailScanSetBit(9, when: sawAssignment, into: &state)
            tailScanSetBit(10, when: sawSupertypeColon, into: &state)
            tailScanSetBit(11, when: sawByKeyword, into: &state)
            tailScanSetBit(12, when: sawTryKeyword, into: &state)
            tailScanSetBit(13, when: functionTypeNameAfterAnnotation, into: &state)
            tailScanSetBit(14, when: !children.isEmpty, into: &state)
            tailScanSetBit(15, when: progress, into: &state)
            tailScanSetBit(16, when: atTopLevel, into: &state)
            tailScanSetBit(17, when: depth.angle == 0, into: &state)
            tailScanSetBit(18, when: lastConsumedToken?.kind == .symbol(.dot), into: &state)
            tailScanSetBit(19, when: lastConsumedToken?.kind == .symbol(.questionDot), into: &state)
            tailScanSetBit(20, when: lastConsumedToken?.kind == .keyword(.object), into: &state)
            tailScanSetBit(23, when: annotationComplete, into: &state)
            tailScanSetBit(24, when: postConsumeStillGrouped, into: &state)
            return state
        }

        tailLoop: while !stream.atEOF() {
            let token = stream.peek()
            let atTopLevel = depth.isTopLevel
                && depth.template == 0

            var annotationPrefixLength = 0
            var annotationComplete = false
            if token.kind == .symbol(.at), atTopLevel,
               case let .complete(end) = LeanParser.annotationPrefixEnd(self, from: 0)
            {
                annotationPrefixLength = end
                annotationComplete = true
            }
            let nextToken = stream.peek(1)
            let tokenBits = tailScanTokenBits(token)
            let nextTokenBits = tailScanTokenBits(nextToken)
            let state = packedState(atTopLevel: atTopLevel, annotationComplete: annotationComplete)
            let local = LeanParser.tailLocalScan(
                token, next: nextToken, previousKind: lastConsumedToken?.kind,
                tokenBits: tokenBits, nextTokenBits: nextTokenBits, stateBits: state
            )

            let action: LeanBindings.PTSAction
            if let localAction = local?.action {
                action = localAction
            } else {
                let canStartTypeName = local?.canStartTypeName ?? (
                    stopsAtFunctionDelegation
                        && LeanParser.canStartTypeName(self, after: lastConsumedToken?.kind)
                )
                var oracle: UInt64 = 0
                if allowsPropertyDelegation, atTopLevel, depth.angle == 0, !sawAssignment,
                   lastConsumedToken?.kind != .symbol(.dot),
                   lastConsumedToken?.kind != .symbol(.questionDot)
                {
                    tailScanSetBit(0, when: local?.backingField ?? LeanParser.isExplicitBackingFieldStart(self), into: &oracle)
                }
                if !inBlock, !children.isEmpty, atTopLevel, hasLeadingNewline(token),
                   token.kind == .keyword(.this)
                {
                    let continuesAfterPreviousToken = lastConsumedToken.map {
                        LeanParser.continuesExpressionAfterNewline(self, kind: $0.kind)
                    } ?? false
                    tailScanSetBit(1, when: continuesAfterPreviousToken, into: &oracle)
                    if !continuesAfterPreviousToken {
                        let pendingInfix = endsWithPendingInfixOperator(children)
                        tailScanSetBit(2, when: pendingInfix, into: &oracle)
                        if !pendingInfix {
                            tailScanSetBit(3, when: endsWithControlFlowCondition(children), into: &oracle)
                        }
                    }
                }
                if atTopLevel {
                    let stops = local?.stops ?? shouldStopStatementBefore(token, inBlock: inBlock)
                    tailScanSetBit(4, when: stops, into: &oracle)
                    if stops {
                        let objectExpression = LeanParser.isObjectExpressionStart(self)
                        tailScanSetBit(5, when: objectExpression, into: &oracle)
                        if !objectExpression {
                            tailScanSetBit(6, when: LeanParser.isGenuineDeclarationBoundary(self), into: &oracle)
                        }
                    }
                    if token.kind == .symbol(.at) {
                        tailScanSetBit(7, when: startsGenuineDeclaration(at: 0), into: &oracle)
                    }
                }
                if token.kind == .symbol(.lBrace), atTopLevel,
                   (allowsClassDelegation && sawSupertypeColon
                       || allowsPropertyDelegation && sawAssignment)
                {
                    tailScanSetBit(8, when: delegateBraceTracker.braceContinuesDelegateExpression(), into: &oracle)
                }

                var resolvedState = state
                tailScanSetBit(21, when: functionTypeNameAfterAnnotation || canStartTypeName, into: &resolvedState)
                tailScanSetBit(22, when: canStartTypeName, into: &resolvedState)
                let input = TailScanInput(
                    mode: 0,
                    tokenBits: tokenBits,
                    nextTokenBits: nextTokenBits,
                    stateBits: resolvedState,
                    oracleBits: oracle
                )
                action = tailScanAction(input)
            }

            if stopsAtFunctionDelegation, atTopLevel, !sawAssignment, action != .consumeFunctionAnnotation {
                functionTypeNameAfterAnnotation = false
            }
            if atTopLevel, token.kind == .symbol(.assign) { sawAssignment = true }
            if atTopLevel, token.kind == .symbol(.colon) { sawSupertypeColon = true }
            if atTopLevel, token.kind == .softKeyword(.by) { sawByKeyword = true }

            switch action {
            case .break:
                break tailLoop
            case .returnImmediately:
                return
            case .stopUnexpectedBy:
                diagnostics.error(
                    "KSWIFTK-PARSE-0006",
                    "Unexpected 'by' after function signature.",
                    range: token.range
                )
                break tailLoop
            case .consumeFunctionAnnotation, .consumeGenericAnnotation:
                if annotationPrefixLength > 0 {
                    for _ in 0..<annotationPrefixLength { _ = consumeToken(into: &children, range: &range) }
                    if action == .consumeFunctionAnnotation {
                        functionTypeNameAfterAnnotation = true
                    }
                    progress = true
                    continue tailLoop
                }
                break
            case .consumeDelegateBrace:
                let braceToken = consumeToken(into: &children, range: &range)
                delegateBraceTracker.note(braceToken.kind, atTopLevel: true)
                depth.track(token.kind)
                progress = true
                continue tailLoop
            case .parseInnerBlock:
                let blockID = LeanParser.consumedTokensEndWithWhenSubject(self, children: children)
                    ? parseWhenBody(inBlock: inBlock)
                    : parseBlock()
                children.append(.node(blockID))
                range.append(arena.node(blockID).range)
                progress = true
                continue tailLoop
            case .parseOuterBlock:
                let blockID = LeanParser.consumedTokensEndWithWhenSubject(self, children: children)
                    ? parseWhenBody(inBlock: inBlock)
                    : parseBlock(isClassBody: isClassBody)
                children.append(.node(blockID))
                range.append(arena.node(blockID).range)
                progress = true
                let nextKind = stream.peek().kind
                let handlerFollows = sawTryKeyword
                    && (nextKind == .keyword(.catch) || nextKind == .keyword(.finally))
                    && Self.endsWithOpenTryBlock(flattenedTokens(children))
                if LeanParser.continuesAfterBlock(self, sawTry: handlerFollows) {
                    continue tailLoop
                }
                break tailLoop
            case .consumeToken, .continue, .forceConsume, .none:
                break
            }

            if case .keyword(.try) = token.kind {
                sawTryKeyword = true
            }
            let consumedToken = consumeToken(into: &children, range: &range)
            progress = true
            delegateBraceTracker.note(consumedToken.kind, atTopLevel: atTopLevel)
            depth.track(token.kind)

            if let postAction = local?.postAction {
                if postAction == .break { break tailLoop }
                continue tailLoop
            }

            let stillGrouped = !depth.isTopLevel || depth.template > 0
            var postOracle: UInt64 = 0
            if !inBlock, hasLeadingNewline(stream.peek()), !stillGrouped {
                let afterConsumed = LeanParser.continuesExpressionAfterNewline(self, kind: consumedToken.kind)
                let consumedWhere = allowsFunctionWhereClause && !sawAssignment
                    && consumedToken.kind == .softKeyword(.where)
                tailScanSetBit(9, when: afterConsumed, into: &postOracle)
                if afterConsumed || consumedWhere {
                    let startsDeclaration = startsGenuineDeclaration(at: 0)
                    tailScanSetBit(7, when: startsDeclaration, into: &postOracle)
                    if startsDeclaration {
                        tailScanSetBit(5, when: LeanParser.isObjectExpressionStart(self), into: &postOracle)
                    }
                } else {
                    let beforeNext = LeanParser.continuesExpressionBeforeNewline(
                        stream.peek(), diagnostics: diagnostics
                    ) || continuesNullableReference(stream.peek())
                    tailScanSetBit(10, when: beforeNext, into: &postOracle)
                    var nextContinues = beforeNext
                        || (allowsDeclarationAssignment && !sawAssignment && stream.peek().kind == .symbol(.assign))
                        || (allowsPropertyDelegation && !sawAssignment && stream.peek().kind == .softKeyword(.by))
                        || (allowsFunctionWhereClause && !sawAssignment && stream.peek().kind == .softKeyword(.where))
                        || (allowsClassHeaderColon && stream.peek().kind == .symbol(.colon))
                        || (allowsDeclaredTypeColon && !sawAssignment
                            && (!sawByKeyword || lastConsumedToken?.kind == .keyword(.object))
                            && stream.peek().kind == .symbol(.colon))
                        || (allowsClassDelegation && sawSupertypeColon && stream.peek().kind == .softKeyword(.by))
                        || (allowsWhereClauseContinuation && stream.peek().kind == .softKeyword(.where))
                    if !nextContinues {
                        let pendingInfix = endsWithPendingInfixOperator(children)
                        tailScanSetBit(2, when: pendingInfix, into: &postOracle)
                        if pendingInfix {
                            nextContinues = true
                        } else {
                            let controlFlowCondition = endsWithControlFlowCondition(children)
                            tailScanSetBit(3, when: controlFlowCondition, into: &postOracle)
                            nextContinues = controlFlowCondition
                        }
                    }
                    if !nextContinues {
                        let contextClause = consumedTokensEndWithContextClause(children)
                        tailScanSetBit(11, when: contextClause, into: &postOracle)
                        if contextClause {
                            tailScanSetBit(12, when: isAnonymousFunctionExpressionStart(), into: &postOracle)
                        }
                    }
                }
            }
            let postState = packedState(
                atTopLevel: atTopLevel,
                postConsumeStillGrouped: stillGrouped
            )
            let postInput = TailScanInput(
                mode: 1,
                tokenBits: tailScanTokenBits(consumedToken),
                nextTokenBits: tailScanTokenBits(stream.peek()),
                stateBits: postState,
                oracleBits: postOracle
            )
            let postAction = tailScanAction(postInput)
            if postAction == .break {
                break tailLoop
            }
        }

        var finalOracle: UInt64 = 0
        let finalStops = shouldStopStatementBefore(stream.peek(), inBlock: inBlock)
        tailScanSetBit(4, when: finalStops, into: &finalOracle)
        let finalState = packedState(atTopLevel: false)
        let finalInput = TailScanInput(
            mode: 2,
            tokenBits: tailScanTokenBits(stream.peek()),
            nextTokenBits: tailScanTokenBits(stream.peek(1)),
            stateBits: finalState,
            oracleBits: finalOracle
        )
        if tailScanAction(finalInput) == .forceConsume {
            _ = consumeToken(into: &children, range: &range)
        }
    }
}
