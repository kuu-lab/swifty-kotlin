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
        guard let scan = LeanParser.scanCharacterLiteral(bytes, at: start) else {
            return unavailableToken(start: start, leadingTrivia: leadingTrivia)
        }
        for diagnostic in scan.diagnostics {
            let (code, message) = characterLiteralDiagnostic(diagnostic.problem)
            diagnostics.error(code, message, range: makeRange(start: diagnostic.start, end: diagnostic.end))
        }
        offset = scan.cursor
        return Token(
            kind: .charLiteral(scan.value),
            range: makeRange(start: start, end: scan.tokenEnd),
            leadingTrivia: leadingTrivia
        )
    }

    private func characterLiteralDiagnostic(_ problem: LeanParser.CharacterLiteralProblem) -> (String, String) {
        switch problem {
        case .unterminated:
            ("KSWIFTK-LEX-0002", "Unterminated character literal.")
        case .empty:
            ("KSWIFTK-LEX-0003", "Empty character literal.")
        case .incompleteEscape:
            ("KSWIFTK-LEX-0002", "Invalid escape sequence in character literal.")
        case .invalidEscape:
            ("KSWIFTK-LEX-0003", "Invalid escape sequence in character literal.")
        case .invalidUnicode:
            ("KSWIFTK-LEX-0003", "Invalid unicode escape in character literal.")
        case .invalidUTF8:
            ("KSWIFTK-LEX-0003", "Invalid UTF-8 sequence in character literal.")
        case .nonBMP:
            ("KSWIFTK-LEX-0003", "Character literal must contain exactly one UTF-16 code unit.")
        case .surplus:
            ("KSWIFTK-LEX-0003", "Character literal must contain exactly one character.")
        }
    }
}
