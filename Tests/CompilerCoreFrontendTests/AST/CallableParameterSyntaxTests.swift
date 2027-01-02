#if canImport(Testing)
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FunctionAndLambdaParameterSyntaxTests {
    @Test
    func lambdaArrowsValidateOnlyTopLevelCandidatesFromRightToLeft() {
        let input = lex("x -> { y -> y } -> z")
        var checked: [Int] = []
        let selected = LeanParser.lambdaArrowIndex(
            in: input.tokens, diagnostics: input.diagnostics
        ) { prefix in
            checked.append(prefix.endIndex)
            return prefix.count == 1
        }
        #expect(selected == 1)
        #expect(checked == [7, 1])
        checked.removeAll()
        let last = LeanParser.lambdaArrowIndex(
            in: input.tokens, diagnostics: input.diagnostics
        ) { prefix in
            checked.append(prefix.endIndex)
            return true
        }
        #expect(last == 7)
        #expect(checked == [7])
        #expect(input.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func lambdaArrowQueriesCanReenterWithoutReplacingTheOuterPrefix() throws {
        let scan = try #require(LambdaArrowScan(resolve: LeanParser.resolveFeatureSymbol))
        let arrow = LeanParser.TokenCode.arrow.rawValue
        let tokens = [arrow, LeanParser.TokenCode.identifier.rawValue, arrow]
        var observed: [Int] = []
        var nested: UInt64 = .max
        let result = scan.call(count: tokens.count, readToken: { tokens[$0] }) { end in
            observed.append(end)
            if end == 2 {
                nested = scan.call(count: 1, readToken: { _ in arrow }, prefixValid: { $0 == 0 })
                return false
            }
            return true
        }
        #expect(observed == [2, 0])
        #expect(nested == 1)
        #expect(result == 1)
        let empty = scan.call(count: 0, readToken: { _ in
            Issue.record("An empty scan read a token")
            return .max
        }, prefixValid: { _ in
            Issue.record("An empty scan validated a prefix")
            return true
        })
        #expect(empty == 0)
    }

    @Test
    func nestedAndRejectedArrowsLeaveNoParameterBoundary() {
        for (source, expected) in [("{ x -> x }", 0), ("(a -> b)", 0), ("a -> b", 1), ("", 0)] {
            let input = lex(source)
            var checks = 0
            let boundary = LeanParser.lambdaArrowIndex(in: input.tokens, diagnostics: input.diagnostics) { _ in
                checks += 1
                return false
            }
            #expect(boundary == nil)
            #expect(checks == expected)
            #expect(input.diagnostics.diagnostics.isEmpty)
        }
    }

    @Test
    func lambdaParameterRangesKeepEmptyPolicyAndNestedCommas() {
        let cases: [(String, [Range<Int>], [Range<Int>])] = [
            ("", [], []),
            (",x,,", [0 ..< 0, 1 ..< 2, 3 ..< 3, 4 ..< 4], [1 ..< 2]),
            ("x: Map<Int, String>, y", [0 ..< 8, 9 ..< 10], [0 ..< 8, 9 ..< 10]),
            ("(x,y), z", [0 ..< 5, 6 ..< 7], [0 ..< 5, 6 ..< 7]),
        ]
        for (source, preserving, dropping) in cases {
            let lexed = lex(source)
            let tokens = Array(lexed.tokens.dropLast())
            #expect(LeanParser.lambdaParameterRanges(
                in: tokens, preservingEmptyRanges: true, diagnostics: lexed.diagnostics
            ) == preserving)
            #expect(LeanParser.lambdaParameterRanges(
                in: tokens, preservingEmptyRanges: false, diagnostics: lexed.diagnostics
            ) == dropping)
            #expect(lexed.diagnostics.diagnostics.isEmpty)
        }
    }

    @Test
    func receiverFunctionTypeParameterArrowStaysInLambdaPrefix() throws {
        let source = "fun demo() = { transform: Int.() -> String -> transform }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.isEmpty)

        let lambdaIndex = try #require(ast.arena.exprs.indices.first {
            if case .lambdaLiteral = ast.arena.exprs[$0] { return true }
            return false
        })
        let lambdaID = ExprID(rawValue: Int32(lambdaIndex))
        guard case let .lambdaLiteral(params, body, _, _) = ast.arena.expr(lambdaID),
              case let .nameRef(bodyName, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected a lambda with a receiver-function-typed parameter")
            return
        }
        #expect(params.map { context.interner.resolve($0) } == ["transform"])
        #expect(context.interner.resolve(bodyName) == "transform")
        let typeRefs = try #require(ast.arena.lambdaParamTypeRefs(for: lambdaID))
        let functionType = try #require(typeRefs.first.flatMap { $0 })
        #expect(renderTypeRef(functionType, in: ast, interner: context.interner) == "Int.() -> String")
    }

    @Test
    func bodyAsAndIsFunctionTypeArrowsDoNotBecomeLambdaArrows() throws {
        for (operatorToken, expectedIsCheck) in [("as", false), ("is", true)] {
            let source = "fun demo() = { x -> x \(operatorToken) (Int) -> Int }"
            let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
            #expect(context.diagnostics.diagnostics.isEmpty)

            let lambdaIndex = try #require(ast.arena.exprs.indices.first {
                if case .lambdaLiteral = ast.arena.exprs[$0] { return true }
                return false
            })
            let lambdaID = ExprID(rawValue: Int32(lambdaIndex))
            guard case let .lambdaLiteral(params, body, _, _) = ast.arena.expr(lambdaID) else {
                Issue.record("Expected a lambda")
                continue
            }
            #expect(params.map { context.interner.resolve($0) } == ["x"], Comment(rawValue: operatorToken))
            let bodyExpression = ast.arena.expr(body)
            if expectedIsCheck {
                guard case let .isCheck(_, target, _, _) = bodyExpression else {
                    Issue.record("Expected an is-check against a function type")
                    continue
                }
                #expect(renderTypeRef(target, in: ast, interner: context.interner) == "(Int) -> Int")
            } else {
                guard case let .asCast(_, target, _, _) = bodyExpression else {
                    Issue.record("Expected an as-cast to a function type")
                    continue
                }
                #expect(renderTypeRef(target, in: ast, interner: context.interner) == "(Int) -> Int")
            }
        }
    }

    @Test
    func castOnlyBraceBodyDoesNotGainLambdaParameters() throws {
        let source = "fun demo() = { x as (Int) -> Int }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.isEmpty)

        let lambda = try #require(ast.arena.exprs.compactMap { expr -> [InternedString]? in
            guard case let .lambdaLiteral(params, _, _, _) = expr else { return nil }
            return params
        }.first)
        #expect(lambda.isEmpty)
    }

    @Test
    func parsesLambdaParametersAcrossNestedTypeCommas() throws {
        let source = "fun demo() = { first: Map<String, Pair<Int, String>>, mapper: (Int, String) -> Pair<Int, String> -> first }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.isEmpty)

        let lambdaIndex = try #require(ast.arena.exprs.indices.first {
            if case .lambdaLiteral = ast.arena.exprs[$0] { return true }
            return false
        })
        let lambdaID = ExprID(rawValue: Int32(lambdaIndex))
        guard case let .lambdaLiteral(params, body, _, _) = ast.arena.expr(lambdaID),
              case let .nameRef(bodyName, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected the nested-type lambda with a name-reference body")
            return
        }

        #expect(params.map { context.interner.resolve($0) } == ["first", "mapper"])
        #expect(context.interner.resolve(bodyName) == "first")
        let typeRefs = try #require(ast.arena.lambdaParamTypeRefs(for: lambdaID))
        #expect(typeRefs.count == 2)
        let genericType = try #require(typeRefs[0])
        let functionType = try #require(typeRefs[1])
        #expect(renderTypeRef(genericType, in: ast, interner: context.interner) == "Map<String, Pair<Int, String>>")
        #expect(renderTypeRef(functionType, in: ast, interner: context.interner) == "(Int, String) -> Pair<Int, String>")
        let end = try #require(ast.arena.exprRange(lambdaID)?.end)
        let expectedEnd = try #require(lex(source).tokens.dropLast().last?.range.end)
        #expect(end == expectedEnd)
    }

    private func renderTypeRef(_ typeRefID: TypeRefID, in ast: ASTModule, interner: StringInterner) -> String {
        guard let typeRef = ast.arena.typeRef(typeRefID) else { return "<missing>" }
        switch typeRef {
        case let .named(path, args, nullable):
            return path.map(interner.resolve).joined(separator: ".")
                + renderTypeArguments(args, in: ast, interner: interner)
                + (nullable ? "?" : "")
        case let .qualifiedNamed(segments, nullable):
            let path = segments.map { segment in
                interner.resolve(segment.name) + renderTypeArguments(segment.args, in: ast, interner: interner)
            }.joined(separator: ".")
            return path + (nullable ? "?" : "")
        case let .functionType(contextReceivers, receiver, params, returnType, isSuspend, nullable):
            let context = contextReceivers.isEmpty
                ? ""
                : "context(" + contextReceivers.map { renderTypeRef($0, in: ast, interner: interner) }.joined(separator: ", ") + ") "
            let suspend = isSuspend ? "suspend " : ""
            let receiver = receiver.map { renderTypeRef($0, in: ast, interner: interner) + "." } ?? ""
            let parameters = params.map { renderTypeRef($0, in: ast, interner: interner) }.joined(separator: ", ")
            return context + suspend + receiver + "(\(parameters)) -> "
                + renderTypeRef(returnType, in: ast, interner: interner)
                + (nullable ? "?" : "")
        case let .intersection(parts):
            return parts.map { renderTypeRef($0, in: ast, interner: interner) }.joined(separator: " & ")
        case let .annotated(base, _):
            return renderTypeRef(base, in: ast, interner: interner)
        }
    }

    private func renderTypeArguments(_ args: [TypeArgRef], in ast: ASTModule, interner: StringInterner) -> String {
        guard !args.isEmpty else { return "" }
        let rendered = args.map { arg in
            switch arg {
            case let .invariant(typeRef): renderTypeRef(typeRef, in: ast, interner: interner)
            case let .out(typeRef): "out " + renderTypeRef(typeRef, in: ast, interner: interner)
            case let .in(typeRef): "in " + renderTypeRef(typeRef, in: ast, interner: interner)
            case .star: "*"
            }
        }.joined(separator: ", ")
        return "<\(rendered)>"
    }

    @Test(arguments: [
        ("() -> Unit", 0, false, nil, 0),
        ("(Int,) -> Unit", 1, false, nil, 0),
        ("(Map<A, B>, Pair<C, D>) -> Unit", 2, false, nil, 0),
        ("(callback: (A, B) -> C, result: Map<K, V>) -> Unit", 2, false, 0, 2),
        ("Array<Int>.(left: Pair<A, B>, callback: (C, D) -> E,) -> Unit", 2, true, 1, 2),
    ])
    func preservesFunctionTypeAST(
        source: String,
        parameterCount: Int,
        expectsReceiver: Bool,
        nestedFunctionParameterIndex: Int?,
        nestedParameterCount: Int
    ) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parsed = try #require(TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        ))
        #expect(parsed.consumed == lexed.tokens.count - 1)
        #expect(lexed.diagnostics.diagnostics.isEmpty)

        guard case let .functionType(_, receiver, parameters, _, _, _) = arena.typeRef(parsed.ref) else {
            Issue.record("Expected a function type for \(source)")
            return
        }
        #expect(parameters.count == parameterCount)
        #expect((receiver != nil) == expectsReceiver)
        if let nestedFunctionParameterIndex {
            try #require(parameters.indices.contains(nestedFunctionParameterIndex))
            let nestedParameter = parameters[nestedFunctionParameterIndex]
            guard case let .functionType(_, _, nestedParameters, _, _, _) = arena.typeRef(nestedParameter) else {
                Issue.record("Expected a nested function parameter for \(source)")
                return
            }
            #expect(nestedParameters.count == nestedParameterCount)
        }
    }

    @Test(arguments: [
        "(, Int) -> Unit",
        "(Int,, String) -> Unit",
        "(label:) -> Unit",
        "(label: Int,, String) -> Unit",
    ])
    func preservesRejectionAndDiagnosticsForEmptyParameterSegments(_ source: String) {
        let lexed = lex(source)
        let result = TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            options: .declaration,
            diagnostics: lexed.diagnostics
        )

        #expect(result.map(\.consumed) == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct SetterParameterLeanTests {
    @Test(arguments: ["out", "`private`"])
    func nestedAnnotationsAndTypeStayOutsideTheParameterName(_ spelling: String) throws {
        let source = """
        var item: Int = 0
            set(@Outer(Inner([Decoy::class])) \(spelling): Int) { field = \(spelling) }
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        try JVMSourceValidationPhase().run(context)
        let property = try #require(topLevelProperty(named: "item", in: ast, interner: context.interner))
        let name = try #require(property.setter?.parameterName)

        #expect(context.interner.resolve(name) == (spelling == "out" ? "out" : "private"))
        #expect(context.errorDiagnostics.isEmpty)
    }

    @Test(arguments: [
        ("var item: Int = 0\nset(@A v) { field = v }", true),
        ("var item: Int = 0\nset(@A @B out: Int) { field = out }", true),
        ("var item: Int = 0\nset(@pkg.A v: Int) { field = v }", true),
        ("var item: Int = 0\nset(@Outer(Inner([Decoy::class])) out: Int) { field = out }", true),
        ("var item: Int = 0\nset(@A(\"text\") `private`: Int) { field = `private` }", true),
        ("var item: Int = 0\nset(v: Int) { field = v }", true),
        ("var item: Int = 0\nprivate set", true),
        ("var item: Int = 0\nset(@A) { }", false),
        ("var item: Int = 0\nset(@A v:) { }", false),
        ("var item: Int = 0\nset(@A v, other) { }", false),
        ("var item: Int = 0\nset(@A( v) { }", false),
    ])
    func validatesJVMSetterParameterAnnotationPrefix(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func missingTypeIsReportedAtTheClosingParen() throws {
        let prefix = "var item: Int = 0\n    set(out:"
        let source = prefix + ") { field = out }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let property = try #require(topLevelProperty(named: "item", in: ast, interner: context.interner))
        let diagnostic = try #require(context.errorDiagnostics.first)

        #expect(property.setter?.parameterName == context.interner.intern("out"))
        #expect(context.errorDiagnostics.count == 1)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0020")
        #expect(diagnostic.message == "Expected type after ':'.")
        #expect(diagnostic.primaryRange?.start.offset == prefix.utf8.count)
        #expect(diagnostic.primaryRange?.end.offset == prefix.utf8.count + 1)
    }

    @Test
    func modifierDiagnosticsUseTheModifierAndTheFollowingName() throws {
        let prefix = "class C { var item: Int = 0; set("
        let source = prefix + "vararg val out: Int) { field = out } }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let property = try #require(memberProperty(named: "item", ofClass: "C", in: ast, interner: context.interner))
        let diagnostics = context.errorDiagnostics.sorted {
            ($0.primaryRange?.start.offset ?? -1) < ($1.primaryRange?.start.offset ?? -1)
        }

        #expect(property.setter?.parameterName == context.interner.intern("out"))
        #expect(diagnostics.map(\.code) == ["KSWIFTK-SEMA-0401", "KSWIFTK-PARSE-0002", "KSWIFTK-PARSE-0002"])
        #expect(diagnostics.map(\.message) == [
            "modifier 'vararg' is not applicable inside 'setter'.",
            "Expected parameter name.",
            "Expected ')'.",
        ])
        #expect(diagnostics.compactMap { $0.primaryRange?.start.offset } == [
            prefix.utf8.count,
            (prefix + "vararg ").utf8.count,
            (prefix + "vararg val ").utf8.count,
        ])
    }
}

@Suite
struct FunctionTypeCallableReceiverLeanTests {

    private func parseExpression(_ source: String) throws -> (
        arena: ASTArena, expr: ExprID, parser: BuildASTPhase.ExpressionParser, diagnosticsCount: Int
    ) {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        let expr = try #require(parser.parse())
        return (arena, expr, parser, lexed.diagnostics.diagnostics.count)
    }

    @Test
    func functionTypeCallableReferenceKeepsReceiverTypeAST() throws {
        let (arena, expr, parser, diagnosticsCount) = try parseExpression("(Int.() -> String)::baz")
        guard case let .callableRef(receiver, member, _) = arena.expr(expr) else {
            Issue.record("Expected a callable reference")
            return
        }
        #expect(receiver == nil)
        let typeRef = try #require(arena.callableRefReceiverTypeRef(for: expr))
        guard case .functionType = arena.typeRef(typeRef) else {
            Issue.record("Expected a function type receiver")
            return
        }
        #expect(parser.current() == nil)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func rejectedLookaheadFallsBackToParenthesizedValueReceiver() throws {
        let (arena, expr, parser, diagnosticsCount) = try parseExpression("(box)::echo")
        guard case let .callableRef(receiver, _, _) = arena.expr(expr) else {
            Issue.record("Expected a callable reference")
            return
        }
        #expect(receiver != nil)
        #expect(arena.callableRefReceiverTypeRef(for: expr) == nil)
        #expect(parser.current() == nil)
        #expect(diagnosticsCount == 0)
    }
}
#endif
