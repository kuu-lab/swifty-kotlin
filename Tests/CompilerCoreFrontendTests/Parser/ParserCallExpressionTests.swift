@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ParserCallExpressionTests {}

#if canImport(Testing)
extension ParserCallExpressionTests {
    @Test
    func anonymousFunctionLookaheadContracts() {
        let cases = [
            ("fun (x: T) {}", true),
            ("fun <T> (x: T) {}", true),
            ("fun T.(x: T) {}", true),
            ("fun (T).(x: T) {}", true),
            ("fun named(x: T) {}", false),
            ("fun (T).named(x: T) {}", false),
            ("fun <T> (T)?.named(x: T) {}", false),
            ("fun ; (x: T)", false),
            ("fun = (x: T)", false),
            ("val (x: T)", false),
            ("fun", false),
            ("fun " + String(repeating: "T ", count: 197) + ". (", true),
            ("fun " + String(repeating: "T ", count: 198) + ". (", false),
        ]
        for (source, expected) in cases {
            let parser = makeAnonymousLookaheadParser(source)
            #expect(parser.isAnonymousFunctionExpressionStart(at: 1) == expected, "\(source.prefix(100))")
            #expect(parser.stream.index == 1)
            #expect(parser.diagnostics.diagnostics.isEmpty)
        }
    }

    private func makeAnonymousLookaheadParser(_ source: String) -> KotlinParser {
        let lexed = lex("prefix anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()
        return parser
    }
}
#endif

extension ParserCallExpressionTests {
    @Test
    func bracketLiteralModesBuildTheExpectedCalls() {
        let cases: [(source: String, annotationArray: Bool, callee: String, arguments: Int)] = [
            ("[]", false, "listOf", 0),
            ("[1, 2]", false, "listOf", 2),
            ("[1,]", false, "listOf", 1),
            ("[]", true, "$annotationArrayLiteral", 0),
            ("[1, 2]", true, "$annotationArrayLiteral", 2),
            ("[1,]", true, "$annotationArrayLiteral", 1),
        ]

        for fixture in cases {
            let snapshot = bracketSnapshot(fixture.source, annotationArray: fixture.annotationArray)
            #expect(snapshot.callee == fixture.callee, "\(fixture.source)")
            #expect(snapshot.argumentCount == fixture.arguments, "\(fixture.source)")
            #expect(snapshot.diagnostics.isEmpty, "\(fixture.source)")
        }
    }

    @Test
    func bracketLiteralFailuresKeepTheLegacyStopToken() {
        let cases: [(source: String, annotationArray: Bool, offset: Int)] = [
            ("[1,,]", false, 3),
            ("[,1]", false, 1),
            ("[1 2]", false, 3),
            ("[1, 2", false, 5),
            ("[1,,]", true, 3),
            ("[,1]", true, 1),
            ("[1 2]", true, 3),
            ("[1, 2", true, 5),
        ]

        for fixture in cases {
            let snapshot = bracketSnapshot(fixture.source, annotationArray: fixture.annotationArray)
            #expect(snapshot.expression == nil, "\(fixture.source)")
            #expect(snapshot.stoppedAtOffset == fixture.offset, "\(fixture.source)")
        }
    }
}

private struct BracketSnapshot {
    let expression: Int32?
    let stoppedAtOffset: Int?
    let diagnostics: [String]
    let callee: String?
    let argumentCount: Int?
}

private func bracketSnapshot(_ source: String, annotationArray: Bool) -> BracketSnapshot {
    let lexed = lex(source)
    let arena = ASTArena()
    let parser = BuildASTPhase.ExpressionParser(
        tokens: lexed.tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
    )
    parser.allowAnnotationArrayLiterals = annotationArray
    let expression = parser.parsePrimary()
    let call: (callee: String, count: Int)? = expression.flatMap { id in
        guard case let .call(callee, _, arguments, _) = arena.expr(id),
              case let .nameRef(name, _) = arena.expr(callee)
        else { return nil }
        return (lexed.interner.resolve(name), arguments.count)
    }
    return BracketSnapshot(
        expression: expression?.rawValue,
        stoppedAtOffset: parser.current()?.range.start.offset,
        diagnostics: lexed.diagnostics.diagnostics.map {
            "\($0.code)|\($0.severity)|\($0.message)|\(String(describing: $0.primaryRange))"
        },
        callee: call?.callee,
        argumentCount: call?.count
    )
}

extension ParserCallExpressionTests {
    @Test(arguments: ["{ 1 }", "({ 1 })"])
    func callArgumentLambdaKeepsTheCalleeLabel(expression: String) throws {
        let lexed = lex("name = \(expression), next")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let callee = lexed.interner.intern("callee")
        let argument = try #require(parser.parseCallArgument(implicitLambdaLabel: callee))
        guard case let .lambdaLiteral(_, _, label, _) = arena.expr(argument.expr) else {
            Issue.record("Expected a lambda argument")
            return
        }
        #expect(label == callee)
        #expect(parser.current()?.kind == .symbol(.comma))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func parenthesizedLambdaFallbackReparsesAnOrdinaryCall() throws {
        let lexed = lex("name = ({ 1 }()), next")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let argument = try #require(parser.parseCallArgument(implicitLambdaLabel: lexed.interner.intern("callee")))
        guard case let .call(callee, _, args, _) = arena.expr(argument.expr),
              case let .lambdaLiteral(_, _, label, _) = arena.expr(callee)
        else {
            Issue.record("Expected an ordinary parenthesized call of a lambda")
            return
        }
        #expect(label == nil)
        #expect(args.isEmpty)
        #expect(arena.isParenthesized(argument.expr))
        #expect(parser.current()?.kind == .symbol(.comma))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func parenthesizedLambdaCallAndAdditionStayInOneArgument() throws {
        let lexed = lex("({ 1 })() + 2, next")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let argument = try #require(parser.parseCallArgument())
        guard case let .binary(.add, lhs, rhs, _) = arena.expr(argument.expr),
              case let .call(callee, _, arguments, _) = arena.expr(lhs),
              case .lambdaLiteral = arena.expr(callee),
              case .intLiteral(2, _) = arena.expr(rhs)
        else {
            Issue.record("Expected a lambda invocation followed by addition")
            return
        }
        #expect(arguments.isEmpty)
        #expect(parser.current()?.kind == .symbol(.comma))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }
}

extension ParserCallExpressionTests {
    @Test(arguments: [
        ("", 0, nil as Int?),
        ("value,", 1, nil),
        ("value,,other", 2, 6),
        (",value", 1, 0),
        ("value, name = *", 1, 15),
    ])
    func callArgumentListStopsBeforeTheClosingParen(
        source: String, count: Int, emptyArgumentOffset: Int?
    ) throws {
        let lexed = lex("f(\(source)) tail")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropFirst(2).dropLast(), interner: lexed.interner,
            astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        let args = parser.parseCallArguments()
        #expect(args.count == count)
        #expect(parser.current()?.kind == .symbol(.rParen))
        #expect(parser.current()?.range.start.offset == 2 + source.utf8.count)
        let expected: [ExpectedDiagnostic] = emptyArgumentOffset == nil ? [] : [.error("KSWIFTK-PARSE-0022")]
        assertExpectedDiagnostics(expected, in: lexed.diagnostics.diagnostics)
        if let emptyArgumentOffset {
            #expect(lexed.diagnostics.diagnostics.first?.primaryRange?.start.offset == 2 + emptyArgumentOffset)
        }
    }
}

extension ParserCallExpressionTests {
    @Test(arguments: [
        ("))", false, 1, false),
        (") next", false, 1, false),
        ("", false, 0, true),
        ("", true, 0, false),
        ("} next", false, 0, false),
        (", next", false, 0, false),
    ])
    func closesCallArgumentsOrLeavesTheCursor(
        suffix: String, includesEOF: Bool, consumed: Int, diagnosesOpening: Bool
    ) {
        let lexed = lex("f(\(suffix)")
        let tokens = includesEOF ? lexed.tokens[...] : lexed.tokens.dropLast()
        let opening = tokens[1]
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens.dropFirst(2), interner: lexed.interner, astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        let start = parser.index
        let close = parser.consumeCallArgumentsClose(open: opening)
        #expect(close == (consumed == 1 ? tokens[start] : nil))
        #expect(parser.index == start + consumed)
        let expected: [ExpectedDiagnostic] = diagnosesOpening ? [
            .error("KSWIFTK-PARSE-0015", containing: "Expected ',' or ')' after call argument."),
        ] : []
        assertExpectedDiagnostics(expected, in: lexed.diagnostics.diagnostics)
        if diagnosesOpening {
            #expect(lexed.diagnostics.diagnostics.first?.primaryRange == opening.range)
        }
    }
}

extension ParserCallExpressionTests {
    @Test
    func callCutOffAfterOpeningParenMarksTheExpressionIncomplete() {
        let lexed = lex("f(")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        #expect(parser.hasIncompleteExpression)
        #expect(parser.index == lexed.tokens.endIndex - 1)
        assertExpectedDiagnostics([.error("KSWIFTK-PARSE-0015")], in: lexed.diagnostics.diagnostics)
    }
}

extension ParserCallExpressionTests {
    @Test
    func lambdaBodyClosesAfterNestedBracesAndLeavesTheFollower() throws {
        let source = "{ { 1 }(); 2 }"
        let lexed = lex("\(source), next")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let lambda = try #require(parser.parseLambdaLiteral())
        #expect(arena.exprRange(lambda)?.end.offset == source.utf8.count)
        #expect(parser.current()?.kind == .symbol(.comma))
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test(arguments: [false, true])
    func unclosedLambdaBodyRewindsToOpeningBrace(includesEOF: Bool) throws {
        let lexed = lex("prefix { { 1 }")
        let tokens = (includesEOF ? lexed.tokens[...] : lexed.tokens.dropLast()).dropFirst()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        #expect(parser.parseLambdaLiteral() == nil)
        #expect(parser.index == tokens.startIndex)
        #expect(arena.exprs.isEmpty)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }

    @Test
    func unclosedObjectLiteralKeepsItsMembersAndConsumesTheBody() throws {
        let source = "object { fun member() = 1"
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let expression = try #require(parser.parseObjectLiteral())
        guard case let .objectLiteral(_, decl?, _) = arena.expr(expression),
              case let .objectDecl(object) = arena.decl(decl)
        else {
            Issue.record("Expected an object literal with a recovered body")
            return
        }
        #expect(object.memberFunctions.count == 1)
        #expect(arena.exprRange(expression)?.end.offset == source.utf8.count)
        #expect(parser.index == tokens.endIndex)
        assertExpectedDiagnostics([], in: lexed.diagnostics.diagnostics)
    }
}

#if canImport(Testing)
extension ParserCallExpressionTests {

    @Test
    func anonymousObjectBodiesStayWithTheirFunctions() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface Marker
        fun withSupertype() =
            object : Marker {}
        fun withoutSupertype() =
            object {}
        object Named : Marker {}
        """, includeStdlib: false)
        for name in ["withSupertype", "withoutSupertype"] {
            let function = try #require(firstFunDecl(named: name, in: ast, interner: ctx.interner))
            guard case let .expr(body, _) = function.body, case .objectLiteral = ast.arena.expr(body) else {
                Issue.record("Expected an anonymous object expression in \(name)")
                continue
            }
        }
        let objectNames = ast.files.flatMap(\.topLevelDecls).compactMap { id -> String? in
            guard case let .objectDecl(object)? = ast.arena.decl(id) else { return nil }
            return ctx.interner.resolve(object.name)
        }
        #expect(objectNames == ["Named"])
        #expect(ctx.diagnostics.diagnostics.isEmpty)
    }
}
#endif
