extension KotlinLexer {
    func templateIdentifierScalarByteLength(at position: Int, isStart: Bool) -> Int? {
        let mode: LeanParser.TemplateIdentifierScan = isStart ? .startScalar : .continuationScalar
        if let width = LeanParser.templateIdentifierWidth(in: bytes, at: position, mode: mode) {
            return width > 0 ? width : nil
        }
        return swiftTemplateIdentifierScalarByteLength(at: position, isStart: isStart)
    }

    private func swiftTemplateIdentifierScalarByteLength(at position: Int, isStart: Bool) -> Int? {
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

    private func swiftTemplateIdentifierWidth(at start: Int) -> Int {
        guard swiftTemplateIdentifierScalarByteLength(at: start, isStart: true) != nil else { return 0 }
        var cursor = start
        while let width = swiftTemplateIdentifierScalarByteLength(at: cursor, isStart: false) {
            cursor += width
        }
        return cursor - start
    }

    private func scanIdentifierCore(start: Int, leadingTrivia: [TriviaPiece]) -> Token {
        var cursor = start
        while cursor < byteCount(), isIdentifierContinue(byte(at: cursor)) {
            cursor += 1
        }
        let name = text(from: start ..< cursor)
        offset = cursor
        let kind: TokenKind
        if let cached = identifierKinds[name] {
            kind = cached
        } else {
            kind = classifyIdentifier(name)
            identifierKinds[name] = kind
        }
        return Token(kind: kind, range: makeRange(start: start, end: cursor), leadingTrivia: leadingTrivia)
    }

    private func classifyIdentifier(_ name: String) -> TokenKind {
        if let keyword = Keyword(rawValue: name) {
            return .keyword(keyword)
        }
        if let softKeyword = SoftKeyword(rawValue: name) {
            return .softKeyword(softKeyword)
        }
        return .identifier(interner.intern(name))
    }

    func scanBacktickedIdentifier(leadingTrivia: [TriviaPiece], start: Int) -> Token {
        offset += 1
        let bodyStart = offset
        while offset < byteCount(), byte(at: offset) != 0x60 {
            offset += 1
        }
        let body = text(from: bodyStart ..< min(offset, byteCount()))
        if offset >= byteCount() {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated backticked identifier.",
                range: makeRange(start: start, end: byteCount())
            )
        } else {
            offset += 1
        }
        return Token(kind: .backtickedIdentifier(interner.intern(body)), range: makeRange(start: start, end: offset), leadingTrivia: leadingTrivia)
    }
}
