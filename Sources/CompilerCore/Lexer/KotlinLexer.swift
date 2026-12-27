import Foundation

final class KotlinLexer {
    typealias SymbolRecognizer = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64?
    typealias IdentifierRecognizer = (UnsafeBufferPointer<UInt8>) -> UInt64?
    typealias BacktickedIdentifierScanner = (Data, Int) -> (end: Int, needsDiagnostic: Bool)?

    let file: FileID
    let bytes: Data
    let interner: StringInterner
    let diagnostics: DiagnosticEngine
    let symbolRecognizer: SymbolRecognizer
    let identifierRecognizer: IdentifierRecognizer
    let backtickedIdentifierScanner: BacktickedIdentifierScanner
    typealias TriviaScanner = (Data, Int) -> (kind: LeanParser.TriviaKind, end: Int)?
    private let triviaScanner: TriviaScanner
    let rawStringQuoteBodyLength: (Int) -> Int?

    private(set) var stoppedForUnavailableScanner = false
    var offset: Int = 0
    var templateExpressionNestingDepth: Int = 0
    var identifierIDs: [StringInternerKey: InternedString] = [:]

    init(
        file: FileID, source: Data, interner: StringInterner, diagnostics: DiagnosticEngine,
        symbolRecognizer: @escaping SymbolRecognizer = LeanParser.recognizeSymbol,
        identifierRecognizer: @escaping IdentifierRecognizer = LeanParser.recognizeIdentifier,
        backtickedIdentifierScanner: @escaping BacktickedIdentifierScanner = LeanParser.scanBacktickedIdentifier,
        triviaScanner: @escaping TriviaScanner = LeanParser.scanTrivia,
        rawStringQuoteBodyLength: @escaping (Int) -> Int? = LeanParser.rawStringQuoteBodyLength
    ) {
        self.file = file
        // Lexer and Lean scanner coordinates are relative to the first byte.
        // Data subsequences can retain a nonzero collection start index.
        bytes = source.startIndex == 0 ? source : source.withUnsafeBytes {
            Data(buffer: $0.bindMemory(to: UInt8.self))
        }
        self.interner = interner
        self.diagnostics = diagnostics
        self.symbolRecognizer = symbolRecognizer
        self.identifierRecognizer = identifierRecognizer
        self.backtickedIdentifierScanner = backtickedIdentifierScanner
        self.triviaScanner = triviaScanner
        self.rawStringQuoteBodyLength = rawStringQuoteBodyLength
    }

    func lexAll() -> [Token] {
        var tokens: [Token] = []
        while offset < byteCount() {
            let leadingTrivia = consumeTrivia()
            if offset >= byteCount() {
                break
            }
            let scanned = scanNextTokens(leadingTrivia: leadingTrivia)
            if stoppedForUnavailableScanner { break }
            tokens.append(contentsOf: scanned)
        }
        let eofLocation = SourceLocation(file: file, offset: byteCount())
        tokens.append(Token(kind: .eof, range: SourceRange(start: eofLocation, end: eofLocation), leadingTrivia: []))
        return tokens
    }

    func consumeTrivia() -> [TriviaPiece] {
        var trivia: [TriviaPiece] = []
        while offset < byteCount() {
            let start = offset
            guard let scan = triviaScanner(bytes, start) else {
                stopForUnavailableScanner(at: start)
                return trivia
            }
            offset = scan.end
            switch scan.kind {
            case .stop:
                return trivia
            case .spaces:
                trivia.append(.spaces(offset - start))
            case .tabs:
                trivia.append(.tabs(offset - start))
            case .newline:
                trivia.append(.newline)
            case .shebang:
                trivia.append(.shebang(text(from: start ..< offset)))
            case .lineComment:
                trivia.append(.lineComment(text(from: start ..< offset)))
            case .blockComment:
                // The nested block scanner owns the body, cursor, and unterminated diagnostic.
                guard case let .consumed(piece) = consumeBlockCommentTrivia() else { return trivia }
                trivia.append(piece)
            }
        }
        return trivia
    }

    func stopForUnavailableScanner(at start: Int) {
        guard !stoppedForUnavailableScanner else { return }
        reportUnavailableLeanLexer(at: makeRange(start: start, end: min(start + 1, byteCount())))
        stoppedForUnavailableScanner = true
        offset = byteCount()
    }

    func unavailableToken(start: Int, leadingTrivia: [TriviaPiece]) -> Token {
        stopForUnavailableScanner(at: start)
        return Token(kind: .eof, range: makeRange(start: offset, end: offset), leadingTrivia: leadingTrivia)
    }

    private enum BlockCommentTriviaResult {
        case consumed(TriviaPiece)
        case unterminated
    }

    private func consumeBlockCommentTrivia() -> BlockCommentTriviaResult? {
        guard starts(with: "/*") else {
            return nil
        }

        let start = offset
        offset += 2

        // The Lean scan marshals every remaining byte, so large inputs keep
        // the linear Swift scan.
        let terminated: Bool
        if byteCount() - offset <= 1_048_576 {
            var input: [UInt64] = [UInt64(byteCount() - offset)]
            input.reserveCapacity(1 + (byteCount() - offset))
            for index in offset ..< byteCount() {
                input.append(UInt64(byte(at: index)))
            }
            guard let outcome = LeanParser.blockCommentScan(input) else {
                stopForUnavailableScanner(at: start)
                return nil
            }
            offset += outcome.consumed
            terminated = outcome.terminated
        } else {
            var depth = 1
            while offset < byteCount(), depth > 0 {
                if starts(with: "/*") {
                    depth += 1
                    offset += 2
                    continue
                }
                if starts(with: "*/") {
                    depth -= 1
                    offset += 2
                    if depth == 0 {
                        break
                    }
                    continue
                }
                offset += 1
            }
            terminated = depth == 0
        }

        if !terminated {
            diagnostics.error(
                "KSWIFTK-LEX-0002",
                "Unterminated block comment.",
                range: SourceRange(
                    start: SourceLocation(file: file, offset: start),
                    end: SourceLocation(file: file, offset: byteCount())
                )
            )
            return .unterminated
        }

        return .consumed(.blockComment(text(from: start ..< offset)))
    }

    func scanNextTokens(leadingTrivia: [TriviaPiece]) -> [Token] {
        guard offset < byteCount() else { return [] }
        let start = offset
        let ch = byte(at: offset)

        if ch == 0x22 {
            if starts(with: "\"\"\"") {
                return scanRawString(leadingTrivia: leadingTrivia, start: start)
            }
            return scanString(leadingTrivia: leadingTrivia, start: start)
        }

        if ch == 0x24 {
            let dollarCount = countConsecutiveDollars(at: offset)
            if dollarCount >= 2 {
                let afterDollars = offset + dollarCount
                if afterDollars < byteCount(), byte(at: afterDollars) == 0x22 {
                    if starts(with: "\"\"\"", at: afterDollars) {
                        return scanMultiDollarRawString(leadingTrivia: leadingTrivia, start: start, dollarCount: dollarCount)
                    }
                    return scanMultiDollarString(leadingTrivia: leadingTrivia, start: start, dollarCount: dollarCount)
                }
            }
        }

        if isIdentifierStart(ch) {
            return [scanIdentifier(leadingTrivia: leadingTrivia, start: start)]
        }

        if ch == 0x60 {
            return [scanBacktickedIdentifier(leadingTrivia: leadingTrivia, start: start)]
        }

        if isDigit(ch) || (ch == 0x2E && offset + 1 < byteCount() && isDigit(byte(at: offset + 1))) {
            return [scanNumber(leadingTrivia: leadingTrivia, start: start)]
        }

        if ch == 0x27 {
            return [scanCharLiteral(leadingTrivia: leadingTrivia, start: start)]
        }

        if let resolved = symbolKind() {
            return [Token(
                kind: .symbol(resolved),
                range: makeRange(start: start, end: offset),
                leadingTrivia: leadingTrivia
            )]
        }

        guard offset < byteCount() else { return [] }
        diagnostics.error(
            "KSWIFTK-LEX-0001",
            "Unknown character '\(text(from: start ..< (start + 1)))'",
            range: SourceRange(
                start: SourceLocation(file: file, offset: start),
                end: SourceLocation(file: file, offset: min(start + 1, byteCount()))
            )
        )
        offset += 1
        return []
    }
}
