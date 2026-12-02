private enum MultiDollarFollowingByteKind: UInt8 {
    case braced
    case backticked
    case identifierStart
    case other
}

extension KotlinLexer {
    private static let maximumTemplateExpressionNestingDepth = 64

    func scanString(leadingTrivia: [TriviaPiece], start: Int) -> [Token] {
        let openStart = offset
        offset += 1
        var tokens: [Token] = []
        tokens.append(Token(kind: .stringQuote, range: makeRange(start: openStart, end: openStart + 1), leadingTrivia: leadingTrivia))
        var segmentStart = offset

        while offset < byteCount() {
            let ch = byte(at: offset)

            if ch == 0x22 {
                appendSegment(to: &tokens, from: segmentStart, to: offset, leadingTrivia: [])
                tokens.append(Token(kind: .stringQuote, range: makeRange(start: offset, end: offset + 1), leadingTrivia: []))
                offset += 1
                return tokens
            }

            if ch == 0x24, offset + 1 < byteCount(), byte(at: offset + 1) == 0x7B {
                appendSegment(to: &tokens, from: segmentStart, to: offset, leadingTrivia: [])
                let templateStart = offset
                offset += 2
                tokens.append(Token(kind: .templateExprStart, range: makeRange(start: templateStart, end: templateStart + 2), leadingTrivia: []))
                let templateExpr = scanTemplateExpression()
                tokens.append(contentsOf: templateExpr.tokens)
                tokens.append(Token(kind: .templateExprEnd, range: templateExpr.closeRange, leadingTrivia: []))
                segmentStart = offset
                continue
            }

            if ch == 0x24, appendSingleDollarTemplateName(segmentStart: segmentStart, tokens: &tokens) {
                segmentStart = offset
                continue
            }

            if ch == 0x5C {
                if !scanStringEscape(segmentStart: &segmentStart) {
                    break
                }
                continue
            }

            if ch == 0x0A || ch == 0x0D {
                diagnostics.error(
                    "KSWIFTK-LEX-0004",
                    "Unescaped line break in string literal.",
                    range: makeRange(start: offset, end: offset + 1)
                )
                offset += 1
                continue
            }

            offset += 1
        }

        diagnostics.error(
            "KSWIFTK-LEX-0002",
            "Unterminated string literal.",
            range: makeRange(start: start, end: byteCount())
        )
        appendSegment(to: &tokens, from: segmentStart, to: byteCount(), leadingTrivia: [])
        return tokens
    }

    func scanRawString(leadingTrivia: [TriviaPiece], start: Int) -> [Token] {
        let quoteStart = offset
        offset += 3
        var tokens: [Token] = []
        tokens.append(
            Token(
                kind: .rawStringQuote,
                range: makeRange(start: quoteStart, end: quoteStart + 3),
                leadingTrivia: leadingTrivia
            )
        )

        var segmentStart = offset
        while offset + 2 < byteCount() {
            if starts(with: "\"\"\"", at: offset) {
                advanceToRawStringClosingDelimiter()
                break
            }
            if byte(at: offset) == 0x24, offset + 1 < byteCount(), byte(at: offset + 1) == 0x7B {
                appendSegment(to: &tokens, from: segmentStart, to: offset, leadingTrivia: [])
                let templateStart = offset
                offset += 2
                tokens.append(Token(kind: .templateExprStart, range: makeRange(start: templateStart, end: templateStart + 2), leadingTrivia: []))
                let templateExpr = scanTemplateExpression()
                tokens.append(contentsOf: templateExpr.tokens)
                tokens.append(Token(kind: .templateExprEnd, range: templateExpr.closeRange, leadingTrivia: []))
                segmentStart = offset
                continue
            }
            if byte(at: offset) == 0x24, appendSingleDollarTemplateName(segmentStart: segmentStart, tokens: &tokens) {
                segmentStart = offset
                continue
            }
            offset += 1
        }

        if offset + 2 >= byteCount() {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated raw string literal.",
                range: makeRange(start: start, end: byteCount())
            )
            appendSegment(to: &tokens, from: segmentStart, to: byteCount(), leadingTrivia: [])
            return tokens
        }

        appendSegment(to: &tokens, from: segmentStart, to: offset, leadingTrivia: [])
        tokens.append(
            Token(
                kind: .rawStringQuote,
                range: makeRange(start: offset, end: offset + 3),
                leadingTrivia: []
            )
        )
        offset += 3
        return tokens
    }

    private func appendSingleDollarTemplateName(segmentStart: Int, tokens: inout [Token]) -> Bool {
        let start = offset + 1
        guard start < byteCount() else { return false }
        let backticked = byte(at: start) == 0x60
        let width = backticked ? 0 : templateNameWidth(at: start)
        guard backticked || width > 0 else { return false }

        appendSegment(to: &tokens, from: segmentStart, to: offset, leadingTrivia: [])
        tokens.append(Token(kind: .templateSimpleNameStart, range: makeRange(start: offset, end: start), leadingTrivia: []))
        offset = start
        tokens.append(backticked
            ? scanBacktickedIdentifier(leadingTrivia: [], start: start)
            : consumeTemplateName(start: start, width: width, leadingTrivia: []))
        return true
    }

    /// Replays the Lean template-scan event stream: gaps between events are
    /// lexed with the original trivia/`scanNextTokens` loop, brace events emit
    /// brace tokens, and pause events delegate to the recursive string/char/
    /// template scans before the Lean scan is resumed.  Returns nil when the
    /// Lean runtime is unavailable or the input window exceeds the scan cap.
    private func leanScanTemplateExpression(expressionStart: Int) -> (tokens: [Token], closeRange: SourceRange)? {
        let scanCap = 65536
        var scanPos = offset
        var depth = 1
        var tokens: [Token] = []

        while true {
            guard byteCount() - scanPos <= scanCap else { return nil }
            var input: [UInt64] = [UInt64(byteCount() - scanPos), UInt64(scanPos), UInt64(depth)]
            input.reserveCapacity(3 + (byteCount() - scanPos))
            for index in scanPos ..< byteCount() {
                input.append(UInt64(byte(at: index)))
            }
            guard let outcome = LeanParser.templateScan(input) else { return nil }
            guard !outcome.events.isEmpty else { return nil }

            var completed: (tokens: [Token], closeRange: SourceRange)?
            var resume = false
            var eventIndex = 0
            for event in outcome.events {
                eventIndex += 1
                let isLast = eventIndex == outcome.events.count
                // Gap processing: lex opaque content between the current offset
                // and the event position exactly like the original loop.
                var pendingTrivia: [TriviaPiece] = []
                while offset < event.start {
                    let trivia = consumeTrivia()
                    if offset >= event.start {
                        pendingTrivia = trivia
                        break
                    }
                    let scanned = scanNextTokens(leadingTrivia: trivia)
                    if scanned.isEmpty {
                        diagnostics.error(
                            "KSWIFTK-LEX-0001",
                            "Invalid character in template expression.",
                            range: makeRange(start: offset, end: min(offset + 1, byteCount()))
                        )
                        offset += 1
                        continue
                    }
                    tokens.append(contentsOf: scanned)
                }
                guard offset == event.start else { return nil }

                switch event.type {
                case 1:
                    tokens.append(Token(kind: .symbol(.lBrace), range: makeRange(start: event.start, end: event.end), leadingTrivia: pendingTrivia))
                    offset = event.end
                case 2:
                    tokens.append(Token(kind: .symbol(.rBrace), range: makeRange(start: event.start, end: event.end), leadingTrivia: pendingTrivia))
                    offset = event.end
                case 3:
                    guard isLast, outcome.terminal else { return nil }
                    offset = event.end
                    completed = (tokens, makeRange(start: event.start, end: event.end))
                case 4:
                    guard isLast, outcome.terminal else { return nil }
                    diagnostics.error(
                        "KSWIFTK-LEX-0002",
                        "Unterminated template expression.",
                        range: SourceRange(
                            start: SourceLocation(file: file, offset: expressionStart),
                            end: SourceLocation(file: file, offset: byteCount())
                        )
                    )
                    completed = (tokens, SourceRange(
                        start: SourceLocation(file: file, offset: expressionStart),
                        end: SourceLocation(file: file, offset: byteCount())
                    ))
                case 5, 6:
                    guard isLast, !outcome.terminal else { return nil }
                    offset = event.start
                    if event.type == 6 {
                        tokens.append(contentsOf: scanRawString(leadingTrivia: pendingTrivia, start: event.start))
                    } else {
                        tokens.append(contentsOf: scanString(leadingTrivia: pendingTrivia, start: event.start))
                    }
                    resume = true
                case 7:
                    guard isLast, !outcome.terminal else { return nil }
                    offset = event.start
                    tokens.append(scanCharLiteral(leadingTrivia: pendingTrivia, start: event.start))
                    resume = true
                case 8:
                    guard isLast, !outcome.terminal else { return nil }
                    offset = event.start
                    let templateRange = makeRange(start: event.start, end: event.end)
                    offset = event.end
                    var nestedTokens: [Token] = []
                    nestedTokens.append(Token(kind: .templateExprStart, range: templateRange, leadingTrivia: pendingTrivia))
                    let nested = scanTemplateExpression()
                    nestedTokens.append(contentsOf: nested.tokens)
                    nestedTokens.append(Token(kind: .templateExprEnd, range: nested.closeRange, leadingTrivia: []))
                    tokens.append(contentsOf: nestedTokens)
                    resume = true
                default:
                    return nil
                }
                if completed != nil || resume { break }
            }

            if let completed {
                return completed
            }
            guard resume else { return nil }
            scanPos = offset
            depth = outcome.depthAtStop
        }
    }

    func scanTemplateExpression() -> (tokens: [Token], closeRange: SourceRange) {
        let expressionStart = offset
        guard templateExpressionNestingDepth < Self.maximumTemplateExpressionNestingDepth else {
            diagnostics.error(
                "KSWIFTK-LEX-0007",
                "String template nesting exceeds the maximum supported depth of \(Self.maximumTemplateExpressionNestingDepth).",
                range: makeRange(start: expressionStart, end: expressionStart)
            )
            return ([], skipTemplateExpression())
        }

        templateExpressionNestingDepth += 1
        defer { templateExpressionNestingDepth -= 1 }

        if let lean = leanScanTemplateExpression(expressionStart: expressionStart) {
            return lean
        }

        var depth = 1
        var tokens: [Token] = []

        while offset < byteCount(), depth > 0 {
            let leadingTrivia = consumeTrivia()
            if offset >= byteCount() {
                break
            }

            if byte(at: offset) == 0x24, offset + 1 < byteCount(), byte(at: offset + 1) == 0x7B {
                let templateStart = offset
                let templateRange = makeRange(start: templateStart, end: templateStart + 2)
                offset += 2
                var nestedTokens: [Token] = []
                nestedTokens.append(Token(kind: .templateExprStart, range: templateRange, leadingTrivia: leadingTrivia))
                let nested = scanTemplateExpression()
                nestedTokens.append(contentsOf: nested.tokens)
                nestedTokens.append(Token(kind: .templateExprEnd, range: nested.closeRange, leadingTrivia: []))
                tokens.append(contentsOf: nestedTokens)
                continue
            }

            if byte(at: offset) == 0x22 {
                if starts(with: "\"\"\"", at: offset) {
                    tokens.append(contentsOf: scanRawString(leadingTrivia: leadingTrivia, start: offset))
                } else {
                    tokens.append(contentsOf: scanString(leadingTrivia: leadingTrivia, start: offset))
                }
                continue
            }

            if byte(at: offset) == 0x27 {
                tokens.append(scanCharLiteral(leadingTrivia: leadingTrivia, start: offset))
                continue
            }

            if byte(at: offset) == 0x7B {
                tokens.append(Token(
                    kind: .symbol(.lBrace),
                    range: makeRange(start: offset, end: offset + 1),
                    leadingTrivia: leadingTrivia
                ))
                offset += 1
                depth += 1
                continue
            }

            if byte(at: offset) == 0x7D {
                if depth == 1 {
                    let closeRange = makeRange(start: offset, end: offset + 1)
                    offset += 1
                    return (tokens, closeRange)
                }
                tokens.append(Token(
                    kind: .symbol(.rBrace),
                    range: makeRange(start: offset, end: offset + 1),
                    leadingTrivia: leadingTrivia
                ))
                offset += 1
                depth -= 1
                continue
            }

            let scanned = scanNextTokens(leadingTrivia: leadingTrivia)
            if scanned.isEmpty {
                diagnostics.error(
                    "KSWIFTK-LEX-0001",
                    "Invalid character in template expression.",
                    range: makeRange(start: offset, end: min(offset + 1, byteCount()))
                )
                offset += 1
                continue
            }
            tokens.append(contentsOf: scanned)
        }

        diagnostics.error(
            "KSWIFTK-LEX-0002",
            "Unterminated template expression.",
            range: SourceRange(
                start: SourceLocation(file: file, offset: expressionStart),
                end: SourceLocation(file: file, offset: byteCount())
            )
        )
        return (tokens, SourceRange(
            start: SourceLocation(file: file, offset: expressionStart),
            end: SourceLocation(file: file, offset: byteCount())
        ))
    }

    private func skipTemplateExpression() -> SourceRange {
        var braceDepth = 1

        while offset < byteCount() {
            _ = consumeTrivia()
            guard offset < byteCount() else { break }

            let current = byte(at: offset)
            if current == 0x22 || current == 0x27 {
                skipQuotedLiteral(quote: current)
                continue
            }

            if current == 0x7B {
                braceDepth += 1
                offset += 1
                continue
            }

            if current == 0x7D {
                let closeStart = offset
                offset += 1
                braceDepth -= 1
                if braceDepth == 0 {
                    return makeRange(start: closeStart, end: offset)
                }
                continue
            }

            offset += 1
        }

        return makeRange(start: offset, end: offset)
    }

    private func skipQuotedLiteral(quote: UInt8) {
        let isRawString = quote == 0x22 && starts(with: "\"\"\"", at: offset)
        offset += isRawString ? 3 : 1

        while offset < byteCount() {
            if isRawString {
                if starts(with: "\"\"\"", at: offset) {
                    offset += 3
                    return
                }
                offset += 1
            } else {
                let current = byte(at: offset)
                offset += 1
                if current == 0x5C, offset < byteCount() {
                    offset += 1
                } else if current == quote {
                    return
                }
            }
        }
    }

    func scanMultiDollarString(leadingTrivia: [TriviaPiece], start: Int, dollarCount: Int) -> [Token] {
        let openStart = offset
        offset += dollarCount + 1
        var tokens: [Token] = []
        tokens.append(
            Token(
                kind: .multiDollarStringQuote(dollarCount: dollarCount),
                range: makeRange(start: openStart, end: openStart + dollarCount + 1),
                leadingTrivia: leadingTrivia
            )
        )
        var segmentStart = offset

        while offset < byteCount() {
            let ch = byte(at: offset)

            if ch == 0x22 {
                appendSegment(to: &tokens, from: segmentStart, to: offset, leadingTrivia: [])
                tokens.append(
                    Token(
                        kind: .multiDollarStringQuote(dollarCount: dollarCount),
                        range: makeRange(start: offset, end: offset + 1),
                        leadingTrivia: []
                    )
                )
                offset += 1
                return tokens
            }

            if ch == 0x24 {
                scanDollarInterpolation(dollarCount: dollarCount, segmentStart: &segmentStart, tokens: &tokens)
                continue
            }

            if ch == 0x5C {
                if !scanStringEscape(segmentStart: &segmentStart) {
                    break
                }
                continue
            }

            if ch == 0x0A || ch == 0x0D {
                diagnostics.error(
                    "KSWIFTK-LEX-0004",
                    "Unescaped line break in string literal.",
                    range: makeRange(start: offset, end: offset + 1)
                )
                offset += 1
                continue
            }

            offset += 1
        }

        diagnostics.error(
            "KSWIFTK-LEX-0002",
            "Unterminated string literal.",
            range: makeRange(start: start, end: byteCount())
        )
        appendSegment(to: &tokens, from: segmentStart, to: byteCount(), leadingTrivia: [])
        return tokens
    }

    private func scanDollarInterpolation(dollarCount: Int, segmentStart: inout Int, tokens: inout [Token]) {
        let dollarStart = offset
        let consecutiveDollars = countConsecutiveDollars(at: offset)
        let afterDollars = offset + consecutiveDollars
        let followingByteKind: MultiDollarFollowingByteKind
        if afterDollars >= byteCount() {
            followingByteKind = .other
        } else if byte(at: afterDollars) == 0x7B {
            followingByteKind = .braced
        } else if byte(at: afterDollars) == 0x60 {
            followingByteKind = .backticked
        } else if templateIdentifierScalarByteLength(at: afterDollars, isStart: true) != nil {
            followingByteKind = .identifierStart
        } else {
            followingByteKind = .other
        }

        guard let decision = LeanParser.multiDollarInterpolation(
            requiredWidth: dollarCount,
            consecutiveDollars: consecutiveDollars,
            followingByteKind: followingByteKind.rawValue
        ) else {
            diagnostics.error(
                "KSWIFTK-LEX-0008",
                "Unable to run the bundled Lean lexer.",
                range: makeRange(start: dollarStart, end: afterDollars)
            )
            offset = afterDollars
            return
        }

        switch decision.kind {
        case .literal:
            offset = dollarStart + decision.consumedLength
        case .expression:
            let templateStart = dollarStart + decision.literalDollars
            appendSegment(to: &tokens, from: segmentStart, to: templateStart, leadingTrivia: [])
            let consumedEnd = dollarStart + decision.consumedLength
            offset = consumedEnd
            tokens.append(
                Token(
                    kind: .templateExprStart,
                    range: makeRange(start: templateStart, end: consumedEnd),
                    leadingTrivia: []
                )
            )
            let templateExpr = scanTemplateExpression()
            tokens.append(contentsOf: templateExpr.tokens)
            tokens.append(Token(kind: .templateExprEnd, range: templateExpr.closeRange, leadingTrivia: []))
            segmentStart = offset
        case .simpleName:
            let templateStart = dollarStart + decision.literalDollars
            appendSegment(to: &tokens, from: segmentStart, to: templateStart, leadingTrivia: [])
            let consumedEnd = dollarStart + decision.consumedLength
            tokens.append(
                Token(
                    kind: .templateSimpleNameStart,
                    range: makeRange(start: templateStart, end: consumedEnd),
                    leadingTrivia: []
                )
            )
            offset = consumedEnd
            if byte(at: offset) == 0x60 {
                tokens.append(scanBacktickedIdentifier(leadingTrivia: [], start: offset))
                segmentStart = offset
                return
            }
            if let templateName = scanTemplateName(leadingTrivia: [], start: offset) {
                tokens.append(templateName)
                segmentStart = offset
                return
            }
            segmentStart = offset
        }
    }

    @discardableResult
    private func scanStringEscape(segmentStart: inout Int) -> Bool {
        if offset + 1 >= byteCount() {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated string escape.",
                range: makeRange(start: offset, end: byteCount())
            )
            return false
        }
        let escaped = byte(at: offset + 1)
        if escaped == 0x75 {
            switch scanUnicodeEscape(escapeStart: offset + 1) {
            case let .success(unicode):
                offset += 1 + unicode.length
                return true
            case .invalidInput:
                let missingEnd = min(offset + 12, byteCount())
                diagnostics.error(
                    "KSWIFTK-LEX-0003",
                    "Invalid unicode escape sequence in string literal.",
                    range: makeRange(start: offset, end: missingEnd)
                )
                if offset + 6 <= byteCount() {
                    offset += 6
                } else {
                    offset += 2
                }
                segmentStart = offset
                return true
            case .unavailable:
                reportUnavailableLeanLexer(at: makeRange(start: offset, end: min(offset + 6, byteCount())))
                if offset + 6 <= byteCount() {
                    offset += 6
                } else {
                    offset += 2
                }
                segmentStart = offset
                return true
            }
        }
        if scalarValue(forEscape: escaped) == nil {
            diagnostics.error(
                "KSWIFTK-LEX-0003",
                "Invalid escape sequence in string literal.",
                range: makeRange(start: offset, end: min(offset + 2, byteCount()))
            )
            offset += 2
            segmentStart = offset
            return true
        }
        offset += 2
        return true
    }

    func scanMultiDollarRawString(leadingTrivia: [TriviaPiece], start: Int, dollarCount: Int) -> [Token] {
        let quoteStart = offset
        offset += dollarCount + 3
        var tokens: [Token] = []
        tokens.append(
            Token(
                kind: .multiDollarRawStringQuote(dollarCount: dollarCount),
                range: makeRange(start: quoteStart, end: quoteStart + dollarCount + 3),
                leadingTrivia: leadingTrivia
            )
        )

        var segmentStart = offset
        while offset + 2 < byteCount() {
            if starts(with: "\"\"\"", at: offset) {
                advanceToRawStringClosingDelimiter()
                break
            }

            if byte(at: offset) == 0x24 {
                scanDollarInterpolation(dollarCount: dollarCount, segmentStart: &segmentStart, tokens: &tokens)
                continue
            }

            offset += 1
        }

        if offset + 2 >= byteCount() {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated raw string literal.",
                range: makeRange(start: start, end: byteCount())
            )
            appendSegment(to: &tokens, from: segmentStart, to: byteCount(), leadingTrivia: [])
            return tokens
        }

        appendSegment(to: &tokens, from: segmentStart, to: offset, leadingTrivia: [])
        tokens.append(
            Token(
                kind: .multiDollarRawStringQuote(dollarCount: dollarCount),
                range: makeRange(start: offset, end: offset + 3),
                leadingTrivia: []
            )
        )
        offset += 3
        return tokens
    }

    private func advanceToRawStringClosingDelimiter() {
        var runEnd = offset + 3
        while runEnd < byteCount(), byte(at: runEnd) == 0x22 {
            runEnd += 1
        }
        offset = runEnd - 3
    }

    func appendSegment(to tokens: inout [Token], from: Int, to: Int, leadingTrivia: [TriviaPiece]) {
        if from >= to {
            return
        }
        let segmentText = text(from: from ..< to)
        tokens.append(
            Token(
                kind: .stringSegment(interner.intern(segmentText)),
                range: makeRange(start: from, end: to),
                leadingTrivia: leadingTrivia
            )
        )
    }
}
