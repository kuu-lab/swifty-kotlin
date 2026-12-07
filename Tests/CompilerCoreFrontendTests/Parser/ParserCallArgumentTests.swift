@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("value", false, false, 0),
        ("name = value", true, false, 2),
        ("*value", false, true, 1),
        ("name = *value", true, true, 3),
        ("`when` = *value", true, true, 3),
        ("private = value", true, false, 2),
        ("get = *value", true, true, 3),
        ("when = value", false, false, 0),
        ("name == value", false, false, 0),
        ("*name = value", false, true, 1),
        ("name = *", true, true, 3),
        ("", false, false, 0),
    ])
    func callArgumentPrefixKeepsTheLabelAndExpressionOffsets(
        source: String, named: Bool, spread: Bool, expressionOffset: Int
    ) throws {
        let lexed = lex("prefix \(source)")
        let argument = lexed.tokens.dropFirst().dropLast()
        let scanned = try #require(LeanParser.scanCallArgumentPrefix(argument, diagnostics: lexed.diagnostics))
        #expect(scanned.labelIndex == (named ? argument.startIndex : nil))
        #expect(scanned.isSpread == spread)
        #expect(scanned.expressionStart == argument.startIndex + expressionOffset)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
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

extension TypeArgumentsLeanParityTests {
    @Test
    func deeplyNestedTypeArgumentConsumptionKeepsFollowingToken() {
        let nesting = 10_000
        let source = String(repeating: "< ", count: nesting) + "T " + String(repeating: "> ", count: nesting) + "tail"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        let node = parser.parseTypeArguments()

        #expect(parser.arena.node(node).kind == .typeArgs)
        #expect(parser.stream.index == nesting * 2 + 1)
        #expect(parser.stream.peek() == lexed.tokens[lexed.tokens.count - 2])
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: ["context", "context(receiver: R)"])
    func unclosedTypeArgumentsPreserveModifierBeforeContext(context: String) {
        let lexed = lex("<T\nprivate \(context)\nfun next() {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.modifierDeclarationLookahead[2] = false
        _ = parser.parseTypeArguments()

        #expect(parser.stream.index == 2)
        #expect(parser.stream.peek().kind == .keyword(.private))
        #expect(parser.modifierDeclarationLookahead == [2: false])
        #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0005"])
        #expect(lexed.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[2].range)
    }

    @Test
    func bareContextWithoutOpeningParenthesisRemainsInTypeArguments() {
        let lexed = lex("<T\ncontext?>")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseTypeArguments()

        #expect(parser.stream.atEOF())
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: ["class", "private class"])
    func unclosedTypeArgumentsLeaveFollowingClassAtTheBoundary(declaration: String) {
        let lexed = lex("<T\n\(declaration) Next {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseTypeArguments()

        #expect(parser.stream.index == 2)
        #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0005"])
        #expect(lexed.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[2].range)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test
    func typeArgumentOffsetIgnoresCloseInsideTemplateInterpolation() throws {
        let lexed = lex(#"anchor skip <"${a > b}"> tail"#)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()
        let interpolationStart = try #require(lexed.tokens.firstIndex { $0.kind == .templateExprStart })
        let interpolationEnd = try #require(lexed.tokens.firstIndex { $0.kind == .templateExprEnd })
        let comparison = try #require(lexed.tokens.firstIndex { $0.kind == .symbol(.greaterThan) })
        try #require(interpolationStart < comparison && comparison < interpolationEnd)

        let end = parser.offsetPastTypeArguments(from: 1)

        #expect(parser.stream.peek(end) == lexed.tokens[lexed.tokens.count - 2])
        #expect(parser.stream.index == 1)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("<T>", true), ("<Map<K, V>>", true), ("<T,>", true), ("<in T>", true), ("<T", true),
        ("<>", false), ("<T,, U>", false), ("<in>", false), ("<T, out>", false), ("Plain", false)
    ])
    func declarationTypeArgumentStart(source: String, accepts: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()

        #expect(parser.canStartTypeArgumentsInternal(hasAnchorToken: true) == accepts)
        #expect(!parser.canStartTypeArgumentsInternal(hasAnchorToken: false))
        #expect(parser.stream.index == 1)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: ["<Map<K>> tail", "<T(fn(a > b))> tail", "<T[x > y]> tail", "<T{a > b}> tail", "<T"])
    func typeArgumentOffsetPreservesExpressionGroups(source: String) {
        let lexed = lex("anchor skip " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()

        let end = parser.offsetPastTypeArguments(from: 1)
        #expect(parser.stream.peek(end) == lexed.tokens[source.hasSuffix("tail") ? lexed.tokens.count - 2 : lexed.tokens.count - 1])
        #expect(parser.stream.index == 1)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    private static let oraclePath = ProcessInfo.processInfo.environment["KSWIFTK_TYPE_ARGUMENTS_ORACLE"]

    private enum Stop: String, Decodable {
        case missingOpen
        case closed
        case recovery
        case eof
    }

    private struct OracleCase: Decodable {
        let source: String
        let tokenCount: Int
        let consumed: Int
        let stop: Stop
    }

    @Test(.enabled(if: oraclePath != nil))
    func matchesLeanOracle() throws {
        let path = try #require(Self.oraclePath)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let cases = try JSONDecoder().decode([OracleCase].self, from: data)
        try #require(cases.count == 791)
        for oracleCase in cases {
            try compareWithSwift(oracleCase)
        }
        print("Compared \(cases.count) Lean oracle cases with the compiler's bundled Lean parser.")
    }

    private func compareWithSwift(_ oracleCase: OracleCase) throws {
        let lexed = lex("class Box" + oracleCase.source)
        let source = Comment(rawValue: oracleCase.source.debugDescription)
        try #require(lexed.diagnostics.diagnostics.isEmpty, source)

        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()
        _ = parser.stream.advance()
        let start = parser.stream.index
        let expectedEnd = start + oracleCase.consumed
        try #require(lexed.tokens.count - start == oracleCase.tokenCount, source)
        try #require(lexed.tokens.indices.contains(expectedEnd), source)

        let node = parser.parseTypeArguments()
        let diagnostics = lexed.diagnostics.diagnostics
        try #require(!diagnostics.contains { $0.code == "KSWIFTK-PARSE-0032" }, source)
        let stop: Stop
        if diagnostics.isEmpty {
            stop = parser.stream.index == start ? .missingOpen : .closed
        } else {
            #expect(diagnostics.map(\.code) == ["KSWIFTK-PARSE-0005"], source)
            #expect(diagnostics.map(\.severity) == [.warning], source)
            stop = parser.stream.atEOF() ? .eof : .recovery
        }

        #expect(stop == oracleCase.stop, source)
        #expect(parser.stream.index == expectedEnd, source)
        #expect(parser.stream.peek() == lexed.tokens[expectedEnd], source)
        #expect(parser.arena.node(node).kind == .typeArgs, source)
        #expect(parser.arena.tokens == Array(lexed.tokens[start ..< expectedEnd]), source)
        if oracleCase.stop == .recovery {
            #expect(diagnostics.first?.primaryRange == lexed.tokens[expectedEnd].range, source)
        }
    }

    @Test
    func typeArgumentLookaheadBudgetAndCache() throws {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lexed = lex("<T\n" + String(repeating: "private ", count: limit) + "T>")
        let modifierStart = 2
        let afterModifiers = modifierStart + limit
        try #require(lexed.tokens.indices.contains(afterModifiers))

        let uncached = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        _ = uncached.parseTypeArguments()
        #expect(uncached.stream.index == modifierStart)
        #expect(uncached.typeArgumentModifierLookahead.count == limit)
        #expect(uncached.typeArgumentModifierLookahead[afterModifiers - 1] == true)
        let budgetDiagnostic = uncached.diagnostics.diagnostics.first { $0.code == "KSWIFTK-PARSE-0007" }
        #expect(budgetDiagnostic?.primaryRange == lexed.tokens[afterModifiers].range)
        #expect(uncached.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0005"])

        let cached = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        cached.typeArgumentModifierLookahead[afterModifiers] = false
        _ = cached.parseTypeArguments()
        #expect(cached.stream.atEOF())
        #expect(cached.typeArgumentModifierLookahead.count == limit + 1)
        #expect(cached.typeArgumentModifierLookahead[modifierStart] == false)
        #expect(cached.diagnostics.diagnostics.isEmpty)

        let annotation = lex("<T\n" + String(repeating: "@A ", count: limit + 1) + "T>")
        let annotated = KotlinParser(
            tokens: annotation.tokens, interner: annotation.interner, diagnostics: annotation.diagnostics
        )
        _ = annotated.parseTypeArguments()
        #expect(annotated.stream.index == modifierStart)
        #expect(annotation.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0005"])
        let excessiveAnnotation = try #require(annotation.tokens.dropFirst(modifierStart + limit * 2).first)
        #expect(annotation.diagnostics.diagnostics.first?.primaryRange == excessiveAnnotation.range)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test
    func valueParameterPrefixContracts() {
        let cases: [(source: String, end: TokenKind)] = [
            ("@param: pkg.A<T>((1)) private val suspend: T )", .eof),
            ("@A private: T )", .eof),
            ("@A var `when`: T )", .eof),
            ("@param: ( T )", .symbol(.at)),
            ("@ ( T )", .symbol(.at)),
            ("@A( T\nfun next() {}", .symbol(.at)),
            ("@A<T", .symbol(.at)),
            ("@A . : T )", .symbol(.at)),
        ]
        for fixture in cases {
            let lexed = lex("(\n" + fixture.source)
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsValueParameters: true)
            #expect(parser.stream.peek().kind == fixture.end, "\(fixture.source)")
            if fixture.end == .eof {
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                #expect(parser.stream.index == 1)
                #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[1].range)
            }
        }
    }

    @Test
    func valueParameterPrefixBudgetContracts() {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lastDot = 3 + 2 * (limit - 1)
        let cases: [(dots: Int, suffix: String, budgetIndex: Int?, closes: Bool)] = [
            (limit - 2, " p: T )", nil, true),
            (limit - 1, "( (1) ) p: T )", lastDot + 5, false),
            (limit, " p: T )", lastDot, false),
            (limit - 1, "( T\nfun next() {}", nil, false),
        ]
        for fixture in cases {
            let source = "(\n@A" + String(repeating: " . X", count: fixture.dots) + fixture.suffix
            let lexed = lex(source)
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsValueParameters: true)
            if fixture.closes {
                #expect(parser.stream.atEOF())
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                #expect(parser.stream.index == 1)
                let codes = parser.diagnostics.diagnostics.map(\.code)
                if let index = fixture.budgetIndex {
                    #expect(codes == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0004"])
                    #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[index].range)
                } else {
                    #expect(codes == ["KSWIFTK-PARSE-0004"])
                }
                #expect(parser.diagnostics.diagnostics.last?.primaryRange == lexed.tokens[1].range)
            }
        }
    }
}

extension TypeArgumentsLeanParityTests {
    @Test
    func bracketLiteralControlMatchesSwiftReference() {
        let cases: [(source: String, annotationArray: Bool)] = [
            ("[]", false),
            ("[1, 2]", false),
            ("[1,]", false),
            ("[1,,]", false),
            ("[,1]", false),
            ("[1 2]", false),
            ("[1, 2", false),
            ("[]", true),
            ("[1, 2]", true),
            ("[1,]", true),
            ("[1,,]", true),
            ("[,1]", true),
            ("[1 2]", true),
            ("[1, 2", true),
        ]

        for fixture in cases {
            let lean = bracketSnapshot(fixture.source, annotationArray: fixture.annotationArray, legacy: false)
            let swift = bracketSnapshot(fixture.source, annotationArray: fixture.annotationArray, legacy: true)
            #expect(lean == swift, "\(fixture.source), annotationArray=\(fixture.annotationArray)")
        }
    }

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
            let snapshot = bracketSnapshot(fixture.source, annotationArray: fixture.annotationArray, legacy: false)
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
            let snapshot = bracketSnapshot(fixture.source, annotationArray: fixture.annotationArray, legacy: false)
            #expect(snapshot.expression == nil, "\(fixture.source)")
            #expect(snapshot.stoppedAtOffset == fixture.offset, "\(fixture.source)")
        }
    }
}

private struct BracketSnapshot: Equatable {
    let expression: Int32?
    let expressions: [Expr]
    let parserIndex: Int
    let stoppedAtOffset: Int?
    let diagnostics: [String]
    let callee: String?
    let argumentCount: Int?
}

private func bracketSnapshot(_ source: String, annotationArray: Bool, legacy: Bool) -> BracketSnapshot {
    let lexed = lex(source)
    let arena = ASTArena()
    let parser = BuildASTPhase.ExpressionParser(
        tokens: lexed.tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
    )
    parser.allowAnnotationArrayLiterals = annotationArray
    let expression = legacy ? parseBracketLiteralWithSwiftControl(parser) : parser.parsePrimary()
    let call: (callee: String, count: Int)? = expression.flatMap { id in
        guard case let .call(callee, _, arguments, _) = arena.expr(id),
              case let .nameRef(name, _) = arena.expr(callee)
        else { return nil }
        return (lexed.interner.resolve(name), arguments.count)
    }
    return BracketSnapshot(
        expression: expression?.rawValue,
        expressions: arena.exprs,
        parserIndex: parser.index,
        stoppedAtOffset: parser.current()?.range.start.offset,
        diagnostics: lexed.diagnostics.diagnostics.map {
            "\($0.code)|\($0.severity)|\($0.message)|\(String(describing: $0.primaryRange))"
        },
        callee: call?.callee,
        argumentCount: call?.count
    )
}

private func parseBracketLiteralWithSwiftControl(_ parser: BuildASTPhase.ExpressionParser) -> ExprID? {
    guard parser.enterRecursion() else { return nil }
    defer { parser.leaveRecursion() }
    guard let token = parser.current(), token.kind == .symbol(.lBracket) else { return nil }
    let calleeName = parser.allowAnnotationArrayLiterals ? "$annotationArrayLiteral" : "listOf"
    _ = parser.consume()
    var arguments: [CallArgument] = []
    while parser.current()?.kind != .symbol(.rBracket), parser.current() != nil {
        guard let value = parser.parseExpression(minPrecedence: 0) else { return nil }
        arguments.append(CallArgument(expr: value))
        guard parser.consumeIf(.symbol(.comma)) != nil else { break }
    }
    guard let closing = parser.consumeIf(.symbol(.rBracket)) else { return nil }
    let range = SourceRange(start: token.range.start, end: closing.range.end)
    let callee = parser.astArena.appendExpr(.nameRef(parser.interner.intern(calleeName), range))
    return parser.astArena.appendExpr(.call(callee: callee, typeArgs: [], args: arguments, range: range))
}
