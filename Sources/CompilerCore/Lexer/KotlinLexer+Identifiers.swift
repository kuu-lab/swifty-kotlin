extension KotlinLexer {
    func templateIdentifierScalarByteLength(at position: Int, isStart: Bool) -> Int? {
        let mode: LeanParser.TemplateIdentifierScan = isStart ? .startScalar : .continuationScalar
        if let width = LeanParser.templateIdentifierWidth(in: bytes, at: position, mode: mode) {
            return width > 0 ? width : nil
        }
        return swiftTemplateIdentifierScalarByteLength(at: position, isStart: isStart)
    }

    func swiftTemplateIdentifierScalarByteLength(at position: Int, isStart: Bool) -> Int? {
        guard position < byteCount() else { return nil }
        let firstByte = byte(at: position)
        if firstByte < 0x80 {
            let isIdentifierByte = isStart ? isIdentifierStart(firstByte) : isIdentifierContinue(firstByte)
            return isIdentifierByte ? 1 : nil
        }

        let scalarPrefix = text(from: position ..< min(position + 4, byteCount()))
        guard let scalar = scalarPrefix.unicodeScalars.first else { return nil }
        let properties = scalar.properties
        let isIdentifierScalar = isStart ? properties.isIDStart : properties.isIDContinue
        return isIdentifierScalar ? scalar.utf8.count : nil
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
        LeanParser.templateIdentifierWidth(in: bytes, at: start, mode: .name)
            ?? swiftTemplateIdentifierWidth(at: start)
    }

    func consumeTemplateName(start: Int, width: Int, leadingTrivia: [TriviaPiece]) -> Token {
        let cursor = start + width
        let name = text(from: start ..< cursor)
        offset = cursor
        return Token(kind: .identifier(interner.intern(name)), range: makeRange(start: start, end: cursor), leadingTrivia: leadingTrivia)
    }

    func swiftTemplateIdentifierWidth(at start: Int) -> Int {
        guard swiftTemplateIdentifierScalarByteLength(at: start, isStart: true) != nil else { return 0 }
        var cursor = start
        while let width = swiftTemplateIdentifierScalarByteLength(at: cursor, isStart: false) {
            cursor += width
        }
        return cursor - start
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
            offset = start
            while offset < byteCount(), isIdentifierContinue(byte(at: offset)) {
                offset += 1
            }
            kind = fallbackIdentifierKind(text(from: start ..< offset))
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

    private func fallbackIdentifierKind(_ name: String) -> TokenKind {
        if let keyword = Keyword(rawValue: name) {
            return .keyword(keyword)
        }
        if let softKeyword = SoftKeyword(rawValue: name) {
            return .softKeyword(softKeyword)
        }
        return internIdentifier(name)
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
        let (end, needsDiagnostic) = backtickedIdentifierScanner(bytes, bodyStart)
            ?? swiftFallbackBacktickedIdentifierEnd(bodyStart: bodyStart)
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

    private func swiftFallbackBacktickedIdentifierEnd(bodyStart: Int) -> (end: Int, needsDiagnostic: Bool) {
        var end = bodyStart
        while end < byteCount(), byte(at: end) != 0x60 {
            end += 1
        }
        return end == byteCount() ? (end, true) : (end + 1, false)
    }
}
