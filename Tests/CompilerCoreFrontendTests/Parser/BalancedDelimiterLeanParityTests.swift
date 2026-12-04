#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test
    func balancedDelimiterScanMatchesLegacyAcceptanceAndStopPosition() throws {
        let fixtures: [(source: String, open: Symbol, close: Symbol)] = [
            ("((value)) tail", .lParen, .rParen),
            ("(value { nested) tail", .lParen, .rParen),
            ("(value] nested)", .lParen, .rParen),
            ("[value [nested]] tail", .lBracket, .rBracket),
            ("{ value { nested } } tail", .lBrace, .rBrace),
            ("<Outer<Inner>> tail", .lessThan, .greaterThan),
            ("(unclosed", .lParen, .rParen),
        ]

        for fixture in fixtures {
            let lexed = lex(fixture.source)
            for includesEOF in [false, true] {
                let tokens = includesEOF ? lexed.tokens : Array(lexed.tokens.dropLast())
                for startIndex in 0 ... tokens.count {
                    let open = TokenKind.symbol(fixture.open)
                    let close = TokenKind.symbol(fixture.close)
                    let expected = legacyBalancedDelimiterScan(
                        in: tokens, from: startIndex, open: open, close: close
                    )
                    let actual = try #require(LeanParser.scanBalancedDelimiter(
                        in: tokens,
                        from: startIndex,
                        open: open,
                        close: close,
                        diagnostics: lexed.diagnostics
                    ))
                    let context = Comment(rawValue: "\(fixture.source), start=\(startIndex), eof=\(includesEOF)")
                    #expect(actual == expected, context)
                }
            }
            #expect(lexed.diagnostics.diagnostics.isEmpty, Comment(rawValue: fixture.source))
        }
    }
}

private func legacyBalancedDelimiterScan(
    in tokens: [Token], from startIndex: Int, open: TokenKind, close: TokenKind
) -> LeanParser.BalancedDelimiterScan {
    guard tokens.indices.contains(startIndex), tokens[startIndex].kind == open else {
        return .missingOpen
    }

    var depth = 0
    var index = startIndex
    while index < tokens.count {
        if tokens[index].kind == open {
            depth += 1
        } else if tokens[index].kind == close {
            depth -= 1
            if depth == 0 {
                return .matched(closeIndex: index)
            }
        }
        index += 1
    }
    return .exhausted(endIndex: index)
}
#endif
