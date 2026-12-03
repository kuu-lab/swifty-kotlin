extension KotlinLexer {
    func scanNumber(leadingTrivia: [TriviaPiece], start: Int) -> Token {
        guard let scan = LeanParser.scanNumericLiteral(bytes, start: start, cursor: offset), scan.endPos > start else {
            return unavailableToken(start: start, leadingTrivia: leadingTrivia)
        }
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
        if !closed, !stoppedForUnavailableScanner {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated character literal.",
                range: makeRange(start: start, end: min(offset + 1, byteCount()))
            )
        }
        return Token(kind: .charLiteral(value), range: makeRange(start: start, end: offset), leadingTrivia: leadingTrivia)
    }

    private func consumeUntilCharacterLiteralClosingQuote() -> Bool {
        guard let recovery = LeanParser.recoverCharacterLiteral(bytes, at: offset) else {
            stopForUnavailableScanner(at: offset)
            return false
        }
        offset = recovery.end
        return recovery.closed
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
