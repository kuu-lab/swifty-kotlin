@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LambdaBodyPlanLeanTests {

    @Test
    func lambdaBodiesKeepStatementAndTrailingExpressionShape() throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { val a = 1; a + 1 }",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let lambdaID = try #require(ast.arena.exprs.indices.first {
            if case .lambdaLiteral = ast.arena.exprs[$0] { return true }
            return false
        })
        guard case let .lambdaLiteral(_, body, _, _) = ast.arena.expr(ExprID(rawValue: Int32(lambdaID))),
              case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected a block lambda body")
            return
        }
        #expect(statements.count == 1)
        #expect(trailingExpr != nil)
    }

}

@Suite
struct TrailingLambdaAcceptanceLeanTests {

    @Test
    func trailingLambdaStillParsesAsPartOfCall() throws {
        let (_, ctx) = try buildASTModule(from: """
        fun run(block: () -> Unit) = block()
        fun test() {
            run { }
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }
}

@Suite
struct TrailingLambdaMembershipOperatorTests {
    @Test(arguments: [
        ("c.let { it.toInt() } in x", false),
        ("c.let { it.toInt() } !in x", true),
        ("c?.let { it.toInt() } in x", false),
        ("c?.let { it.toInt() } !in x", true),
        ("(c.let { it.toInt() }) in x", false),
        ("(c.let { it.toInt() }) !in x", true),
    ])
    func membershipOperatorContinuesPastTrailingLambda(expression: String, negated: Bool) throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test(c: String?, x: Set<Int>) = \(expression)
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(bodyExpression, _) = function.body else {
            Issue.record("Expected an expression-bodied function")
            return
        }

        let lhs: ExprID
        let rhs: ExprID
        switch (negated, ast.arena.expr(bodyExpression)) {
        case let (false, .inExpr(parsedLHS, parsedRHS, _)):
            lhs = parsedLHS
            rhs = parsedRHS
        case let (true, .notInExpr(parsedLHS, parsedRHS, _)):
            lhs = parsedLHS
            rhs = parsedRHS
        default:
            Issue.record("Expected the membership operator to own the whole expression")
            return
        }

        let callee: InternedString
        switch ast.arena.expr(lhs) {
        case let .memberCall(_, parsedCallee, _, _, _), let .safeMemberCall(_, parsedCallee, _, _, _):
            callee = parsedCallee
        default:
            Issue.record("Expected the left operand to be the trailing-lambda call")
            return
        }
        #expect(ctx.interner.resolve(callee) == "let")
        guard case let .nameRef(rhsName, _) = ast.arena.expr(rhs) else {
            Issue.record("Expected the right operand to remain in the membership expression")
            return
        }
        #expect(ctx.interner.resolve(rhsName) == "x")
    }
}

@Suite
struct TrailingLambdaPostfixOperatorTests {
    private func nullAssertedCallee(
        named expected: String,
        in ast: ASTModule,
        body: FunctionBody,
        interner: StringInterner
    ) {
        guard case let .expr(bodyExpression, _) = body else {
            Issue.record("Expected an expression-bodied declaration")
            return
        }
        guard case let .nullAssert(asserted, _) = ast.arena.expr(bodyExpression) else {
            Issue.record("Expected `!!` to own the whole expression")
            return
        }
        guard case let .memberCall(_, callee, _, _, _) = ast.arena.expr(asserted) else {
            Issue.record("Expected the asserted expression to be the trailing-lambda call")
            return
        }
        #expect(interner.resolve(callee) == expected)
    }

    @Test(arguments: [
        "fun test(c: String?) = c.let { it.toInt() }!!",
        "val String?.test get() = this.let { it.toInt() }!!",
        "fun String?.test() = this.let { it.toInt() }!!",
    ])
    func notNullAssertionContinuesPastTrailingLambda(declaration: String) throws {
        let (ast, ctx) = try buildASTModule(from: declaration, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        for file in ast.files where ctx.sourceManager.origin(of: file.fileID) == .user {
            #expect(file.scriptBody.isEmpty, "`!!` after a trailing lambda must not be re-parsed as a top-level statement")
        }

        if let function = topLevelFunction(named: "test", in: ast, interner: ctx.interner) {
            nullAssertedCallee(named: "let", in: ast, body: function.body, interner: ctx.interner)
        } else if let property = topLevelProperty(named: "test", in: ast, interner: ctx.interner),
                  let getter = property.getter {
            nullAssertedCallee(named: "let", in: ast, body: getter.body, interner: ctx.interner)
        } else {
            Issue.record("Expected a `test` declaration")
        }
    }

    @Test(arguments: [
        "c.let { it.toInt() } !is Int",
        "c?.let { it.toInt() } !is Int",
    ])
    func notIsContinuesPastTrailingLambda(expression: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test(c: String?) = \(expression)
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(bodyExpression, _) = function.body else {
            Issue.record("Expected an expression-bodied function")
            return
        }
        guard case let .isCheck(lhs, _, negated, _) = ast.arena.expr(bodyExpression) else {
            Issue.record("Expected the `!is` check to own the whole expression")
            return
        }
        #expect(negated)

        let callee: InternedString
        switch ast.arena.expr(lhs) {
        case let .memberCall(_, parsedCallee, _, _, _), let .safeMemberCall(_, parsedCallee, _, _, _):
            callee = parsedCallee
        default:
            Issue.record("Expected the left operand to be the trailing-lambda call")
            return
        }
        #expect(ctx.interner.resolve(callee) == "let")
    }
}

#if canImport(Testing)
@Suite
struct LambdaLeadingEmptyStatementTests {
    @Test
    func leadingEmptyStatementPreservesLambdaValueAndPlainBlockValue() throws {
        let (ast, _) = try buildASTModule(from: """
        fun fromRun() = run { ; 7 }
        fun fromDirectInvocation() = { ; 42 }()
        fun fromIfBranch() = if (true) { ; 7 } else { 8 }
        """, includeStdlib: false)

        let lambdaValues = ast.arena.exprs.compactMap { expr -> Int? in
            guard case let .lambdaLiteral(_, body, _, _) = expr,
                  case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(body),
                  statements.isEmpty,
                  let trailingExpr,
                  case let .intLiteral(value, _) = ast.arena.expr(trailingExpr)
            else {
                return nil
            }
            return Int(value)
        }
        #expect(lambdaValues == [7, 42])

        let ifBranches = ast.arena.exprs.compactMap { expr -> (ExprID, ExprID?)? in
            guard case let .ifExpr(_, thenExpr, elseExpr, _) = expr else {
                return nil
            }
            return (thenExpr, elseExpr)
        }
        let (thenExpr, elseExpr) = try #require(ifBranches.first)
        guard case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(thenExpr),
              statements.isEmpty,
              let trailingExpr,
              case .intLiteral(7, _) = ast.arena.expr(trailingExpr),
              let elseExpr,
              case .blockExpr(_, let elseTrailing, _) = ast.arena.expr(elseExpr),
              let elseTrailing,
              case .intLiteral(8, _) = ast.arena.expr(elseTrailing)
        else {
            Issue.record("Expected both if branches to retain their trailing block expressions")
            return
        }
    }
}

@Suite
struct LambdaLiteralDirectInvocationTests {
    private func mainStatements(in source: String) throws -> ([ExprID], ASTModule) {
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let decl = try #require(firstFunDecl(named: "main", in: ast, interner: ctx.interner))
        guard case let .block(statements, _) = decl.body else {
            Issue.record("expected block body")
            throw CancellationError()
        }
        return (statements, ast)
    }

    private func callArgExpr(of statement: ExprID, in ast: ASTModule) throws -> ExprID {
        guard case let .call(_, _, args, _) = ast.arena.expr(statement),
              let arg = args.first?.expr
        else {
            Issue.record("expected a call statement with an argument")
            throw CancellationError()
        }
        return arg
    }

    @Test
    func testBareLambdaArgumentContinuesIntoCall() throws {
        let (statements, ast) = try mainStatements(in: """
        fun main() {
            println({ 42 }())
        }
        """)
        let arg = try callArgExpr(of: try #require(statements.first), in: ast)
        guard case let .call(callee, _, _, _) = ast.arena.expr(arg) else {
            Issue.record("expected the argument to be a call")
            return
        }
        guard case .lambdaLiteral = ast.arena.expr(callee) else {
            Issue.record("expected the call callee to be a lambda literal")
            return
        }
    }

    @Test
    func testParenthesizedLambdaArgumentContinuesIntoCall() throws {
        let (statements, ast) = try mainStatements(in: """
        fun main() {
            println(({ 42 })())
        }
        """)
        let arg = try callArgExpr(of: try #require(statements.first), in: ast)
        guard case let .call(callee, _, _, _) = ast.arena.expr(arg) else {
            Issue.record("expected the argument to be a call")
            return
        }
        guard case .lambdaLiteral = ast.arena.expr(callee) else {
            Issue.record("expected the call callee to be a lambda literal")
            return
        }
    }

    @Test
    func testParenthesizedLambdaArgumentStaysLambdaWithoutSuffix() throws {
        let (statements, ast) = try mainStatements(in: """
        fun main() {
            println(({ 42 }))
        }
        """)
        let arg = try callArgExpr(of: try #require(statements.first), in: ast)
        guard case .lambdaLiteral = ast.arena.expr(arg) else {
            Issue.record("expected the argument to stay a lambda literal")
            return
        }
    }

    @Test
    func testLambdaCallArgumentContinuesIntoBinaryExpression() throws {
        let (statements, ast) = try mainStatements(in: """
        fun main() {
            println({ 5 }() + { 6 }())
        }
        """)
        let arg = try callArgExpr(of: try #require(statements.first), in: ast)
        guard case let .binary(_, lhs, rhs, _) = ast.arena.expr(arg) else {
            Issue.record("expected the argument to be a binary expression")
            return
        }
        for side in [lhs, rhs] {
            guard case let .call(callee, _, _, _) = ast.arena.expr(side),
                  case .lambdaLiteral = ast.arena.expr(callee)
            else {
                Issue.record("expected each binary operand to invoke a lambda literal")
                return
            }
        }
    }

    @Test
    func testFollowingArgumentsStillParse() throws {
        let (statements, ast) = try mainStatements(in: """
        fun main() {
            foo({ 42 }(), 2, { 7 })
        }
        """)
        guard case let .call(_, _, args, _) = ast.arena.expr(try #require(statements.first)) else {
            Issue.record("expected a call statement")
            return
        }
        #expect(args.count == 3)
        guard case let .call(callee, _, _, _) = ast.arena.expr(try #require(args.first).expr),
              case .lambdaLiteral = ast.arena.expr(callee)
        else {
            Issue.record("expected the first argument to invoke a lambda literal")
            return
        }
    }
}
#endif
