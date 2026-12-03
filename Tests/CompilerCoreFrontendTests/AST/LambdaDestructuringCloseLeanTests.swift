@testable import CompilerCore
import Testing

@Suite
struct LambdaDestructuringCloseLeanTests {
    @Test(arguments: [
        ([TokenKind.symbol(.lParen), .symbol(.rParen)], 1),
        ([TokenKind.symbol(.lParen), .symbol(.lParen), .symbol(.rParen), .symbol(.rParen)], 3),
        ([TokenKind.symbol(.lBracket), .symbol(.lBracket), .symbol(.rBracket), .symbol(.rBracket)], 3),
        // The legacy scan matches only the opening delimiter's own kind; other
        // bracket kinds do not nest or block the outer close.
        ([TokenKind.symbol(.lParen), .symbol(.lBracket), .symbol(.rParen)], 2),
        ([TokenKind.symbol(.lBracket), .symbol(.lParen), .symbol(.rBracket)], 2),
    ])
    func findsOuterClose(kinds: [TokenKind], expected: Int) {
        #expect(LeanParser.lambdaDestructuringCloseIndex(
            in: makeTokens(kinds),
            diagnostics: nil
        ) == expected)
    }

    @Test(arguments: [
        [TokenKind.eof, .symbol(.rParen)],
        [.symbol(.lParen)],
        [.symbol(.lParen), .symbol(.lParen), .symbol(.rParen)],
        [.symbol(.lBracket), .symbol(.lBracket), .symbol(.rBracket)],
    ])
    func rejectsMissingOrUnclosedInput(kinds: [TokenKind]) {
        #expect(LeanParser.lambdaDestructuringCloseIndex(
            in: makeTokens(kinds),
            diagnostics: nil
        ) == nil)
    }

    @Test
    func matchesLegacyScanForShortInputs() {
        let alphabet: [TokenKind] = [
            .symbol(.lParen), .symbol(.rParen), .symbol(.lBracket), .symbol(.rBracket), .eof,
        ]
        for length in 0...4 {
            enumerateSequences(alphabet: alphabet, length: length) { kinds in
                let tokens = makeTokens(kinds)
                #expect(LeanParser.lambdaDestructuringCloseIndex(
                    in: tokens,
                    diagnostics: nil
                ) == referenceCloseIndex(in: tokens), "kinds: \(kinds)")
            }
        }
    }

    private static func makeTokens(_ kinds: [TokenKind]) -> [Token] {
        kinds.enumerated().map { index, kind in
            let start = SourceLocation(file: FileID(rawValue: 0), offset: index)
            let end = SourceLocation(file: FileID(rawValue: 0), offset: index + 1)
            return Token(kind: kind, range: SourceRange(start: start, end: end))
        }
    }

    private func makeTokens(_ kinds: [TokenKind]) -> [Token] {
        Self.makeTokens(kinds)
    }

    private func referenceCloseIndex(in tokens: [Token]) -> Int? {
        guard let openingKind = tokens.first?.kind else { return nil }
        let closingKind: TokenKind
        switch openingKind {
        case .symbol(.lParen): closingKind = .symbol(.rParen)
        case .symbol(.lBracket): closingKind = .symbol(.rBracket)
        default: return nil
        }
        var depth = 0
        for index in tokens.indices {
            if tokens[index].kind == openingKind {
                depth += 1
            } else if tokens[index].kind == closingKind {
                depth -= 1
                if depth == 0 { return index }
            }
        }
        return nil
    }

    private func enumerateSequences(
        alphabet: [TokenKind],
        length: Int,
        visit: ([TokenKind]) -> Void
    ) {
        if length == 0 {
            visit([])
            return
        }
        func build(_ prefix: [TokenKind]) {
            if prefix.count == length {
                visit(prefix)
                return
            }
            for kind in alphabet {
                build(prefix + [kind])
            }
        }
        build([])
    }

    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        let result = LeanParser.runScan(LambdaDestructuringCloseInput(words: [0]))
        #expect(result != nil)
        #expect(result?.output.first == 0)
    }
}
