#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct BraceInDefaultValueParameterTests {
    @Test
    func multilineScopeFunctionDefaultPreservesLambdaAndFollowingParameter() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun f(x: Int = run {
            var count = 0
            count = count + 1
            count
        }, y: Int = 2): Int = x + y
        """, includeStdlib: false)
        let funDecl = try #require(firstFunDecl(named: "f", in: ast, interner: ctx.interner))

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        #expect(funDecl.valueParams.map(\.name) == ["x", "y"].map(ctx.interner.intern))
        #expect(funDecl.valueParams.allSatisfy { $0.hasDefaultValue })
        let defaultValue = try #require(funDecl.valueParams.first?.defaultValue)
        guard case let .call(_, _, args, _) = ast.arena.expr(defaultValue),
              let lambda = args.first?.expr,
              case let .lambdaLiteral(_, body, _, _) = ast.arena.expr(lambda),
              case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected a scope-function call with a block lambda")
            return
        }
        #expect(statements.count == 2)
        let result = try #require(trailingExpr)
        guard case let .nameRef(name, _) = ast.arena.expr(result) else {
            Issue.record("Expected the lambda to return count")
            return
        }
        #expect(name == ctx.interner.intern("count"))
    }

    @Test
    func testScopeFunctionDefaultValueDoesNotTruncateParameterList() throws {
        let (ast, ctx) = try buildASTModule(from: """
        package demo
        fun f(x: Int = run { 5 }): Int = x
        """, includeStdlib: false)
        let funDecl = try #require(firstFunDecl(named: "f", in: ast, interner: ctx.interner))

        #expect(funDecl.valueParams.map(\.name) == [ctx.interner.intern("x")])
        #expect(funDecl.valueParams.first?.hasDefaultValue == true)
    }

    @Test
    func testLambdaLiteralDefaultValueDoesNotTruncateParameterList() throws {
        let (ast, ctx) = try buildASTModule(from: """
        package demo
        fun g(action: () -> Int = { 42 }): Int = action()
        """, includeStdlib: false)
        let funDecl = try #require(firstFunDecl(named: "g", in: ast, interner: ctx.interner))

        #expect(funDecl.valueParams.map(\.name) == [ctx.interner.intern("action")])
        #expect(funDecl.valueParams.first?.hasDefaultValue == true)
    }

    @Test
    func testParameterAfterBraceContainingDefaultIsNotDropped() throws {
        let (ast, ctx) = try buildASTModule(from: """
        package demo
        fun h(x: Int = run { 1 }, y: Int = 2): Int = x + y
        """, includeStdlib: false)
        let funDecl = try #require(firstFunDecl(named: "h", in: ast, interner: ctx.interner))

        #expect(funDecl.valueParams.map(\.name) == ["x", "y"].map(ctx.interner.intern))
        #expect(funDecl.valueParams.allSatisfy { $0.hasDefaultValue })
    }

    @Test
    func testDefaultLambdaPreservesSemicolonStatementBoundaries() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun f(value: Int = run { var count = 0; count = count + 1; count }, tail: Int = 2): Int = value + tail
        """, includeStdlib: false)
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: ctx.interner))
        #expect(function.valueParams.count == 2)
        let defaultExpr = try #require(function.valueParams.first?.defaultValue)
        guard case let .call(_, _, args, _) = ast.arena.expr(defaultExpr),
              let lambda = args.last,
              case let .lambdaLiteral(_, body, _, _) = ast.arena.expr(lambda.expr),
              case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected a run lambda with a block body")
            return
        }
        #expect(statements.count == 2)
        let trailing = try #require(trailingExpr)
        guard case let .nameRef(name, _) = ast.arena.expr(trailing) else {
            Issue.record("Expected the lambda's trailing count reference")
            return
        }
        #expect(name == ctx.interner.intern("count"))
    }
}

@Suite
struct DefaultValueSeparatorTests {
    @Test(arguments: [
        "value: Int = 1",
        "value: Map<A, Pair<B, C>> = call(argument = 1)",
        "@Suppress(names = [\"unused\"]) value: Map<A, B> = call(argument = 1)",
        "value: Int = run { var current = 0; current = current + 1; current }",
        "value: Int = compare(1 < 2)",
        "value: Int",
        "value: Int =",
        "@Marker(value = 1 < 2) value: Int = 3",
    ])
    func preservesLegacySplitPosition(_ source: String) throws {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        let legacySeparator = Self.legacySeparatorIndex(in: tokens)
        let split = BuildASTPhase(diagnostics: lexed.diagnostics).splitDefaultValue(tokens)

        let expectedPrefixEnd = legacySeparator ?? tokens.endIndex
        #expect(split.withoutDefault.map(\.range.start.offset) == tokens[..<expectedPrefixEnd].map(\.range.start.offset))
        if let legacySeparator {
            let expectedDefault = Array(tokens[(legacySeparator + 1)...])
            #expect(split.defaultTokens?.map(\.range.start.offset) == expectedDefault.map(\.range.start.offset))
        } else {
            #expect(split.defaultTokens == nil)
        }
    }

    @Test
    func preservesParameterASTAndDiagnosticsAcrossNestedEquals() throws {
        let (ast, context) = try buildASTModule(from: """
        fun f(
            @Suppress(names = ["unused"])
            value: Map<String, List<Int>> = holder.get(argument = 1),
            comparison: Boolean = 1 < 2
        ): Boolean = comparison
        """, includeStdlib: false)
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: context.interner))

        #expect(context.diagnostics.diagnostics.isEmpty)
        #expect(function.valueParams.map { context.interner.resolve($0.name) } == ["value", "comparison"])
        #expect(function.valueParams.allSatisfy { $0.hasDefaultValue })
        #expect(function.valueParams.allSatisfy { $0.defaultValue != nil })
    }

    private static func legacySeparatorIndex(in tokens: [Token]) -> Int? {
        var depth = BuildASTPhase.BracketDepth()
        for (index, token) in tokens.enumerated() {
            if token.kind == .symbol(.assign), depth.isAtTopLevel {
                return index
            }
            depth.track(token.kind)
        }
        return nil
    }
}

@Suite
struct ValueParameterMissingTypeTests {
    @Test(arguments: [
        "class C(Int)",
        "class C(val x)",
        "class C(var x)",
        "class C(x)",
        "class C(x, y)",
        "class C(val x: Int, y)",
        "fun f(x) {}",
        "fun f(x: Int, y) {}",
        "class C { constructor(x) {} }",
        "annotation class A(val v)",
        "fun f(@Suppress(\"x\") q) {}",
        "fun f(x = 5) {}",
    ])
    func rejectsValueParameterWithoutType(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error
                && $0.code == "KSWIFTK-PARSE-0020"
                && $0.message == "An explicit type is required on a value parameter."
        })
    }

    @Test(arguments: [
        "class C(val x: Int)",
        "class C(x: Int)",
        "class C(val x: Int, y: String = \"a\")",
        "class C()",
        "interface I { fun m(p: Int) }",
        "fun f(a: Int, vararg b: String, c: (Int) -> Unit) {}",
        "fun f(@Suppress(\"x\") q: Int) {}",
        "fun f(x: Int = 5) {}",
        "val h = { a: Int, b: String -> a }",
        "val j = { a, b -> a }",
        "val k: (Int) -> Int = fun(x) { return x }",
        "val l: (Int) -> Int = fun(x: Int) { return x }",
        "fun probe(): (Int) -> Int { return fun(value) { return value + 1 } }",
    ])
    func acceptsWellFormedParameters(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-PARSE-0020"
        })
    }
}
#endif
