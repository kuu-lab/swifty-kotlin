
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
                    loops: arena.loops,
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
        loops: ParsedLoopBoundaries = ParsedLoopBoundaries(),
        recover: () -> UInt64? = { nil },
        diagnostics: DiagnosticEngine? = nil
    ) -> Bool where Prev.Element == Token, Next.Element == Token {
        // Lean-decided combination: the depth scan and branch structure are
        // verified in Lean; the context-dependent sub-checks still run in Swift
        // and feed the oracle bits.
        func encoded(_ kind: TokenKind) -> UInt64 {
            let cls = classifyContinuationToken(kind)
            return cls + (isBinaryOperatorToken(kind) ? 256 : 0)
        }
        let nextArray = Array(nextHead.prefix(2))
        let nextWhile = nextArray.first.flatMap { $0.kind == .keyword(.while) ? $0.range.start : nil }
        var hasDo = false
        var needsRecovery = false
        var closesDo = false
        let previous = previousTail.map { token in
            if token.kind == .keyword(.do) {
                hasDo = true
                if let condition = loops.conditionByDo[token.range.start] {
                    if condition == nextWhile { closesDo = true }
                } else {
                    needsRecovery = true
                }
            }
            return encoded(token.kind)
        }

        var oracle: UInt64 = 0
        if KotlinParser.endsWithPendingInfixOperator(previousTail) { oracle |= 1 }
        if KotlinParser.endsWithControlFlowCondition(previousTail, diagnostics: diagnostics) { oracle |= 2 }
        if hasDo, nextWhile != nil || previousTail.last?.kind == .symbol(.rParen) {
            if needsRecovery {
                oracle |= recover() ?? recoverLoops(previousTail).oracle(at: previous.count, beforeWhile: nextWhile != nil)
            } else {
                if nextWhile != nil { oracle |= closesDo ? 2 : 16 }
                if let end = previousTail.last?.range.end, loops.whileHeaderEnds.contains(end) { oracle |= 2 }
            }
        }
        if endsWithUnattachedAnnotation(previousTail) { oracle |= 4 }
        if let first = nextArray.first,
           previousTail.last?.kind == .symbol(.rParen),
           canStartModifiedAnonymousFunction(first.kind),
           isContextualAnonymousFunctionContinuation(previousTail: previousTail, nextHead: nextHead)
        {
            oracle |= 8
        }
        if nextArray.first?.kind == .symbol(.doubleColon), TypeRefParserCore.endsWithNullableReceiver(previousTail) {
            oracle |= 32
        } else if let first = nextArray.first, LeanParser.continuesExpressionBeforeNewline(first, diagnostics: diagnostics) {
            switch first.kind {
            case .keyword(.catch), .keyword(.finally):
                if KotlinParser.endsWithOpenTryBlock(previousTail) { oracle |= 32 }
            default:
                oracle |= 32
            }
        }
        if nextArray.first?.kind == .symbol(.assign), isDeclarationAssignmentContinuation(previousTail) { oracle |= 64 }
        if nextArray.first?.kind == .symbol(.lBrace), canAcceptTrailingLambda(on: previousTail) { oracle |= 128 }
        if allowsContextualAnonymousFunctionContinuation { oracle |= 256 }
        guard let decision = LeanParser.runScan(ContinuationBoundaryInput(
            previous: previous,
            nextFirst: nextArray.count > 0 ? encoded(nextArray[0].kind) : 0,
            nextSecond: nextArray.count > 1 ? encoded(nextArray[1].kind) : 0,
            oracle: oracle
        ))?.continues else {
            LeanParser.reportUnavailable(diagnostics, at: previousTail.last?.range ?? nextHead.first?.range)
            return false
        }
        return decision
    }

    private struct RecoveredLoops {
        var followingConditions: Set<Int> = []
        var headerEnds: Set<Int> = []

        func oracle(at offset: Int, beforeWhile: Bool) -> UInt64 {
            if headerEnds.contains(offset) { return 2 }
            if !beforeWhile { return 0 }
            return followingConditions.contains(offset) ? 2 : 16
        }
    }

    private static func recoverLoops(_ tokens: some Collection<Token>) -> RecoveredLoops {
        var result = RecoveredLoops()
        let kinds = tokens.map(\.kind)
        var openers: [Int] = []
        var openerByCloser: [Int: Int] = [:]
        var nestedLoopKeywords: Set<Int> = []
        var nestedHeaderCloses: Set<Int> = []
        var openDoCount = 0
        for index in kinds.indices {
            switch kinds[index] {
            case .symbol(.lParen), .symbol(.lBracket), .symbol(.lBrace), .templateExprStart:
                openers.append(index)
            case .symbol(.rParen), .symbol(.rBracket), .symbol(.rBrace), .templateExprEnd:
                guard let opener = openers.popLast() else { continue }
                openerByCloser[index] = opener
                guard openers.isEmpty, opener > 0, kinds[index] == .symbol(.rParen) else { continue }
                if nestedLoopKeywords.contains(opener - 1) { result.headerEnds.insert(index + 1) }
                if kinds[opener - 1] == .keyword(.if) || kinds[opener - 1] == .keyword(.for)
                    || nestedLoopKeywords.contains(opener - 1)
                {
                    nestedHeaderCloses.insert(index)
                }
            case .keyword(.do) where openers.isEmpty:
                openDoCount += 1
            case .keyword(.while) where openers.isEmpty:
                if openDoCount > 0 { result.followingConditions.insert(index) }
                let head = statementPrefixStart(before: index, kinds: kinds, openerByCloser: openerByCloser)
                let inStatementPosition = head > 0
                    && (kinds[head - 1] == .keyword(.else) || nestedHeaderCloses.contains(head - 1)
                        || (head < index && kinds[head - 1] == .keyword(.do)))
                if openDoCount == 0 || inStatementPosition {
                    nestedLoopKeywords.insert(index)
                } else {
                    openDoCount -= 1
                }
            default:
                break
            }
        }

        if openDoCount > 0 { result.followingConditions.insert(kinds.count) }
        return result
    }

    private static func statementPrefixStart(
        before index: Int, kinds: [TokenKind], openerByCloser: [Int: Int]
    ) -> Int {
        var head = index
        while head >= 2 {
            if kinds[head - 1] == .symbol(.at) {
                head -= 2
                continue
            }
            var name = head - 1
            if let opener = openerByCloser[name], opener > 0, kinds[name] != .symbol(.rBrace) {
                name = opener - 1
                if kinds[name] == .symbol(.at) {
                    head = name
                    continue
                }
            }
            while name >= 2, kinds[name - 1] == .symbol(.dot) {
                name -= 2
            }
            guard name >= 1, kinds[name - 1] == .symbol(.at) else { break }
            head = name - 1
        }
        return head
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
                    guard cursor != previousTail.startIndex,
                          previousTail.index(after: cursor) != previousTail.index(before: previousTail.endIndex)
                    else {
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
        guard index > tokens.startIndex, !tokens[index].leadingTrivia.contains(where: { piece in
            if case .newline = piece { return true }
            return false
        }) else { return false }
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
        requireLeanResult(LeanParser.filterTopLevelSemicolons(tokens, diagnostics: diagnostics))
    }

    private static func trailingLambdaTokenWord(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lParen): return 1 << 0
        case .symbol(.rParen): return 1 << 1
        case .symbol(.lBracket): return 1 << 2
        case .symbol(.rBracket): return 1 << 3
        case .symbol(.lBrace): return 1 << 4
        case .symbol(.rBrace): return 1 << 5
        case .symbol(.lessThan): return 1 << 6
        case .symbol(.greaterThan): return 1 << 7
        case .softKeyword(.`init`): return (1 << 8) | (1 << 19)
        case .identifier, .backtickedIdentifier, .softKeyword: return 1 << 8
        case .keyword(.val): return 1 << 9
        case .keyword(.var): return 1 << 10
        case .keyword(.object): return 1 << 11
        case .keyword(.fun): return 1 << 12
        case .keyword(.class): return 1 << 13
        case .keyword(.interface): return 1 << 14
        case .keyword(.try): return 1 << 15
        case .keyword(.do): return 1 << 16
        case .keyword(.when): return 1 << 17
        case .keyword(.suspend): return 1 << 18
        default: return 0
        }
    }

    static func canAcceptTrailingLambda<C: BidirectionalCollection>(on tokens: C) -> Bool where C.Element == Token {
        let words = tokens.map { trailingLambdaTokenWord($0.kind) }
        return requireLeanResult(LeanParser.trailingLambdaAcceptance(words: words))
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
        let declarationTokens = Self.skipLeadingLocalDeclarationLabels(filtered)
        let localDeclAnnotations = annotationsFromTokens(declarationTokens, interner: interner)
        let strippedFiltered = Self.skipLeadingLocalAnnotations(declarationTokens, interner: interner)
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

    func splitTokensIntoStatements(
        _ tokens: [Token], loops: ParsedLoopBoundaries = ParsedLoopBoundaries()
    ) -> [[Token]] {
        guard let groups = leanSplitStatements(tokens, loops: loops) else {
            LeanParser.reportUnavailable(diagnostics, at: tokens.first?.range)
            return []
        }
        return groups
    }

    /// Lean-driven scan: token classes, newline trivia, and the continuation
    /// oracle are host-encoded; the split structure and depth suppression are
    /// decided by the verified Lean scan. The continuation oracle uses the
    /// accumulated current group as `previousTail`, exactly like the original.
    /// The continuation oracle at a newline can use the entire prefix instead
    /// of the current group: all consulted boundaries and prior splits are
    /// top-level, zero-depth points (KUU-4761). Keep each scanner's classifier
    /// separate, and preserve the diagnostic-producing oracle invocation order.
    static func statementScanInput(
        _ tokens: [Token], loops: ParsedLoopBoundaries, diagnostics: DiagnosticEngine?, classify: (TokenKind) -> UInt64
    ) -> [UInt64] {
        func hasLeadingNewline(_ token: Token) -> Bool {
            token.leadingTrivia.contains { piece in
                if case .newline = piece { return true }
                return false
            }
        }
        lazy var recovered = recoverLoops(tokens)
        var input: [UInt64] = [UInt64(tokens.count)]
        input.reserveCapacity(1 + tokens.count)
        for (idx, token) in tokens.enumerated() {
            var word = classify(token.kind)
            if hasLeadingNewline(token) {
                word += 256
                if idx > 0,
                   Self.isContinuationBoundary(
                       previousTail: tokens[0 ... (idx - 1)],
                       nextHead: tokens[idx...],
                       loops: loops,
                       recover: { recovered.oracle(at: idx, beforeWhile: token.kind == .keyword(.while)) },
                       diagnostics: diagnostics
                   )
                {
                    word += 512
                }
            }
            input.append(word)
        }
        return input
    }

    private func leanSplitStatements(_ tokens: [Token], loops: ParsedLoopBoundaries) -> [[Token]]? {
        let input = Self.statementScanInput(tokens, loops: loops, diagnostics: diagnostics, classify: classifyStatementToken)
        guard let ranges = LeanParser.statementRangesScan(input) else { return nil }
        return ranges.map { Array(tokens[$0.0 ..< $0.1]) }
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
        switch LeanParser.scanBalancedDelimiter(
            in: tokens, from: startIndex, open: open, close: close, diagnostics: diagnostics
        ) {
        case let .matched(closeIndex)?:
            return closeIndex + 1
        case let .exhausted(endIndex)?:
            return endIndex
        case .missingOpen?, nil:
            return startIndex
        }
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
