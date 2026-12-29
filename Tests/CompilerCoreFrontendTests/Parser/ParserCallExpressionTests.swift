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

#if canImport(Testing)
@Suite
struct ExpressionParserDepthTests {

    @Test("Deeply nested parenthesized expressions report a diagnostic")
    func testDeeplyNestedParenthesizedExpressionReportsDepthDiagnostic() throws {
        let expression = makeParenthesizedExpression(
            depth: BuildASTPhase.ExpressionParser.maxRecursionDepth + 1
        )
        let (_, ctx) = try buildASTModule(from: "fun make() = \(expression)", includeStdlib: false)

        #expect(ctx.diagnosticsWithCode("KSWIFTK-PARSE-0012", severity: .error).count == 1)
    }

    @Test("Parenthesized expressions below the recursion limit still parse")
    func testParenthesizedExpressionBelowDepthLimitParses() throws {
        let expression = makeParenthesizedExpression(
            depth: (BuildASTPhase.ExpressionParser.maxRecursionDepth / 3) - 1
        )
        let (ast, ctx) = try buildASTModule(from: "fun make() = \(expression)", includeStdlib: false)

        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")

        let function = try #require(firstFunDecl(named: "make", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case .intLiteral(1, _) = ast.arena.expr(body) else {
            Issue.record("Expected make to retain its expression body")
            return
        }
    }

    @Test("Nested anonymous object constructor arguments share expression recursion depth")
    func testNestedObjectSupertypeArgumentsReportDepthDiagnostic() throws {
        var expression = "null"
        for _ in 0..<(BuildASTPhase.ExpressionParser.maxRecursionDepth + 8) {
            expression = "object : Box(\(expression)) {}"
        }
        let (_, ctx) = try buildASTModule(from: """
        open class Box(val child: Box?)
        fun make() = \(expression)
        """, includeStdlib: false)

        #expect(ctx.diagnosticsWithCode("KSWIFTK-PARSE-0012", severity: .error).count == 1)
    }

    private func makeParenthesizedExpression(depth: Int) -> String {
        String(repeating: "(", count: depth) + "1" + String(repeating: ")", count: depth)
    }
}
#endif

#if canImport(Testing)
@Suite
struct ParserNestingDepthTests {
    @Test("Structured syntax at the shared nesting limit parses")
    func structuredSyntaxAtLimitParses() {
        let source = String(repeating: "if (true) ", count: KotlinParser.maxNestingDepth - 1) + "1"
        let parsed = parse(source)

        #expect(!parsed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0013" })
    }

    @Test(arguments: [
        ("", false, 0),
        ("", true, 0),
        (";", true, 1),
        ("; next", true, 1),
        ("} next", true, 1),
        ("val next", false, 1),
        ("\nnext val value", true, 1),
        ("junk\nnext", true, 1),
        ("junk\nnext", false, 2),
        ("junk } next", true, 1),
        ("junk catch next", true, 1),
        ("} junk val next", false, 2),
    ])
    func nestingLimitRecoveryStopsAtExpectedToken(source: String, inBlock: Bool, skipped: Int) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.recoverFromNestingLimit(inBlock: inBlock, kind: .block)

        #expect(parser.stream.index == skipped)
        #expect(parser.stream.peek() == lexed.tokens[skipped])
        #expect(parser.arena.node(node).kind == .block)
        #expect(parser.arena.children(of: node).count == skipped)
        #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0013"])
    }

    @Test("Excess structured nesting reports once and resumes at the next declaration")
    func excessStructuredNestingReportsOnceAndResumes() {
        let deepIf = String(repeating: "if (true) ", count: KotlinParser.maxNestingDepth + 16) + "1"
        let parsed = parse(deepIf + "\nfun afterDepthLimit() = 1\n")

        let depthDiagnostics = parsed.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0013" }
        let functionCount = parsed.arena.nodes.filter { $0.kind == .funDecl }.count

        #expect(depthDiagnostics.count == 1)
        #expect(functionCount == 1)
    }
}
#endif
