@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport
import RuntimeABI

struct KotlinStringSurrogateLiteralTests {
    @Test
    func escapedAndActualPrivateUseLiteralsRemainDistinctFromSurrogates() {
        let decoded = decodeKotlinStringEscapes(#"\uE000\uE7FF\uE800\uD800x\uDFFF\uD800\uDC00"#)
        #expect(KotlinStringSurrogateEncoding.utf16CodeUnits(decoded) == [
            0xE000, 0xE7FF, 0xE800, 0xD800, 0x0078, 0xDFFF, 0xD800, 0xDC00,
        ])
        let actual = decodeKotlinStringEscapes("\u{E800}\u{E000}")
        #expect(KotlinStringSurrogateEncoding.utf16CodeUnits(actual) == [0xE800, 0xE000])
    }
}

@Suite
struct StringLiteralLeanParityTests {
    struct Case: CustomStringConvertible {
        let source: String
        let interpolation: LeanParser.StringInterpolationKind
        let stop: LeanParser.StringScanStop
        var diagnosticCodes: [String] = []

        var description: String { source.debugDescription }
        var comment: Comment { Comment(rawValue: description) }
    }

    @Test(arguments: [
        Case(source: "\"plain\"; tail", interpolation: .none, stop: .closingQuote),
        Case(source: "\"$name ${value}\"; tail", interpolation: .mixed, stop: .closingQuote),
        Case(
            source: "\"${}\"; tail", interpolation: .expression, stop: .closingQuote,
            diagnosticCodes: ["KSWIFTK-PARSE-0004"]
        ),
        Case(source: "\"${\"nested\" + value}\"; tail", interpolation: .expression, stop: .closingQuote),
        Case(source: "\"\"\"$name ${\"nested\" + value}\"\"\"; tail", interpolation: .mixed, stop: .closingQuote),
        Case(source: "$$\"$name $$value $${value}\"; tail", interpolation: .mixed, stop: .closingQuote),
        Case(source: "$$\"\"\"$name $$value $${\"nested\"}\"\"\"; tail", interpolation: .mixed, stop: .closingQuote),
        Case(source: "\"unterminated", interpolation: .none, stop: .endOfInput),
    ])
    func matchesLegacySwift(sourceCase: Case) throws {
        let lexed = lex(sourceCase.source)
        let tokens = lexed.tokens.dropLast()
        let opening = try #require(tokens.first)
        let scan = try #require(
            LeanParser.scanStringLiteral(in: tokens, from: tokens.startIndex + 1, opening: opening.kind),
            sourceCase.comment
        )
        #expect(scan.interpolationKind == sourceCase.interpolation, sourceCase.comment)
        #expect(scan.stop == sourceCase.stop, sourceCase.comment)

        let leanDiagnostics = DiagnosticEngine()
        let leanArena = ASTArena()
        let leanParser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: leanArena, diagnostics: leanDiagnostics
        )
        let leanExpr = try #require(leanParser.parseStringLiteral(), sourceCase.comment)

        let legacyDiagnostics = DiagnosticEngine()
        let legacyArena = ASTArena()
        let legacyParser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: legacyArena, diagnostics: legacyDiagnostics
        )
        let legacyExpr = try #require(legacyParser.parseLegacyStringLiteral(), sourceCase.comment)

        #expect(scan.endIndex == legacyParser.index, sourceCase.comment)
        #expect(leanParser.index == legacyParser.index, sourceCase.comment)
        #expect(leanExpr == legacyExpr, sourceCase.comment)
        #expect(leanArena.exprs == legacyArena.exprs, sourceCase.comment)
        #expect(leanDiagnostics.diagnostics == legacyDiagnostics.diagnostics, sourceCase.comment)
        #expect(leanDiagnostics.diagnostics.map(\.code) == sourceCase.diagnosticCodes, sourceCase.comment)
        #expect(legacyDiagnostics.diagnostics.map(\.code) == sourceCase.diagnosticCodes, sourceCase.comment)
    }

    @Test
    func unterminatedInterpolationStopsAtEndOfInput() throws {
        let lexed = lex("\"${value}\"")
        var tokens = Array(lexed.tokens.dropLast())
        let endMarker = try #require(tokens.firstIndex { $0.kind == .templateExprEnd })
        tokens.remove(at: endMarker)
        let slice = tokens[...]
        let opening = try #require(slice.first)

        let scan = try #require(
            LeanParser.scanStringLiteral(in: slice, from: slice.startIndex + 1, opening: opening.kind)
        )
        #expect(scan.stop == .unterminatedInterpolation)
        #expect(scan.endIndex == slice.endIndex)
    }
}

extension BuildASTPhase.ExpressionParser {
    func parseLegacyStringLiteral() -> ExprID? {
        guard let open = consume() else { return nil }
        var end = open.range.end
        let closingKind = open.kind
        let shouldDecodeEscapes: Bool
        switch open.kind {
        case .stringQuote, .multiDollarStringQuote:
            shouldDecodeEscapes = true
        default:
            shouldDecodeEscapes = false
        }

        var hasTemplate = false
        var scanIdx = index
        while scanIdx < tokens.endIndex {
            let token = tokens[scanIdx]
            if token.kind == closingKind { break }
            if case .templateExprStart = token.kind { hasTemplate = true; break }
            if case .templateSimpleNameStart = token.kind { hasTemplate = true; break }
            scanIdx += 1
        }

        if !hasTemplate {
            var pieces: [String] = []
            while let token = current() {
                if token.kind == closingKind {
                    _ = consume()
                    end = token.range.end
                    break
                }
                if case let .stringSegment(segment) = token.kind {
                    let segmentText = interner.resolve(segment)
                    pieces.append(shouldDecodeEscapes
                        ? decodeKotlinStringEscapes(segmentText)
                        : KotlinStringSurrogateEncoding.encode(normalizeKotlinRawStringLineEndings(segmentText)))
                }
                end = token.range.end
                _ = consume()
            }
            let id = interner.intern(pieces.joined())
            return astArena.appendExpr(.stringLiteral(id, SourceRange(start: open.range.start, end: end)))
        }

        var parts: [StringTemplatePart] = []
        while let token = current() {
            if token.kind == closingKind {
                _ = consume()
                end = token.range.end
                break
            }
            if case let .stringSegment(segment) = token.kind {
                let text = interner.resolve(segment)
                let effectiveSegment = shouldDecodeEscapes
                    ? interner.intern(decodeKotlinStringEscapes(text))
                    : interner.intern(KotlinStringSurrogateEncoding.encode(normalizeKotlinRawStringLineEndings(text)))
                parts.append(.literal(effectiveSegment))
                end = token.range.end
                _ = consume()
                continue
            }
            if case .templateSimpleNameStart = token.kind {
                _ = consume()
                if let nameToken = current(), let name = tokenText(nameToken) {
                    _ = consume()
                    let expression: Expr = interner.resolve(name) == "this"
                        ? .thisRef(label: nil, nameToken.range) : .nameRef(name, nameToken.range)
                    parts.append(.expression(astArena.appendExpr(expression)))
                    end = nameToken.range.end
                }
                continue
            }
            if case .templateExprStart = token.kind {
                _ = consume()
                if let exprID = parseExpression(minPrecedence: 0) {
                    parts.append(.expression(exprID))
                    if let exprRange = astArena.exprRange(exprID) { end = exprRange.end }
                    if let unexpected = current(), unexpected.kind != .templateExprEnd {
                        diagnostics?.error(
                            "KSWIFTK-PARSE-0018", "Unexpected token after expression.", range: unexpected.range
                        )
                    }
                } else {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0004", "Expected expression.", range: current()?.range ?? token.range
                    )
                }
                if let closeToken = current(), case .templateExprEnd = closeToken.kind {
                    end = closeToken.range.end
                    _ = consume()
                }
                continue
            }
            end = token.range.end
            _ = consume()
        }
        return astArena.appendExpr(
            .stringTemplate(parts: parts, range: SourceRange(start: open.range.start, end: end))
        )
    }
}

@Suite
struct StrayAtSignParsingTests {
    @Test
    func duplicateAtSignAfterLabelIsRejected() throws {
        let source = "fun main() { x@@ }"
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-PARSE-0001"
        }, "Expected a syntax diagnostic for the second '@': \(context.diagnostics.diagnostics)")
    }
}

@Suite
struct TailScanLeanTests {
    private func word(_ bits: [Int]) -> UInt64 {
        bits.reduce(UInt64(0)) { $0 | (UInt64(1) << UInt64($1)) }
    }

    private func decision(
        mode: UInt64,
        token: [Int] = [],
        next: [Int] = [],
        state: [Int] = [],
        oracle: [Int] = []
    ) -> UInt64? {
        LeanParser.tailScanDecision([mode, word(token), word(next), word(state), word(oracle)])
    }

    @Test
    func bridgePreConsumptionActions() throws {
        #expect(try #require(decision(mode: 0, state: [6, 16, 17], oracle: [0])) == 1)
        #expect(try #require(decision(mode: 0, token: [0], state: [8, 16, 21, 23])) == 3)
        #expect(try #require(decision(mode: 0, token: [5], next: [6], state: [8, 16])) == 10)
        #expect(try #require(decision(mode: 0, token: [3], state: [8, 16])) == 2)
        #expect(try #require(decision(mode: 0, state: [16], oracle: [4, 6])) == 1)
        #expect(try #require(decision(mode: 0, token: [0], state: [16, 23])) == 4)
        #expect(try #require(decision(mode: 0, token: [7], state: [3, 10, 16], oracle: [8])) == 5)
        #expect(try #require(decision(mode: 0, token: [7], state: [0, 16])) == 6)
        #expect(try #require(decision(mode: 0, token: [7], state: [16])) == 7)
        #expect(try #require(decision(mode: 0)) == 8)
    }

    @Test
    func bridgePostConsumptionNewlineActions() throws {
        #expect(try #require(decision(mode: 1, token: [8], state: [16])) == 1)
        #expect(try #require(decision(mode: 1, next: [10], state: [24])) == 9)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [9])) == 9)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [7, 9])) == 1)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [10])) == 9)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [11, 12])) == 9)
        #expect(try #require(decision(mode: 1, next: [10])) == 1)
    }

    @Test
    func bridgeDeclaredTypeColonAfterBy() throws {
        #expect(try #require(decision(mode: 1, next: [2, 10], state: [7, 11])) == 1)
        #expect(try #require(decision(mode: 1, next: [2, 10], state: [7, 11, 20])) == 9)
        #expect(try #require(decision(mode: 1, next: [2, 10], state: [7])) == 9)
    }

    @Test
    func bridgeFinalProgressFallback() throws {
        #expect(try #require(decision(mode: 2)) == 11)
        #expect(try #require(decision(mode: 2, state: [15])) == 0)
        #expect(try #require(decision(mode: 2, oracle: [4])) == 0)
    }

    @Test
    func testDeclaredTypeMayContinueOnNextLine() throws {
        let (_, ctx) = try buildASTModule(from: """
        fun value()
            : Int = 1
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }

    @Test
    func testDelegateObjectBraceRemainsInPropertyInitializer() throws {
        let (_, ctx) = try buildASTModule(from: """
        interface I
        class Impl : I
        val value: I by object : I {
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }

    @Test
    func testBodylessFunctionStopsBeforeCompanionObject() throws {
        let (ast, ctx) = try buildASTModule(from: """
        abstract class Host {
            abstract fun dropAll()
            companion object {
                fun reset() = 1
            }
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
        let hasCompanion = ast.arena.decls.contains {
            guard case let .objectDecl(decl) = $0 else { return false }
            return decl.modifiers.contains(.companion)
        }
        #expect(hasCompanion)
    }

    private struct TailCase {
        let source: String
        var inBlock = false
        var allowsDeclarationAssignment = false
        var allowsClassHeaderColon = false
        var allowsClassDelegation = false
        var allowsWhereClauseContinuation = false
        var allowsFunctionWhereClause = false
        var allowsPropertyDelegation = false
        var allowsDeclaredTypeColon = false
        var stopsAtFunctionDelegation = false
        var isClassBody = false
    }

    @Test
    func tailScanMatchesLegacySwiftOnFocusedCorpus() {
        let cases = [
            TailCase(source: "value\nval next = 1"),
            TailCase(source: "value\n+ other\nval next = 1"),
            TailCase(source: "value +\nother\nval next = 1"),
            TailCase(source: "value; val next = 1"),
            TailCase(source: "value\nthis\nval next = 1"),
            TailCase(source: "foo()\n    : Int = 1\nval next = 2", allowsDeclaredTypeColon: true),
            TailCase(source: "where T : Any\nfun next()", allowsFunctionWhereClause: true),
            TailCase(source: "by delegate\nval next = 1", stopsAtFunctionDelegation: true),
            TailCase(source: "companion object { }\nval next = 1", stopsAtFunctionDelegation: true),
            TailCase(source: "@Anno Type\nfun next() = 1", stopsAtFunctionDelegation: true),
            TailCase(source: "field\nval next = 1", allowsPropertyDelegation: true),
            TailCase(
                source: "= object\n    : D { }\nval next = 1",
                allowsDeclarationAssignment: true,
                allowsPropertyDelegation: true,
                allowsDeclaredTypeColon: true
            ),
            TailCase(
                source: "= if (flag) { one() } else { two() }\nval next = 1",
                allowsDeclarationAssignment: true,
                allowsPropertyDelegation: true
            ),
            TailCase(source: "try { work() }\ncatch (e: E) { fail() }\nval next = 1"),
            TailCase(source: "@Anno val next = 1"),
            TailCase(source: "context(x: T)\nfun next() = x"),
            TailCase(source: "if (flag)\n{ work() }\nval next = 1"),
            TailCase(source: "value <T>\nval next = 1"),
            TailCase(source: ": Base by delegate\n{ }\nval next = 1", allowsClassHeaderColon: true, allowsClassDelegation: true, isClassBody: true),
            TailCase(source: "where T : Any\nval next = 1", allowsWhereClauseContinuation: true),
        ]
        for fixture in cases {
            compareTail(fixture)
        }
        print("Compared \(cases.count) tail-scan inputs with the previous Swift loop.")
    }

    private func compareTail(_ fixture: TailCase) {
        let lexed = lex(fixture.source)
        let legacy = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        let migrated = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        var legacyChildren: [SyntaxChild] = []
        var migratedChildren: [SyntaxChild] = []
        var legacyRange = RangeAccumulator()
        var migratedRange = RangeAccumulator()

        legacy.parseLegacyTail(
            inBlock: fixture.inBlock, into: &legacyChildren, range: &legacyRange,
            allowsDeclarationAssignment: fixture.allowsDeclarationAssignment,
            allowsClassHeaderColon: fixture.allowsClassHeaderColon,
            allowsClassDelegation: fixture.allowsClassDelegation,
            allowsWhereClauseContinuation: fixture.allowsWhereClauseContinuation,
            allowsFunctionWhereClause: fixture.allowsFunctionWhereClause,
            allowsPropertyDelegation: fixture.allowsPropertyDelegation,
            allowsDeclaredTypeColon: fixture.allowsDeclaredTypeColon,
            stopsAtFunctionDelegation: fixture.stopsAtFunctionDelegation,
            isClassBody: fixture.isClassBody
        )
        migrated.parseTail(
            inBlock: fixture.inBlock, into: &migratedChildren, range: &migratedRange,
            allowsDeclarationAssignment: fixture.allowsDeclarationAssignment,
            allowsClassHeaderColon: fixture.allowsClassHeaderColon,
            allowsClassDelegation: fixture.allowsClassDelegation,
            allowsWhereClauseContinuation: fixture.allowsWhereClauseContinuation,
            allowsFunctionWhereClause: fixture.allowsFunctionWhereClause,
            allowsPropertyDelegation: fixture.allowsPropertyDelegation,
            allowsDeclaredTypeColon: fixture.allowsDeclaredTypeColon,
            stopsAtFunctionDelegation: fixture.stopsAtFunctionDelegation,
            isClassBody: fixture.isClassBody
        )

        let input = Comment(rawValue: fixture.source.debugDescription)
        #expect(migratedChildren == legacyChildren, input)
        #expect(migratedRange.value == legacyRange.value, input)
        #expect(migrated.stream.index == legacy.stream.index, input)
        #expect(migrated.stream.peek() == legacy.stream.peek(), input)
        #expect(migrated.arena.nodes == legacy.arena.nodes, input)
        #expect(migrated.arena.children == legacy.arena.children, input)
        #expect(migrated.arena.tokens == legacy.arena.tokens, input)
        #expect(migrated.diagnostics.diagnostics == legacy.diagnostics.diagnostics, input)
    }

}

// The previous Swift tail loop is the parity reference. It shares the
// subparsers so the comparison isolates branch, stop, newline, and progress decisions.
// The focused corpus does not end with a when subject, so block parsing is shared directly.
private extension KotlinParser {
    func parseLegacyTail(
        inBlock: Bool, into children: inout [SyntaxChild], range: inout RangeAccumulator,
        allowsDeclarationAssignment: Bool = false,
        allowsClassHeaderColon: Bool = false,
        allowsClassDelegation: Bool = false,
        allowsWhereClauseContinuation: Bool = false,
        allowsFunctionWhereClause: Bool = false,
        allowsPropertyDelegation: Bool = false,
        allowsDeclaredTypeColon: Bool = false,
        stopsAtFunctionDelegation: Bool = false,
        isClassBody: Bool = false
    ) {
        var progress = false
        var sawAssignment = false
        var sawSupertypeColon = false
        var sawByKeyword = false
        var sawTryKeyword = false
        var functionTypeNameAfterAnnotation = false
        var delegateBraceTracker = DelegateExpressionBraceTracker()
        var depth = BracketDepth()
        while !stream.atEOF() {
            let token = stream.peek()
            let atTopLevel = depth.isTopLevel
                && depth.template == 0
            if allowsPropertyDelegation, atTopLevel, depth.angle == 0, !sawAssignment,
               LeanParser.isExplicitBackingFieldStart(self),
               lastConsumedToken?.kind != .symbol(.dot),
               lastConsumedToken?.kind != .symbol(.questionDot)
            {
                break
            }
            if stopsAtFunctionDelegation, atTopLevel, !sawAssignment {
                let expectsTypeName = functionTypeNameAfterAnnotation || LeanParser.canStartTypeName(self, after: lastConsumedToken?.kind)
                if token.kind == .symbol(.at), expectsTypeName {
                    if case let .complete(end) = LeanParser.annotationPrefixEnd(self, from: 0) {
                        for _ in 0..<end { _ = consumeToken(into: &children, range: &range) }
                        functionTypeNameAfterAnnotation = true
                        progress = true
                        continue
                    }
                }
                // Class members do not require a separator after a bodyless
                // function. Keep a type named `companion` in the signature,
                // but leave a following companion declaration to parseBlock.
                if !expectsTypeName, token.kind == .keyword(.companion), stream.peek(1).kind == .keyword(.object) {
                    return
                }
                functionTypeNameAfterAnnotation = false
            }
            if stopsAtFunctionDelegation,
               atTopLevel,
               !sawAssignment,
               token.kind == .softKeyword(.by),
               !LeanParser.canStartTypeName(self, after: lastConsumedToken?.kind)
            {
                diagnostics.error(
                    "KSWIFTK-PARSE-0006",
                    "Unexpected 'by' after function signature.",
                    range: token.range
                )
                break
            }
            if !inBlock, !children.isEmpty, atTopLevel, hasLeadingNewline(token),
               token.kind == .keyword(.this)
            {
                let continuesAfterPreviousToken = lastConsumedToken.map {
                    LeanParser.continuesExpressionAfterNewline(self, kind: $0.kind)
                } ?? false
                if !continuesAfterPreviousToken,
                   !endsWithPendingInfixOperator(children),
                   !endsWithControlFlowCondition(children)
                {
                    break
                }
            }
            if atTopLevel, token.kind == .symbol(.assign) { sawAssignment = true }
            if atTopLevel, token.kind == .symbol(.colon) { sawSupertypeColon = true }
            if atTopLevel, token.kind == .softKeyword(.by) { sawByKeyword = true }
            if atTopLevel, shouldStopStatementBefore(token, inBlock: inBlock), !LeanParser.isObjectExpressionStart(self),
               LeanParser.isGenuineDeclarationBoundary(self)
            {
                break
            }
            if atTopLevel, token.kind == .symbol(.at), !startsGenuineDeclaration(at: 0) {
                if case let .complete(end) = LeanParser.annotationPrefixEnd(self, from: 0) {
                    for _ in 0..<end { _ = consumeToken(into: &children, range: &range) }
                    progress = true
                    continue
                }
            }
            if case .symbol(.lBrace) = token.kind,
               atTopLevel,
               (allowsClassDelegation && sawSupertypeColon
                   || allowsPropertyDelegation && sawAssignment),
               delegateBraceTracker.braceContinuesDelegateExpression()
            {
                // A brace that belongs to a `by` expression in a class header
                // or object-literal property initializer (`by when (x) { ... }`,
                // `by if (c) { } else { }`, ...) is part of the expression, not
                // the declaration/object body. Keep its tokens with the
                // declaration so AST construction can parse the full expression;
                // a later top-level brace can still start the class or object body.
                let braceToken = consumeToken(into: &children, range: &range)
                delegateBraceTracker.note(braceToken.kind, atTopLevel: true)
                depth.track(token.kind)
                progress = true
                continue
            }
            if case .symbol(.lBrace) = token.kind, inBlock, atTopLevel {
                let blockID = parseBlock()
                children.append(.node(blockID))
                range.append(arena.node(blockID).range)
                progress = true
                continue
            }
            if case .symbol(.lBrace) = token.kind, atTopLevel {
                let blockID = parseBlock(isClassBody: isClassBody)
                children.append(.node(blockID))
                range.append(arena.node(blockID).range)
                progress = true
                if LeanParser.continuesAfterBlock(self, sawTry: sawTryKeyword) {
                    continue
                }
                break
            }
            if case .keyword(.try) = token.kind {
                sawTryKeyword = true
            }
            let consumedToken = consumeToken(into: &children, range: &range)
            progress = true
            delegateBraceTracker.note(consumedToken.kind, atTopLevel: atTopLevel)
            depth.track(token.kind)
            if case .symbol(.semicolon) = token.kind, atTopLevel {
                break
            }
            if !inBlock, hasLeadingNewline(stream.peek()) {
                let stillGrouped = !depth.isTopLevel
                    || depth.template > 0
                if stillGrouped {
                    continue
                }
                if LeanParser.continuesExpressionAfterNewline(self, kind: token.kind)
                    || (allowsFunctionWhereClause && !sawAssignment && token.kind == .softKeyword(.where))
                {
                    if startsGenuineDeclaration(at: 0), !LeanParser.isObjectExpressionStart(self) {
                        break
                    }
                    continue
                }
                if LeanParser.continuesExpressionBeforeNewline(stream.peek(), diagnostics: diagnostics)
                    || (allowsDeclarationAssignment && !sawAssignment && stream.peek().kind == .symbol(.assign))
                    || (allowsPropertyDelegation && !sawAssignment && stream.peek().kind == .softKeyword(.by))
                    || (allowsFunctionWhereClause && !sawAssignment
                        && stream.peek().kind == .softKeyword(.where))
                    || (allowsClassHeaderColon && stream.peek().kind == .symbol(.colon))
                    // A function return type or property type annotation may
                    // also begin on the next line (`fun R.f()\n    : R`).
                    // Once a delegation `by` has been consumed the signature
                    // region is over: a following `:` cannot be a declared
                    // type (`val x by foo()\n    : Int` is rejected by
                    // kotlinc, not absorbed into the delegate expression).
                    // The exception is an `object` literal delegate, whose
                    // own supertype colon may still start on the next line
                    // (`val x by object\n    : D { }`).
                    || (allowsDeclaredTypeColon && !sawAssignment
                        && (!sawByKeyword || lastConsumedToken?.kind == .keyword(.object))
                        && stream.peek().kind == .symbol(.colon))
                    || (allowsClassDelegation && sawSupertypeColon && stream.peek().kind == .softKeyword(.by))
                    || (allowsWhereClauseContinuation && stream.peek().kind == .softKeyword(.where))
                    || endsWithPendingInfixOperator(children)
                    || endsWithControlFlowCondition(children)
                {
                    continue
                }
                if LeanParser.consumedTokensEndWithContextClause(self, children: children),
                   isAnonymousFunctionExpressionStart()
                {
                    continue
                }
                break
            }
        }
        if !progress, !shouldStopStatementBefore(stream.peek(), inBlock: inBlock) {
            _ = consumeToken(into: &children, range: &range)
        }
    }
}
