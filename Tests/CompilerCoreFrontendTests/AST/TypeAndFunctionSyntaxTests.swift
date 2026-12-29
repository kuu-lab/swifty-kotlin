@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FunctionTypeAsCastParsingTests {
    @Test(arguments: [
        ("() -> Int", 0, false, false, false, false),
        ("(Int) -> Int", 1, false, false, false, false),
        ("(Int, String) -> Boolean", 2, false, false, false, false),
        ("suspend (Int) -> Int", 1, false, true, false, false),
        ("Int.() -> Int", 0, true, false, false, false),
        ("suspend Int.() -> Int", 0, true, true, false, false),
        ("((Int) -> Int)?", 1, false, false, true, false),
        ("(Int) -> (Int) -> Int", 1, false, false, false, true),
    ] as [(source: String, parameterCount: Int, hasReceiver: Bool, isSuspend: Bool, nullable: Bool, nestedResult: Bool)], [("as", false), ("as?", true)])
    func functionTypeCastTarget(
        type: (source: String, parameterCount: Int, hasReceiver: Bool, isSuspend: Bool, nullable: Bool, nestedResult: Bool),
        cast: (source: String, isSafe: Bool)
    ) throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun check(x: Any): Any = x \(cast.source) \(type.source)",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let casts = ast.arena.exprs.compactMap { expr -> (TypeRefID, Bool)? in
            guard case let .asCast(_, target, isSafe, _) = expr else { return nil }
            return (target, isSafe)
        }
        let (target, isSafe) = try #require(casts.first)
        #expect(casts.count == 1)
        #expect(isSafe == cast.isSafe)
        guard case let .functionType(_, receiver, params, result, isSuspend, nullable)? = ast.arena.typeRef(target) else {
            Issue.record("Expected a function type target")
            return
        }
        #expect(isSuspend == type.isSuspend)
        #expect((receiver != nil) == type.hasReceiver)
        #expect(params.count == type.parameterCount)
        #expect(nullable == type.nullable)
        if type.nestedResult {
            guard case .functionType? = ast.arena.typeRef(result) else {
                Issue.record("Expected a nested function return type")
                return
            }
        }
    }

    @Test(arguments: [
        ("println(foo@{ 7 } as () -> Int)", true, false, "foo"),
        ("println((foo@{ 7 }) as () -> Int)", true, false, nil),
        ("println({ 7 } as () -> Int)", true, false, nil),
        ("println(foo@{ 7 } as? () -> Int)", true, true, "foo"),
        ("println(foo@{ 7 } as Any)", false, false, "foo"),
        ("foo(lbl@{ it } as (Int) -> Int)", true, false, "lbl"),
    ] as [(String, Bool, Bool, String?)])
    func callArgumentLambdaCast(call: String, expectsFunctionType: Bool, expectsSafe: Bool, expectedLabel: String?) throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun main() { \(call) }",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let casts = ast.arena.exprs.compactMap { expr -> (ExprID, TypeRefID, Bool)? in
            guard case let .asCast(operand, target, isSafe, _) = expr else { return nil }
            return (operand, target, isSafe)
        }
        let (operand, target, isSafe) = try #require(casts.first)
        #expect(casts.count == 1)
        #expect(isSafe == expectsSafe)
        if expectsFunctionType {
            guard case .functionType? = ast.arena.typeRef(target) else {
                Issue.record("Expected a function type cast target")
                return
            }
        }
        if let expectedLabel {
            guard case let .lambdaLiteral(_, _, label?, _)? = ast.arena.expr(operand) else {
                Issue.record("Expected the cast operand to be the labeled lambda")
                return
            }
            #expect(ctx.interner.resolve(label) == expectedLabel)
        }
    }

    @Test
    func castTargetConsumesParenthesizedFunctionArrow() throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun check(x: Any): Any = x as (Boolean) -> Any",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let casts = ast.arena.exprs.compactMap { expr -> TypeRefID? in
            guard case let .asCast(_, target, _, _) = expr else { return nil }
            return target
        }
        let target = try #require(casts.first)
        guard case let .functionType(_, _, params, _, _, _)? = ast.arena.typeRef(target) else {
            Issue.record("Expected `(Boolean) -> Any` to parse as a function type")
            return
        }
        #expect(params.count == 1)
    }
}

@Suite
struct FunctionTypeIsCheckParsingTests {
    @Test(arguments: [
        ("(Int) -> Int", 1, false, false, false, false),
        ("suspend (Int) -> Int", 1, false, true, false, false),
        ("Int.() -> Int", 0, true, false, false, false),
        ("suspend Int.() -> Int", 0, true, true, false, false),
        ("((Int) -> Int)?", 1, false, false, true, false),
        ("(Int) -> (Int) -> Int", 1, false, false, false, true),
    ] as [(source: String, parameterCount: Int, hasReceiver: Bool, isSuspend: Bool, nullable: Bool, nestedResult: Bool)], [("is", false, false), ("!is", true, false), ("is", false, true), ("!is", true, true)])
    func testFunctionTypeTarget(
        type: (source: String, parameterCount: Int, hasReceiver: Bool, isSuspend: Bool, nullable: Bool, nestedResult: Bool),
        context: (operatorText: String, negated: Bool, isWhen: Bool)
    ) throws {
        let expression = context.isWhen
            ? "when (x) { \(context.operatorText) \(type.source) -> true; else -> false }"
            : "x \(context.operatorText) \(type.source)"
        let (ast, ctx) = try buildASTModule(
            from: "fun check(x: Any): Boolean = \(expression)",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let checks = ast.arena.exprs.compactMap { expr -> (TypeRefID, Bool)? in
            guard case let .isCheck(_, target, negated, _) = expr else { return nil }
            return (target, negated)
        }
        #expect(checks.count == 1)
        let (target, negated) = try #require(checks.first)
        #expect(negated == context.negated)
        guard case let .functionType(_, receiver, params, result, isSuspend, nullable)? = ast.arena.typeRef(target) else {
            Issue.record("Expected a function type target")
            return
        }
        #expect(isSuspend == type.isSuspend)
        #expect((receiver != nil) == type.hasReceiver)
        #expect(params.count == type.parameterCount)
        #expect(nullable == type.nullable)
        if type.nestedResult {
            guard case .functionType? = ast.arena.typeRef(result) else {
                Issue.record("Expected a nested function return type")
                return
            }
        }
        if context.isWhen {
            let whenExpr = try #require(ast.arena.exprs.first { if case .whenExpr = $0 { return true }; return false })
            guard case let .whenExpr(_, branches, elseExpr, _) = whenExpr else { return }
            #expect(branches.count == 1)
            #expect(elseExpr != nil)
            guard case .boolLiteral(true, _)? = ast.arena.expr(try #require(branches.first).body) else {
                Issue.record("The branch arrow must remain separate from the function type")
                return
            }
        }
    }
}

@Suite
struct GenericFunctionTypeParameterParsingTests {
    @Test(arguments: [
        ("fun<TItem>", "where"),
        ("fun <TItem>", "where"),
        ("fun<TItem>", "filter"),
    ])
    func genericExtensionFunctionAcceptsTypeParametersBeforeReceiver(
        _ functionHead: String,
        _ functionName: String
    ) throws {
        let source = """
        infix \(functionHead) Iterable<TItem>.\(functionName)(predicate : (TItem)->Boolean) : Iterable<TItem> {
            return this
        }
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)

        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let function = try #require(ast.files.flatMap(\.topLevelDecls).compactMap { id -> FunDecl? in
            guard case let .funDecl(value) = ast.arena.decl(id) else { return nil }
            return value
        }.first)
        #expect(context.interner.resolve(function.name) == functionName)
        #expect(function.typeParams.map { context.interner.resolve($0.name) } == ["TItem"])
        #expect(function.receiverType != nil)
        #expect(function.valueParams.count == 1)
    }

    @Test
    func functionNamedWhereStillParsesItsActualWhereClause() throws {
        let (ast, context) = try buildASTModule(
            from: "fun<T> T.where(): T where T : Any = this",
            includeStdlib: false
        )

        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let function = try #require(ast.files.flatMap(\.topLevelDecls).compactMap { id -> FunDecl? in
            guard case let .funDecl(value) = ast.arena.decl(id) else { return nil }
            return value
        }.first)
        #expect(context.interner.resolve(function.name) == "where")
        #expect(function.typeParams.first?.upperBounds.count == 1)
    }
}

#if canImport(Testing)
@Suite
struct CallSiteTypeArgumentListTests {
    private func parseExpression(_ source: String) throws
        -> (expr: ExprID, arena: ASTArena, parser: BuildASTPhase.ExpressionParser,
            interner: StringInterner, diagnostics: DiagnosticEngine)
    {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )
        let expr = try #require(parser.parse())
        return (expr, arena, parser, lexed.interner, lexed.diagnostics)
    }

    @Test(arguments: [
        ("id<Int,>(1)", 1),
        ("pair<Int, String,>(1, \"a\")", 2),
        ("Box<Int,>(2)", 1),
        ("id<Int,\n>(1)", 1),
        ("id<\n    Int\n    ,\n>(1)", 1),
        ("id<List<Int,>>(x)", 1),
        ("id<Map<String, List<Int,>,>,>(x)", 1),
    ])
    func trailingCommaCallParsesAsGenericCall(_ source: String, expectedTypeArgs: Int) throws {
        let (expr, arena, parser, _, diagnostics) = try parseExpression(source)

        guard case let .call(_, typeArgs, _, _) = arena.expr(expr) else {
            Issue.record("Expected an explicit generic call for \(source)")
            return
        }
        #expect(typeArgs.count == expectedTypeArgs)
        #expect(parser.current() == nil)
        #expect(!diagnostics.hasError, "Unexpected diagnostics: \(diagnostics.diagnostics)")
    }

    @Test
    func memberCallTrailingCommaParsesAsGenericCall() throws {
        let (expr, arena, parser, interner, diagnostics) = try parseExpression("box.get<Int,>(3)")

        guard case let .memberCall(_, callee, typeArgs, _, _) = arena.expr(expr) else {
            Issue.record("Expected a member call for box.get<Int,>(3)")
            return
        }
        #expect(callee == interner.intern("get"))
        #expect(typeArgs.count == 1)
        #expect(parser.current() == nil)
        #expect(!diagnostics.hasError, "Unexpected diagnostics: \(diagnostics.diagnostics)")
    }

    @Test
    func trailingCommaBeforeTrailingLambdaParsesAsGenericCall() throws {
        let (expr, arena, parser, _, diagnostics) = try parseExpression("run0<Int,> { 7 }")

        guard case let .call(_, typeArgs, args, _) = arena.expr(expr) else {
            Issue.record("Expected a call for run0<Int,> { 7 }")
            return
        }
        #expect(typeArgs.count == 1)
        #expect(args.count == 1)
        #expect(args.first?.isTrailingLambda == true)
        #expect(parser.current() == nil)
        #expect(!diagnostics.hasError, "Unexpected diagnostics: \(diagnostics.diagnostics)")
    }

    @Test
    func qualifiedCallTrailingCommaParsesThroughFrontend() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun <T> id(x: T): T = x
        fun <T, U> pair(a: T, b: U): T = a
        class Box<T>(val v: T) { fun <U> get(u: U): U = u }
        fun main() {
            println(id<Int,>(1))
            println(pair<Int, String,>(1, "a"))
            println(Box<Int,>(2).v)
            println(Box(0).get<Int,>(3))
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        #expect(ast.arena.exprs.contains {
            if case let .call(_, typeArgs, _, _) = $0 { return typeArgs.count == 1 }
            return false
        })
        #expect(ast.arena.exprs.contains {
            if case let .memberCall(_, _, typeArgs, _, _) = $0 { return typeArgs.count == 1 }
            return false
        })
    }

    @Test(arguments: [
        "id<>(1)",
        "id<,>(1)",
        "id<,Int>(1)",
        "id<Int,,>(1)",
        "id<Int,,String>(1)",
    ])
    func malformedTypeArgumentListsStayRejected(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()

        #expect(lexed.diagnostics.hasError || parser.current() != nil,
                "`\(source)` parsed cleanly — expected rejection")
        #expect(!arena.exprs.contains {
            if case let .call(_, typeArgs, _, _) = $0 { return !typeArgs.isEmpty }
            return false
        }, "`\(source)` must not produce a call carrying explicit type arguments")
        #expect(!arena.exprs.contains {
            if case let .memberCall(_, _, typeArgs, _, _) = $0 { return !typeArgs.isEmpty }
            return false
        }, "`\(source)` must not produce a member call carrying explicit type arguments")
    }

    @Test(arguments: [
        "id<>(1)",
        "id<,>(1)",
        "id<,Int>(1)",
        "id<Int,,>(1)",
        "id<Int,,String>(1)",
    ])
    func malformedTypeArgumentListsDiagnoseInFrontend(_ source: String) throws {
        let (_, ctx) = try buildASTModule(
            from: "fun <T> id(x: T): T = x\nfun main() { println(\(source)) }",
            includeStdlib: false
        )

        #expect(ctx.diagnostics.hasError,
                "Expected a diagnostic for `\(source)`, got none")
    }
}

@Suite("TypeRefParser Lean type arguments")
struct TypeRefParserLeanTypeArgumentTests {
    private struct Fixture {
        let result: TypeRefParserCore.TypeRefParseResult?
        let tokens: [Token]
        let arena: ASTArena
        let interner: StringInterner
        let diagnostics: DiagnosticEngine
    }

    @Test
    func generatedTypeArgumentActionsPreserveParserTransitions() throws {
        let name = StringInterner().intern("T")
        let cases: [(LeanParser.TypeRefArgumentPhase, TokenKind, LeanParser.TypeRefArgumentAction)] = [
            (.opening, .symbol(.lessThan), .opened),
            (.opening, .eof, .reject),
            (.firstArgument, .symbol(.greaterThan), .reject),
            (.firstArgument, .symbol(.star), .star),
            (.firstArgument, .keyword(.in), .inProjection),
            (.afterComma, .softKeyword(.out), .outProjection),
            (.afterComma, .identifier(name), .invariant),
            (.afterComma, .symbol(.greaterThan), .close),
            (.afterArgument, .symbol(.comma), .comma),
            (.afterArgument, .identifier(name), .reject),
        ]
        for (phase, token, expected) in cases {
            let action = try #require(LeanParser.typeRefArgumentAction(
                for: token, phase: phase, diagnostics: nil, range: nil
            ))
            #expect(action == expected)
        }
        let scalar = try #require(TypeRefArgumentPlanScalar(resolve: LeanParser.resolveFeatureSymbol))
        for phase: UInt8 in [4, 127, 255] {
            let rejected = scalar.call(.init(phase: phase, kind: 0))
            #expect(rejected?.action == .reject)
        }
        #expect(TypeRefArgumentPlanScalar(resolve: { _ in nil }) == nil)
    }

    @Test
    func nestedProjectedArgumentsKeepTheirASTAndTrailingComma() throws {
        let fixture = parse("List<out Map<in K, V>, *, in T,>")
        let parsed = try #require(fixture.result)
        #expect(parsed.consumed == fixture.tokens.count)
        #expect(fixture.diagnostics.diagnostics.isEmpty)

        guard case let .named(path, args, nullable) = fixture.arena.typeRef(parsed.ref) else {
            Issue.record("Expected a named List type")
            return
        }
        #expect(path == [fixture.interner.intern("List")])
        #expect(!nullable)
        #expect(args.count == 3)

        guard case let .out(mapRef) = args[0],
              case let .named(mapPath, mapArgs, mapNullable) = fixture.arena.typeRef(mapRef)
        else {
            Issue.record("Expected the first argument to be out Map<in K, V>")
            return
        }
        #expect(mapPath == [fixture.interner.intern("Map")])
        #expect(!mapNullable)
        #expect(mapArgs.count == 2)
        guard case let .in(keyRef) = mapArgs[0],
              case let .named(keyPath, _, _) = fixture.arena.typeRef(keyRef)
        else {
            Issue.record("Expected Map's first argument to be in K")
            return
        }
        #expect(keyPath == [fixture.interner.intern("K")])

        #expect(args[1] == .star)
        guard case let .in(valueRef) = args[2],
              case let .named(valuePath, _, _) = fixture.arena.typeRef(valueRef)
        else {
            Issue.record("Expected List's third argument to be in T")
            return
        }
        #expect(valuePath == [fixture.interner.intern("T")])
    }

    @Test
    func malformedOrUnclosedListsStopBeforeTheOpeningAngle() throws {
        for source in [
            "List<>",
            "List<, T>",
            "List<T,, U>",
            "List<out>",
            "List<in>",
            "List<T",
            "List<Outer<Inner>",
        ] {
            let fixture = parse(source)
            let parsed = try #require(fixture.result, Comment(rawValue: source.debugDescription))
            #expect(parsed.consumed == 1, Comment(rawValue: source.debugDescription))
            #expect(fixture.tokens[parsed.consumed].kind == .symbol(.lessThan))
            #expect(fixture.diagnostics.diagnostics.isEmpty)
            guard case let .named(path, args, _) = fixture.arena.typeRef(parsed.ref) else {
                Issue.record("Expected the unparameterized List prefix for \(source)")
                continue
            }
            #expect(path == [fixture.interner.intern("List")])
            #expect(args.isEmpty)
        }
    }

    @Test
    func nestedCloseLeavesTheFollowingTypeFollowerUnconsumed() throws {
        let fixture = parse("List<Outer<T,>, out Map<*, U>> tail")
        let parsed = try #require(fixture.result)
        #expect(fixture.tokens[parsed.consumed].kind == .identifier(fixture.interner.intern("tail")))
        #expect(fixture.diagnostics.diagnostics.isEmpty)
    }

    private func parse(_ source: String) -> Fixture {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        let arena = ASTArena()
        let result = TypeRefParserCore.parseTypeRefPrefix(
            tokens[...],
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        )
        return Fixture(
            result: result,
            tokens: tokens,
            arena: arena,
            interner: lexed.interner,
            diagnostics: lexed.diagnostics
        )
    }
}
#endif
