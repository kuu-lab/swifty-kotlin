extension KotlinLexer {
    func templateIdentifierScalarByteLength(at position: Int, isStart: Bool) -> Int? {
        let mode: LeanParser.TemplateIdentifierScan = isStart ? .startScalar : .continuationScalar
        if let width = LeanParser.templateIdentifierWidth(in: bytes, at: position, mode: mode) {
            return width > 0 ? width : nil
        }
        reportUnavailableLeanLexer(at: makeRange(start: position, end: min(position + 1, byteCount())))
        return nil
    }

    func scanIdentifier(leadingTrivia: [TriviaPiece], start: Int) -> Token {
        scanIdentifierCore(start: start, leadingTrivia: leadingTrivia)
    }

    func scanTemplateName(leadingTrivia: [TriviaPiece], start: Int) -> Token? {
        let width = templateNameWidth(at: start)
        guard width > 0 else { return nil }
        return consumeTemplateName(start: start, width: width, leadingTrivia: leadingTrivia)
    }

    func templateNameWidth(at start: Int) -> Int {
        guard let width = LeanParser.templateIdentifierWidth(in: bytes, at: start, mode: .name) else {
            reportUnavailableLeanLexer(at: makeRange(start: start, end: min(start + 1, byteCount())))
            return 0
        }
        return width
    }

    func consumeTemplateName(start: Int, width: Int, leadingTrivia: [TriviaPiece]) -> Token {
        let cursor = start + width
        let name = text(from: start ..< cursor)
        offset = cursor
        return Token(kind: .identifier(interner.intern(name)), range: makeRange(start: start, end: cursor), leadingTrivia: leadingTrivia)
    }

    private func scanIdentifierCore(start: Int, leadingTrivia: [TriviaPiece]) -> Token {
        let encoded = bytes.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            let source = buffer.bindMemory(to: UInt8.self)
            return identifierRecognizer(UnsafeBufferPointer(rebasing: source[start...]))
        }
        let kind: TokenKind
        // The low byte carries the kind code. The upper bits carry the consumed byte count.
        if let encoded, let width = Int(exactly: encoded >> 8),
           width > 0, width <= byteCount() - start,
           let recognized = identifierKind(code: Int(encoded & 0xFF), range: start ..< (start + width))
        {
            offset = start + width
            kind = recognized
        } else {
            return unavailableToken(start: start, leadingTrivia: leadingTrivia)
        }
        return Token(kind: kind, range: makeRange(start: start, end: offset), leadingTrivia: leadingTrivia)
    }

    // Lean's keyword table uses case order with hard keyword codes starting at 1 and soft codes at 128.
    private static let keywordsByLeanCode = Keyword.allCases
    private static let softKeywordsByLeanCode = SoftKeyword.allCases

    private func identifierKind(code: Int, range: Range<Int>) -> TokenKind? {
        if code == 0 {
            return internIdentifier(text(from: range))
        }
        let keywordIndex = code - 1
        if Self.keywordsByLeanCode.indices.contains(keywordIndex) {
            return .keyword(Self.keywordsByLeanCode[keywordIndex])
        }
        let softKeywordIndex = code - 128
        if Self.softKeywordsByLeanCode.indices.contains(softKeywordIndex) {
            return .softKeyword(Self.softKeywordsByLeanCode[softKeywordIndex])
        }
        return nil
    }

    private func internIdentifier(_ name: String) -> TokenKind {
        let key = StringInternerKey(name)
        if let id = identifierIDs[key] {
            return .identifier(id)
        }
        let id = interner.intern(name)
        identifierIDs[key] = id
        return .identifier(id)
    }

    func scanBacktickedIdentifier(leadingTrivia: [TriviaPiece], start: Int) -> Token {
        let bodyStart = start + 1
        guard let (end, needsDiagnostic) = backtickedIdentifierScanner(bytes, bodyStart) else {
            return unavailableToken(start: start, leadingTrivia: leadingTrivia)
        }
        offset = end
        let bodyEnd = needsDiagnostic ? end : end - 1
        let body = text(from: bodyStart ..< bodyEnd)
        if needsDiagnostic {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated backticked identifier.",
                range: makeRange(start: start, end: end)
            )
        }
        return Token(kind: .backtickedIdentifier(interner.intern(body)), range: makeRange(start: start, end: end), leadingTrivia: leadingTrivia)
    }

}
