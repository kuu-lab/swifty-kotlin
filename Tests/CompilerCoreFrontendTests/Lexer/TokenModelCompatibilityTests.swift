#if canImport(Testing)
import CompilerCore
import Foundation
import Testing

@Suite
struct CompilerSyntaxCompatibilityTests {
    @Test
    func qualifiedTokenTypesPreserveTheirCodableShape() throws {
        let expected = CompilerCore.Token(
            kind: .identifier(CompilerCore.InternedString(rawValue: 7)),
            range: CompilerCore.SourceRange(
                start: CompilerCore.SourceLocation(file: CompilerCore.FileID(rawValue: 2), offset: 3),
                end: CompilerCore.SourceLocation(file: CompilerCore.FileID(rawValue: 2), offset: 5)
            ),
            leadingTrivia: [.spaces(1)]
        )
        let existingToken = Data("""
        {"kind":{"identifier":{"_0":7}},"leadingTrivia":[{"spaces":{"_0":1}}],"range":{"end":{"file":2,"offset":5},"start":{"file":2,"offset":3}},"trailingTrivia":[]}
        """.utf8)

        #expect(try JSONDecoder().decode(CompilerCore.Token.self, from: existingToken) == expected)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(expected) == existingToken)
    }

    @Test
    func qualifiedIDStillDecodesLegacyKeyedValues() throws {
        let id = try JSONDecoder().decode(CompilerCore.NodeID.self, from: Data(#"{"rawValue":42}"#.utf8))
        #expect(id.rawValue == 42)
        #expect(try JSONEncoder().encode(id) == Data("42".utf8))
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct TokenModelTests {
    @Test
    func testTriviaPieceBlockCommentAndShebang() {
        let block = TriviaPiece.blockComment("/* comment */")
        let shebang = TriviaPiece.shebang("#!/usr/bin/env kotlin")
        #expect(block != shebang)
        #expect(block != .blockComment("/* other */"))
        #expect(shebang != .shebang("#!/bin/sh"))
    }

    @Test
    func testTokenKindMissingBacktickedIdentifierAndCharLiteral() {
        let interner = StringInterner()
        let range = makeRange(start: 0, end: 1)

        #expect(Token(kind: .missing(expected: .keyword(.fun)), range: range).kind
            == .missing(expected: .keyword(.fun)))
        #expect(Token(kind: .backtickedIdentifier(interner.intern("myFun")), range: range).kind
            == .backtickedIdentifier(interner.intern("myFun")))
        #expect(Token(kind: .charLiteral(65), range: range).kind == .charLiteral(65))
    }

    @Test
    func testTokenInitializerHandlesDefaultsAndExplicitTrivia() {
        let range = makeRange(start: 0, end: 4)
        let defaultToken = Token(kind: .keyword(.fun), range: range)
        #expect(defaultToken.leadingTrivia == [])
        #expect(defaultToken.trailingTrivia == [])

        let token = Token(
            kind: .symbol(.plus),
            range: range,
            leadingTrivia: [.spaces(1), .tabs(1)],
            trailingTrivia: [.newline, .lineComment("// trailing")]
        )
        #expect(token.kind == .symbol(.plus))
        #expect(token.range == range)
        #expect(token.leadingTrivia == [.spaces(1), .tabs(1)])
        #expect(token.trailingTrivia == [.newline, .lineComment("// trailing")])
    }

    private static let keywordSpellings: [(Keyword, String)] = [
        (.as, "as"),
        (.break, "break"),
        (.class, "class"),
        (.catch, "catch"),
        (.continue, "continue"),
        (.data, "data"),
        (.do, "do"),
        (.else, "else"),
        (.false, "false"),
        (.dynamic, "dynamic"),
        (.enum, "enum"),
        (.external, "external"),
        (.for, "for"),
        (.fun, "fun"),
        (.if, "if"),
        (.infix, "infix"),
        (.in, "in"),
        (.is, "is"),
        (.import, "import"),
        (.interface, "interface"),
        (.finally, "finally"),
        (.null, "null"),
        (.operator, "operator"),
        (.object, "object"),
        (.package, "package"),
        (.return, "return"),
        (.super, "super"),
        (.this, "this"),
        (.typealias, "typealias"),
        (.throw, "throw"),
        (.true, "true"),
        (.try, "try"),
        (.val, "val"),
        (.var, "var"),
        (.while, "while"),
        (.when, "when"),
        (.sealed, "sealed"),
        (.inner, "inner"),
        (.reified, "reified"),
        (.open, "open"),
        (.private, "private"),
        (.public, "public"),
        (.protected, "protected"),
        (.internal, "internal"),
        (.override, "override"),
        (.final, "final"),
        (.abstract, "abstract"),
        (.suspend, "suspend"),
        (.inline, "inline"),
        (.expect, "expect"),
        (.actual, "actual"),
        (.constructor, "constructor"),
        (.companion, "companion"),
        (.annotation, "annotation"),
        (.const, "const"),
        (.crossinline, "crossinline"),
        (.lateinit, "lateinit"),
        (.noinline, "noinline"),
        (.tailrec, "tailrec"),
        (.vararg, "vararg"),
        (.value, "value"),
    ]

    @Test
    func testKeywordSpellingsCoverEveryCaseAndRoundTrip() {
        #expect(
            Set(Self.keywordSpellings.map(\.0)) == Set(Keyword.allCases),
            "keywordSpellings is out of sync with Keyword.allCases"
        )
        for (keyword, spelling) in Self.keywordSpellings {
            #expect(keyword.rawValue == spelling, "Keyword.\(keyword) rawValue mismatch")
            #expect(Keyword(rawValue: spelling) == keyword, "Keyword(rawValue: \"\(spelling)\") round-trip failed")
        }
    }

    @Test
    func testKeywordInitFromInvalidRawValueReturnsNil() {
        #expect(Keyword(rawValue: "notAKeyword") == nil)
        #expect(Keyword(rawValue: "") == nil)
        #expect(Keyword(rawValue: "FUN") == nil)
    }

    @Test
    func testDistinctKeywordsProduceDistinctTokenKinds() {
        #expect(TokenKind.keyword(.fun) != TokenKind.keyword(.val))
        #expect(TokenKind.keyword(.class) != TokenKind.keyword(.interface))
    }

    private static let softKeywordSpellings: [(SoftKeyword, String)] = [
        (.by, "by"),
        (.get, "get"),
        (.set, "set"),
        (.field, "field"),
        (.property, "property"),
        (.receiver, "receiver"),
        (.param, "param"),
        (.setparam, "setparam"),
        (.delegate, "delegate"),
        (.file, "file"),
        (.context, "context"),
        (.where, "where"),
        (.`init`, "init"),
        (.constructor, "constructor"),
        (.out, "out"),
        (.when, "when"),
    ]

    @Test
    func testSoftKeywordSpellingsCoverEveryCaseAndRoundTrip() {
        #expect(
            Set(Self.softKeywordSpellings.map(\.0)) == Set(SoftKeyword.allCases),
            "softKeywordSpellings is out of sync with SoftKeyword.allCases"
        )
        for (softKeyword, spelling) in Self.softKeywordSpellings {
            #expect(softKeyword.rawValue == spelling, "SoftKeyword.\(softKeyword) rawValue mismatch")
            #expect(
                SoftKeyword(rawValue: spelling) == softKeyword,
                "SoftKeyword(rawValue: \"\(spelling)\") round-trip failed"
            )
        }
    }

    @Test
    func testSoftKeywordInitFromInvalidRawValueReturnsNil() {
        #expect(SoftKeyword(rawValue: "notASoftKeyword") == nil)
        #expect(SoftKeyword(rawValue: "") == nil)
        #expect(SoftKeyword(rawValue: "GET") == nil)
    }

    @Test
    func testDistinctSoftKeywordsProduceDistinctTokenKinds() {
        #expect(TokenKind.softKeyword(.get) != TokenKind.softKeyword(.set))
        #expect(TokenKind.softKeyword(.field) != TokenKind.softKeyword(.property))
    }
}

extension TokenModelTests {

    private static let symbolSpellings: [(Symbol, String)] = [
        (.plus, "+"),
        (.minus, "-"),
        (.star, "*"),
        (.slash, "/"),
        (.percent, "%"),
        (.plusPlus, "++"),
        (.minusMinus, "--"),
        (.amp, "&"),
        (.ampAmp, "&&"),
        (.barBar, "||"),
        (.bang, "!"),
        (.equalEqual, "=="),
        (.bangEqual, "!="),
        (.tripleEqual, "==="),
        (.notTripleEqual, "!=="),
        (.lessThan, "<"),
        (.lessOrEqual, "<="),
        (.greaterThan, ">"),
        (.greaterOrEqual, ">="),
        (.assign, "="),
        (.plusAssign, "+="),
        (.minusAssign, "-="),
        (.starAssign, "*="),
        (.slashAssign, "/="),
        (.percentAssign, "%="),
        (.dotDot, ".."),
        (.dotDotLt, "..<"),
        (.questionQuestion, "??"),
        (.question, "?"),
        (.questionDot, "?."),
        (.questionColon, "?:"),
        (.bangBang, "!!"),
        (.doubleColon, "::"),
        (.comma, ","),
        (.dot, "."),
        (.semicolon, ";"),
        (.colon, ":"),
        (.arrow, "->"),
        (.fatArrow, "=>"),
        (.lParen, "("),
        (.rParen, ")"),
        (.lBracket, "["),
        (.rBracket, "]"),
        (.lBrace, "{"),
        (.rBrace, "}"),
        (.at, "@"),
        (.hash, "#"),
    ]

    @Test
    func testSymbolSpellingsCoverEveryCaseAndRoundTrip() {
        #expect(
            Set(Self.symbolSpellings.map(\.0)) == Set(Symbol.allCases),
            "symbolSpellings is out of sync with Symbol.allCases"
        )
        for (symbol, spelling) in Self.symbolSpellings {
            #expect(symbol.rawValue == spelling, "Symbol.\(symbol) rawValue mismatch")
            #expect(Symbol(rawValue: spelling) == symbol, "Symbol(rawValue: \"\(spelling)\") round-trip failed")
        }
    }

    @Test
    func testSymbolInitFromInvalidRawValueReturnsNil() {
        #expect(Symbol(rawValue: "notASymbol") == nil)
        #expect(Symbol(rawValue: "") == nil)
        #expect(Symbol(rawValue: "+++") == nil)
    }

    @Test
    func testDistinctSymbolsProduceDistinctTokenKinds() {
        #expect(TokenKind.symbol(.plus) != TokenKind.symbol(.minus))
        #expect(TokenKind.symbol(.lParen) != TokenKind.symbol(.rParen))
    }

    /// `TokenKind` carries associated values (and an `indirect` case), so it
    /// cannot be `CaseIterable`; this list is maintained by hand. Keep one
    /// entry per case so the matrix below covers the whole enum.
    private static func allTokenKinds(interner: StringInterner) -> [TokenKind] {
        let id = interner.intern("x")
        return [
            .identifier(id),
            .backtickedIdentifier(id),
            .keyword(.fun),
            .softKeyword(.get),
            .intLiteral("1"),
            .longLiteral("1L"),
            .uintLiteral("1u"),
            .ulongLiteral("1uL"),
            .floatLiteral("1.0f"),
            .doubleLiteral("1.0"),
            .charLiteral(65),
            .stringSegment(id),
            .stringQuote,
            .rawStringQuote,
            .multiDollarStringQuote(dollarCount: 2),
            .multiDollarRawStringQuote(dollarCount: 2),
            .templateExprStart,
            .templateExprEnd,
            .templateSimpleNameStart,
            .symbol(.plus),
            .eof,
            .missing(expected: .eof),
        ]
    }

    @Test
    func testTokenKindAllVariantsAreMutuallyDistinct() {
        let allKinds = Self.allTokenKinds(interner: StringInterner())

        for i in allKinds.indices {
            for j in allKinds.indices where i != j {
                #expect(allKinds[i] != allKinds[j], "TokenKind at index \(i) should not equal index \(j)")
            }
        }
    }

    @Test
    func testTokenKindPayloadsParticipateInEquality() {
        let interner = StringInterner()
        let id = interner.intern("myVar")
        let other = interner.intern("otherVar")

        #expect(TokenKind.identifier(id) != .identifier(other))
        #expect(TokenKind.backtickedIdentifier(id) != .backtickedIdentifier(other))
        #expect(TokenKind.stringSegment(id) != .stringSegment(other))
        #expect(TokenKind.intLiteral("42") != .intLiteral("0"))
        #expect(TokenKind.longLiteral("42L") != .longLiteral("0L"))
        #expect(TokenKind.uintLiteral("42u") != .uintLiteral("0u"))
        #expect(TokenKind.ulongLiteral("42uL") != .ulongLiteral("0uL"))
        #expect(TokenKind.floatLiteral("3.14f") != .floatLiteral("2.71f"))
        #expect(TokenKind.doubleLiteral("3.14") != .doubleLiteral("2.71"))
        #expect(TokenKind.charLiteral(0x41) != .charLiteral(0x42))
        #expect(TokenKind.multiDollarStringQuote(dollarCount: 2) != .multiDollarStringQuote(dollarCount: 3))
        #expect(TokenKind.multiDollarRawStringQuote(dollarCount: 2) != .multiDollarRawStringQuote(dollarCount: 3))
        #expect(TokenKind.keyword(.val) != .keyword(.var))
        #expect(TokenKind.softKeyword(.get) != .softKeyword(.set))
        #expect(TokenKind.symbol(.lParen) != .symbol(.rParen))

        #expect(TokenKind.missing(expected: .keyword(.val)) == .missing(expected: .keyword(.val)))
        #expect(TokenKind.missing(expected: .keyword(.val)) != .missing(expected: .keyword(.var)))
        #expect(TokenKind.missing(expected: .keyword(.val)) != .keyword(.val))
        #expect(TokenKind.missing(expected: .symbol(.lParen)) != .missing(expected: .symbol(.rParen)))
    }
}

@Suite
struct TokenStreamTests {
    @Test
    func testPeekReturnsSyntheticEOFForEmptyStreamAndNegativeOffset() {
        let stream = TokenStream([])

        #expect(stream.peek().kind == .eof)
        #expect(stream.peek(-1).kind == .eof)
    }

    @Test
    func testPeekReturnsInRangeTokenAndEOFForOutOfRange() {
        let interner = StringInterner()
        let first = makeToken(kind: .identifier(interner.intern("first")))
        let second = makeToken(kind: .identifier(interner.intern("second")), start: 1, end: 2)
        let stream = TokenStream([first, second])

        #expect(stream.peek(0) == first)
        #expect(stream.peek(1) == second)
        #expect(stream.peek(2).kind == .eof)
        _ = stream.advance()
        #expect(stream.peek() == second)
        #expect(stream.peek(Int.max) == TokenStream([]).peek())
    }

    @Test
    func testAdvanceStopsAtEndWithoutOverflowingIndex() {
        let token = makeToken(kind: .keyword(.fun))
        let stream = TokenStream([token])

        #expect(stream.advance() == token)
        #expect(stream.index == 1)
        #expect(stream.advance().kind == .eof)
        #expect(stream.index == 1 && stream.peek(Int.max) == TokenStream([]).peek())
    }

    @Test
    func testAtEOFReflectsCurrentCursorState() {
        let nonEmpty = TokenStream([makeToken(kind: .keyword(.if))])
        #expect(!(nonEmpty.atEOF()))
        _ = nonEmpty.advance()
        #expect(nonEmpty.atEOF())

        let empty = TokenStream([])
        #expect(empty.atEOF())
    }

    @Test
    func testConsumeIfConsumesOnlyWhenPredicateMatches() {
        let interner = StringInterner()
        let first = makeToken(kind: .identifier(interner.intern("x")))
        let second = makeToken(kind: .symbol(.plus), start: 1, end: 2)
        let stream = TokenStream([first, second])

        let consumed = stream.consumeIf { token in
            if case .identifier = token.kind { return true }
            return false
        }
        #expect(consumed == first)
        #expect(stream.index == 1)

        let notConsumed = stream.consumeIf { token in
            if case .keyword = token.kind { return true }
            return false
        }
        #expect(notConsumed == nil)
        #expect(stream.index == 1)
    }

    @Test
    func testPeekConsecutivePositiveOffsetsOutOfRange() {
        let token = makeToken(kind: .eof, start: 3, end: 3)
        let stream = TokenStream([token])
        let syntheticEOF = TokenStream([]).peek()

        #expect(stream.peek(0) == token)
        for offset in [1, 2, 3, 4, 5, Int.min, Int.max] {
            #expect(stream.peek(offset) == syntheticEOF, "peek(\(offset)) should return synthetic EOF")
        }
    }

    @Test
    func testConsecutiveAdvanceOnEmptyStream() {
        let stream = TokenStream([])

        for _ in 0 ..< 5 {
            let token = stream.advance()
            #expect(token.kind == .eof)
            #expect(stream.index == 0)
        }
    }

    @Test
    func testConsumeIfPredicateCanAccessTokenDetails() {
        let interner = StringInterner()
        let helloID = interner.intern("hello")
        let id = makeToken(kind: .identifier(helloID))
        let plus = makeToken(kind: .symbol(.plus), start: 5, end: 6)
        let num = makeToken(kind: .intLiteral("42"), start: 6, end: 8)
        let stream = TokenStream([id, plus, num])

        let matched = stream.consumeIf { token in
            if case let .identifier(interned) = token.kind {
                return interned == helloID
            }
            return false
        }
        #expect(matched == id)
        #expect(stream.index == 1)

        let matchedSymbol = stream.consumeIf { token in
            if case let .symbol(sym) = token.kind {
                return sym == .plus || sym == .minus
            }
            return false
        }
        #expect(matchedSymbol == plus)
        #expect(stream.index == 2)

        let noMatch = stream.consumeIf { token in
            if case let .intLiteral(value) = token.kind,
               let intValue = Int(value)
            {
                return intValue > 100
            }
            return false
        }
        #expect(noMatch == nil)
        #expect(stream.index == 2)
    }
}
#endif
