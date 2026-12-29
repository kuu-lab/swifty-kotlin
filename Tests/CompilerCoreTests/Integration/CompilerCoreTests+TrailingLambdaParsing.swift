#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension CompilerCoreTests {
    @Test(arguments: [
        ("visit({ 1 })", false), ("visit { 1 }", true),
        ("visit<Int>({ 1 })", false), ("visit<Int> { 1 }", true),
        ("visit<Int>() { 1 }", true), ("visit label@ { 1 }", true),
        ("receiver.visit({ 1 })", false), ("receiver.visit { 1 }", true),
        ("receiver?.visit<Int>({ 1 })", false), ("receiver?.visit<Int>() { 1 }", true),
    ])
    func testCallArgumentPreservesTrailingLambdaSyntaxThroughSerialization(
        expression: String, trailing: Bool
    ) throws {
        let (ast, ctx) = try buildASTModule(from: "fun test() = \(expression)", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(callID, _) = function.body else {
            Issue.record("Expected an expression body")
            return
        }
        let args: [CallArgument]
        switch ast.arena.expr(callID) {
        case let .call(_, _, arguments, _),
             let .memberCall(_, _, _, arguments, _),
             let .safeMemberCall(_, _, _, arguments, _):
            args = arguments
        default:
            Issue.record("Expected a call")
            return
        }
        let argument = try #require(args.last)
        #expect(argument.isTrailingLambda == trailing)
        let restored = try JSONDecoder().decode([CallArgument].self, from: JSONEncoder().encode(args))
        #expect(restored == args)
        #expect(restored.last?.isTrailingLambda == trailing)
    }

    @Test(arguments: [
        ("receiver.visit label@{ it }", false, 0, 1, "label"),
        ("receiver.visit() label@{ it }", false, 0, 1, "label"),
        ("receiver.visit(7) label@{ it }", false, 0, 2, "label"),
        ("receiver.visit<Int> label@{ it }", false, 1, 1, "label"),
        ("receiver.visit<Int>() label@{ it }", false, 1, 1, "label"),
        ("receiver.visit<Int>(7) label@{ it }", false, 1, 2, "label"),
        ("receiver?.visit label@{ it }", true, 0, 1, "label"),
        ("receiver?.visit() label@{ it }", true, 0, 1, "label"),
        ("receiver?.visit(7) label@{ it }", true, 0, 2, "label"),
        ("receiver?.visit<Int> label@{ it }", true, 1, 1, "label"),
        ("receiver?.visit<Int>() label@{ it }", true, 1, 1, "label"),
        ("receiver?.visit<Int>(7) label@{ it }", true, 1, 2, "label"),
        ("receiver.visit `visit label`@{ it }", false, 0, 1, "visit label"),
        ("receiver.visit inner@{ it }", false, 0, 1, "inner"),
        ("receiver?.visit<Int>() field@{ it }", true, 1, 1, "field"),
    ])
    func testLabeledTrailingLambdaPreservesMemberCall(
        expression: String, isSafe: Bool, expectedTypeArgs: Int, expectedArgumentCount: Int, expectedLabel: String
    ) throws {
        let (ast, ctx) = try buildASTModule(from: "fun test() = \(expression)", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(callID, _) = function.body,
              let call = ast.arena.expr(callID)
        else {
            Issue.record("Expected an expression body")
            return
        }
        let receiver: ExprID
        let callee: InternedString
        let typeArgs: [TypeRefID]
        let args: [CallArgument]
        switch call {
        case let .memberCall(r, c, t, a, _):
            #expect(!isSafe)
            (receiver, callee, typeArgs, args) = (r, c, t, a)
        case let .safeMemberCall(r, c, t, a, _):
            #expect(isSafe)
            (receiver, callee, typeArgs, args) = (r, c, t, a)
        default:
            Issue.record("Expected a member call, got \(call)")
            return
        }
        guard case let .nameRef(receiverName, _) = ast.arena.expr(receiver) else {
            Issue.record("Expected the original receiver")
            return
        }
        #expect(receiverName == ctx.interner.intern("receiver"))
        #expect(callee == ctx.interner.intern("visit"))
        #expect(typeArgs.count == expectedTypeArgs)
        #expect(args.count == expectedArgumentCount)
        let lambda = try #require(args.last)
        guard case let .lambdaLiteral(_, _, label?, lambdaRange) = ast.arena.expr(lambda.expr) else {
            Issue.record("Expected a labeled trailing lambda argument")
            return
        }
        #expect(label == ctx.interner.intern(expectedLabel))
        #expect(ast.arena.exprRange(callID)?.end == lambdaRange.end)
    }

    @Test(arguments: [
        ("visit label@{ 1 }", 0, 1, "label"),
        ("visit() label@{ 1 }", 0, 1, "label"),
        ("visit(7) label@{ 1 }", 0, 2, "label"),
        ("visit<Int> label@{ 1 }", 1, 1, "label"),
        ("visit<Int>() label@{ 1 }", 1, 1, "label"),
        ("visit<Int>(7) label@{ 1 }", 1, 2, "label"),
        ("visit<Int> inner@{ 1 }", 1, 1, "inner"),
        ("visit() field@{ 1 }", 0, 1, "field"),
    ])
    func testLabeledTrailingLambdaPreservesTopLevelCall(
        expression: String, expectedTypeArgs: Int, expectedArgumentCount: Int, expectedLabel: String
    ) throws {
        let (ast, ctx) = try buildASTModule(from: "fun test() = \(expression)", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(callID, _) = function.body,
              case let .call(callee, typeArgs, args, _) = ast.arena.expr(callID),
              case let .nameRef(name, _) = ast.arena.expr(callee)
        else {
            Issue.record("Expected a top-level call")
            return
        }
        #expect(name == ctx.interner.intern("visit"))
        #expect(typeArgs.count == expectedTypeArgs)
        #expect(args.count == expectedArgumentCount)
        let lambda = try #require(args.last)
        guard case let .lambdaLiteral(_, _, label?, lambdaRange) = ast.arena.expr(lambda.expr) else {
            Issue.record("Expected a labeled trailing lambda argument")
            return
        }
        #expect(label == ctx.interner.intern(expectedLabel))
        #expect(ast.arena.exprRange(callID)?.end == lambdaRange.end)
    }

    @Test(arguments: ["inner", "field", "`visit label`"])
    func testLabeledTrailingLambdaPreservesReturnTarget(labelName: String) throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun test() = receiver.visit \(labelName)@{ return@\(labelName) 7 }",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(callID, _) = function.body,
              case let .memberCall(_, _, _, args, _) = ast.arena.expr(callID),
              let argument = args.last,
              case let .lambdaLiteral(_, body, label?, _) = ast.arena.expr(argument.expr),
              case let .returnExpr(value?, target?, _) = ast.arena.expr(body),
              case let .intLiteral(number, _) = ast.arena.expr(value)
        else {
            Issue.record("Expected a labeled local return with its value")
            return
        }
        #expect(label == ctx.interner.intern(labelName.replacingOccurrences(of: "`", with: "")))
        #expect(target == label)
        #expect(number == 7)
    }

    @Test func testLabeledTrailingLambdaBindsCollectionExtensions() throws {
        let ctx = try semaContext(
            from: """
        fun test(values: List<Int>, nullable: List<Int>?) {
            values.forEach lit@{ println(it) }
            values.forEach() lit@{ if (it == 2) return@lit; println(it) }
            values.map m@{ value -> value * 2 }
            nullable?.forEach lit@{ println(it) }
            nullable?.map<Int, Int> m@{ value -> value * 2 }
        }
        """,
            includeStdlib: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = KnownCompilerNames(interner: ctx.interner)
        let mapName = ctx.interner.intern("map")
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                [names.forEach, mapName].contains(name)
            default:
                false
            }
        }
        #expect(calls.count == 5)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(Array(symbol.fqName.dropLast()) == ["kotlin", "collections"].map(ctx.interner.intern))
            #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType != nil)
        }
    }

    @Test func testTrailingLambdaParsing() throws {
        let sources: [String] = [
            // 0: without parens parses as call expression
            """
            package sample0
            fun apply(block: () -> Int): Int = block()
            fun main0(): Int = apply { 42 }
            """,

            // 1: with explicit type arguments parses as call expression
            """
            package sample1
            fun <T> build(block: () -> T): T = block()
            fun main1(): Int = build<Int> { 1 }
            """,

            // 2: with multiple statements parses as lambda block body
            """
            package sample2
            fun main2() {
                val s = buildString {
                    append("hello ")
                    append("world")
                }
                println(s)
            }
            """,

            // 3: member trailing lambda with two parameters
            """
            package sample3
            fun main3() {
                val values = listOf(1, 2, 3)
                val total = values.fold(0) { acc, value -> acc + value }
                println(total)
            }
            """,

            // 4: parenthesized call with two lambda arguments
            """
            package sample4
            fun foo(a: () -> Int, b: () -> String): Int = 0
            fun main4(): Int = foo({ 42 }, { "x" })
            """,

            // 5: top-level property with generic trailing lambda initializer
            """
            package sample5
            fun <T> build(block: () -> T): T = block()
            val topLevelValue5 = build<Int> { 1 }
            """,

            // 6: top-level property with non-generic trailing lambda initializer
            """
            package sample6
            fun apply(block: () -> Int): Int = block()
            val topLevelValue6 = apply { 42 }
            """,

            // 7: class member property with generic trailing lambda initializer
            """
            package sample7
            fun <T> build(block: () -> T): T = block()
            class Holder {
                val member = build<Int> { 7 }
            }
            """,

            // 8: top-level property trailing lambda preserves inner semicolons
            """
            package sample8
            fun apply(block: () -> Int): Int = block()
            val topLevelValue8 = apply { val x = 42; x }
            """,

            // 9: source-backed lazy delegate trailing lambda preserves inner semicolons
            """
            package sample9
            val topLevelLazyValue9 by lazy { val x = 42; x }
            """,

            // 10: custom delegate constructor and generic factory retain the
            // trailing lambda as the final call argument
            """
            package sample10
            class Delegate10<T>(private val initializer: () -> T) {
                operator fun getValue(thisRef: Any?, property: KProperty<*>): T = initializer()
            }
            fun <T> delegateFactory10(initializer: () -> T): Delegate10<T> = Delegate10(initializer)
            val delegateCtor10: String by Delegate10 { val value = "ctor"; value }
            val delegateFactory10Value: String by delegateFactory10 { val value = "factory"; value }
            val delegateParenthesized10: String by Delegate10({ "parenthesized" })
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runFrontend(ctx)

            for path in paths {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "Shared trailing-lambda fixture should have no errors for \(path): \(errors.map(\.message))")
            }

            let ast = try #require(ctx.ast)
            let interner = ctx.interner

            // 0
            do {
                let function = try #require(topLevelFunction(named: "main0", in: ast, interner: interner))
                guard case let .expr(exprID, _) = function.body,
                      let expr = ast.arena.expr(exprID),
                      case let .call(calleeID, _, args, _) = expr
                else {
                    Issue.record("Expected trailing lambda call to parse as call expression.")
                    return
                }

                #expect(args.count == 1)
                guard let calleeExpr = ast.arena.expr(calleeID),
                      case let .nameRef(calleeName, _) = calleeExpr
                else {
                    Issue.record("Expected call callee to be a name reference.")
                    return
                }
                let apply = try #require(topLevelFunction(named: "apply", in: ast, interner: interner))
                #expect(calleeName == apply.name)

                guard let lambdaExpr = ast.arena.expr(args[0].expr),
                      case .lambdaLiteral = lambdaExpr
                else {
                    Issue.record("Expected trailing lambda argument.")
                    return
                }
            }

            // 1
            do {
                let function = try #require(topLevelFunction(named: "main1", in: ast, interner: interner))
                guard case let .expr(exprID, _) = function.body,
                      let expr = ast.arena.expr(exprID),
                      case let .call(_, typeArgs, args, _) = expr
                else {
                    Issue.record("Expected generic trailing lambda call to parse as call expression.")
                    return
                }

                #expect(typeArgs.count == 1)
                #expect(args.count == 1)
            }

            // 2
            do {
                let function = try #require(topLevelFunction(named: "main2", in: ast, interner: interner))
                guard case let .block(statements, _) = function.body,
                      let localDeclID = statements.first,
                      let localDeclExpr = ast.arena.expr(localDeclID),
                      case let .localDecl(_, _, _, initializer, _, _, _) = localDeclExpr,
                      let callExprID = initializer,
                      let callExpr = ast.arena.expr(callExprID),
                      case let .call(_, _, args, _) = callExpr,
                      let lambdaArg = args.first,
                      let lambdaExpr = ast.arena.expr(lambdaArg.expr),
                      case let .lambdaLiteral(_, lambdaBodyID, _, _) = lambdaExpr,
                      let lambdaBody = ast.arena.expr(lambdaBodyID),
                      case let .blockExpr(bodyStatements, trailingExpr, _) = lambdaBody
                else {
                    Issue.record("Expected builder trailing lambda body to be parsed as block expression.")
                    return
                }

                #expect(bodyStatements.count == 1)
                let firstStmtID = try #require(bodyStatements.first)
                let trailingID = try #require(trailingExpr)
                guard let firstStmt = ast.arena.expr(firstStmtID), case .call = firstStmt else {
                    Issue.record("Expected first lambda statement to be a call expression.")
                    return
                }
                guard let trailing = ast.arena.expr(trailingID), case .call = trailing else {
                    Issue.record("Expected trailing lambda expression to be a call expression.")
                    return
                }
            }

            // 3
            do {
                let function = try #require(topLevelFunction(named: "main3", in: ast, interner: interner))
                guard case let .block(statements, _) = function.body,
                      statements.count >= 2,
                      let localDeclExpr = ast.arena.expr(statements[1]),
                      case let .localDecl(_, _, _, initializer, _, _, _) = localDeclExpr,
                      let callExprID = initializer,
                      let callExpr = ast.arena.expr(callExprID),
                      case let .memberCall(_, calleeName, _, args, _) = callExpr,
                      calleeName == KnownCompilerNames(interner: interner).fold,
                      args.count == 2,
                      let lambdaExpr = ast.arena.expr(args[1].expr),
                      case let .lambdaLiteral(params, bodyExprID, _, _) = lambdaExpr,
                      let bodyExpr = ast.arena.expr(bodyExprID)
                else {
                    Issue.record("Expected fold call with trailing lambda argument.")
                    return
                }

                #expect(params == ["acc", "value"].map(interner.intern))
                guard case .binary = bodyExpr else {
                    Issue.record("Expected lambda body to parse as a binary expression.")
                    return
                }
            }

            // 4
            do {
                let function = try #require(topLevelFunction(named: "main4", in: ast, interner: interner))
                guard case let .expr(exprID, _) = function.body,
                      let expr = ast.arena.expr(exprID),
                      case let .call(calleeID, _, args, _) = expr
                else {
                    Issue.record("Expected parenthesized lambda call to parse as a call expression.")
                    return
                }

                guard args.count == 2 else {
                    Issue.record("Expected two lambda arguments, got \(args.count).")
                    return
                }
                guard let calleeExpr = ast.arena.expr(calleeID),
                      case let .nameRef(calleeName, _) = calleeExpr
                else {
                    Issue.record("Expected call callee to be a name reference.")
                    return
                }
                let foo = try #require(topLevelFunction(named: "foo", in: ast, interner: interner))
                #expect(calleeName == foo.name)

                guard let firstArgExpr = ast.arena.expr(args[0].expr),
                      case .lambdaLiteral = firstArgExpr
                else {
                    Issue.record("Expected first argument to be a lambda literal.")
                    return
                }

                guard let secondArgExpr = ast.arena.expr(args[1].expr),
                      case .lambdaLiteral = secondArgExpr
                else {
                    Issue.record("Expected second argument to be a lambda literal.")
                    return
                }
            }

            // 5
            do {
                let property = try #require(topLevelProperty(named: "topLevelValue5", in: ast, interner: interner))
                let initializerID = try #require(property.initializer)
                guard let initializerExpr = ast.arena.expr(initializerID),
                      case let .call(calleeID, typeArgs, args, _) = initializerExpr
                else {
                    Issue.record("Expected property initializer to parse as a call expression.")
                    return
                }

                #expect(typeArgs.count == 1)
                #expect(args.count == 1)
                guard let calleeExpr = ast.arena.expr(calleeID),
                      case let .nameRef(calleeName, _) = calleeExpr
                else {
                    Issue.record("Expected call callee to be a name reference.")
                    return
                }
                let build = try #require(topLevelFunction(named: "build", in: ast, interner: interner))
                #expect(calleeName == build.name)
                guard let lambdaExpr = ast.arena.expr(args[0].expr),
                      case .lambdaLiteral = lambdaExpr
                else {
                    Issue.record("Expected trailing lambda argument.")
                    return
                }
            }

            // 6
            do {
                let property = try #require(topLevelProperty(named: "topLevelValue6", in: ast, interner: interner))
                let initializerID = try #require(property.initializer)
                guard let initializerExpr = ast.arena.expr(initializerID),
                      case let .call(_, _, args, _) = initializerExpr
                else {
                    Issue.record("Expected property initializer to parse as a call expression.")
                    return
                }
                #expect(args.count == 1)
                guard let lambdaExpr = ast.arena.expr(args[0].expr),
                      case .lambdaLiteral = lambdaExpr
                else {
                    Issue.record("Expected trailing lambda argument.")
                    return
                }
            }

            // 7
            do {
                let property = try #require(
                    memberProperty(named: "member", ofClass: "Holder", in: ast, interner: interner)
                )
                let initializerID = try #require(property.initializer)
                guard let initializerExpr = ast.arena.expr(initializerID),
                      case let .call(_, typeArgs, args, _) = initializerExpr
                else {
                    Issue.record("Expected member property initializer to parse as a call expression.")
                    return
                }
                #expect(typeArgs.count == 1)
                #expect(args.count == 1)
                guard let lambdaExpr = ast.arena.expr(args[0].expr),
                      case .lambdaLiteral = lambdaExpr
                else {
                    Issue.record("Expected trailing lambda argument.")
                    return
                }
            }

            // 8
            do {
                let property = try #require(topLevelProperty(named: "topLevelValue8", in: ast, interner: interner))
                let initializerID = try #require(property.initializer)
                guard let initializerExpr = ast.arena.expr(initializerID),
                      case let .call(_, _, args, _) = initializerExpr
                else {
                    Issue.record("Expected property initializer to parse as a call expression.")
                    return
                }
                #expect(args.count == 1)
                guard let lambdaExpr = ast.arena.expr(args[0].expr),
                      case .lambdaLiteral = lambdaExpr
                else {
                    Issue.record("Expected trailing lambda argument.")
                    return
                }
            }

            // 9
            do {
                let property = try #require(topLevelProperty(named: "topLevelLazyValue9", in: ast, interner: interner))
                let delegateID = try #require(property.delegateExpression)
                guard let delegateExpr = ast.arena.expr(delegateID),
                      case let .call(_, _, args, _) = delegateExpr,
                      args.count == 1,
                      let lambdaExpr = ast.arena.expr(args[0].expr),
                      case let .lambdaLiteral(_, bodyID, _, _) = lambdaExpr,
                      let bodyExpr = ast.arena.expr(bodyID),
                      case let .blockExpr(bodyStatements, trailingExpr, _) = bodyExpr
                else {
                    Issue.record("Expected lazy delegate trailing lambda to preserve its block structure.")
                    return
                }

                #expect(bodyStatements.count == 1)
                #expect(trailingExpr != nil)
            }

            // 10
            for propertyName in ["delegateCtor10", "delegateFactory10Value", "delegateParenthesized10"] {
                let property = try #require(topLevelProperty(named: propertyName, in: ast, interner: interner))
                let delegateID = try #require(property.delegateExpression)
                guard case let .call(_, _, args, _) = ast.arena.expr(delegateID),
                      let lastArgument = args.last,
                      case .lambdaLiteral = ast.arena.expr(lastArgument.expr)
                else {
                    Issue.record("Expected delegate \(propertyName) to retain a parsed trailing lambda call argument and body.")
                    return
                }

                guard propertyName != "delegateParenthesized10" else { continue }
                guard case let .lambdaLiteral(_, bodyID, _, _) = ast.arena.expr(lastArgument.expr),
                      let bodyExpr = ast.arena.expr(bodyID),
                      case let .blockExpr(statements, trailingExpr, _) = bodyExpr,
                      case let .block(delegateBodyExpressions, _) = property.delegateBody
                else {
                    Issue.record("Expected delegate \(propertyName) to retain the call argument body for lowering.")
                    return
                }

                var expectedBodyExpressions = statements
                if let trailingExpr {
                    expectedBodyExpressions.append(trailingExpr)
                }
                #expect(delegateBodyExpressions == expectedBodyExpressions)
            }
        }
    }

    @Test func testDelegateTrailingLambdaDoesNotDuplicateMissingOperatorDiagnostic() throws {
        let source = """
        class DelegateWithoutGetValue<T>(private val initializer: () -> T)
        val broken: String by DelegateWithoutGetValue { "broken" }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0103", atLeast: true)], includeStdlib: true)

        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        let missingGetValueErrors = errors.filter { $0.code == "KSWIFTK-SEMA-0103" }
        #expect(
            missingGetValueErrors.count == 1,
            "Unexpected diagnostics: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }
}
#endif
