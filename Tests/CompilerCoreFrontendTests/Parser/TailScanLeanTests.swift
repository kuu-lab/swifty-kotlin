@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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
