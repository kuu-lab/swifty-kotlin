extension KotlinLexer {
    func symbolKind() -> Symbol? {
        guard offset < byteCount() else { return nil }
        let start = offset
        let encoded = bytes.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> UInt64? in
            guard start < buffer.count else { return nil }
            let count = UInt8(min(5, buffer.count - start))
            func byte(_ index: Int) -> UInt8 {
                index < Int(count) ? buffer[start + index] : 0
            }
            return symbolRecognizer(
                byte(0), byte(1), byte(2), byte(3), byte(4), count
            )
        }
        guard let encoded else {
            stopForUnavailableScanner(at: start)
            return nil
        }
        guard encoded != 0 else { return nil }
        let code = Int(encoded & 0xFF) - 1
        let consumed = Int(encoded >> 8)
        guard Self.symbolsByLeanCode.indices.contains(code),
              consumed > 0,
              consumed <= min(5, byteCount() - start)
        else {
            return nil
        }
        offset += consumed
        return Self.symbolsByLeanCode[code]
    }

    private static let symbolsByLeanCode = Symbol.allCases
}

final class TokenStream {
    let tokens: [Token]
    private(set) var index: Int = 0

    private var syntheticEOFToken: Token {
        Token(
            kind: .eof,
            range: SourceRange(
                start: SourceLocation(file: FileID.invalid, offset: 0),
                end: SourceLocation(file: FileID.invalid, offset: 0)
            )
        )
    }

    init(_ tokens: [Token]) {
        self.tokens = tokens
    }

    func peek(_ offset: Int = 0) -> Token {
        if tokens.isEmpty || offset < 0 {
            return syntheticEOFToken
        }
        let target = index + offset
        if target < tokens.count {
            return tokens[target]
        }
        return syntheticEOFToken
    }

    func advance() -> Token {
        let token = peek()
        if index < tokens.count {
            index += 1
        }
        return token
    }

    func atEOF() -> Bool {
        peek().kind == .eof
    }

    func consumeIf(_ predicate: (Token) -> Bool) -> Token? {
        let token = peek()
        if predicate(token) {
            return advance()
        }
        return nil
    }
}
