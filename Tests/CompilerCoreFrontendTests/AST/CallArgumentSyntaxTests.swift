@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct InfixCallLambdaImplicitLabelTests {
    @Test
    func infixCallStoresCalleeAsDirectLambdaLabel() throws {
        let (ast, ctx) = try buildASTModule(from: """
        infix fun Int.myMap(block: () -> Unit) {}
        fun test() {
            0 myMap { return@myMap }
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .block(statements, _) = function.body,
              let callID = statements.first,
              case let .memberCall(_, callee, _, args, _) = ast.arena.expr(callID),
              callee == ctx.interner.intern("myMap"),
              let argument = args.first,
              case let .lambdaLiteral(_, body, label?, _) = ast.arena.expr(argument.expr)
        else {
            Issue.record("Expected an infix call with a lambda labeled by its callee")
            return
        }

        #expect(label == ctx.interner.intern("myMap"))
        guard case let .returnExpr(_, returnLabel?, _) = ast.arena.expr(body) else {
            Issue.record("Expected the lambda body to retain its local return label")
            return
        }
        #expect(returnLabel == label)
    }

    @Test
    func infixCallKeepsFollowingInfixOperatorOutsideLambdaArgument() throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun test() = 0 first { 1 } second 2",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(expression, _) = function.body,
              case let .memberCall(receiver, second, _, _, _) = ast.arena.expr(expression),
              second == ctx.interner.intern("second"),
              case let .memberCall(_, first, _, arguments, _) = ast.arena.expr(receiver),
              first == ctx.interner.intern("first"),
              let argument = arguments.first,
              case let .lambdaLiteral(_, _, label?, _) = ast.arena.expr(argument.expr)
        else {
            Issue.record("Expected left-associated infix calls with the lambda as the first call's argument")
            return
        }

        #expect(label == ctx.interner.intern("first"))
    }
}

#if canImport(Testing)
@Suite
struct CallArgumentParsingTests {
    @Test(arguments: [
        "f(1 2)", "f(1b)", "f(1c)", "f(1x)", "f(1z)",
        "f(\"x\" y)", "f(a b)", "f(1b, 2)", "listOf(1, 2 z)",
        "println(listOf(1b))", "println(listOf(1b).size)",
        "obj.f(1 2)", "obj?.f(1b)", "f<Int>(1b)", "obj.f<Int>(1b)",
        "f(value = 1 2)", "f(*items other)", "f(1\n2)",
    ])
    func rejectsMissingArgumentSeparator(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()

        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0015"
        })
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "Expected ',' or ')' after call argument.")
    }

    @Test(arguments: [
        "f(,1)", "f(1,,2)", "f(,)", "f(,,)", "f(1,,)",
        "f(x = ,1)", "f(x = )", "f(*)", "f(*,)", "f(,,1)",
        "obj.f(,1)", "obj?.f(,1)", "f<Int>(,1)", "println(f(,1))",
        "g(f(,1), 2)",
    ])
    func rejectsEmptyArgumentElement(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()

        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0022"
        })
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "Expected an argument.")
    }

    @Test(arguments: [
        "fun main() { println(f(,1)) }",
        "fun main() { val v = f(1,,2) }",
        "fun main() { println(obj.f(,1)) }",
        "fun f(x: Int) = x\nfun main() { println(f(x = ,1)) }",
        "enum class E(val x: Int) { A(,1) }",
        "open class Base(x: Int)\nclass C : Base(,1)",
        "open class Base(x: Int, y: Int)\nclass C : Base(1,,2)",
        "open class Base()\nclass C : Base(,)",
        "open class Base(x: Int)\nclass C : Base(x = ,1)",
        "open class Base(x: Int)\nclass C : Base {\n    constructor() : super(,1)\n}",
    ])
    func frontendReportsEmptyArgumentElement(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0022" && $0.severity == .error
        })
    }

    @Test(arguments: [
        "open class Base(x: Int)\nclass C : Base(1 2)",
        "open class Base(x: Int)\nclass C : Base(x = 1 2)",
    ])
    func frontendReportsMissingSupertypeArgSeparator(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0015" && $0.severity == .error
        })
    }

    @Test
    func emptyArgumentElementDiagnosticPointsToComma() throws {
        let lexed = lex("f(,1)")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0022"
        })
        #expect(diagnostic.primaryRange?.start.offset == 2)
        #expect(diagnostic.primaryRange?.end.offset == 3)
    }

    @Test(arguments: [
        "f()", "f(1)", "f(1, 2)", "f(1,)", "f(1,\n2,\n)",
        "f(value = 1, other = 2)", "f(*items, 2)", "f(1 + 2)",
        "f(a to b)", "f(1L, 2u, 3UL, 4f)", "f(g(1, 2).size, 3)",
        "obj?.f<Int>(1, 2)", "f(1) { 2 }", "f({ 1 }, ({ 2 }))",
        "println(f(b = { 2 }(), a = { 3 }()))",
    ])
    func acceptsValidArguments(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        #expect(parser.parse() != nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(parser.current() == nil)
    }

    @Test(arguments: [
        ("f(1) { 2 }", 0, 2, "f"),
        ("f<Int>(1) { 2 }", 1, 2, "f"),
        ("f { 2 }", 0, 1, "f"),
        ("f<Int> { 2 }", 1, 1, "f"),
        ("f(1) done@ { 2 }", 0, 2, "done"),
        ("f<Int>(1) done@ { 2 }", 1, 2, "done"),
        ("f done@ { 2 }", 0, 1, "done"),
        ("f<Int> done@ { 2 }", 1, 1, "done"),
    ])
    func typedAndUntypedTrailingCallsPreserveShapeAndRange(_ source: String, expectedTypeArgs: Int, expectedArgs: Int, expectedLabel: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let expression = try #require(parser.parse())
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        guard case let .call(callee, typeArgs, args, range) = arena.expr(expression),
              case let .nameRef(name, _) = arena.expr(callee),
              let trailing = args.last,
              case let .lambdaLiteral(_, _, label?, _) = arena.expr(trailing.expr)
        else {
            Issue.record("Expected a direct call with a trailing lambda")
            return
        }
        #expect(name == lexed.interner.intern("f"))
        #expect(typeArgs.count == expectedTypeArgs)
        #expect(args.count == expectedArgs)
        #expect(trailing.isTrailingLambda)
        #expect(label == lexed.interner.intern(expectedLabel))
        #expect(range.start.offset == 0)
        #expect(range.end.offset == source.utf8.count)
    }

    @Test
    func frontendAcceptsNamedArgumentsWithImmediatelyInvokedLambdas() throws {
        let source = """
        fun f(a: Int, b: Int) = a * 10 + b
        fun main() {
            println(f(b = { 2 }(), a = { 3 }()))
        }
        """
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0015"
        })
    }

    @Test(arguments: [
        "fun main() { println(1 2) }",
        "fun main() { println(1b) }",
        "fun main() { println(\"x\" y) }",
        "fun main() { val a = 7; println(a b) }",
        "fun main() { println(listOf(1b).size) }",
        "fun main() { val xs = listOf(1, 2 z) }",
        "fun value() = f(1b)",
        "val value = f(1b)",
        "fun main() { val block = { f(1b) } }",
        "fun main() { var x = 0; when (0) { else -> x = f(1b) } }",
    ])
    func frontendReportsMissingSeparator(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0015" && $0.severity == .error
        })
    }

    @Test
    func diagnosticPointsToUnexpectedToken() throws {
        let lexed = lex("f(1 2)")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first)
        #expect(diagnostic.primaryRange?.start.offset == 4)
        #expect(diagnostic.primaryRange?.end.offset == 5)
    }

    @Test
    func rejectsFloatingLiteralFollowedByIdentifier() throws {
        let lexed = lex("1e5e5")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parse() != nil)
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0018"
        })
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "Unexpected token after expression.")
        #expect(diagnostic.primaryRange?.start.offset == 3)
    }

    @Test
    func frontendRejectsKuu1884MinimalReproduction() throws {
        let source = """
        fun main() {
            val f = 1e5e5
            println(f)
        }
        """
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        let diagnostics = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0018"
        }
        #expect(diagnostics.count == 1)
        let diagnostic = try #require(diagnostics.first)
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.primaryRange?.start.offset == "fun main() {\n    val f = 1e5".utf8.count)
    }

    @Test(arguments: [
        "fun f(x: Int): Int = x\nfun g(x: Int): Int = x\nfun h(): (Int) -> Int = { f(g(it) }",
        "fun f(x: Int): Int = x\nfun h(): (Int) -> Int = { f(it }",
        "fun f(x: Int): Int = x\nfun h(): (Int) -> Int = { f(it, }",
        "fun f(x: Int): Int = x\nfun main() { val l = { y: Int -> f(y }; println(l(1)) }",
        "fun main() { val l = { listOf(1).size }; println(l(1.toString()) }",
        "class A { fun f(x: Int) = x }\nfun h(a: A): (Int) -> Int = { a.f(it }",
        "class A { fun f(x: Int) = x }\nfun h(a: A): (Int) -> Int = { a?.f(it }",
        "fun <T> f(x: T) = x\nfun h(): (Int) -> Int = { f<Int>(it }",
    ])
    func frontendRejectsCallUnclosedBeforeEnclosingLambdaEnd(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0015" && $0.severity == .error
        })
    }

    @Test
    func frontendAcceptsWellFormedNestedCallInsideLambda() throws {
        let source = """
        fun f(x: Int): Int = x * x
        fun g(x: Int): Int = x + 2
        fun h(): (Int) -> Int = { f(g(it)) }
        """
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0015"
        })
    }
}

@Suite
struct NamedVarargArgumentParsingTests {
    @Test(arguments: [
        ("xs = values", true, false),
        ("xs = *values", true, true),
        ("*values", false, true),
    ])
    func preservesArgumentLabelAndSpread(
        argument: String, named: Bool, spread: Bool
    ) throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun main() = h(\(argument))", includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let function = try #require(firstFunDecl(named: "main", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case let .call(_, _, args, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected the function body to remain a call")
            return
        }
        #expect(args.count == 1)
        let arg = try #require(args.first)
        #expect(arg.label == (named ? ctx.interner.intern("xs") : nil))
        #expect(arg.isSpread == spread)
        guard case let .nameRef(value, _) = ast.arena.expr(arg.expr) else {
            Issue.record("Expected the array expression to remain the argument")
            return
        }
        #expect(value == ctx.interner.intern("values"))
    }
}
#endif
