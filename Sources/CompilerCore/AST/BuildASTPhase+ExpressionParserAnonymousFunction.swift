
extension BuildASTPhase.ExpressionParser {
    func isAnonymousFunctionLiteralStart(from offset: Int = 0) -> Bool {
        let startIndex = index + offset
        guard startIndex >= tokens.startIndex, startIndex < tokens.endIndex else {
            return false
        }
        return Self.isAnonymousFunctionLiteralStart(tokens: tokens, at: startIndex)
    }

    private static func anonymousFunctionTokenWord(_ token: Token) -> UInt64 {
        switch token.kind {
        case .keyword(.fun): return 1 << 0
        case .symbol(.lParen): return 1 << 1
        case .symbol(.rParen): return 1 << 2
        case .symbol(.lBracket): return 1 << 3
        case .symbol(.rBracket): return 1 << 4
        case .symbol(.lessThan): return 1 << 5
        case .symbol(.greaterThan): return 1 << 6
        case .symbol(.dot): return 1 << 7
        case .symbol(.questionDot): return 1 << 8
        case .symbol(.lBrace): return 1 << 9
        case .symbol(.rBrace): return 1 << 10
        case .symbol(.semicolon): return 1 << 11
        case .symbol(.assign): return 1 << 12
        case .symbol(.question): return 1 << 14
        default:
            return token.kind.isLabelName ? 1 << 13 : 0
        }
    }

    static func isAnonymousFunctionLiteralStart<Tokens: Collection>(
        tokens: Tokens,
        at startIndex: Tokens.Index
    ) -> Bool where Tokens.Element == Token {
        guard startIndex != tokens.endIndex else {
            return false
        }
        var words: [UInt64] = []
        var cursor = startIndex
        // Protected by ParserProofs.afStartsAnonymousFunction_prefix_window:
        // the Lean decision is unchanged by dropping any suffix after 4298 words.
        while cursor != tokens.endIndex, words.count < 4298 {
            words.append(anonymousFunctionTokenWord(tokens[cursor]))
            cursor = tokens.index(after: cursor)
        }
        return requireLeanResult(LeanParser.anonymousFunctionStart(words: words))
    }

    func contextParameterAnonymousFunctionOffset() -> Int? {
        guard let offset = LeanParser.contextParameterFunctionOffset(
            in: tokens[index...], diagnostics: diagnostics
        ), isAnonymousFunctionLiteralStart(from: offset) else {
            return nil
        }
        // An empty context() call can end at a newline; keep the existing
        // same-line malformed contextual prefix diagnostic.
        if offset >= 3, tokens[index + 1].kind == .symbol(.lParen),
           tokens[index + 2].kind == .symbol(.rParen),
           tokens[(index + 3)...(index + offset)].contains(where: { $0.leadingTrivia.contains(.newline) })
        {
            return nil
        }
        return offset
    }

    /// Unlike a lambda literal, an unlabeled `return` inside an anonymous
    /// function always returns from the anonymous function itself — never a
    /// non-local return to an enclosing named function — regardless of
    /// whether the anonymous function ends up inlined into a higher-order
    /// call. `.localFunDecl` already gets this right (its own Sema/KIR
    /// lowering resets the return target to itself), so this desugars to a
    /// synthetic local function declaration plus a bound callable reference
    /// to it, wrapped in a block so the synthetic name's scope doesn't leak
    /// into the surrounding expression:
    ///
    ///     fun(x: Int): Int { return x * 2 }
    ///     // desugars to (with a fresh, unspellable synthetic name):
    ///     { fun __AnonymousFunction_7_142(x: Int): Int { return x * 2 }; ::__AnonymousFunction_7_142 }
    ///
    /// Block and plain expression bodies reuse local-function semantics.
    ///
    /// A `label@ fun(...)` prefix reuses the label as the synthetic function
    /// name so `return@label` resolves like a function-name labeled return.
    func parseAnonymousFunctionLiteral(functionOffset: Int = 0, label: InternedString? = nil) -> ExprID? {
        let expressionStartIndex = index
        let functionStartIndex = index + functionOffset

        var lParenIndex: Int?
        var scanCursor = functionStartIndex + 1
        var scanDepth = 0
        while scanCursor < tokens.endIndex {
            let tok = tokens[scanCursor]
            switch tok.kind {
            case .symbol(.lParen):
                if scanDepth == 0 {
                    lParenIndex = scanCursor
                    break
                }
                scanDepth += 1
            case .symbol(.rParen), .symbol(.rBracket), .symbol(.greaterThan):
                scanDepth -= 1
            case .symbol(.lBracket), .symbol(.lessThan):
                scanDepth += 1
            case .symbol(.lBrace), .symbol(.rBrace), .symbol(.semicolon), .symbol(.assign):
                if scanDepth == 0 { break }
            default:
                break
            }
            if lParenIndex != nil { break }
            scanCursor += 1
        }
        guard let lParenIndex else {
            return nil
        }

        index = lParenIndex
        let funToken = tokens[functionStartIndex]
        if lParenIndex > functionStartIndex + 1,
           tokens[functionStartIndex + 1].kind == .symbol(.lessThan) {
            diagnostics?.error(
                "KSWIFTK-PARSE-0001",
                "type parameters are prohibited here.",
                range: tokens[functionStartIndex + 1].range
            )
        }
        skipBalanced(open: .lParen, close: .rParen)

        if matches(.symbol(.colon)) {
            _ = consume()
            var depth = BuildASTPhase.BracketDepth()
            var previousKind: TokenKind?
            var sawAnnotation = false
            typeScan: while let token = current() {
                if depth.isAtTopLevel {
                    switch token.kind {
                    case .symbol(.lBrace), .symbol(.assign),
                         .symbol(.rParen), .symbol(.rBracket), .symbol(.rBrace),
                         .symbol(.semicolon), .symbol(.comma), .eof:
                        break typeScan
                    case .identifier, .backtickedIdentifier, .softKeyword:
                        let followsAnnotationArgs = sawAnnotation
                            && previousKind == .symbol(.rParen)
                        if let previousKind,
                           !Self.isAnonymousFunctionTypeConnector(previousKind),
                           !followsAnnotationArgs {
                            break typeScan
                        }
                    case .keyword(.suspend), .keyword(.dynamic):
                        if previousKind != nil {
                            break typeScan
                        }
                    case .keyword:
                        break typeScan
                    default:
                        break
                    }
                }
                if token.kind == .symbol(.at) {
                    sawAnnotation = true
                }
                depth.track(token.kind)
                previousKind = token.kind
                _ = consume()
            }
        }

        let expressionBody: ExprID?
        let headerEndIndex = index
        if matches(.symbol(.assign)) {
            _ = consume()
            guard let body = parseExpression(minPrecedence: 0) else {
                index = expressionStartIndex
                return nil
            }
            expressionBody = body
        } else if matches(.symbol(.lBrace)) {
            skipBalanced(open: .lBrace, close: .rBrace)
            expressionBody = nil
        } else {
            expressionBody = nil
        }
        let endIndex = index

        let syntheticName = label ?? interner.intern(
            "__AnonymousFunction_\(funToken.range.start.file.rawValue)_\(funToken.range.start.offset)"
        )
        let nameToken = Token(kind: .identifier(syntheticName), range: funToken.range)
        var synthTokens = Array(tokens[expressionStartIndex..<functionStartIndex])
        synthTokens.append(contentsOf: tokens[functionStartIndex..<lParenIndex])
        synthTokens.append(nameToken)
        synthTokens.append(contentsOf: tokens[lParenIndex..<(expressionBody == nil ? endIndex : headerEndIndex)])

        let phase = BuildASTPhase(diagnostics: diagnostics)
        guard let localFunExprID = phase.parseLocalFunDeclExpr(
            from: synthTokens, interner: interner, astArena: astArena,
            bodyOverride: expressionBody.flatMap { body in
                astArena.exprRange(body).map { .expr(body, $0) }
            },
            isAnonymousFunction: true
        ) else {
            index = expressionStartIndex
            return nil
        }
        astArena.markAnonymousFunction(localFunExprID)
        if label != nil {
            astArena.markLabeledAnonymousFunction(localFunExprID)
        }

        let range = SourceRange(start: tokens[expressionStartIndex].range.start, end: tokens[endIndex - 1].range.end)
        let callableRefID = astArena.appendExpr(.callableRef(receiver: nil, member: syntheticName, range: range))
        let function = astArena.appendExpr(.blockExpr(statements: [localFunExprID], trailingExpr: callableRefID, range: range))
        astArena.markAnonymousFunction(localFunExprID)
        astArena.markAnonymousFunction(function)
        return function
    }

    private static func isAnonymousFunctionTypeConnector(_ kind: TokenKind) -> Bool {
        switch kind {
        case .symbol(.dot), .symbol(.questionDot), .symbol(.arrow),
             .symbol(.lessThan), .symbol(.at), .keyword(.suspend),
             .softKeyword(.context):
            return true
        default:
            return false
        }
    }

}
