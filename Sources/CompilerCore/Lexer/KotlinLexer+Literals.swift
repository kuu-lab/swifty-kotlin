extension KotlinLexer {
    func scanNumber(leadingTrivia: [TriviaPiece], start: Int) -> Token {
        if let scan = LeanParser.scanNumericLiteral(bytes, start: start, cursor: offset) {
            for diag in scan.diags {
                let (code, message) = numericScanDiagnostic(variant: diag.variant)
                diagnostics.error(code, message, range: makeRange(start: diag.start, end: diag.end))
            }
            offset = scan.endPos
            let literal = text(from: start ..< scan.endPos)
            return Token(
                kind: numericScanTokenKind(scan.kind, literal),
                range: makeRange(start: start, end: scan.endPos),
                leadingTrivia: leadingTrivia
            )
        }
        var cursor = offset
        var hasDot = false
        var hasExponent = false
        var parsedPrefix = false
        var isHexOrBin = false

        (parsedPrefix, isHexOrBin) = scanNumberPrefix(cursor: &cursor, start: start)

        if !parsedPrefix {
            scanDecimalDigits(cursor: &cursor, start: start, hasDot: &hasDot)
        }

        if !parsedPrefix && cursor < byteCount() && (byte(at: cursor) == 0x45 || byte(at: cursor) == 0x65) {
            hasExponent = true
            cursor += 1
            if cursor < byteCount(), byte(at: cursor) == 0x2B || byte(at: cursor) == 0x2D {
                cursor += 1
            }
            _ = scanPrefixedDigits(cursor: &cursor, isDigit: isDigit, rangeStart: start)
        }

        if !parsedPrefix, !hasDot, !hasExponent {
            var digitCount = 0
            var index = start
            while index < cursor {
                if isDigit(byte(at: index)) {
                    digitCount += 1
                }
                index += 1
            }
            if digitCount > 1, byte(at: start) == 0x30 {
                diagnostics.error(
                    "KSWIFTK-LEX-0005",
                    "Leading zeros are not allowed in integer literals.",
                    range: makeRange(start: start, end: cursor)
                )
            }
        }

        let suffix = cursor < byteCount() ? byte(at: cursor) : nil
        var textEnd = cursor

        // Unsigned suffixes: u/U (UInt) or uL/UL (ULong). Must be checked before L.
        if suffix == 0x75 || suffix == 0x55 {
            if hasDot || hasExponent {
                diagnostics.error(
                    "KSWIFTK-LEX-0003",
                    "Unsigned suffix 'u'/'U' is not allowed on floating-point literals.",
                    range: makeRange(start: cursor, end: cursor + 1)
                )
            }
            textEnd = cursor + 1
            let nextChar = textEnd < byteCount() ? byte(at: textEnd) : nil
            if nextChar == 0x4C || nextChar == 0x6C {
                if nextChar == 0x6C {
                    diagnostics.error(
                        "KSWIFTK-LEX-0003",
                        "Use uppercase 'L' for ULong suffix; lowercase 'l' is not allowed.",
                        range: makeRange(start: textEnd, end: textEnd + 1)
                    )
                }
                textEnd += 1
                return makeNumericToken(kind: TokenKind.ulongLiteral, start: start, end: textEnd, leadingTrivia: leadingTrivia)
            }
            return makeNumericToken(kind: TokenKind.uintLiteral, start: start, end: textEnd, leadingTrivia: leadingTrivia)
        } else if suffix == 0x4C {
            if hasDot || hasExponent {
                diagnostics.error(
                    "KSWIFTK-LEX-0003",
                    "Long suffix 'L' is not allowed on floating-point literals.",
                    range: makeRange(start: cursor, end: cursor + 1)
                )
            }
            textEnd = cursor + 1
            return makeNumericToken(kind: TokenKind.longLiteral, start: start, end: textEnd, leadingTrivia: leadingTrivia)
        } else if suffix == 0x6C {
            diagnostics.error(
                "KSWIFTK-LEX-0003",
                "Use uppercase 'L' for Long suffix; lowercase 'l' is not allowed.",
                range: makeRange(start: cursor, end: cursor + 1)
            )
            if hasDot || hasExponent {
                diagnostics.error(
                    "KSWIFTK-LEX-0003",
                    "Long suffix 'L' is not allowed on floating-point literals.",
                    range: makeRange(start: cursor, end: cursor + 1)
                )
            }
            textEnd = cursor + 1
            return makeNumericToken(kind: TokenKind.longLiteral, start: start, end: textEnd, leadingTrivia: leadingTrivia)
        } else if suffix == 0x46 || suffix == 0x66 {
            if isHexOrBin {
                diagnostics.error(
                    "KSWIFTK-LEX-0003",
                    "Float suffix is not allowed on hex or binary literals.",
                    range: makeRange(start: cursor, end: cursor + 1)
                )
            }
            textEnd = cursor + 1
            return makeNumericToken(kind: TokenKind.floatLiteral, start: start, end: textEnd, leadingTrivia: leadingTrivia)
        } else if suffix == 0x44 || suffix == 0x64 {
            diagnostics.error(
                "KSWIFTK-LEX-0003",
                "Double suffix 'd'/'D' is not supported in Kotlin.",
                range: makeRange(start: cursor, end: cursor + 1)
            )
            textEnd = cursor + 1
            return makeNumericToken(kind: TokenKind.doubleLiteral, start: start, end: textEnd, leadingTrivia: leadingTrivia)
        }

        if hasDot || hasExponent {
            return makeNumericToken(kind: TokenKind.doubleLiteral, start: start, end: textEnd, leadingTrivia: leadingTrivia)
        }
        return makeNumericToken(kind: TokenKind.intLiteral, start: start, end: textEnd, leadingTrivia: leadingTrivia)
    }

    private func numericScanDiagnostic(variant: Int) -> (String, String) {
        switch variant {
        case 1:
            return ("KSWIFTK-LEX-0005", "Leading zeros are not allowed in integer literals.")
        case 2:
            return ("KSWIFTK-LEX-0003", "Unsigned suffix 'u'/'U' is not allowed on floating-point literals.")
        case 3:
            return ("KSWIFTK-LEX-0003", "Use uppercase 'L' for ULong suffix; lowercase 'l' is not allowed.")
        case 4:
            return ("KSWIFTK-LEX-0003", "Long suffix 'L' is not allowed on floating-point literals.")
        case 5:
            return ("KSWIFTK-LEX-0003", "Use uppercase 'L' for Long suffix; lowercase 'l' is not allowed.")
        case 6:
            return ("KSWIFTK-LEX-0003", "Float suffix is not allowed on hex or binary literals.")
        case 7:
            return ("KSWIFTK-LEX-0003", "Double suffix 'd'/'D' is not supported in Kotlin.")
        case 8:
            return ("KSWIFTK-LEX-0006", "Invalid underscore placement in numeric literal.")
        case 9:
            return ("KSWIFTK-LEX-0003", "Invalid number format in numeric literal.")
        case 10:
            return ("KSWIFTK-LEX-0006", "Trailing underscore in numeric literal.")
        case 11:
            return ("KSWIFTK-LEX-0003", "Octal literal prefix '0o' is not supported in Kotlin.")
        default:
            return ("KSWIFTK-LEX-0003", "Invalid number format in numeric literal.")
        }
    }

    private func numericScanTokenKind(_ kind: Int, _ literal: String) -> TokenKind {
        switch kind {
        case 1:
            return .longLiteral(literal)
        case 2:
            return .ulongLiteral(literal)
        case 3:
            return .uintLiteral(literal)
        case 4:
            return .floatLiteral(literal)
        case 5:
            return .doubleLiteral(literal)
        default:
            return .intLiteral(literal)
        }
    }

    private func scanPrefixedDigits(cursor: inout Int, isDigit: (UInt8) -> Bool, rangeStart: Int) -> Int {
        let startDigits = cursor
        if cursor < byteCount(), byte(at: cursor) == 0x5F {
            diagnostics.error(
                "KSWIFTK-LEX-0006",
                "Invalid underscore placement in numeric literal.",
                range: makeRange(start: cursor, end: min(cursor + 1, byteCount()))
            )
        }
        var digitCount = 0
        while cursor < byteCount() {
            let ch = byte(at: cursor)
            if isDigit(ch) {
                digitCount += 1
                cursor += 1
                continue
            }
            if ch == 0x5F {
                cursor += 1
                continue
            }
            break
        }
        if digitCount == 0 {
            diagnostics.error(
                "KSWIFTK-LEX-0003",
                "Invalid number format in numeric literal.",
                range: makeRange(start: rangeStart, end: min(cursor + 1, byteCount()))
            )
        } else if cursor > startDigits, byte(at: cursor - 1) == 0x5F {
            diagnostics.error(
                "KSWIFTK-LEX-0006",
                "Trailing underscore in numeric literal.",
                range: makeRange(start: cursor - 1, end: cursor)
            )
        }
        return digitCount
    }

    private func makeNumericToken(kind: (String) -> TokenKind, start: Int, end: Int, leadingTrivia: [TriviaPiece]) -> Token {
        let literal = text(from: start ..< end)
        offset = end
        return Token(kind: kind(literal), range: makeRange(start: start, end: end), leadingTrivia: leadingTrivia)
    }

    private func scanNumberPrefix(cursor: inout Int, start: Int) -> (Bool, Bool) {
        guard byte(at: cursor) == 0x30 && cursor + 1 < byteCount() else {
            return (false, false)
        }
        let marker = byte(at: cursor + 1)
        if marker == 0x78 || marker == 0x58 {
            cursor += 2
            _ = scanPrefixedDigits(cursor: &cursor, isDigit: isHexDigit, rangeStart: start)
            return (true, true)
        }
        if marker == 0x62 || marker == 0x42 {
            cursor += 2
            _ = scanPrefixedDigits(cursor: &cursor, isDigit: isBinaryDigit, rangeStart: start)
            return (true, true)
        }
        if marker == 0x6F || marker == 0x4F {
            cursor += 2
            diagnostics.error(
                "KSWIFTK-LEX-0003",
                "Octal literal prefix '0o' is not supported in Kotlin.",
                range: makeRange(start: start, end: cursor)
            )
            while cursor < byteCount() {
                let ch = byte(at: cursor)
                if isOctalDigit(ch) || ch == 0x5F {
                    cursor += 1
                    continue
                }
                break
            }
            return (true, false)
        }
        return (false, false)
    }

    private func scanDecimalDigits(cursor: inout Int, start: Int, hasDot: inout Bool) {
        while cursor < byteCount() {
            let ch = byte(at: cursor)
            if isDigit(ch) {
                cursor += 1
                continue
            }
            if ch == 0x5F {
                cursor += 1
                continue
            }
            if ch == 0x2E, !hasDot {
                if cursor + 1 >= byteCount() || !isDigit(byte(at: cursor + 1)) {
                    break
                }
                if cursor > start, byte(at: cursor - 1) == 0x5F {
                    diagnostics.error(
                        "KSWIFTK-LEX-0006",
                        "Trailing underscore in numeric literal.",
                        range: makeRange(start: cursor - 1, end: cursor)
                    )
                }
                hasDot = true
                cursor += 1
                continue
            }
            break
        }
        if cursor > start, byte(at: cursor - 1) == 0x5F {
            diagnostics.error(
                "KSWIFTK-LEX-0006",
                "Trailing underscore in numeric literal.",
                range: makeRange(start: cursor - 1, end: cursor)
            )
        }
    }

    func scanCharLiteral(leadingTrivia: [TriviaPiece], start: Int) -> Token {
        offset += 1
        if offset >= byteCount() {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated character literal.",
                range: makeRange(start: start, end: byteCount())
            )
            return Token(kind: .charLiteral(0), range: makeRange(start: start, end: byteCount()), leadingTrivia: leadingTrivia)
        }

        var value: UInt32 = 0
        var emittedContentError = false
        if byte(at: offset) == 0x27 {
            diagnostics.error(
                "KSWIFTK-LEX-0003",
                "Empty character literal.",
                range: makeRange(start: start, end: min(start + 2, byteCount()))
            )
            offset += 1
            return Token(kind: .charLiteral(0), range: makeRange(start: start, end: offset), leadingTrivia: leadingTrivia)
        }
        if byte(at: offset) == 0x0A || byte(at: offset) == 0x0D {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated character literal.",
                range: makeRange(start: start, end: offset)
            )
            return Token(kind: .charLiteral(0), range: makeRange(start: start, end: offset), leadingTrivia: leadingTrivia)
        }
        if byte(at: offset) == 0x5C {
            if offset + 1 >= byteCount() {
                diagnostics.error(
                    "KSWIFTK-LEX-0002",
                    "Invalid escape sequence in character literal.",
                    range: makeRange(start: start, end: byteCount())
                )
                return Token(kind: .charLiteral(0), range: makeRange(start: start, end: byteCount()), leadingTrivia: leadingTrivia)
            }
            let escape = byte(at: offset + 1)
            if escape == 0x75 {
                switch scanUnicodeEscape(escapeStart: offset + 1) {
                case let .success(unicode):
                    value = unicode.scalar
                    offset += 1 + unicode.length
                case .invalidInput:
                    let missingEnd = min(offset + 6, byteCount())
                    diagnostics.error(
                        "KSWIFTK-LEX-0003",
                        "Invalid unicode escape in character literal.",
                        range: makeRange(start: offset, end: missingEnd)
                    )
                    offset += 2
                    emittedContentError = true
                case .unavailable:
                    reportUnavailableLeanLexer(at: makeRange(start: offset, end: min(offset + 6, byteCount())))
                    offset += 2
                    emittedContentError = true
                }
            } else if let scalar = scalarValue(forEscape: escape) {
                value = scalar
                offset += 2
            } else {
                diagnostics.error(
                    "KSWIFTK-LEX-0003",
                    "Invalid escape sequence in character literal.",
                    range: makeRange(start: offset, end: min(offset + 2, byteCount()))
                )
                offset += 2
                emittedContentError = true
            }
        } else {
            switch decodeUTF8Scalar(at: offset) {
            case let .success(decoded):
                value = decoded.scalar
                offset += decoded.length
            case .invalidInput:
                diagnostics.error(
                    "KSWIFTK-LEX-0003",
                    "Invalid UTF-8 sequence in character literal.",
                    range: makeRange(start: offset, end: min(offset + 1, byteCount()))
                )
                offset += 1
                emittedContentError = true
            case .unavailable:
                reportUnavailableLeanLexer(at: makeRange(start: offset, end: min(offset + 1, byteCount())))
                offset += 1
                emittedContentError = true
            }
        }

        if value > 0xFFFF {
            diagnostics.error(
                "KSWIFTK-LEX-0003",
                "Character literal must contain exactly one UTF-16 code unit.",
                range: makeRange(start: start, end: min(offset + 1, byteCount()))
            )
            value = 0
            emittedContentError = true
        }

        if offset >= byteCount() {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated character literal.",
                range: makeRange(start: start, end: byteCount())
            )
            return Token(kind: .charLiteral(value), range: makeRange(start: start, end: byteCount()), leadingTrivia: leadingTrivia)
        }

        if byte(at: offset) == 0x27 {
            offset += 1
            return Token(kind: .charLiteral(value), range: makeRange(start: start, end: offset), leadingTrivia: leadingTrivia)
        }

        if byte(at: offset) == 0x0A || byte(at: offset) == 0x0D {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated character literal.",
                range: makeRange(start: start, end: offset)
            )
            return Token(kind: .charLiteral(value), range: makeRange(start: start, end: offset), leadingTrivia: leadingTrivia)
        }

        if !emittedContentError {
            diagnostics.error(
                "KSWIFTK-LEX-0003",
                "Character literal must contain exactly one character.",
                range: makeRange(start: start, end: min(offset + 1, byteCount()))
            )
        }

        let closed = consumeUntilCharacterLiteralClosingQuote()
        if !closed {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated character literal.",
                range: makeRange(start: start, end: min(offset + 1, byteCount()))
            )
        }
        return Token(kind: .charLiteral(value), range: makeRange(start: start, end: offset), leadingTrivia: leadingTrivia)
    }

    private func consumeUntilCharacterLiteralClosingQuote() -> Bool {
        if let recovery = LeanParser.recoverCharacterLiteral(bytes, at: offset) {
            offset = recovery.end
            return recovery.closed
        }

        while offset < byteCount() {
            let current = byte(at: offset)
            if current == 0x27 {
                offset += 1
                return true
            }
            if current == 0x0A || current == 0x0D {
                return false
            }
            offset += 1
        }
        return false
    }

    func decodeUTF8Scalar(at start: Int) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard start >= 0, start < byteCount() else { return .invalidInput }
        let first = byte(at: start)
        if first < 0x80 {
            return .success((scalar: UInt32(first), length: 1))
        }
        return LeanParser.scanUTF8Scalar(smallByteSlice(at: start, maximumCount: 4))
    }
}
