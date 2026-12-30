extension KotlinParser {
    func parseLeadingDeclarationPrefix(into children: inout [SyntaxChild], range: inout RangeAccumulator) {
        consumeLeadingPrefix(.declaration, into: &children, range: &range)
    }

    func consumeLeadingPrefix(
        _ mode: LeanParser.LeadingPrefixMode,
        into children: inout [SyntaxChild],
        range: inout RangeAccumulator
    ) {
        guard let result = LeanParser.scanLeadingPrefix(self, mode: mode) else { return }
        appendScannedLeadingPrefix(result.consumed, recovered: result.recovered, into: &children, range: &range)
    }

    func appendScannedLeadingPrefix(
        _ consumed: Int, recovered: Bool, into children: inout [SyntaxChild], range: inout RangeAccumulator
    ) {
        for _ in 0 ..< consumed {
            _ = consumeToken(into: &children, range: &range)
        }
        if recovered {
            let missingRange = zeroWidthRange(at: stream.peek())
            diagnostics.error(
                "KSWIFTK-PARSE-0001", "Expected ')' to close annotation arguments.",
                range: missingRange
            )
            let missing = Token(kind: .missing(expected: .symbol(.rParen)), range: missingRange)
            children.append(.token(arena.appendToken(missing)))
            range.append(missingRange)
        }
    }

    func isAnnotationUseSiteTarget(_ token: Token) -> Bool {
        switch token.kind {
        case let .softKeyword(soft):
            return SoftKeyword.useSiteTargets.contains(soft)
        case let .identifier(id), let .backtickedIdentifier(id):
            return SoftKeyword.useSiteTargetNames.contains(interner.resolve(id))
        case let .keyword(keyword):
            return SoftKeyword.useSiteTargetNames.contains(keyword.rawValue)
        default:
            return false
        }
    }

    func isReceiverUseSiteTarget(_ token: Token) -> Bool {
        switch token.kind {
        case .softKeyword(.receiver):
            return true
        case let .identifier(id), let .backtickedIdentifier(id):
            return interner.resolve(id) == "receiver"
        case let .keyword(keyword):
            return keyword.rawValue == "receiver"
        default:
            return false
        }
    }

    func parseBalancedGroup(
        opening: Symbol,
        closing: Symbol,
        allowsValueParameters: Bool = false,
        allowsWhenSubjectVariable: Bool = false
    ) -> NodeID {
        parseBalancedGroupWithCompletion(
            opening: opening, closing: closing, allowsValueParameters: allowsValueParameters,
            allowsWhenSubjectVariable: allowsWhenSubjectVariable
        ).node
    }

    func parseBalancedGroupWithCompletion(
        opening: Symbol,
        closing: Symbol,
        allowsValueParameters: Bool = false,
        allowsWhenSubjectVariable: Bool = false
    ) -> (node: NodeID, completed: Bool) {
        guard let result = LeanParser.scanBalancedGroup(
            self, opening: opening, closing: closing, allowsValueParameters: allowsValueParameters,
            allowsWhenSubjectVariable: allowsWhenSubjectVariable
        ) else {
            reportUnavailableLeanParser()
            return (arena.appendNode(kind: .statement, range: invalidRange, []), false)
        }
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        for _ in 0 ..< result.consumed {
            _ = consumeToken(into: &children, range: &range)
        }
        if result.unterminated {
            diagnostics.warning(
                "KSWIFTK-PARSE-0004",
                "Unterminated '\(opening.rawValue)' group.",
                range: stream.peek().rangeIfAvailable
            )
        }
        let node = arena.appendNode(kind: .statement, range: range.value ?? invalidRange, children)
        // The missing-open scan result consumes zero tokens; recovery and EOF are unterminated.
        return (node, result.consumed > 0 && !result.unterminated)
    }

    func consumeIf(expected: TokenKind, into children: inout [SyntaxChild], range: inout RangeAccumulator, code: String) {
        if stream.peek().kind == expected {
            _ = consumeToken(into: &children, range: &range)
            return
        }
        insertMissingToken(expected: expected, into: &children, range: &range, code: code, message: "Expected \(expected).")
    }

    func consumeIfSymbol(_ symbol: Symbol, into children: inout [SyntaxChild], range: inout RangeAccumulator) -> Bool {
        if case .symbol(symbol) = stream.peek().kind {
            _ = consumeToken(into: &children, range: &range)
            return true
        }
        return false
    }

    func consumeToken(into children: inout [SyntaxChild], range: inout RangeAccumulator) -> Token {
        let token = stream.advance()
        let tokenID = arena.appendToken(token)
        let child: SyntaxChild = .token(tokenID)
        children.append(child)
        range.append(token.range)
        if token.kind != .eof {
            lastConsumedToken = token
        }
        return token
    }

    func childRange(_ child: SyntaxChild) -> SourceRange {
        switch child {
        case let .token(tokenID):
            guard let token = arena.token(tokenID) else { return invalidRange }
            return token.range
        case let .node(nodeID):
            return arena.node(nodeID).range
        }
    }

    func shouldStopStatementBefore(_ token: Token, inBlock: Bool) -> Bool {
        if isLabelStart { return false }
        return LeanParser.shouldStopStatementBefore(
            token,
            inBlock: inBlock,
            hasLeadingNewline: hasLeadingNewline(token),
            diagnostics: diagnostics
        )
    }

    var isLabelStart: Bool {
        LeanParser.isLabelStart(self)
    }

    static func isDeclarationModifierKeyword(_ keyword: Keyword) -> Bool {
        switch keyword {
        case .public, .private, .internal, .protected, .open, .abstract, .sealed, .data, .annotation,
             .inner, .expect, .actual, .const, .lateinit, .override, .final, .crossinline, .noinline, .tailrec,
             .inline, .suspend, .operator, .infix, .external, .value, .vararg:
            true
        default:
            false
        }
    }

    static func isDeclarationKeyword(_ keyword: Keyword) -> Bool {
        if Self.isDeclarationModifierKeyword(keyword) {
            return true
        }
        switch keyword {
        // `import` is only a directive at compilation-unit level; inside
        // blocks it is an ordinary identifier (KUU-4363).
        case .class, .object, .interface, .fun, .val, .var, .typealias, .enum, .package, .companion:
            return true
        default:
            return false
        }
    }

    func isDeclarationStart(_ kind: TokenKind) -> Bool {
        LeanParser.isBareDeclarationStart(self, kind: kind)
    }

    func isIdentifierLike(_ kind: TokenKind) -> Bool {
        kind.isLabelName
    }

    func hasLeadingNewline(_ token: Token) -> Bool {
        token.leadingTrivia.contains(.newline)
    }

    func zeroWidthRange(at token: Token) -> SourceRange {
        let loc = token.range.start
        return SourceRange(start: loc, end: loc)
    }

    func insertMissingToken(
        expected: TokenKind,
        into children: inout [SyntaxChild],
        range: inout RangeAccumulator,
        code: String,
        message: String,
        severity: DiagnosticSeverity = .warning
    ) {
        let missingRange = zeroWidthRange(at: stream.peek())
        switch severity {
        case .error:
            diagnostics.error(code, message, range: missingRange)
        case .warning:
            diagnostics.warning(code, message, range: missingRange)
        case .note:
            diagnostics.note(code, message, range: missingRange)
        case .info:
            diagnostics.info(code, message, range: missingRange)
        }
        let missingToken = Token(kind: .missing(expected: expected), range: missingRange)
        let tokenID = arena.appendToken(missingToken)
        children.append(.token(tokenID))
        range.append(missingRange)
    }

    func skipToSynchronizationPoint(
        inBlock: Bool,
        into children: inout [SyntaxChild],
        range: inout RangeAccumulator
    ) {
        let skippedCount = requireLeanResult(LeanParser.recoverySkipCount(self, inBlock: inBlock))
        consumeSkippedTokens(skippedCount, into: &children, range: &range)
    }

    func consumeSkippedTokens(_ skippedCount: Int, into children: inout [SyntaxChild], range: inout RangeAccumulator) {
        guard skippedCount > 0 else { return }
        let skippedStart = stream.peek().range
        for _ in 0..<skippedCount {
            _ = consumeToken(into: &children, range: &range)
        }
        diagnostics.error(
            "KSWIFTK-PARSE-0006",
            "Skipped \(skippedCount) unexpected token(s).",
            range: skippedStart
        )
    }

    func endsWithPendingInfixOperator(_ children: [SyntaxChild]) -> Bool {
        requireLeanResult(LeanParser.pendingInfixScan(self, children: children)).accepted
    }

    static func endsWithPendingInfixOperator<C: BidirectionalCollection>(
        _ tokens: C, diagnostics: DiagnosticEngine? = nil
    ) -> Bool
        where C.Element == Token
    {
        requireLeanResult(LeanParser.pendingInfixScan(tokens, diagnostics: diagnostics)).accepted
    }

    func endsWithControlFlowCondition(_ children: [SyntaxChild]) -> Bool {
        LeanParser.endsWithControlFlowCondition(self, children: children)
            && !Self.endsWithCatchCall(flattenedTokens(children))
    }

    static func endsWithControlFlowCondition<C: BidirectionalCollection>(
        _ tokens: C, diagnostics: DiagnosticEngine? = nil
    ) -> Bool where C.Element == Token {
        LeanParser.endsWithControlFlowCondition(tokens, diagnostics: diagnostics)
            && !endsWithCatchCall(tokens)
    }

    static func endsWithCatchCall<C: BidirectionalCollection>(_ tokens: C) -> Bool where C.Element == Token {
        var index = tokens.endIndex
        var depth = 0
        while index != tokens.startIndex {
            tokens.formIndex(before: &index)
            switch tokens[index].kind {
            case .symbol(.rParen):
                depth += 1
            case .symbol(.lParen):
                depth -= 1
            default:
                if depth == 0 { return false }
            }
            if depth == 0 { break }
        }
        guard index != tokens.startIndex else { return false }
        tokens.formIndex(before: &index)
        return tokens[index].kind == .keyword(.catch) && !endsWithOpenTryBlock(tokens[..<index])
    }

    static func endsWithOpenTryBlock<C: BidirectionalCollection>(_ tokens: C) -> Bool where C.Element == Token {
        var index = tokens.endIndex
        func previous() -> TokenKind? {
            guard index != tokens.startIndex else { return nil }
            tokens.formIndex(before: &index)
            return tokens[index].kind
        }
        func skipGroup(opening: TokenKind, closing: TokenKind) -> Bool {
            var depth = 1
            while let kind = previous() {
                if kind == closing {
                    depth += 1
                } else if kind == opening {
                    depth -= 1
                    if depth == 0 { return true }
                }
            }
            return false
        }
        guard previous() == .symbol(.rBrace),
              skipGroup(opening: .symbol(.lBrace), closing: .symbol(.rBrace))
        else {
            return false
        }
        switch previous() {
        case .keyword(.try):
            return true
        case .symbol(.rParen):
            return skipGroup(opening: .symbol(.lParen), closing: .symbol(.rParen))
                && previous() == .keyword(.catch)
                && previous() == .symbol(.rBrace)
        default:
            return false
        }
    }

    func flattenedTokens(_ children: [SyntaxChild]) -> [Token] {
        var tokens: [Token] = []
        var pending: [SyntaxChild] = children.reversed()
        while let child = pending.popLast() {
            switch child {
            case let .token(id):
                if let token = arena.token(id) { tokens.append(token) }
            case let .node(id):
                pending.append(contentsOf: arena.children(of: id).reversed())
            }
        }
        return tokens
    }

    var invalidRange: SourceRange {
        SourceRange(
            start: SourceLocation(file: FileID.invalid, offset: 0),
            end: SourceLocation(file: FileID.invalid, offset: 0)
        )
    }

    /// Bracket nesting tracked while flat-scanning tokens. Unmatched closers
    /// clamp at zero so one-sided groups cannot drive a count negative. Each
    /// loop reads only the counters it needs: `isTopLevel` deliberately
    /// excludes `angle`, because an unmatched `<`/`>` may be a comparison
    /// operator rather than a type-argument list.
    struct BracketDepth {
        var angle = 0
        var paren = 0
        var bracket = 0
        var brace = 0
        /// Open `${ ... }` string-template groups. A newline inside a template
        /// expression is never a statement boundary, so boundary checks gate
        /// on `template == 0` — but `isTopLevel` deliberately excludes it: a
        /// `{` inside a template must still reach the block/`when`-body
        /// parser like one inside `(`.
        var template = 0

        var isTopLevel: Bool {
            paren == 0 && bracket == 0 && brace == 0
        }

        mutating func track(_ kind: TokenKind) {
            switch kind {
            case .symbol(.lessThan): angle += 1
            case .symbol(.greaterThan): angle = max(0, angle - 1)
            case .symbol(.lParen): paren += 1
            case .symbol(.rParen): paren = max(0, paren - 1)
            case .symbol(.lBracket): bracket += 1
            case .symbol(.rBracket): bracket = max(0, bracket - 1)
            case .symbol(.lBrace): brace += 1
            case .symbol(.rBrace): brace = max(0, brace - 1)
            case .templateExprStart: template += 1
            case .templateExprEnd: template = max(0, template - 1)
            default: break
            }
        }
    }
}

/// Tracks a `by` delegate expression while flat-scanning class/object headers
/// and property initializers containing object literals, so a top-level `{`
/// can be classified as part of the delegate expression — the body of `when`,
/// `if`/`else`, `try`/`catch`/`finally`, or `do`, an object literal's body, or a
/// lambda directly after `by` — versus the declaration's own body. kotlinc
/// never parses a trailing lambda in this position: `C by run { x }` reports
/// "function invocation 'run(...)' expected" and treats the brace as the class body.
struct DelegateExpressionBraceTracker {
    private(set) var sawBy = false
    private(set) var objectPendingBody = false
    private var previous: TokenKind?
    private var parenFollowsControlKeyword: [Bool] = []
    private var closedParenFollowsControlKeyword = false

    mutating func note(_ kind: TokenKind, atTopLevel: Bool) {
        if atTopLevel {
            if kind == .softKeyword(.by) {
                sawBy = true
            } else if kind == .symbol(.comma), !objectPendingBody {
                sawBy = false
            }
            if sawBy, kind == .keyword(.object) {
                objectPendingBody = true
            }
            if objectPendingBody, kind == .symbol(.lBrace) {
                objectPendingBody = false
            }
        }
        if sawBy {
            switch kind {
            case .symbol(.lParen):
                parenFollowsControlKeyword.append(Self.isBraceBodiedControlKeyword(previous))
            case .symbol(.rParen):
                closedParenFollowsControlKeyword = parenFollowsControlKeyword.popLast() ?? false
            default:
                break
            }
        }
        previous = kind
    }

    mutating func reset() {
        self = DelegateExpressionBraceTracker()
    }

    func braceContinuesDelegateExpression() -> Bool {
        guard sawBy else { return false }
        if objectPendingBody { return true }
        switch previous {
        case .softKeyword(.by),
             .keyword(.when), .keyword(.if), .keyword(.else),
             .keyword(.try), .keyword(.finally), .keyword(.do),
             .keyword(.object):
            return true
        case .symbol(.rParen):
            return closedParenFollowsControlKeyword
        default:
            return false
        }
    }

    private static func isBraceBodiedControlKeyword(_ kind: TokenKind?) -> Bool {
        switch kind {
        case .keyword(.when), .keyword(.if), .keyword(.catch),
             .keyword(.for), .keyword(.while):
            return true
        default:
            return false
        }
    }
}

extension Token {
    var rangeIfAvailable: SourceRange {
        range
    }
}

struct RangeAccumulator {
    var value: SourceRange?

    mutating func append(_ range: SourceRange) {
        if let current = value {
            value = SourceRange(start: current.start, end: range.end)
        } else {
            value = range
        }
    }
}
