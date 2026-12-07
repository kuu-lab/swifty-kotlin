#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct WhenConditionMultilineOperatorTests {
    @Test
    func disjunctionChainAcrossNewlinesParsesAsOneCondition() throws {
        let parsed = parse("""
        fun choose(flag: Int): Int = when {
            flag == 1 ||
                flag == 2 ||
                flag == 3 ||
                flag == 4 -> 10
            else -> 0
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }

    @Test
    func isTypeConditionSurvivesNewlineAfterTypeArgumentList() throws {
        let parsed = parse("""
        fun pick(x: Any): Int = when (x) {
            is List<Int>
                -> 1
            else -> 0
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        (".foo", true), ("?.member", true), ("!!", true), ("?: fallback", true),
        ("&& other", true), ("|| other", true), ("is T", true), ("in xs", true), ("as T", true),
        ("!is T", true), ("!in xs", true), ("!flag", false), ("-1", false), ("+1", false),
    ])
    func whenConditionNewlinePreservesCompoundOperators(source: String, expected: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        #expect(LeanParser.whenConditionContinuesAfterLineBreak(parser) == expected)
        #expect(parser.stream.index == 0)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct WhenElseBranchPositionTests {
    @Test
    func rejectsBranchesAfterElseInExpressionAndStatementForms() throws {
        let source = """
        fun subjectExpression(value: Int): Int = when (value) { else -> 1; 1 -> 2 }
        fun subjectlessExpression(): Int = when { else -> 1; true -> 2 }
        fun statement(value: Int) {
            when (value) { else -> println(1); 1 -> println(2) }
        }
        fun repeatedElse(): Int = when (1) { else -> 1; else -> 2 }
        """
        let ctx = makeContextFromSource(source)
        try runFrontend(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        let elsePositionErrors = errors.filter { $0.code == "KSWIFTK-PARSE-0027" }
        #expect(elsePositionErrors.count == 4, "Got: \(errors)")
        #expect(elsePositionErrors.allSatisfy {
            $0.message == "The 'else' branch must be the last branch in a 'when' expression."
        })
    }

    @Test
    func acceptsElseAsTheFinalWhenBranch() throws {
        let source = """
        fun subjectExpression(value: Int): Int = when (value) { 1 -> 2; else -> 1 }
        fun subjectlessExpression(): Int = when { true -> 2; else -> 1 }
        fun statement(value: Int) {
            when (value) { 1 -> println(2); else -> println(1) }
        }
        """
        let ctx = makeContextFromSource(source)
        try runFrontend(ctx)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct WhenInfixDeclarationBoundaryTests {
    struct TestCase: CustomTestStringConvertible {
        let member: Bool
        let following: String
        let expectedFunCount: Int
        let expectedClassCount: Int
        let expectedPropertyCount: Int

        var testDescription: String {
            "member=\(member), following='\(following)'"
        }
    }

    private static let testCases: [TestCase] = [
        TestCase(member: false, following: "fun after() = 4", expectedFunCount: 2, expectedClassCount: 0, expectedPropertyCount: 0),
        TestCase(member: false, following: "class After", expectedFunCount: 1, expectedClassCount: 1, expectedPropertyCount: 0),
        TestCase(member: false, following: "val after = 4", expectedFunCount: 1, expectedClassCount: 0, expectedPropertyCount: 1),
        TestCase(member: true, following: "fun after() = 4", expectedFunCount: 2, expectedClassCount: 1, expectedPropertyCount: 0),
        TestCase(member: true, following: "class After", expectedFunCount: 1, expectedClassCount: 2, expectedPropertyCount: 0),
        TestCase(member: true, following: "val after = 4", expectedFunCount: 1, expectedClassCount: 1, expectedPropertyCount: 1),
    ]

    @Test(arguments: testCases)
    func whenInfixKeepsItsSuffixAndFollowingDeclaration(testCase: TestCase) throws {
        let prefix = testCase.member ? "class Demo {\nprivate " : ""
        let function = """
        fun choose(flag: Boolean): Pair<Int, Int> = when (flag) {
            true -> 1
            false -> 2
        } to 3
        """
        let source = prefix + function + "\n" + testCase.following + (testCase.member ? "\n}" : "")
        let parsed = parse(source)
        let choose = try #require(parsed.arena.nodes.first { $0.kind == .funDecl })

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        #expect(choose.range.end.offset == prefix.utf8.count + function.utf8.count)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == testCase.expectedFunCount)
        #expect(parsed.arena.nodes.count { $0.kind == .classDecl } == testCase.expectedClassCount)
        #expect(parsed.arena.nodes.count { $0.kind == .propertyDecl } == testCase.expectedPropertyCount)
    }
}

@Suite
struct WhenInitializerLambdaSemicolonTests {
    @Test
    func semicolonInsideBranchLambdaOfPropertyInitializerWhen() throws {
        let parsed = parse("""
        fun main() {
            var calls = ""
            val r = when (1) {
                0 -> run { calls += "x"; 1 }
                1 -> run { calls += "y"; 2 }
                else -> 3
            }
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 3)
    }

    @Test
    func semicolonInsideBranchLambdaOfSubjectlessPropertyInitializerWhen() throws {
        let parsed = parse("""
        fun main() {
            var calls = ""
            val r = when {
                calls.isEmpty() -> run { calls = "x"; 1 }
                else -> 3
            }
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }

    @Test
    func semicolonInsideBranchLambdaOfFunctionBodyWhen() throws {
        let parsed = parse("""
        fun g(b: () -> Unit) {}
        fun h(x: Int) {}
        fun f() = when {
            true -> g { h(1); h(2) }
            else -> {}
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }

    @Test
    func semicolonInsideBranchAndElseLambdasOfFunctionBodyWhen() throws {
        let parsed = parse("""
        fun g(b: () -> Unit) {}
        fun h(x: Int) {}
        fun f(x: Int) = when (x) {
            1 -> g { h(1); h(2) }
            else -> g { h(3); h(4) }
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }

    @Test
    func semicolonInsideBranchLambdaOfBlockStatementWhen() throws {
        let parsed = parse("""
        fun g(b: () -> Unit) {}
        fun h(x: Int) {}
        fun f() {
            when {
                true -> g { h(1); h(2) }
                else -> g { h(3); h(4) }
            }
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: ["", "suspend ", "List<Int>.", "String?.", "(List<Int>?)."])
    func whenSubjectKeepsMultilineContextFunctionType(prefix: String) {
        let lexed = lex("(val item:\ncontext(String) \(prefix)() -> String = value)\nfun after() {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let group = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)
        let tokens = parser.arena.children(of: group).compactMap { child -> TokenKind? in
            guard case let .token(id) = child else { return nil }
            return parser.arena.token(id)?.kind
        }
        #expect(tokens.contains(.symbol(.assign)))
        #expect(tokens.last == .symbol(.rParen))
        #expect(parser.stream.peek().kind == .keyword(.fun))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test
    func whenSubjectPrefixContracts() {
        let cases: [(subject: String, end: TokenKind)] = [
            ("val get = value )", .eof),
            ("val `when`: Array<(T = U)\nfun T> = value )", .eof),
            ("val item: List<(T = U)> =\nfun after() {}", .keyword(.fun)),
            ("val item:\nfun next() = value )", .keyword(.val)),
            ("val item:\n@A Int = value )", .keyword(.val)),
            ("val item:\nopen = value )", .eof),
            ("val item:\nprivate fun next() = value )", .keyword(.val)),
            ("val item: T, U = value )", .keyword(.val)),
            ("var item: T = value )", .keyword(.var)),
        ]
        for fixture in cases {
            let lexed = lex("(\n" + fixture.subject)
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen,
                                          allowsWhenSubjectVariable: true)
            #expect(parser.stream.peek().kind == fixture.end, "\(fixture.subject)")
            if fixture.end == .eof {
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == parser.stream.peek().range)
            }
        }
    }

    @Test(arguments: [
        ("val item:\ncontext = value )", false),
        ("val item:\ncontext? = value )", false),
        ("val item: List<\ncontext(T)> = value )", false),
        ("val item: T\ncontext(receiver: R) fun next() = value )", true),
    ])
    func whenSubjectContextBoundaryUsesTheTypeCursor(subject: String, rejects: Bool) {
        let lexed = lex("(\n" + subject)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)
        if rejects {
            #expect(parser.stream.index == 1)
            #expect(parser.stream.peek().kind == .keyword(.val))
            #expect(parser.arena.tokens == [lexed.tokens[0]])
            #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
            #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[1].range)
        } else {
            #expect(parser.stream.atEOF())
            #expect(parser.diagnostics.diagnostics.isEmpty)
        }
    }

    @Test(arguments: [
        ("context = value )", false),
        ("context? = value )", false),
        ("context(receiver: R) fun next() = value )", true),
    ])
    func whenSubjectContextAfterModifiers(subject: String, rejects: Bool) {
        let lexed = lex("(\nval item: T\nprivate inline " + subject)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)

        #expect(parser.modifierDeclarationLookahead == [5: rejects, 6: rejects, 7: rejects])
        if rejects {
            #expect(parser.stream.index == 1)
            #expect(parser.arena.tokens == [lexed.tokens[0]])
            #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
            #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[1].range)
        } else {
            #expect(parser.stream.atEOF())
            #expect(parser.diagnostics.diagnostics.isEmpty)
        }
    }

    @Test
    func whenSubjectPrefixBudgetContracts() {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        for typeLength in [limit - 1, limit] {
            let lexed = lex("(\nval subject: " + String(repeating: "T ", count: typeLength) + "= value )")
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen,
                                          allowsWhenSubjectVariable: true)
            if typeLength < limit {
                #expect(parser.stream.atEOF())
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                let assignIndex = 4 + typeLength
                #expect(parser.stream.index == 1)
                #expect(lexed.tokens[assignIndex].kind == .symbol(.assign))
                #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0004"])
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[assignIndex].range)
            }
        }

        let modifiers = String(repeating: "private ", count: limit)
        let lexed = lex("(\nval subject:\n" + modifiers + "fun next() = value )")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)
        let firstModifier = 4
        let exhaustedAt = firstModifier + limit
        #expect(parser.stream.index == 1)
        #expect(lexed.tokens[exhaustedAt].kind == .keyword(.fun))
        #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0004"])
        #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[exhaustedAt].range)
        #expect(parser.modifierDeclarationLookahead[firstModifier] == true)
        #expect(parser.modifierDeclarationLookahead[exhaustedAt] == nil)
        #expect(parser.modifierDeclarationLookahead[1] == nil)
    }

    @Test
    func whenSubjectModifierProbeUsesTheTypeCursor() {
        let subjectStart = 1
        let firstModifier = 4
        let lastModifier = 5
        let terminal = 6
        for (type, declares) in [("private\ninline T", false), ("private\ninline fun next()", true)] {
            let lexed = lex("(\nval subject:\n" + type + " = value )")
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
            parser.modifierDeclarationLookahead[subjectStart] = !declares
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)
            #expect(parser.modifierDeclarationLookahead == [
                subjectStart: !declares, firstModifier: declares, lastModifier: declares, terminal: declares,
            ])
            #expect(parser.stream.atEOF() == !declares)
            #expect(parser.diagnostics.diagnostics.map(\.code) == (declares ? ["KSWIFTK-PARSE-0004"] : []))
            if declares {
                #expect(parser.stream.index == subjectStart)
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[subjectStart].range)
            }
        }

        let lexed = lex("(\nval subject:\nopen = value )")
        for cached in [false, true] {
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
            parser.modifierDeclarationLookahead[firstModifier] = cached
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)
            #expect(parser.modifierDeclarationLookahead == [firstModifier: cached])
            #expect(parser.stream.atEOF() == !cached)
            #expect(parser.diagnostics.diagnostics.map(\.code) == (cached ? ["KSWIFTK-PARSE-0004"] : []))
        }
    }
}

@Suite
struct TryExpressionSyntaxTests {
    @Test(arguments: [
        "fun main() { println(try { 5 }) }",
        "fun main() { try { println(\"t\") } }",
        "fun main() { println(try { \"s\" as? Int } .let { it }) }",
        "fun main() { val value = try { 5 } }",
        "val value = try { 5 }",
        "fun value() = try { 5 }",
        "fun main() { val f = { try { 5 } } }",
        "fun main() { try { try { 5 } } finally { } }",
    ])
    func missingHandlerReportsOnce(_ source: String) throws {
        let ctx = makeContextFromSource(source)
        try runFrontend(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0016" }
        #expect(errors.count == 1)
        let error = try #require(errors.first)
        #expect(error.severity == .error)
        #expect(error.message == "Expected 'catch' or 'finally' after 'try' block.")
        let range = try #require(error.primaryRange)
        #expect(String(decoding: Array(source.utf8)[range.start.offset ..< range.end.offset], as: UTF8.self) == "try")
    }

    @Test(arguments: [
        "try { 5 } catch (e: Exception) { 6 }",
        "try { 5 } finally { }",
        "try { 5 } catch (e: Exception) { 6 } finally { }",
        "try { 5 }\ncatch (e: Exception) { 6 }\ncatch (e: Throwable) { 7 }",
        "try { 5 }\nfinally { }",
        "(try { 5 } finally { }).let { it }",
    ])
    func validHandlersRemainAccepted(_ expression: String) throws {
        let ctx = makeContextFromSource("fun main() { println(\(expression)) }")
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        #expect(ast.arena.exprs.contains { if case .tryExpr = $0 { true } else { false } })
    }

    @Test
    func syntaxRecoveryPreservesFollowingDeclaration() {
        let source = "try { 5 }\nfun after() = 7"
        let parsed = parse(source)
        #expect(parsed.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0016" }.count == 1)
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == 1)
    }
}

@Suite
struct BareThrowTests {
    @Test
    func rejectsThrowWithoutExpression() throws {
        let ctx = makeContextFromSource("fun main() { throw }")
        try runFrontend(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-PARSE-0001"])
    }

    @Test
    func keepsThrowWithExpression() throws {
        let ctx = makeContextFromSource("fun main() { throw IllegalStateException(\"x\") }")
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
#endif
