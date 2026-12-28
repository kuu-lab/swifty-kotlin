import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LambdaDestructuringLeanScanTests {
    private func hasDestructuringParameter(_ parameters: String) throws -> Bool {
        let (ast, _) = try buildASTModule(
            from: "fun demo() = { \(parameters) -> 0 }",
            includeStdlib: false
        )
        return ast.arena.exprs.contains {
            if case .lambdaLiteral = $0 { return true }
            return false
        } && ast.arena.exprs.contains {
            if case .destructuringDecl = $0 { return true }
            return false
        }
    }

    @Test(arguments: [
        "(a, b)",
        "(a, b,)",
        "(val a, val b)",
        "(var a, var b)",
        "(val a, val b,)",
    ])
    func validFormsProduceDestructuringParameters(parameters: String) throws {
        #expect(try hasDestructuringParameter(parameters))
    }

    @Test(arguments: [
        "(val a, b)",
        "(a, val b)",
        "(,)",
        "(a,, b)",
        "()",
    ])
    func invalidFormsDoNotProduceDestructuringParameters(parameters: String) throws {
        #expect(try !hasDestructuringParameter(parameters))
    }

}

@Suite
struct LambdaDestructuringParameterTests {
    @Test(arguments: ["(a)", "(a,)", "(a: Int)", "(a: () -> Int)", "(_)", "(`a b`)", "(a): List<Int>"])
    func preservesSingleComponent(parameters: String) throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { \(parameters) -> 0 }",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let lambdaIndex = try #require(ast.arena.exprs.indices.first {
            if case .lambdaLiteral = ast.arena.exprs[$0] { return true }
            return false
        })
        let lambdaID = ExprID(rawValue: Int32(lambdaIndex))
        guard case let .lambdaLiteral(params, body, _, _) = ast.arena.expr(lambdaID),
              case let .blockExpr(statements, _, _) = ast.arena.expr(body),
              let declaration = statements.first,
              case let .destructuringDecl(names, isMutable, initializer, _) = ast.arena.expr(declaration),
              case let .nameRef(parameter, _) = ast.arena.expr(initializer)
        else {
            Issue.record("Expected a single-component destructuring parameter")
            return
        }
        #expect(params == [parameter])
        #expect(statements.count == 1)
        #expect(!isMutable)
        let expected: [String?] = [parameters == "(_)" ? nil : (parameters.contains("`") ? "a b" : "a")]
        #expect(names.map { $0.map(ctx.interner.resolve) } == expected)
        let annotations = ast.arena.lambdaParamTypeRefs(for: lambdaID)
        if parameters.contains("):") {
            #expect(annotations?.count == 1)
            #expect(annotations?.first.flatMap { $0 } != nil)
        } else {
            #expect(annotations == nil)
        }
    }

    @Test(arguments: ["[a, b]", "[a, b]: Pair<Int, Int>"])
    func preservesSquareBracketDestructuringParameter(parameters: String) throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { \(parameters) -> a + b }",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let lambdaIndex = try #require(ast.arena.exprs.indices.first {
            if case .lambdaLiteral = ast.arena.exprs[$0] { return true }
            return false
        })
        let lambdaID = ExprID(rawValue: Int32(lambdaIndex))
        guard case let .lambdaLiteral(params, body, _, _) = ast.arena.expr(lambdaID),
              case let .blockExpr(statements, _, _) = ast.arena.expr(body),
              let declaration = statements.first,
              case let .destructuringDecl(names, isMutable, initializer, _) = ast.arena.expr(declaration),
              case let .nameRef(parameter, _) = ast.arena.expr(initializer)
        else {
            Issue.record("Expected a square-bracket destructuring parameter")
            return
        }
        #expect(params == [parameter])
        #expect(!isMutable)
        #expect(names.map { $0.map(ctx.interner.resolve) } == ["a", "b"])
        #expect(ast.arena.destructuringDeclLayout(for: declaration)?.syntax == .squareBrackets)
        if parameters.contains("]:") {
            let annotations = try #require(ast.arena.lambdaParamTypeRefs(for: lambdaID))
            #expect(annotations.count == 1)
            #expect(annotations.first.flatMap { $0 } != nil)
        } else {
            #expect(ast.arena.lambdaParamTypeRefs(for: lambdaID) == nil)
        }
    }

    @Test(arguments: ["()", "(,)", "(a,,)", "(a + b)", "(a b)", "(a:)", "(a) + b", "(a); b", "(a) as (Int) -> Int", ",", ", a", "a,,", "a,, b"])
    func malformedPrefixesDoNotBecomeDestructuringParameters(prefix: String) throws {
        let (ast, _) = try buildASTModule(
            from: "fun demo() = { \(prefix) -> 0 }",
            includeStdlib: false
        )
        let params = try #require(ast.arena.exprs.compactMap { expr -> [InternedString]? in
            guard case let .lambdaLiteral(params, _, _, _) = expr else { return nil }
            return params
        }.first)
        #expect(params.isEmpty)
        #expect(!ast.arena.exprs.contains {
            if case .destructuringDecl = $0 { return true }
            return false
        })
    }

    @Test(arguments: [
        "acc, (direction, distance)",
        "(direction, distance), acc",
        "acc, (_, distance)",
        "acc, (direction, _)",
        "acc, (direction, distance): Pair<Point, Int>",
        "acc: Point, (direction, distance): Pair<Point, Int>",
        "(direction, distance), (other, amount)",
        "acc, (direction)",
        "(direction), acc",
        "acc, (_)",
        "acc: Point, (direction): List<Point>",
        "acc, (direction, distance,)",
        "acc, (direction: Point, distance: Int)",
        "acc, (direction: () -> Point, distance: Int)",
    ], [false, true])
    func preservesParameterPositionsAndComponents(parameters: String, trailingComma: Bool) throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { \(parameters)\(trailingComma ? "," : "") -> 0 }",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let (params, body) = try #require(ast.arena.exprs.compactMap { expr -> ([InternedString], ExprID)? in
            guard case let .lambdaLiteral(params, body, _, _) = expr else { return nil }
            return (params, body)
        }.first)
        #expect(params.count == 2)
        guard case let .blockExpr(statements, _, _)? = ast.arena.expr(body) else {
            Issue.record("Expected destructuring declarations in the lambda body")
            return
        }
        let firstIsDestructured = parameters.hasPrefix("(")
        let bothAreDestructured = parameters.contains("(other,")
        #expect(statements.count == (bothAreDestructured ? 2 : 1))
        let componentGroups: [[String?]] = bothAreDestructured
            ? [["direction", "distance"], ["other", "amount"]]
            : parameters.contains("distance") || parameters.contains(", _)")
                ? [[parameters.contains("(_, ") ? nil : "direction",
                    parameters.contains(", _)") ? nil : "distance"]]
                : [[parameters.contains("(_)") ? nil : "direction"]]
        for (index, statement) in statements.enumerated() {
            guard case let .destructuringDecl(names, isMutable, initializer, _)? = ast.arena.expr(statement),
                  case let .nameRef(parameter, _)? = ast.arena.expr(initializer)
            else {
                Issue.record("Expected a destructuring declaration referencing its lambda parameter")
                continue
            }
            #expect(!isMutable)
            #expect(names.map { $0.map(ctx.interner.resolve) } == componentGroups[index])
            let parameterIndex = bothAreDestructured ? index : (firstIsDestructured ? 0 : 1)
            #expect(parameter == params[parameterIndex])
        }
        if !bothAreDestructured {
            #expect(ctx.interner.resolve(params[firstIsDestructured ? 1 : 0]) == "acc")
        }
        let lambdaIndex = try #require(ast.arena.exprs.indices.first { index in
            if case .lambdaLiteral = ast.arena.exprs[index] { return true }
            return false
        })
        let lambdaID = ExprID(rawValue: Int32(lambdaIndex))
        if parameters.contains("):") {
            let annotations = try #require(ast.arena.lambdaParamTypeRefs(for: lambdaID))
            #expect(annotations.count == 2)
            #expect(annotations[1] != nil)
            #expect((annotations[0] != nil) == parameters.hasPrefix("acc:"))
        }
    }

    @Test(arguments: [
        "__destructured_1, (a, b) -> __destructured_1 + a + b",
        "(__destructured_1, a), (b, c) -> __destructured_1 + a + b + c",
        "acc, (a, b) -> acc + __destructured_1",
        "acc, (a, b) -> \"$__destructured_1\"",
        "acc, (a, b) -> ::__destructured_1",
    ])
    func generatedParametersDoNotShadowUserNames(lambda: String) throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { \(lambda) }",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let params = try #require(ast.arena.exprs.compactMap { expr -> [InternedString]? in
            guard case let .lambdaLiteral(params, _, _, _) = expr else { return nil }
            return params
        }.first)
        #expect(params.count == 2)
        #expect(Set(params).count == 2)
        #expect(ctx.interner.resolve(params[1]) != "__destructured_1")
        if lambda.hasPrefix("__destructured_1,") {
            #expect(ctx.interner.resolve(params[0]) == "__destructured_1")
        }
    }
}

@Suite
struct LambdaParamSegmentLeanScanTests {
    @Test(arguments: [
        "fun demo() = { a: Int -> a }",
        "fun demo() = { (a, b) -> a }",
        "fun demo() = { a: () -> Int -> a }",
        "fun demo() = { a: List<Int> -> a }",
    ])
    func wellFormedLambdasStayLambdas(source: String) throws {
        let (ast, _) = try buildASTModule(from: source, includeStdlib: false)
        let hasLambda = ast.arena.exprs.contains {
            if case .lambdaLiteral = $0 { return true }
            return false
        }
        #expect(hasLambda)
    }

}

#if canImport(Testing)
@Suite
struct LambdaDestructuringTypedEntriesTests {
    @Test(arguments: [4, 12])
    func typedGenericEntriesStayDestructured(entryCount: Int) throws {
        let names = (0 ..< entryCount).map { "p\($0)" }
        let entries = names.map { "\($0): Pair<Int, Int>" }.joined(separator: ", ")
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { (\(entries)) -> 0 }",
            includeStdlib: false
        )

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let destructured = ast.arena.exprs.compactMap { expr -> [String?]? in
            guard case let .destructuringDecl(declared, _, _, _) = expr else { return nil }
            return declared.map { $0.map { ctx.interner.resolve($0) } }
        }
        #expect(destructured == [names])
    }

    @Test
    func typedNameBasedEntriesKeepTheirProperties() throws {
        let names = (0 ..< 4).map { "p\($0)" }
        let properties = (0 ..< 4).map { "c\($0)" }
        let entries = zip(names, properties).map { "val \($0): Pair<Int, Int> = \($1)" }.joined(separator: ", ")
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { (\(entries)) -> 0 }",
            includeStdlib: false
        )

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let index = try #require(ast.arena.exprs.indices.first {
            if case .destructuringDecl = ast.arena.exprs[$0] { return true }
            return false
        })
        let declaration = ExprID(rawValue: Int32(index))
        guard case let .destructuringDecl(declared, _, _, _) = ast.arena.expr(declaration) else {
            Issue.record("Expected a destructuring declaration")
            return
        }
        #expect(declared.map { $0.map { ctx.interner.resolve($0) } } == names)
        let layout = try #require(ast.arena.destructuringDeclLayout(for: declaration))
        #expect(layout.properties.map { $0.map { ctx.interner.resolve($0) } } == properties)
    }
}
#endif

#if canImport(Testing)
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
