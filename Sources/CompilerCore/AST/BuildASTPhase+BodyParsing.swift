
extension BuildASTPhase {
    func declarationBody(
        from nodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena
    ) -> FunctionBody {
        let directTokens = collectDirectTokens(from: nodeID, in: arena)
        let hasExpressionBody = firstTopLevelIndex(
            of: .symbol(.assign), in: directTokens, stoppingAt: .symbol(.lBrace)
        ) != nil

        if !hasExpressionBody {
            for child in arena.children(of: nodeID) {
                if case let .node(childID) = child, arena.node(childID).kind == .block {
                    let exprs = blockExpressions(from: childID, in: arena, interner: interner, astArena: astArena)
                    return .block(exprs, arena.node(childID).range)
                }
            }
        }

        let tokens = collectTokens(from: nodeID, in: arena)
        guard let assignIndex = firstTopLevelIndex(of: .symbol(.assign), in: tokens) else {
            return .unit
        }

        let bodyStartIndex = assignIndex + 1
        if bodyStartIndex >= tokens.count {
            return .unit
        }
        let exprTokens = tokens[bodyStartIndex...]
        let parser = ExpressionParser(
            tokens: exprTokens, interner: interner, astArena: astArena, diagnostics: diagnostics
        )
        guard let exprID = parser.parse() else {
            return .unit
        }
        guard let range = astArena.exprRange(exprID) else {
            return .unit
        }
        return .expr(exprID, range)
    }

    private func firstTopLevelIndex(
        of kind: TokenKind, in tokens: [Token], stoppingAt otherKind: TokenKind? = nil
    ) -> Int? {
        var depth = BracketDepth()
        for (index, token) in tokens.enumerated() {
            if token.kind == kind, depth.isAtTopLevel {
                return index
            }
            if let otherKind, token.kind == otherKind, depth.isAtTopLevel {
                return nil
            }
            depth.track(token.kind)
        }
        return nil
    }

    func blockExpressions(
        from blockNodeID: NodeID,
        in arena: SyntaxArena,
        interner: StringInterner,
        astArena: ASTArena,
        excludingNodeIDs: Set<NodeID> = []
    ) -> [ExprID] {
        // The Kotlin CST parser may split `expr\n  .member()` into
        // separate statement nodes, but `.member()` is a continuation
        // of the previous expression, not a standalone statement.
        let groups = collectBlockStatementGroups(
            from: blockNodeID, in: arena, excludingNodeIDs: excludingNodeIDs
        )

        var result: [ExprID] = []
        for group in groups {
            if let exprID = parseStatementGroup(
                raw: group.raw, filtered: group.filtered,
                interner: interner, astArena: astArena
            ) {
                result.append(exprID)
            }
        }
        if result.contains(where: { expression in
            if case .localFunDecl(_, _, _, _, .expr, _, _, _, _) = astArena.expr(expression) { return true }
            return false
        }) {
            let blockTokens = collectTokens(from: blockNodeID, in: arena)
            for expression in result {
                validateLocalFunctionSeparator(after: expression, in: blockTokens, astArena: astArena)
            }
        }
        return result
    }

    func collectBlockStatementGroups(
        from blockNodeID: NodeID,
        in arena: SyntaxArena,
        excludingNodeIDs: Set<NodeID> = []
    ) -> [(raw: [Token], filtered: [Token])] {
        var groups: [(raw: [Token], filtered: [Token])] = []
        for child in arena.children(of: blockNodeID) {
            guard case let .node(nodeID) = child else { continue }
            let node = arena.node(nodeID)
            guard isStatementLikeKind(node.kind) else { continue }
            // Top-level `fun` declarations at script root are already recorded
            // as real file-scope FunDecls by the caller (see
            // FrontendPhases.buildFileAST); re-parsing them here too would
            // additionally nest them as shadowing local functions inside the
            // synthesized `main()` body.
            if excludingNodeIDs.contains(nodeID) { continue }

            let rawTokens = collectTokens(from: nodeID, in: arena)
            // Strip only top-level semicolons; keep semicolons inside braces so
            // that nested block expressions (e.g. `if (c) { a; b }`) can still
            // split on them later in ExpressionParser.
            // A semicolon inside a loop statement can be its empty body (e.g.
            // `while (condition);`), so loop tokens must reach ExpressionParser
            // intact. Statement separators after a loop are sibling tokens and
            // are not part of this syntax node.
            let filtered = if node.kind == .loopStmt {
                rawTokens
            } else {
                filterTopLevelSemicolons(rawTokens[...])
            }
            guard !filtered.isEmpty else { continue }

            let shouldMergeWithPrevious: Bool
            if let previousFiltered = groups.last?.filtered {
                // CST statement nodes already preserve contextual anonymous
                // functions across their newline. The token-level compatibility
                // merge is only for expression-owned block token streams, where
                // semicolons are not pre-filtered; applying it here could hide
                // an explicit semicolon stripped from `filtered`.
                shouldMergeWithPrevious = Self.isContinuationBoundary(
                    previousTail: previousFiltered,
                    nextHead: filtered[...],
                    allowsContextualAnonymousFunctionContinuation: false,
                    diagnostics: diagnostics
                )
            } else {
                shouldMergeWithPrevious = false
            }
            if shouldMergeWithPrevious {
                groups[groups.count - 1].raw.append(contentsOf: rawTokens)
                groups[groups.count - 1].filtered.append(contentsOf: filtered)
                continue
            }

            groups.append((raw: rawTokens, filtered: filtered))
        }
        return groups
    }

    private static func classifyContinuationToken(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.at): return 1
        case .keyword(.for): return 2
        case .keyword(.while): return 3
        case .keyword(.do): return 4
        case .symbol(.lParen): return 5
        case .symbol(.comma): return 6
        case .symbol(.rParen): return 7
        case .symbol(.rBracket): return 8
        case .symbol(.lBrace): return 9
        case .symbol(.assign): return 10
        case .symbol(.greaterThan): return 13
        case .keyword(.fun): return 14
        case .symbol(.lBracket): return 16
        case .templateExprStart: return 17
        case .templateExprEnd: return 18
        case .symbol(.rBrace): return 19
        default:
            if kind.isLabelName { return 11 }
            if isBinaryOperatorToken(kind) { return 12 }
            if case let .keyword(keyword) = kind, KotlinParser.isDeclarationModifierKeyword(keyword) {
                return 15
            }
            return 0
        }
    }

    static func isContinuationBoundary<Prev: BidirectionalCollection, Next: Collection>(
        previousTail: Prev,
        nextHead: Next,
        allowsContextualAnonymousFunctionContinuation: Bool = true,
        diagnostics: DiagnosticEngine? = nil
    ) -> Bool where Prev.Element == Token, Next.Element == Token {
        let prevArray = Array(previousTail)
        if prevArray.count <= 4096,
           let decision = leanContinuationBoundary(
               previousTail: previousTail,
               prevArray: prevArray,
               nextHead: nextHead,
               allowsContextualAnonymousFunctionContinuation: allowsContextualAnonymousFunctionContinuation,
               diagnostics: diagnostics
           )
        {
            return decision
        }
        return isContinuationBoundaryFallback(
            previousTail: previousTail,
            nextHead: nextHead,
            allowsContextualAnonymousFunctionContinuation: allowsContextualAnonymousFunctionContinuation,
            diagnostics: diagnostics
        )
    }

    /// Lean-decided combination: the depth scan and branch structure are
    /// verified in Lean; the context-dependent sub-checks still run in Swift
    /// and feed the oracle bits.
    private static func leanContinuationBoundary<Prev: BidirectionalCollection, Next: Collection>(
        previousTail: Prev,
        prevArray: [Token],
        nextHead: Next,
        allowsContextualAnonymousFunctionContinuation: Bool,
        diagnostics: DiagnosticEngine?
    ) -> Bool? where Prev.Element == Token, Next.Element == Token {
        func encoded(_ kind: TokenKind) -> UInt64 {
            let cls = classifyContinuationToken(kind)
            return cls + (isBinaryOperatorToken(kind) ? 256 : 0)
        }
        var input: [UInt64] = [UInt64(prevArray.count)]
        input.reserveCapacity(prevArray.count + 4)
        for token in prevArray {
            input.append(encoded(token.kind))
        }
        let nextArray = Array(nextHead.prefix(2))
        input.append(nextArray.count > 0 ? encoded(nextArray[0].kind) : 0)
        input.append(nextArray.count > 1 ? encoded(nextArray[1].kind) : 0)

        var oracle: UInt64 = 0
        if KotlinParser.endsWithPendingInfixOperator(previousTail) { oracle |= 1 }
        if KotlinParser.endsWithControlFlowCondition(previousTail, diagnostics: diagnostics) { oracle |= 2 }
        if endsWithUnattachedAnnotation(previousTail) { oracle |= 4 }
        if let first = nextArray.first,
           previousTail.last?.kind == .symbol(.rParen),
           canStartModifiedAnonymousFunction(first.kind),
           isContextualAnonymousFunctionContinuation(previousTail: previousTail, nextHead: nextHead)
        {
            oracle |= 8
        }
        if nextArray.first?.kind == .keyword(.while), isDoWhileExpressionPrefix(previousTail) { oracle |= 16 }
        if let first = nextArray.first, LeanParser.continuesExpressionBeforeNewline(first, diagnostics: diagnostics) { oracle |= 32 }
        if nextArray.first?.kind == .symbol(.assign), isDeclarationAssignmentContinuation(previousTail) { oracle |= 64 }
        if nextArray.first?.kind == .symbol(.lBrace), canAcceptTrailingLambda(on: previousTail) { oracle |= 128 }
        if allowsContextualAnonymousFunctionContinuation { oracle |= 256 }
        input.append(oracle)
        return LeanParser.continuationBoundaryDecide(input)
    }

    private static func isContinuationBoundaryFallback<Prev: BidirectionalCollection, Next: Collection>(
        previousTail: Prev,
        nextHead: Next,
        allowsContextualAnonymousFunctionContinuation: Bool = true,
        diagnostics: DiagnosticEngine? = nil
    ) -> Bool where Prev.Element == Token, Next.Element == Token {
        guard let last = previousTail.last else {
            return false
        }
        if last.kind == .symbol(.at),
           previousTail.dropLast().last?.kind.isLabelName == true,
           let next = nextHead.first
        {
            switch next.kind {
            case .keyword(.for), .keyword(.while), .keyword(.do):
                return true
            default:
                break
            }
        }
        let lastIndex = previousTail.index(before: previousTail.endIndex)
        let endsWithLabelReference = last.kind.isLabelName
            && lastIndex > previousTail.startIndex
            && previousTail[previousTail.index(before: lastIndex)].kind == .symbol(.at)
        if (!endsWithLabelReference && isStatementContinuationAtLineEnd(last.kind))
            || last.kind == .symbol(.lParen)
            || last.kind == .symbol(.comma)
        {
            return true
        }
        if hasUnclosedStatementDelimiter(previousTail) {
            return true
        }
        // `a or\n    (b)`: Kotlin allows a newline after an infix function
        // name, and `if (a)\n    body`: the branch body may start on the line
        // after the condition. The CST parser splits both at the newline.
        if KotlinParser.endsWithPendingInfixOperator(previousTail, diagnostics: diagnostics)
            || KotlinParser.endsWithControlFlowCondition(previousTail, diagnostics: diagnostics)
            || endsWithUnattachedAnnotation(previousTail)
        {
            return true
        }
        guard let first = nextHead.first else {
            return false
        }
        if allowsContextualAnonymousFunctionContinuation,
           previousTail.last?.kind == .symbol(.rParen),
           canStartModifiedAnonymousFunction(first.kind),
           isContextualAnonymousFunctionContinuation(
               previousTail: previousTail,
               nextHead: nextHead
           )
        {
            return true
        }
        if first.kind == .keyword(.while), isDoWhileExpressionPrefix(previousTail) {
            return true
        }
        if first.kind.isLabelName,
           nextHead.dropFirst().first?.kind == .symbol(.at) {
            return false
        }
        if LeanParser.continuesExpressionBeforeNewline(first, diagnostics: diagnostics)
            || first.kind == .symbol(.comma)
            || first.kind == .symbol(.rParen)
            || first.kind == .symbol(.rBracket)
        {
            return true
        }
        if first.kind == .symbol(.assign),
           isDeclarationAssignmentContinuation(previousTail)
        {
            return true
        }
        if first.kind == .symbol(.lBrace), canAcceptTrailingLambda(on: previousTail) {
            return true
        }
        return false
    }

    private static func canStartModifiedAnonymousFunction(_ kind: TokenKind) -> Bool {
        if kind == .keyword(.fun) {
            return true
        }
        guard case let .keyword(keyword) = kind else {
            return false
        }
        return KotlinParser.isDeclarationModifierKeyword(keyword)
    }

    private static func isContextualAnonymousFunctionContinuation<Prev: BidirectionalCollection, Next: Collection>(
        previousTail: Prev,
        nextHead: Next
    ) -> Bool where Prev.Element == Token, Next.Element == Token {
        var functionIndex = nextHead.startIndex
        while functionIndex != nextHead.endIndex,
              case let .keyword(keyword) = nextHead[functionIndex].kind,
              KotlinParser.isDeclarationModifierKeyword(keyword)
        {
            functionIndex = nextHead.index(after: functionIndex)
        }
        guard functionIndex != nextHead.endIndex,
              ExpressionParser.isAnonymousFunctionLiteralStart(
                  tokens: nextHead,
                  at: functionIndex
              ),
              previousTail.last?.kind == .symbol(.rParen)
        else {
            return false
        }

        var depth = 0
        var cursor = previousTail.index(before: previousTail.endIndex)
        while true {
            switch previousTail[cursor].kind {
            case .symbol(.rParen):
                depth += 1
            case .symbol(.lParen):
                depth -= 1
                if depth == 0 {
                    guard cursor != previousTail.startIndex else {
                        return false
                    }
                    let contextIndex = previousTail.index(before: cursor)
                    guard previousTail[contextIndex].kind == .softKeyword(.context) else {
                        return false
                    }
                    if contextIndex != previousTail.startIndex {
                        let receiverSeparatorIndex = previousTail.index(before: contextIndex)
                        if previousTail[receiverSeparatorIndex].kind == .symbol(.dot)
                            || previousTail[receiverSeparatorIndex].kind == .symbol(.questionDot)
                        {
                            return false
                        }
                    }
                    return true
                }
            default:
                break
            }
            if cursor == previousTail.startIndex {
                break
            }
            cursor = previousTail.index(before: cursor)
        }
        return false
    }

    private static func endsWithUnattachedAnnotation<C: BidirectionalCollection>(
        _ tokens: C
    ) -> Bool where C.Element == Token {
        var index = tokens.startIndex
        var depth = 0
        var annotationChainStart: C.Index?
        while index < tokens.endIndex {
            let kind = tokens[index].kind
            if depth == 0 {
                if kind == .symbol(.at), !isLabelPosition(before: index, in: tokens),
                   let end = annotationSpanEnd(from: index, in: tokens)
                {
                    if annotationChainStart == nil {
                        annotationChainStart = index
                    }
                    index = end
                    continue
                }
                annotationChainStart = nil
            }
            switch kind {
            case .symbol(.lParen), .symbol(.lBracket), .symbol(.lBrace):
                depth += 1
            case .symbol(.rParen), .symbol(.rBracket), .symbol(.rBrace):
                depth = max(0, depth - 1)
            default:
                break
            }
            index = tokens.index(after: index)
        }
        return annotationChainStart != nil
    }

    private static func isLabelPosition<C: BidirectionalCollection>(
        before index: C.Index, in tokens: C
    ) -> Bool where C.Element == Token {
        guard index > tokens.startIndex else { return false }
        var scan = tokens.index(before: index)

        while true {
            let close = tokens[scan].kind
            let open: TokenKind
            if close == .symbol(.rParen) {
                open = .symbol(.lParen)
            } else if close == .symbol(.rBracket) {
                open = .symbol(.lBracket)
            } else {
                break
            }
            var depth = 0
            var matched = false
            while true {
                let kind = tokens[scan].kind
                if kind == close {
                    depth += 1
                } else if kind == open {
                    depth -= 1
                    if depth == 0 {
                        matched = true
                        break
                    }
                }
                if scan == tokens.startIndex { break }
                scan = tokens.index(before: scan)
            }
            guard matched, scan > tokens.startIndex else { return false }
            scan = tokens.index(before: scan)
        }

        switch tokens[scan].kind {
        case .keyword(.return), .keyword(.break), .keyword(.continue),
             .keyword(.this), .keyword(.super):
            return true
        case let kind where kind.isLabelName || kind == .symbol(.dot):
            while tokens[scan].kind.isLabelName || tokens[scan].kind == .symbol(.dot) {
                if scan == tokens.startIndex { return true }
                scan = tokens.index(before: scan)
            }
            if tokens[scan].kind == .symbol(.colon) {
                if scan == tokens.startIndex { return true }
                scan = tokens.index(before: scan)
                while tokens[scan].kind.isLabelName {
                    if scan == tokens.startIndex { return true }
                    scan = tokens.index(before: scan)
                }
            }
            return tokens[scan].kind != .symbol(.at)
        default:
            return false
        }
    }

    private static func annotationSpanEnd<C: BidirectionalCollection>(
        from at: C.Index, in tokens: C
    ) -> C.Index? where C.Element == Token {
        func isNameToken(_ kind: TokenKind) -> Bool {
            kind.isLabelName
        }
        var index = tokens.index(after: at)
        guard index < tokens.endIndex else { return nil }
        let afterName = tokens.index(after: index)
        if isNameToken(tokens[index].kind),
           afterName < tokens.endIndex,
           tokens[afterName].kind == .symbol(.colon)
        {
            index = tokens.index(after: afterName)
        }
        guard index < tokens.endIndex, isNameToken(tokens[index].kind) else {
            return nil
        }
        index = tokens.index(after: index)
        while index < tokens.endIndex, tokens[index].kind == .symbol(.dot) {
            let afterDot = tokens.index(after: index)
            guard afterDot < tokens.endIndex, isNameToken(tokens[afterDot].kind) else {
                return index
            }
            index = tokens.index(after: afterDot)
        }
        guard index < tokens.endIndex, tokens[index].kind == .symbol(.lParen) else {
            return index
        }
        var depth = 0
        while index < tokens.endIndex {
            let kind = tokens[index].kind
            if kind == .symbol(.lParen) {
                depth += 1
            } else if kind == .symbol(.rParen) {
                depth -= 1
                if depth == 0 {
                    return tokens.index(after: index)
                }
            }
            index = tokens.index(after: index)
        }
        return nil
    }

    private static func isDoWhileExpressionPrefix<C: BidirectionalCollection>(
        _ tokens: C
    ) -> Bool where C.Element == Token {
        var index = tokens.startIndex
        while index < tokens.endIndex {
            guard tokens[index].kind.isLabelName else { break }
            let afterName = tokens.index(after: index)
            guard afterName < tokens.endIndex,
                  tokens[afterName].kind == .symbol(.at)
            else {
                break
            }
            index = tokens.index(after: afterName)
        }
        return index < tokens.endIndex && tokens[index].kind == .keyword(.do)
    }

    private static func isDeclarationAssignmentContinuation<C: Collection>(_ tokens: C) -> Bool where C.Element == Token {
        var depth = BracketDepth()
        var sawDeclaration = false
        for token in tokens {
            if depth.isBracketBraceParenTopLevel {
                if token.kind == .symbol(.assign) || token.kind == .symbol(.lBrace) { return false }
                switch token.kind {
                case .keyword(.fun), .keyword(.val), .keyword(.var):
                    sawDeclaration = true
                default:
                    break
                }
            }
            depth.track(token.kind)
        }
        return sawDeclaration
    }

    func filterTopLevelSemicolons(_ tokens: ArraySlice<Token>) -> [Token] {
        if let filtered = LeanParser.filterTopLevelSemicolonsLean(tokens, diagnostics: diagnostics) {
            return filtered
        }
        var result: [Token] = []
        result.reserveCapacity(tokens.count)
        var braceDepth = 0
        for token in tokens {
            switch token.kind {
            case .symbol(.lBrace): braceDepth += 1
            case .symbol(.rBrace): braceDepth = max(0, braceDepth - 1)
            default: break
            }
            if token.kind == .symbol(.semicolon), braceDepth == 0 {
                continue
            }
            result.append(token)
        }
        return result
    }

    private static func hasUnclosedStatementDelimiter<C: Collection>(_ tokens: C) -> Bool where C.Element == Token {
        LeanParser.unclosedStatementDelimiter(tokenKinds: tokens.map(\.kind)) ?? false
    }

    private static func trailingLambdaSetBit(_ bit: Int, when value: Bool, into word: inout UInt64) {
        if value { word |= UInt64(1) << UInt64(bit) }
    }

    private static func trailingLambdaTokenWord(_ kind: TokenKind) -> UInt64 {
        var word: UInt64 = 0
        trailingLambdaSetBit(0, when: kind == .symbol(.lParen), into: &word)
        trailingLambdaSetBit(1, when: kind == .symbol(.rParen), into: &word)
        trailingLambdaSetBit(2, when: kind == .symbol(.lBracket), into: &word)
        trailingLambdaSetBit(3, when: kind == .symbol(.rBracket), into: &word)
        trailingLambdaSetBit(4, when: kind == .symbol(.lBrace), into: &word)
        trailingLambdaSetBit(5, when: kind == .symbol(.rBrace), into: &word)
        trailingLambdaSetBit(6, when: kind == .symbol(.lessThan), into: &word)
        trailingLambdaSetBit(7, when: kind == .symbol(.greaterThan), into: &word)
        switch kind {
        case .identifier, .backtickedIdentifier, .softKeyword:
            trailingLambdaSetBit(8, when: true, into: &word)
        default:
            break
        }
        trailingLambdaSetBit(9, when: kind == .keyword(.val), into: &word)
        trailingLambdaSetBit(10, when: kind == .keyword(.var), into: &word)
        trailingLambdaSetBit(11, when: kind == .keyword(.object), into: &word)
        trailingLambdaSetBit(12, when: kind == .keyword(.fun), into: &word)
        trailingLambdaSetBit(13, when: kind == .keyword(.class), into: &word)
        trailingLambdaSetBit(14, when: kind == .keyword(.interface), into: &word)
        trailingLambdaSetBit(15, when: kind == .keyword(.try), into: &word)
        trailingLambdaSetBit(16, when: kind == .keyword(.do), into: &word)
        trailingLambdaSetBit(17, when: kind == .keyword(.when), into: &word)
        trailingLambdaSetBit(18, when: kind == .keyword(.suspend), into: &word)
        trailingLambdaSetBit(19, when: kind == .softKeyword(.`init`), into: &word)
        return word
    }

    static func canAcceptTrailingLambda<C: BidirectionalCollection>(on tokens: C) -> Bool where C.Element == Token {
        let words = tokens.map { trailingLambdaTokenWord($0.kind) }
        var input: [UInt64] = [UInt64(words.count)]
        input.append(contentsOf: words)
        if let accepted = LeanParser.trailingLambdaAcceptance(input) {
            return accepted
        }
        return legacyCanAcceptTrailingLambda(on: tokens)
    }

    static func legacyCanAcceptTrailingLambda<C: BidirectionalCollection>(on tokens: C) -> Bool where C.Element == Token {
        if isLocalPropertyDeclarationEndingWithName(tokens) {
            return false
        }
        guard let last = tokens.last else {
            return false
        }
        if hasPendingBracedBodyHeader(tokens) {
            return true
        }
        switch last.kind {
        case .symbol(.rParen):
            return endsWithCallArgumentList(tokens)
        case .symbol(.greaterThan):
            return endsWithNameTypeArguments(tokens)
        case .keyword(.try), .keyword(.do), .keyword(.when),
             .keyword(.suspend), .softKeyword(.`init`):
            return true
        default:
            return false
        }
    }

    private static func hasPendingBracedBodyHeader<C: Collection>(_ tokens: C) -> Bool where C.Element == Token {
        var depth = BracketDepth()
        var awaitsBody = false
        for token in tokens {
            if depth.isBracketBraceParenTopLevel {
                switch token.kind {
                case .keyword(.fun), .keyword(.object), .keyword(.class), .keyword(.interface):
                    awaitsBody = true
                case .symbol(.lBrace):
                    awaitsBody = false
                default:
                    break
                }
            }
            depth.track(token.kind)
        }
        return awaitsBody
    }

    private static func endsWithCallArgumentList<C: BidirectionalCollection>(_ tokens: C) -> Bool where C.Element == Token {
        var depth = 0
        var index = tokens.index(before: tokens.endIndex)
        while true {
            switch tokens[index].kind {
            case .symbol(.rParen):
                depth += 1
            case .symbol(.lParen):
                depth -= 1
                if depth == 0 {
                    guard index > tokens.startIndex else { return false }
                    switch tokens[tokens.index(before: index)].kind {
                    case .identifier, .backtickedIdentifier, .softKeyword,
                         .symbol(.rParen), .symbol(.rBracket), .symbol(.rBrace),
                         .symbol(.greaterThan):
                        return true
                    default:
                        return false
                    }
                }
            default:
                break
            }
            if index == tokens.startIndex { return false }
            index = tokens.index(before: index)
        }
    }

    private static func endsWithNameTypeArguments<C: BidirectionalCollection>(_ tokens: C) -> Bool where C.Element == Token {
        var depth = 0
        var index = tokens.index(before: tokens.endIndex)
        while true {
            switch tokens[index].kind {
            case .symbol(.greaterThan):
                depth += 1
            case .symbol(.lessThan):
                depth -= 1
                if depth == 0 {
                    guard index > tokens.startIndex else { return false }
                    switch tokens[tokens.index(before: index)].kind {
                    case .identifier, .backtickedIdentifier, .softKeyword,
                         .symbol(.greaterThan):
                        return true
                    default:
                        return false
                    }
                }
            default:
                break
            }
            if index == tokens.startIndex { return false }
            index = tokens.index(before: index)
        }
    }

    private static func isLocalPropertyDeclarationEndingWithName<C: BidirectionalCollection>(
        _ tokens: C
    ) -> Bool where C.Element == Token {
        var depth = BracketDepth()
        var sawLocalProperty = false
        var awaitsObjectBody = false
        for token in tokens {
            if depth.isBracketBraceParenTopLevel {
                if token.kind == .keyword(.val) || token.kind == .keyword(.var) {
                    sawLocalProperty = true
                }
                if token.kind == .keyword(.object) {
                    awaitsObjectBody = true
                } else if token.kind == .symbol(.lBrace) {
                    awaitsObjectBody = false
                }
            }
            depth.track(token.kind)
        }
        guard sawLocalProperty, !awaitsObjectBody, let last = tokens.last else {
            return false
        }
        switch last.kind {
        case .identifier, .backtickedIdentifier, .softKeyword:
            return true
        default:
            return false
        }
    }

    func parseStatementGroup(
        raw: [Token],
        filtered: [Token],
        interner: StringInterner,
        astArena: ASTArena
    ) -> ExprID? {
        // Local nominals retain header annotations for declaration validation.
        // Local fun/val dispatch needs the stripped view to see the head
        // keyword. Assignment and expression statements keep the unstripped
        // head so leading annotations still attach to the parsed expression —
        // dropping them would also drop unresolved-annotation diagnostics.
        //
        // Every probe is speculative: a failing attempt (e.g. an assignment
        // scan that parses `do x` as a compound-assign LHS) can emit
        // diagnostics for a parse the group is then reparsed without. Roll
        // those back; only the winning parse keeps its diagnostics.
        let speculationCheckpoint = diagnostics?.checkpoint()
        func undoFailedSpeculation() {
            if let speculationCheckpoint {
                diagnostics?.rollback(to: speculationCheckpoint)
            }
        }
        if let expr = Self.parseLocalNominalDeclExpr(
            from: raw, interner: interner, astArena: astArena, diagnostics: diagnostics
        ) {
            return expr
        }
        undoFailedSpeculation()
        // Local fun parsing strips leading annotations itself so it can attach
        // all declaration-level annotations to the produced declaration
        // (KUU-4290). Local val/var declarations get the same forwarding here:
        // the stripped view below drops the annotation tokens, so collect the
        // leading annotations first and re-attach them to the produced
        // declaration expression — the channel local fun uses, where OptIn
        // propagation, annotation-target validation and symbol annotation
        // registration pick them up (KUU-3920 forwarded only `@Suppress`;
        // KUU-4284 forwards every declaration annotation).
        let localDeclAnnotations = annotationsFromTokens(filtered, interner: interner)
        let strippedFiltered = Self.skipLeadingLocalAnnotations(filtered, interner: interner)
        if let expr = parseLocalFunDeclExpr(from: raw, interner: interner, astArena: astArena) {
            return expr
        }
        undoFailedSpeculation()
        if let expr = parseLocalDeclarationExpr(from: strippedFiltered, interner: interner, astArena: astArena) {
            if !localDeclAnnotations.isEmpty {
                astArena.prependExpressionAnnotations(localDeclAnnotations, for: expr)
            }
            return expr
        }
        // `val`/`var` is a hard keyword, so no later probe can parse the group;
        // keep the declaration's own diagnostics (`val r = ::`) instead of
        // rolling them back and dropping the statement silently.
        if Self.startsLocalPropertyDeclaration(strippedFiltered),
           let speculationCheckpoint, (diagnostics?.checkpoint() ?? 0) > speculationCheckpoint
        {
            return nil
        }
        undoFailedSpeculation()
        if let expr = parseLocalAssignmentExpr(from: filtered, interner: interner, astArena: astArena) {
            return expr
        }
        undoFailedSpeculation()
        let parser = ExpressionParser(
            tokens: filtered, interner: interner, astArena: astArena, diagnostics: diagnostics
        )
        return parser.parse()
    }

    private func classifyStatementToken(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.semicolon): return 1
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

    func splitTokensIntoStatements(_ tokens: [Token]) -> [[Token]] {
        if tokens.count <= 2048, let groups = leanSplitStatements(tokens) {
            return groups
        }
        return splitTokensIntoStatementsFallback(tokens)
    }

    /// Lean-driven scan: token classes, newline trivia, and the continuation
    /// oracle are host-encoded; the split structure and depth suppression are
    /// decided by the verified Lean scan. The continuation oracle uses the
    /// accumulated current group as `previousTail`, exactly like the original.
    private func leanSplitStatements(_ tokens: [Token]) -> [[Token]]? {
        func hasLeadingNewline(_ token: Token) -> Bool {
            token.leadingTrivia.contains { piece in
                if case .newline = piece { return true }
                return false
            }
        }
        // The continuation oracle at a newline depends on the current group's
        // tokens, which are exactly the tokens since the last split. Because
        // splits only happen at top level and the oracle is only consulted at
        // top level, evaluating against the full prefix is equivalent (see
        // KUU-4761); compute per-token with the prefix for simplicity.
        var input: [UInt64] = [UInt64(tokens.count)]
        input.reserveCapacity(1 + tokens.count)
        for (idx, token) in tokens.enumerated() {
            var word = classifyStatementToken(token.kind)
            if hasLeadingNewline(token) {
                word += 256
                if idx > 0,
                   Self.isContinuationBoundary(
                       previousTail: tokens[0 ... (idx - 1)],
                       nextHead: tokens[idx...],
                       diagnostics: diagnostics
                   )
                {
                    word += 512
                }
            }
            input.append(word)
        }
        guard let ranges = LeanParser.statementRangesScan(input) else { return nil }
        return ranges.map { Array(tokens[$0.0 ..< $0.1]) }
    }

    private func splitTokensIntoStatementsFallback(_ tokens: [Token]) -> [[Token]] {
        var groups: [[Token]] = []
        var current: [Token] = []
        var depth = BracketDepth()
        for (idx, token) in tokens.enumerated() {
            if depth.isBracketBraceParenTopLevel, depth.template == 0 {
                if token.kind == .symbol(.semicolon) {
                    if !current.isEmpty {
                        groups.append(current)
                        current = []
                    }
                    continue
                }
                let hasNewline = token.leadingTrivia.contains { piece in
                    if case .newline = piece { return true }
                    return false
                }
                if hasNewline, !current.isEmpty,
                   !Self.isContinuationBoundary(previousTail: current, nextHead: tokens[idx...], diagnostics: diagnostics)
                {
                    groups.append(current)
                    current = []
                }
            }
            depth.track(token.kind)
            current.append(token)
        }
        if !current.isEmpty {
            groups.append(current)
        }
        return groups
    }

    static func isBinaryOperatorToken(_ kind: TokenKind) -> Bool {
        switch kind {
        case .symbol(.plus), .symbol(.minus), .symbol(.star), .symbol(.slash), .symbol(.percent),
             .symbol(.ampAmp), .symbol(.barBar),
             .symbol(.equalEqual), .symbol(.bangEqual),
             .symbol(.lessThan), .symbol(.lessOrEqual), .symbol(.greaterThan), .symbol(.greaterOrEqual),
             .symbol(.assign), .symbol(.plusAssign), .symbol(.minusAssign),
             .symbol(.starAssign), .symbol(.slashAssign), .symbol(.percentAssign),
             .symbol(.dotDot), .symbol(.dotDotLt),
             .symbol(.questionQuestion), .symbol(.questionColon),
             .symbol(.dot), .symbol(.questionDot),
             .symbol(.doubleColon),
             .symbol(.arrow), .symbol(.fatArrow),
             .keyword(.as), .keyword(.is), .keyword(.in),
             .keyword(.else), .keyword(.catch), .keyword(.finally):
            true
        default:
            false
        }
    }

    static func isStatementContinuationAtLineEnd(_ kind: TokenKind) -> Bool {
        switch kind {
        case .symbol(.greaterThan):
            return false
        default:
            return isBinaryOperatorToken(kind)
        }
    }

    func skipBalancedBracket(
        in tokens: [Token],
        from startIndex: Int,
        open: TokenKind,
        close: TokenKind
    ) -> Int {
        guard startIndex < tokens.count, tokens[startIndex].kind == open else {
            return startIndex
        }
        var depth = 0
        var index = startIndex
        while index < tokens.count {
            let kind = tokens[index].kind
            if kind == open {
                depth += 1
            } else if kind == close {
                depth -= 1
                if depth == 0 {
                    return index + 1
                }
            }
            index += 1
        }
        return index
    }

    func resolveToken(_ tokenID: TokenID, in arena: SyntaxArena) -> Token? {
        guard let token = arena.token(tokenID) else { return nil }
        if case .missing(expected: .symbol(.rParen)) = token.kind {
            return Token(kind: .symbol(.rParen), range: token.range)
        }
        return token
    }

    func collectTokens(from nodeID: NodeID, in arena: SyntaxArena) -> [Token] {
        if let cached = tokenCache[nodeID] {
            return cached
        }
        var tokens: [Token] = []
        for child in arena.children(of: nodeID) {
            switch child {
            case let .token(tokenID):
                if let token = resolveToken(tokenID, in: arena) {
                    tokens.append(token)
                }
            case let .node(childID):
                tokens.append(contentsOf: collectTokens(from: childID, in: arena))
            }
        }
        tokenCache[nodeID] = tokens
        return tokens
    }

    func collectDirectTokens(from nodeID: NodeID, in arena: SyntaxArena) -> [Token] {
        var tokens: [Token] = []
        for child in arena.children(of: nodeID) {
            guard case let .token(tokenID) = child,
                  let token = resolveToken(tokenID, in: arena)
            else {
                continue
            }
            tokens.append(token)
        }
        return tokens
    }

    func isStatementLikeKind(_ kind: SyntaxKind) -> Bool {
        switch kind {
        case .statement, .propertyDecl, .loopStmt,
             .ifExpr, .whenExpr, .tryExpr, .callExpr,
             .funDecl, .classDecl, .objectDecl, .interfaceDecl,
             .typeAliasDecl:
            true
        default:
            false
        }
    }

    func declarationAnnotations(
        from nodeID: NodeID, in arena: SyntaxArena, interner: StringInterner
    ) -> [AnnotationNode] {
        annotationsFromTokens(collectTokens(from: nodeID, in: arena), interner: interner)
    }

    func annotationsFromTokens(_ tokens: [Token], interner: StringInterner) -> [AnnotationNode] {
        var annotations: [AnnotationNode] = []
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            if isDeclarationStart(token.kind) { break }
            guard token.kind == .symbol(.at) else { index += 1; continue }
            guard let parsed = AnnotationParsingSupport.parseAnnotation(
                from: tokens, start: index, interner: interner, allowUseSiteTarget: true
            ) else { index += 1; continue }
            annotations.append(parsed.annotation)
            index = parsed.nextIndex
        }
        return annotations
    }

    static func skipLeadingLocalAnnotations(_ tokens: [Token], interner: StringInterner) -> [Token] {
        var index = 0
        while index < tokens.count, tokens[index].kind == .symbol(.at) {
            guard let parsed = AnnotationParsingSupport.parseAnnotation(
                from: tokens, start: index, interner: interner, allowUseSiteTarget: true
            ) else {
                break
            }
            index = parsed.nextIndex
        }
        return index == 0 ? tokens : Array(tokens[index...])
    }

    static func startsLocalPropertyDeclaration(_ tokens: [Token]) -> Bool {
        let tokens = skipLeadingLocalDeclarationLabels(tokens)
        var index = 0
        while index < tokens.count,
              case let .keyword(keyword) = tokens[index].kind,
              isLocalStatementModifierKeyword(keyword)
        {
            index += 1
        }
        guard index < tokens.count else { return false }
        return tokens[index].kind == .keyword(.val) || tokens[index].kind == .keyword(.var)
    }

    static func skipLeadingLocalDeclarationLabels(_ tokens: [Token]) -> [Token] {
        var index = 0
        while index + 1 < tokens.count,
              tokens[index].kind.isLabelName,
              tokens[index + 1].kind == .symbol(.at)
        {
            index += 2
        }
        return index == 0 ? tokens : Array(tokens[index...])
    }

    private func isDeclarationStart(_ kind: TokenKind) -> Bool {
        switch kind {
        case .keyword(.class), .keyword(.object), .keyword(.interface),
             .keyword(.fun), .keyword(.val), .keyword(.var),
             .keyword(.typealias), .keyword(.enum), .keyword(.companion),
             .keyword(.constructor), .softKeyword(.constructor):
            true
        default:
            false
        }
    }
}
