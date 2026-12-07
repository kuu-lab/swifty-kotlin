@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct TrailingLambdaAcceptanceLeanTests {
    private func word(_ bits: [Int]) -> UInt64 {
        bits.reduce(UInt64(0)) { $0 | (UInt64(1) << UInt64($1)) }
    }

    private func decision(_ words: [UInt64]) -> Bool? {
        LeanParser.trailingLambdaAcceptance([UInt64(words.count)] + words)
    }

    @Test
    func bridgeAcceptanceDecisions() throws {
        let identifier = word([8])
        #expect(try #require(decision([])) == false)
        #expect(try #require(decision([identifier, word([0]), word([1])])) == true)
        #expect(try #require(decision([word([0]), identifier, word([1])])) == false)
        #expect(try #require(decision([identifier, word([6]), identifier, word([7])])) == true)
        #expect(try #require(decision([word([12]), identifier])) == true)
        #expect(try #require(decision([word([9]), identifier])) == false)
        #expect(try #require(decision([identifier, word([15])])) == true)
    }

    @Test(arguments: [
        "foo()",
        "foo(bar(1))",
        "(1)",
        "foo<T>",
        "foo<Map<K, V>>",
        "<T>",
        "fun f(): Int",
        "object : I",
        "class C",
        "interface I",
        "val value",
        "val value = Unit",
        "val o = object : I",
        "var o: I = object : Outer.I",
        "val o = object : I {}",
        "val result = object : I {}.value",
        "x = try",
        "x = when",
        "label@ do",
        "x = suspend",
        "x = init",
        "foo() + bar",
        "foo()[0]",
        "run { 1 }",
    ])
    func matchesLegacySwift(source: String) {
        let tokens = Array(lex(source).tokens.dropLast())
        let input = Comment(rawValue: source.debugDescription)
        #expect(
            BuildASTPhase.canAcceptTrailingLambda(on: tokens)
                == BuildASTPhase.legacyCanAcceptTrailingLambda(on: tokens),
            input
        )
    }

    @Test
    func trailingLambdaStillParsesAsPartOfCall() throws {
        let (_, ctx) = try buildASTModule(from: """
        fun run(block: () -> Unit) = block()
        fun test() {
            run { }
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }
}


private extension BuildASTPhase {
    static func legacyCanAcceptTrailingLambda<C: BidirectionalCollection>(on tokens: C) -> Bool where C.Element == Token {
        if isLocalPropertyDeclarationEndingWithName(tokens) {
            return false
        }
        guard let last = tokens.last else {
            return false
        }
        if hasPendingBracedBodyHeader(tokens) {
            return true
        }
        switch last.kind {
        case .symbol(.rParen):
            return endsWithCallArgumentList(tokens)
        case .symbol(.greaterThan):
            return endsWithNameTypeArguments(tokens)
        case .keyword(.try), .keyword(.do), .keyword(.when),
             .keyword(.suspend), .softKeyword(.`init`):
            return true
        default:
            return false
        }
    }

    private static func hasPendingBracedBodyHeader<C: Collection>(_ tokens: C) -> Bool where C.Element == Token {
        var depth = BracketDepth()
        var awaitsBody = false
        for token in tokens {
            if depth.isBracketBraceParenTopLevel {
                switch token.kind {
                case .keyword(.fun), .keyword(.object), .keyword(.class), .keyword(.interface):
                    awaitsBody = true
                case .symbol(.lBrace):
                    awaitsBody = false
                default:
                    break
                }
            }
            depth.track(token.kind)
        }
        return awaitsBody
    }

    private static func endsWithCallArgumentList<C: BidirectionalCollection>(_ tokens: C) -> Bool where C.Element == Token {
        var depth = 0
        var index = tokens.index(before: tokens.endIndex)
        while true {
            switch tokens[index].kind {
            case .symbol(.rParen):
                depth += 1
            case .symbol(.lParen):
                depth -= 1
                if depth == 0 {
                    guard index > tokens.startIndex else { return false }
                    switch tokens[tokens.index(before: index)].kind {
                    case .identifier, .backtickedIdentifier, .softKeyword,
                         .symbol(.rParen), .symbol(.rBracket), .symbol(.rBrace),
                         .symbol(.greaterThan):
                        return true
                    default:
                        return false
                    }
                }
            default:
                break
            }
            if index == tokens.startIndex { return false }
            index = tokens.index(before: index)
        }
    }

    private static func endsWithNameTypeArguments<C: BidirectionalCollection>(_ tokens: C) -> Bool where C.Element == Token {
        var depth = 0
        var index = tokens.index(before: tokens.endIndex)
        while true {
            switch tokens[index].kind {
            case .symbol(.greaterThan):
                depth += 1
            case .symbol(.lessThan):
                depth -= 1
                if depth == 0 {
                    guard index > tokens.startIndex else { return false }
                    switch tokens[tokens.index(before: index)].kind {
                    case .identifier, .backtickedIdentifier, .softKeyword,
                         .symbol(.greaterThan):
                        return true
                    default:
                        return false
                    }
                }
            default:
                break
            }
            if index == tokens.startIndex { return false }
            index = tokens.index(before: index)
        }
    }

    private static func isLocalPropertyDeclarationEndingWithName<C: BidirectionalCollection>(
        _ tokens: C
    ) -> Bool where C.Element == Token {
        var depth = BracketDepth()
        var sawLocalProperty = false
        var awaitsObjectBody = false
        for token in tokens {
            if depth.isBracketBraceParenTopLevel {
                if token.kind == .keyword(.val) || token.kind == .keyword(.var) {
                    sawLocalProperty = true
                }
                if token.kind == .keyword(.object) {
                    awaitsObjectBody = true
                } else if token.kind == .symbol(.lBrace) {
                    awaitsObjectBody = false
                }
            }
            depth.track(token.kind)
        }
        guard sawLocalProperty, !awaitsObjectBody, let last = tokens.last else {
            return false
        }
        switch last.kind {
        case .identifier, .backtickedIdentifier, .softKeyword:
            return true
        default:
            return false
        }
    }
}
