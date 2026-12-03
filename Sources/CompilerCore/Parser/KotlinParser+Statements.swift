extension KotlinParser {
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
               hasLeadingNewline(token),
               LeanParser.shouldSplitStatementOnNewline(token, diagnostics: diagnostics)
            {
                let checksContinuation = if case .symbol = token.kind {
                    true
                } else {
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
            if case .symbol(.lBrace) = token.kind, inBlock {
                let blockID = LeanParser.consumedTokensEndWithWhenSubject(self, children: children)
                    ? parseWhenBody(inBlock: inBlock)
                    : parseBlock()
                children.append(.node(blockID))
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

        if case .symbol(.lParen) = stream.peek().kind {
            let subjectGroup = parseBalancedGroup(
                opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true
            )
            children.append(.node(subjectGroup))
            range.append(arena.node(subjectGroup).range)
        }

        if case .symbol(.lBrace) = stream.peek().kind {
            let body = parseWhenBody(inBlock: inBlock)
            children.append(.node(body))
            range.append(arena.node(body).range)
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
        var input: [UInt64] = [0, 0]
        var flatTokens: [Token] = []
        var count = 0
        while count < cap {
            let token = stream.peek(count)
            if token.kind == .eof { break }
            flatTokens.append(token)
            var word = inlineBodyScanClassBits(of: token.kind)
            switch token.kind {
            case .keyword(.else): word |= 16
            case .keyword(.catch), .keyword(.finally): word |= 32
            default: break
            }
            if token.kind == .symbol(.comma) { word |= 64 }
            if token.kind == .symbol(.semicolon) { word |= 128 }
            let labelStart = LeanParser.isLabelStart(self, atOffset: count)
            let stops = !labelStart && LeanParser.shouldStopStatementBefore(
                token,
                inBlock: inBlock,
                hasLeadingNewline: hasLeadingNewline(token),
                diagnostics: diagnostics
            )
            if stops { word |= 256 }
            if hasLeadingNewline(token) { word |= 512 }
            if LeanParser.shouldSplitStatementOnNewline(token, diagnostics: diagnostics) { word |= 1024 }
            if case .symbol = token.kind,
               LeanParser.continuesExpressionBeforeNewline(token, diagnostics: diagnostics)
            {
                word |= 2048
            }
            if LeanParser.isAnonymousFunctionExpressionStart(self, at: count) { word |= 4096 }
            input.append(UInt64(word))
            count += 1
        }
        if count >= cap { return nil }
        // Pending-infix oracle: exact without top-level blocks because the
        // flat stream prefix then equals the consumed children tokens.
        for index in 0 ..< count {
            if Self.endsWithPendingInfixOperator(flatTokens[0 ..< index], diagnostics: diagnostics) {
                input[2 + index] |= 16384
            }
        }
        var flags: UInt64 = 0
        if inBlock { flags |= 1 }
        if stopBeforeElse { flags |= 2 }
        if stopBeforeCatchFinally { flags |= 4 }
        if stopBeforeTopLevelComma { flags |= 8 }
        input[0] = UInt64(count)
        input[1] = flags
        guard let consumed = LeanParser.inlineBodyScan(input), consumed <= UInt64(count) else { return nil }
        // Conservative exactness check over the consumed region: fall back
        // when oracle bits could diverge from real-children evaluation.
        var checkDepth = BracketDepth()
        for index in 0 ..< Int(consumed) {
            let token = flatTokens[index]
            if inBlock, checkDepth.isTopLevel, token.kind == .symbol(.lBrace) { return nil }
            if token.kind == .keyword(.when) { return nil }
            if token.kind == .softKeyword(.context) { return nil }
            checkDepth.track(token.kind)
        }
        return Int(consumed)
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
            if stopBeforeTopLevelComma, atBodyBoundary,
               token.kind == .symbol(.comma) { break }
            if stopBeforeCatchFinally, atBodyBoundary {
                if case .keyword(.catch) = token.kind { break }
                if case .keyword(.finally) = token.kind { break }
            }
            if inBlock,
               children.count > startChildCount,
               atBodyBoundary,
               hasLeadingNewline(token),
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
                   LeanParser.continuesExpressionBeforeNewline(next, diagnostics: diagnostics)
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

        while !stream.atEOF() {
            let token = stream.peek()
            if case .symbol(.rBrace) = token.kind {
                _ = consumeToken(into: &children, range: &range)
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

        consumeIf(
            expected: .symbol(.arrow),
            into: &children,
            range: &range,
            code: "KSWIFTK-PARSE-0010"
        )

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

        return arena.appendNode(kind: .whenConditionList, range: range.value ?? invalidRange, children)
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
        case .identifier, .backtickedIdentifier:
            .callExpr
        case .softKeyword:
            .callExpr
        default:
            .statement
        }
    }

    private func leanResolveStatementKind(_ candidate: SyntaxKind, children: [SyntaxChild]) -> SyntaxKind? {
        guard children.count <= 4096 else { return nil }
        let leadClass: UInt64
        switch candidate {
        case .ifExpr: leadClass = 1
        case .whenExpr: leadClass = 2
        case .tryExpr: leadClass = 3
        case .callExpr: leadClass = 4
        default: leadClass = 0
        }
        var input: [UInt64] = [leadClass, UInt64(children.count)]
        input.reserveCapacity(children.count + 2)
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
            input.append(bits)
        }
        guard let encoded = LeanParser.statementKind(input) else { return nil }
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
        if let leanResult = leanResolveStatementKind(candidate, children: children) {
            return leanResult
        }
        switch candidate {
        case .ifExpr, .whenExpr, .tryExpr:
            return candidate
        case .callExpr:
            for child in children {
                if case let .node(childID) = child,
                   arena.node(childID).kind == .block
                {
                    return .callExpr
                }
                if case let .token(tokenID) = child,
                   let token = arena.token(tokenID),
                   token.kind == .symbol(.lParen)
                {
                    return .callExpr
                }
            }
            return .statement
        default:
            return .statement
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
                let header = parseBalancedGroup(opening: .lParen, closing: .rParen)
                children.append(.node(header))
                range.append(arena.node(header).range)
            }
            appendLoopBody(into: &children, range: &range)

        case .keyword(.do):
            appendDoWhileBody(into: &children, range: &range)
            if case .keyword(.while) = stream.peek().kind {
                _ = consumeToken(into: &children, range: &range)
                if case .symbol(.lParen) = stream.peek().kind {
                    let condition = parseBalancedGroup(opening: .lParen, closing: .rParen)
                    children.append(.node(condition))
                    range.append(arena.node(condition).range)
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
        range.append(arena.node(body).range)
        if stream.index == before, !stream.atEOF() {
            _ = consumeToken(into: &children, range: &range)
        }
    }

    func appendDoWhileBody(into children: inout [SyntaxChild], range: inout RangeAccumulator) {
        if case .symbol(.lBrace) = stream.peek().kind {
            let block = parseBlock()
            children.append(.node(block))
            range.append(arena.node(block).range)
            return
        }

        var bodyChildren: [SyntaxChild] = []
        var bodyRange = RangeAccumulator()
        var depth = BracketDepth()

        if let consumed = leanDoBodyScanCount() {
            for _ in 0 ..< consumed where !stream.atEOF() {
                _ = consumeToken(into: &bodyChildren, range: &bodyRange)
            }
        } else {
            while !stream.atEOF() {
            let token = stream.peek()
            let atTopLevel = depth.isTopLevel
            if atTopLevel, !bodyChildren.isEmpty,
               token.kind == .keyword(.while)
            {
                break
            }
            if shouldStopStatementBefore(token, inBlock: true) {
                break
            }
            if atTopLevel,
               !bodyChildren.isEmpty,
               hasLeadingNewline(token),
               LeanParser.shouldSplitStatementOnNewline(token, diagnostics: diagnostics)
            {
                break
            }

            _ = consumeToken(into: &bodyChildren, range: &bodyRange)
            depth.track(token.kind)

            if token.kind == .symbol(.semicolon), atTopLevel {
                break
            }
            }
        }

        if bodyChildren.isEmpty {
            let before = stream.index
            let body = parseStatement(inBlock: true)
            children.append(.node(body))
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

    /// Precomputes the oracle bits for the brace-less do-body window and
    /// asks Lean how many tokens the body consumes. Returns `nil` when the
    /// scan is unavailable or the window exceeds the cap, in which case the
    /// caller falls back to the inline loop.
    private func leanDoBodyScanCount() -> Int? {
        let cap = 4096
        var input: [UInt64] = [0]
        var count = 0
        while count < cap {
            let token = stream.peek(count)
            if token.kind == .eof { break }
            var word = doBodyScanClassBits(of: token.kind)
            let labelStart = LeanParser.isLabelStart(self, atOffset: count)
            let stops = !labelStart && LeanParser.shouldStopStatementBefore(
                token,
                inBlock: true,
                hasLeadingNewline: hasLeadingNewline(token),
                diagnostics: diagnostics
            )
            if stops { word |= 32 }
            if hasLeadingNewline(token) { word |= 64 }
            if LeanParser.shouldSplitStatementOnNewline(token, diagnostics: diagnostics) { word |= 128 }
            input.append(UInt64(word))
            count += 1
        }
        if count >= cap { return nil }
        input[0] = UInt64(count)
        guard let consumed = LeanParser.doBodyScan(input), consumed <= UInt64(count) else { return nil }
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

    func offsetPastBalancedGroup(from offset: Int, maxDistance: Int? = nil) -> Int {
        LeanParser.offsetPastParens(self, from: offset, maxDistance: maxDistance)
    }

    func offsetPastTypeArguments(from offset: Int) -> Int {
        LeanParser.offsetPastTypeArguments(self, from: offset)
    }

    private enum TailScanAction: UInt64 {
        case none = 0
        case breakLoop = 1
        case stopUnexpectedBy = 2
        case consumeFunctionAnnotation = 3
        case consumeGenericAnnotation = 4
        case consumeDelegateBrace = 5
        case parseInnerBlock = 6
        case parseOuterBlock = 7
        case consumeToken = 8
        case continueLoop = 9
        case returnImmediately = 10
        case forceConsume = 11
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
            annotationComplete: Bool = false,
            expectsTypeName: Bool = false,
            canStartTypeName: Bool = false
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
            tailScanSetBit(21, when: expectsTypeName, into: &state)
            tailScanSetBit(22, when: canStartTypeName, into: &state)
            tailScanSetBit(23, when: annotationComplete, into: &state)
            tailScanSetBit(24, when: postConsumeStillGrouped, into: &state)
            return state
        }

        func legacyPostAction(consumedToken: Token, atTopLevelBeforeConsume: Bool) -> TailScanAction {
            if consumedToken.kind == .symbol(.semicolon), atTopLevelBeforeConsume {
                return .breakLoop
            }
            guard !inBlock, hasLeadingNewline(stream.peek()) else { return .continueLoop }
            let stillGrouped = !depth.isTopLevel || depth.template > 0
            if stillGrouped { return .continueLoop }
            if LeanParser.continuesExpressionAfterNewline(self, kind: consumedToken.kind)
                || (allowsFunctionWhereClause && !sawAssignment && consumedToken.kind == .softKeyword(.where))
            {
                if startsGenuineDeclaration(at: 0), !LeanParser.isObjectExpressionStart(self) {
                    return .breakLoop
                }
                return .continueLoop
            }
            if LeanParser.continuesExpressionBeforeNewline(stream.peek(), diagnostics: diagnostics)
                || (allowsDeclarationAssignment && !sawAssignment && stream.peek().kind == .symbol(.assign))
                || (allowsPropertyDelegation && !sawAssignment && stream.peek().kind == .softKeyword(.by))
                || (allowsFunctionWhereClause && !sawAssignment && stream.peek().kind == .softKeyword(.where))
                || (allowsClassHeaderColon && stream.peek().kind == .symbol(.colon))
                || (allowsDeclaredTypeColon && !sawAssignment
                    && (!sawByKeyword || lastConsumedToken?.kind == .keyword(.object))
                    && stream.peek().kind == .symbol(.colon))
                || (allowsClassDelegation && sawSupertypeColon && stream.peek().kind == .softKeyword(.by))
                || (allowsWhereClauseContinuation && stream.peek().kind == .softKeyword(.where))
                || endsWithPendingInfixOperator(children)
                || endsWithControlFlowCondition(children)
            {
                return .continueLoop
            }
            if consumedTokensEndWithContextClause(children), isAnonymousFunctionExpressionStart() {
                return .continueLoop
            }
            return .breakLoop
        }

        func legacyPreAction(
            token: Token,
            atTopLevel: Bool,
            annotationComplete: Bool,
            expectsTypeName: Bool,
            canStartTypeName: Bool
        ) -> TailScanAction {
            if allowsPropertyDelegation, atTopLevel, depth.angle == 0, !sawAssignment,
               LeanParser.isExplicitBackingFieldStart(self),
               lastConsumedToken?.kind != .symbol(.dot),
               lastConsumedToken?.kind != .symbol(.questionDot)
            {
                return .breakLoop
            }
            if stopsAtFunctionDelegation, atTopLevel, !sawAssignment {
                if token.kind == .symbol(.at), expectsTypeName, annotationComplete {
                    return .consumeFunctionAnnotation
                }
                if !expectsTypeName, token.kind == .keyword(.companion), stream.peek(1).kind == .keyword(.object) {
                    return .returnImmediately
                }
                if token.kind == .softKeyword(.by), !canStartTypeName {
                    return .stopUnexpectedBy
                }
            }
            if !inBlock, !children.isEmpty, atTopLevel, hasLeadingNewline(token),
               token.kind == .keyword(.this)
            {
                let continuesAfterPreviousToken = lastConsumedToken.map {
                    LeanParser.continuesExpressionAfterNewline(self, kind: $0.kind)
                } ?? false
                if !continuesAfterPreviousToken,
                   !endsWithPendingInfixOperator(children),
                   !endsWithControlFlowCondition(children)
                {
                    return .breakLoop
                }
            }
            if atTopLevel, shouldStopStatementBefore(token, inBlock: inBlock), !LeanParser.isObjectExpressionStart(self),
               LeanParser.isGenuineDeclarationBoundary(self)
            {
                return .breakLoop
            }
            if atTopLevel, token.kind == .symbol(.at), !startsGenuineDeclaration(at: 0), annotationComplete {
                return .consumeGenericAnnotation
            }
            if token.kind == .symbol(.lBrace),
               atTopLevel,
               (allowsClassDelegation && sawSupertypeColon
                   || allowsPropertyDelegation && sawAssignment),
               delegateBraceTracker.braceContinuesDelegateExpression()
            {
                return .consumeDelegateBrace
            }
            if token.kind == .symbol(.lBrace), inBlock, atTopLevel {
                return .parseInnerBlock
            }
            if token.kind == .symbol(.lBrace), atTopLevel {
                return .parseOuterBlock
            }
            return .consumeToken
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
            let canStartTypeName = stopsAtFunctionDelegation
                && LeanParser.canStartTypeName(self, after: lastConsumedToken?.kind)
            let expectsTypeName = functionTypeNameAfterAnnotation || canStartTypeName

            var oracle: UInt64 = 0
            if allowsPropertyDelegation, atTopLevel, depth.angle == 0, !sawAssignment,
               lastConsumedToken?.kind != .symbol(.dot),
               lastConsumedToken?.kind != .symbol(.questionDot)
            {
                tailScanSetBit(0, when: LeanParser.isExplicitBackingFieldStart(self), into: &oracle)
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
                let stops = shouldStopStatementBefore(token, inBlock: inBlock)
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

            let state = packedState(
                atTopLevel: atTopLevel,
                annotationComplete: annotationComplete,
                expectsTypeName: expectsTypeName,
                canStartTypeName: canStartTypeName
            )
            let input: [UInt64] = [
                0,
                tailScanTokenBits(token),
                tailScanTokenBits(stream.peek(1)),
                state,
                oracle
            ]
            let action: TailScanAction
            if let encoded = LeanParser.tailScanDecision(input),
               let decoded = TailScanAction(rawValue: encoded)
            {
                action = decoded
            } else {
                action = legacyPreAction(
                    token: token,
                    atTopLevel: atTopLevel,
                    annotationComplete: annotationComplete,
                    expectsTypeName: expectsTypeName,
                    canStartTypeName: canStartTypeName
                )
            }

            if stopsAtFunctionDelegation, atTopLevel, !sawAssignment, action != .consumeFunctionAnnotation {
                functionTypeNameAfterAnnotation = false
            }
            if atTopLevel, token.kind == .symbol(.assign) { sawAssignment = true }
            if atTopLevel, token.kind == .symbol(.colon) { sawSupertypeColon = true }
            if atTopLevel, token.kind == .softKeyword(.by) { sawByKeyword = true }

            var consumeNormally = false
            switch action {
            case .breakLoop:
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
                consumeNormally = true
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
                if LeanParser.continuesAfterBlock(self, sawTry: sawTryKeyword) {
                    continue tailLoop
                }
                break tailLoop
            case .consumeToken, .continueLoop, .forceConsume, .none:
                consumeNormally = true
            }

            if consumeNormally {
                if case .keyword(.try) = token.kind {
                    sawTryKeyword = true
                }
                let consumedToken = consumeToken(into: &children, range: &range)
                progress = true
                delegateBraceTracker.note(consumedToken.kind, atTopLevel: atTopLevel)
                depth.track(token.kind)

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
                        )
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
                let postInput: [UInt64] = [
                    1,
                    tailScanTokenBits(consumedToken),
                    tailScanTokenBits(stream.peek()),
                    postState,
                    postOracle
                ]
                let postAction: TailScanAction
                if let encoded = LeanParser.tailScanDecision(postInput),
                   let decoded = TailScanAction(rawValue: encoded)
                {
                    postAction = decoded
                } else {
                    postAction = legacyPostAction(
                        consumedToken: consumedToken,
                        atTopLevelBeforeConsume: atTopLevel
                    )
                }
                if postAction == .breakLoop {
                    break tailLoop
                }
            }
        }

        var finalOracle: UInt64 = 0
        let finalStops = shouldStopStatementBefore(stream.peek(), inBlock: inBlock)
        tailScanSetBit(4, when: finalStops, into: &finalOracle)
        let finalState = packedState(atTopLevel: false)
        let finalInput: [UInt64] = [
            2,
            tailScanTokenBits(stream.peek()),
            tailScanTokenBits(stream.peek(1)),
            finalState,
            finalOracle
        ]
        let forceConsume: Bool
        if let encoded = LeanParser.tailScanDecision(finalInput),
           let decoded = TailScanAction(rawValue: encoded)
        {
            forceConsume = decoded == .forceConsume
        } else {
            forceConsume = !progress && !finalStops
        }
        if forceConsume {
            _ = consumeToken(into: &children, range: &range)
        }
    }
}
