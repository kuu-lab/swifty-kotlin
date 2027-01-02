import Foundation
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite
struct AnonymousFunctionStartLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }

    @Test
    func tokenWordsArePassedWithoutASeparateCountHeader() {
        let cases: [([UInt64], Bool)] = [
            ([bit(0), bit(1)], true),
            ([bit(0), bit(13), bit(1)], false),
            ([bit(0), bit(13), bit(7), bit(1)], true),
            ([bit(0), bit(2), bit(6), bit(1)], false),
            ([bit(0), bit(9), bit(1)], false),
            ([bit(13), bit(1)], false),
        ]
        for (words, expected) in cases {
            #expect(LeanParser.anonymousFunctionStart(words: words) == expected)
        }
    }

    private final class LookaheadReads {
        var count = 0
    }

    private struct CountedLookaheadTokens: Collection {
        let storage: ArraySlice<Token>
        let reads: LookaheadReads

        var startIndex: Int { storage.startIndex }
        var endIndex: Int { storage.endIndex }
        func index(after i: Int) -> Int { storage.index(after: i) }

        subscript(position: Int) -> Token {
            reads.count += 1
            return storage[position]
        }
    }

    @Test(arguments: [4297, 4298, 4299, 200_000])
    func boundedLookaheadPreservesTightWindowAndCountsReads(size: Int) throws {
        let lexed = lex("fun")
        let range = try #require(lexed.tokens.first?.range)
        let name = lexed.interner.intern("name")
        typealias Pair = (TokenKind, UInt64)
        let generic: [Pair] = [(.symbol(.lessThan), bit(5)), (.symbol(.greaterThan), bit(6))]
        let identifier: Pair = (.identifier(name), bit(13))
        let parens: [Pair] = [(.symbol(.lParen), bit(1))]
            + Array(repeating: identifier, count: 4094)
            + [(.symbol(.rParen), bit(2)), (.symbol(.question), bit(14)),
               (.symbol(.dot), bit(7)), identifier]
        let tight: [Pair] = [(.keyword(.fun), bit(0))]
            + Array(repeating: generic, count: 99).flatMap { $0 } + parens
        #expect(tight.count == 4298)
        let input = Array((tight + Array(repeating: identifier, count: max(0, size - tight.count))).prefix(size))
        let tokens = Array(repeating: Token(kind: .eof, range: range), count: 7)
            + input.map { Token(kind: $0.0, range: range) }
        let reads = LookaheadReads()
        let slice = CountedLookaheadTokens(storage: tokens.dropFirst(7), reads: reads)
        #expect(slice.startIndex == 7)
        let full = try #require(LeanParser.anonymousFunctionStart(words: input.map { $0.1 }))
        #expect(full == (size == 4297))
        #expect(BuildASTPhase.ExpressionParser.isAnonymousFunctionLiteralStart(tokens: slice, at: slice.startIndex) == full)
        #expect(reads.count == min(size, 4298))
    }

    @Test
    func anonymousFunctionParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        val f = fun(x: Int): Int = x * 2
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func receiverAnonymousFunctionParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        val f = fun Int.(): Int = this + 1
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func namedFunctionDeclarationIsNotConsumedAsAnonymousFunction() throws {
        let (_, context) = try buildASTModule(from: """
        fun named(x: Int): Int = x
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func contextAnonymousFunctionParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)
        val f = context(x: String) fun(): String = x
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

extension AnonymousFunctionStartLeanTests {
    @Test(arguments: [
        ("context(cb: (Int) -> Int) suspend inline fun() = 1", 12 as Int?),
        ("context(x: String) fun(", 6),
        ("context() fun() = 1", 3),
        ("context()\nfun() = 1", nil),
        ("context() /* comment */\nfun() = 1", nil),
        ("context(x: String)\nfun() = 1", 6),
        ("context fun() = 1", nil),
        ("context(cb: (Int) -> Int suspend fun() = 1", nil),
        ("context(x: String) suspend", nil),
        ("context(x: String); fun() = 1", nil),
        ("context(x: String) get fun() = 1", nil),
        ("context(x: String) fun (String).named() = 1", nil),
    ])
    func contextualPrefixReturnsRelativeAnonymousFunctionOffset(_ source: String, _ expected: Int?) {
        let lexed = lex("val f = " + source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropFirst(2).dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        parser.index += 1

        #expect(parser.contextParameterAnonymousFunctionOffset() == expected)
        #expect(!lexed.diagnostics.hasError)
    }
}

#if canImport(Testing)
@Suite
struct AnonymousFunctionBodyParsingTests {
    @Test(arguments: [
        "fun main() { val g = fun(x: Int) = x * 2 }",
        "val f = fun() = 1",
        "val f = named@ fun(): String = \"ok\"",
    ])
    func acceptsPlainExpressionBodies(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        try JVMSourceValidationPhase().run(context)

        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        ("val f = named@ fun(): String = \"ok\"", true),
        ("val f = named@fun(x: Int): Int = x", true),
        ("val f = `named label`@ fun(): Int { return 1 }", true),
        ("val f = named@ fun String.(): String = this", true),
        ("fun host() { named@ fun(): Int = 1 }", true),
        ("val f = fun(): Int = 1", true),
        ("val f = named@ { 1 }", true),
        ("fun host() { named@ while (true) { break@named } }", true),
        ("val f = named @ fun(): Int = 1", false),
        ("val f = named@ fun(): Int", false),
        ("val f = named@ fun declared(): Int = 1", false),
        ("val f = named@ fun(", false),
    ])
    func validatesJVMLabeledAnonymousFunctionHeaders(source: String, accepted: Bool) throws {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(ctx)
        try JVMSourceValidationPhase().run(ctx)
        #expect(ctx.diagnostics.hasError == !accepted, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func expressionBodyInsideArrayLambdaIsPreserved() throws {
        let (ast, context) = try buildASTModule(from: """
        fun main() {
            val funcs = Array(3) { fun(): Int = it * it }
        }
        """, includeStdlib: false)

        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0426"
        }, "\(context.diagnostics.diagnostics)")

        let snapshot = ast.arena.snapshot()
        let anonymousFunctionBodies = snapshot.expressions.enumerated().compactMap { entry -> FunctionBody? in
            let (index, expression) = entry
            let expressionID = ExprID(rawValue: Int32(index))
            guard snapshot.anonymousFunctionExpressions.contains(expressionID),
                  case let .localFunDecl(_, _, _, _, body, _, _, _, _) = expression
            else {
                return nil
            }
            return body
        }
        #expect(anonymousFunctionBodies.contains { body in
            if case .expr = body { return true }
            return false
        })
    }

    @Test(arguments: [
        "@file:OptIn(kotlin.ExperimentalContextParameters::class)\nval y = context(p: String) fun() = p",
        "val y = fun String.(): String = this",
        "@file:OptIn(kotlin.ExperimentalContextParameters::class)\nval y = context(p: String) fun String.() = p",
    ])
    func acceptsContextReceiverExpressionBodies(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func newlineBetweenContextPrefixAndAnonymousFunctionParses() throws {
        let (_, context) = try buildASTModule(from: """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)
        fun main() {
            with("O") {
                val f = context(a: String)
                fun(y: String): String = a + y
            }
        }
        """, includeStdlib: false)

        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func newlineBetweenContextPrefixAndAnonymousFunctionParsesInUnbracedIfBranch() throws {
        let (ast, context) = try buildASTModule(from: """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)
        fun main() {
            with("O") {
                if (true) context(a: String)
                fun(y: String): String = a + y
            }
        }
        """, includeStdlib: false)

        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let snapshot = ast.arena.snapshot()
        #expect(snapshot.expressions.contains { expression in
            guard case let .ifExpr(_, thenID, _, _) = expression else {
                return false
            }
            return snapshot.anonymousFunctionExpressions.contains(thenID)
        })
    }

    @Test
    func malformedContextPrefixInUnbracedIfBranchIsRejected() throws {
        let (_, context) = try buildASTModule(from: """
        fun context(x: Int) {}
        fun main() {
            if (true) context(42)
            fun(y: String): String = y
        }
        """, includeStdlib: false)

        assertExpectedDiagnostics([
            .error("KSWIFTK-PARSE-0030", containing: "context parameters must be named"),
        ], in: context)
    }

    @Test(arguments: [
        ("context() fun(): String = \"ok\"", "Empty context parameter list."),
        ("context(a: String,, b: String) fun(): String = \"ok\"", "Expecting a parameter declaration."),
    ])
    func malformedContextParameterListsAreRejected(_ expression: String, _ message: String) throws {
        let (_, context) = try buildASTModule(from: """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)
        val f = \(expression)
        """, includeStdlib: false)

        assertExpectedDiagnostics([
            .error("KSWIFTK-PARSE-0001", containing: message),
        ], in: context)
    }

    @Test(arguments: [
        "context() fun f(): String = \"ok\"",
        "context() val p: String get() = \"ok\"",
    ])
    func rejectsEmptyNamedContextDeclarations(source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-PARSE-0001"
                && $0.message.contains("Empty context parameter list.")
        })
    }

    @Test(arguments: [
        ("context() fun f() {}", false),
        ("context() val p: String get() = \"ok\"", false),
        ("@Suppress(\"x\") context() fun f() {}", false),
        ("val f = context() fun(): String = \"ok\"", false),
        ("fun demo() { val f = context() fun(): String = \"ok\" }", false),
        ("fun context(): String = \"ok\"\nfun demo() { val f = context() fun(): String = \"ignored\" }", false),
        ("context(a: String) fun f(): String = a", true),
        ("context(a: String,) fun f(): String = a", true),
        ("val f = context(a: String,) fun(): String = a", true),
        ("fun context(): String = \"ok\"\nfun demo() { println(context()) }", true),
        ("fun context(): String = \"ok\"\nfun demo() { context()\nfun(): String = \"ignored\" }", true),
        ("fun context(): String = \"ok\"\nfun demo() { val f = context()\nfun(): String = \"ignored\"\nprintln(f) }", true),
    ])
    func validatesNonemptyNamedContextPrefix(source: String, valid: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.diagnostics.map(\.code) == (valid ? [] : ["KSWIFTK-JVM-0001"]))
    }

    @Test
    func trailingCommaInContextPrefixStillParsesAnonymousFunction() throws {
        let (ast, context) = try buildASTModule(from: """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)
        val f = context(a: String,)
        fun(): String = a
        """, includeStdlib: false)

        assertExpectedDiagnostics([], in: context)
        let snapshot = ast.arena.snapshot()
        #expect(snapshot.localFunContextReceivers.values.contains { $0.count == 1 })
    }

    @Test
    func newlineBetweenContextPrefixAndAnonymousFunctionParsesInTopLevelInitializer() throws {
        let (_, context) = try buildASTModule(from: """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)
        val f = context(a: String)
        fun(y: String): String = a + y
        """, includeStdlib: false)

        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func semicolonBetweenContextPrefixAndAnonymousFunctionDoesNotParseAsContextualFunction() throws {
        let (_, context) = try buildASTModule(from: """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)
        fun main() {
            val f = context(a: String);
            fun(y: String): String = a + y
        }
        """, includeStdlib: false)

        #expect(context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun main() { val g = fun(x: Int) { return x * 2 } }",
        "val f = fun() { return 1 }",
    ])
    func acceptsBlockBodies(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "val f = fun(): Int",
        "val f = fun()",
        "val f = fun String.(x: Int): Int",
        "fun main() { val f = fun(): Int }",
        "fun main() { val f = l@ fun(): Int }",
        "fun main() { fun(): Int }",
        "fun foo(x: () -> Int) {}\nfun main() { foo(fun(): Int) }",
        "fun main() { val f = fun(): Int\n    f() }",
        "class C { fun m() { val h = fun(): Int } }",
        "fun main() { val f = fun(): List<Int> }",
        "fun main() { val f = fun(): Int; f() }",
        "fun foo(block: () -> () -> Int) {}\nfun main() { foo { fun(): Int } }",
    ])
    func bodilessAnonymousFunctionReportsMustHaveBody(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0426"
                && $0.message == "function 'anonymous' must have a body."
        }, "\(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0015" || $0.code == "KSWIFTK-PARSE-0001"
        }, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "val f = fun <T>(x: T) = x",
        "val f = fun <T>(): Int",
        "fun main() { val f = fun <T> String.(x: T): T = x }",
    ])
    func genericAnonymousFunctionReportsProhibitedTypeParameters(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0001"
                && $0.message == "type parameters are prohibited here."
        }, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun main() { val f = Array(3) { fun(): Int = it * it } }",
        "fun main() { val f = run { fun(): Int = 7 } }",
        "fun main() { listOf(1).forEach { fun(): Int = it } }",
        "fun main() { val f = { fun(x: Int): Int = x + 1 }() }",
        "fun main() { val f = Array(2) { val b = it + 1\n    fun(): Int = b * 2 } }",
    ])
    func lambdaBodyExpressionBodyAnonymousFunction(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun main() { val f = run { fun(): Int } }",
        "fun main() { listOf(1).forEach { fun(): Int } }",
    ])
    func lambdaBodyBodilessAnonymousFunctionReportsMustHaveBody(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0426"
                && $0.message == "function 'anonymous' must have a body."
        }, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        ("fun main() { fun Int.(): Int = this * 2 }", false),
        ("fun main() { val f = { fun Int.(): Int = this * 2 } }", false),
        ("fun main() { listOf(1).forEach { fun Int.(): Int = this * it } }", false),
        ("fun main() { fun <T>(x: T) = x }", true),
    ])
    func statementPositionNamelessAnonymousFunctions(_ source: String, expectsTypeParameterError: Bool) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        if expectsTypeParameterError {
            #expect(context.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-PARSE-0001"
                    && $0.message == "type parameters are prohibited here."
            }, "\(context.diagnostics.diagnostics)")
        } else {
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        }
    }
}
#endif

@Suite
struct BalancedAnonymousFunctionDelimiterTests {
    @Test(arguments: [
        ("(x(y)) tail", false, 6),
        ("({}) tail", false, 4),
        ("(x} tail", false, 4),
        ("(", false, 1),
        ("{x{y}} tail", true, 6),
        ("{(x)} tail", true, 5),
        ("{x) tail", true, 4),
        ("{", true, 1),
        ("tail", false, 0),
        ("tail", true, 0),
        ("", false, 0),
        ("", true, 0),
    ])
    func skipBalancedRetainsCursorAtMatchingCloseOrEOF(
        _ source: String, _ braces: Bool, _ consumed: Int
    ) {
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        if braces {
            parser.skipBalanced(open: .lBrace, close: .rBrace)
        } else {
            parser.skipBalanced(open: .lParen, close: .rParen)
        }
        #expect(parser.index == tokens.startIndex + consumed)
        #expect(parser.current()?.kind == tokens.dropFirst(consumed).first?.kind)
    }
}
