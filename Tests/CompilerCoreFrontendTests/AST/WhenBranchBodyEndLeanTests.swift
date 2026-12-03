#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct WhenBranchBodyEndLeanTests {
    private func makeParser(source: String) -> BuildASTPhase.ExpressionParser {
        let lexed = lex(source)
        return BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
    }

    @Test
    func leanEntryPointIsLinkedAndStopsAtImmediateSemicolon() {
        let semicolon = UInt64(1) << UInt64(8)
        #expect(LeanParser.whenBranchBodyEnd([1, semicolon]) == 0)
    }

    @Test(arguments: [
        ";",
        "}",
        "value;",
        "value\nelse -> fallback",
        "value + other\nelse -> fallback",
        "value +\nelse -> fallback",
        "call(outer; inner)\nelse -> fallback",
        "items[zero; one]\nelse -> fallback",
        "run { value; other }\nelse -> fallback",
        "value\nmissingArrow",
        "value\n1 -> next",
        "value\nis String -> next",
        "value\nelse -> fallback",
        "value\nelse if guard -> fallback",
        "if (condition) first\nelse if guard -> fallback",
        "x as List<String>\nelse -> fallback",
        "as List<String>\nelse -> fallback",
        "x >\nelse -> fallback",
        "x++\nelse -> fallback",
        "x!!\nelse -> fallback",
        "x downTo 1\nelse -> fallback",
        "x downTo step\nelse -> fallback",
        "downTo\nelse -> fallback",
        "x downTo\nelse -> fallback",
        "x.step\nelse -> fallback",
        "x\n.plus(y)\nelse -> fallback",
        "x is String,\nis Int -> next",
        "value\nis String\nis Int -> next",
        "value\nis String\nfoo -> next",
        "value\nx +\n3 -> next",
        "value\nx\n.plus(y) -> next",
        "value\nx\nfoo -> next",
        "value\nelse if\nguard -> next",
        "value\nelse if guard\nelse -> next",
        "x\n-> next",
    ])
    func leanAndLegacyScansStopAtTheSamePosition(source: String) {
        let parser = makeParser(source: source)
        let leanEnd = parser.findWhenBranchBodyEnd(startIndex: 0)
        let legacyEnd = parser.legacyFindWhenBranchBodyEnd(startIndex: 0)
        #expect(leanEnd == legacyEnd)
    }

    @Test
    func generatedTokenCorpusMatchesLegacyStopPositions() {
        let interner = StringInterner()
        let x = interner.intern("x")
        let downTo = interner.intern("downTo")
        let step = interner.intern("step")
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        let kinds: [TokenKind] = [
            .identifier(x), .identifier(downTo), .identifier(step), .intLiteral("1"),
            .keyword(.else), .keyword(.if), .keyword(.is), .keyword(.in), .keyword(.as),
            .keyword(.true), .softKeyword(SoftKeyword(rawValue: "init")!),
            .symbol(.semicolon), .symbol(.arrow), .symbol(.comma), .symbol(.lessThan),
            .symbol(.greaterThan), .symbol(.dot), .symbol(.questionDot), .symbol(.doubleColon),
            .symbol(.bang), .symbol(.bangBang), .symbol(.question), .symbol(.questionQuestion),
            .symbol(.questionColon), .symbol(.assign), .symbol(.plus), .symbol(.minus),
            .symbol(.star), .symbol(.slash), .symbol(.percent), .symbol(.plusPlus),
            .symbol(.minusMinus), .symbol(.ampAmp), .symbol(.barBar), .symbol(.equalEqual),
            .symbol(.bangEqual), .symbol(.lessOrEqual), .symbol(.greaterOrEqual),
            .symbol(.dotDot), .symbol(.dotDotLt), .symbol(.colon), .symbol(.at),
            .symbol(.hash), .symbol(.lParen), .symbol(.rParen), .symbol(.lBracket),
            .symbol(.rBracket), .symbol(.lBrace), .symbol(.rBrace),
            .templateExprStart, .templateExprEnd,
        ]

        var state: UInt64 = 0x9E3779B97F4A7C15
        func nextRandom() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 16
        }

        var firstMismatch: String?
        for caseIndex in 0 ..< 600 {
            let length = 1 + Int(nextRandom() % 20)
            let tokens = (0 ..< length).map { index -> Token in
                let kind = kinds[Int(nextRandom() % UInt64(kinds.count))]
                let newline = index > 0 && nextRandom() % 4 == 0
                return Token(
                    kind: kind,
                    range: range,
                    leadingTrivia: newline ? [.newline] : []
                )
            }
            let parser = BuildASTPhase.ExpressionParser(
                tokens: tokens,
                interner: interner,
                astArena: ASTArena(),
                diagnostics: nil
            )
            let leanEnd = parser.findWhenBranchBodyEnd(startIndex: 0)
            let legacyEnd = parser.legacyFindWhenBranchBodyEnd(startIndex: 0)
            if leanEnd != legacyEnd {
                firstMismatch = "case \(caseIndex): lean=\(leanEnd), legacy=\(legacyEnd), tokens="
                    + tokens.map { "\($0.kind)\($0.leadingTrivia.isEmpty ? "" : "^nl")" }.joined(separator: " ")
                break
            }
        }
        #expect(firstMismatch == nil)
        if let firstMismatch {
            Issue.record(Comment(rawValue: firstMismatch))
        }
    }

    @Test
    func nestedWhenBranchesStillParse() throws {
        let source = """
        fun choose(x: Int): Int = when (x) {
            1 -> x as Int
            2 -> x + 1
            else if x > 0 -> x
            else -> 0
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "choose", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case let .whenExpr(_, branches, elseExpr, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected choose to keep a complete when expression body")
            return
        }
        #expect(branches.count == 3)
        #expect(elseExpr != nil)
    }
}
#endif
