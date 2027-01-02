@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct UnbracedIfAssignmentTests {
    private func parsedIf(in context: CompilationContext) throws -> (ASTModule, Expr) {
        let ast = try #require(context.ast)
        let file = try #require(ast.files.first {
            context.sourceManager.origin(of: $0.fileID) == .user
        })
        let function = try #require(file.topLevelDecls.compactMap { declaration -> FunDecl? in
            guard case let .funDecl(function) = ast.arena.decl(declaration),
                  function.name == context.interner.intern("choose")
            else { return nil }
            return function
        }.first)
        guard case let .block(statements, _) = function.body else {
            throw TestFailure("Expected a function block")
        }
        let statement = try #require(statements.first { expression in
            if case .ifExpr = ast.arena.expr(expression) { return true }
            return false
        })
        return (ast, try #require(ast.arena.expr(statement)))
    }

    @Test
    func assignmentThenBodyDoesNotConsumeElse() throws {
        let context = makeContextFromSource("""
        fun choose(flag: Boolean) {
            var value = 0
            if (flag) value = 1 else value = 2
        }
        """, includeStdlib: false)
        try runFrontend(context)
        let (ast, branch) = try parsedIf(in: context)
        guard case let .ifExpr(_, thenID, elseID, _) = branch,
              case let .localAssign(_, thenValue, _) = ast.arena.expr(thenID),
              let elseID,
              case let .localAssign(_, elseValue, _) = ast.arena.expr(elseID)
        else {
            Issue.record("Both unbraced branches must preserve their assignments")
            return
        }
        guard case .intLiteral(1, _) = ast.arena.expr(thenValue),
              case .intLiteral(2, _) = ast.arena.expr(elseValue)
        else {
            Issue.record("Assignments must retain the value from their own branch")
            return
        }
    }

    @Test
    func comparisonInAssignmentDoesNotHideElse() throws {
        let context = makeContextFromSource("""
        fun choose(flag: Boolean, input: Int) {
            var value = false
            if (flag) value = input < 0 else value = true
        }
        """, includeStdlib: false)
        try runFrontend(context)
        let (ast, branch) = try parsedIf(in: context)
        guard case let .ifExpr(_, _, elseID, _) = branch,
              let elseID,
              case let .localAssign(_, elseValue, _) = ast.arena.expr(elseID),
              case .boolLiteral(true, _) = ast.arena.expr(elseValue)
        else {
            Issue.record("A comparison must preserve the enclosing else assignment")
            return
        }
    }

    @Test
    func nestedIfValueKeepsItsElseAndTheEnclosingElse() throws {
        let context = makeContextFromSource("""
        fun choose(outer: Boolean, inner: Boolean) {
            var value = 0
            if (outer) value = if (inner) 1 else 2 else value = 3
        }
        """, includeStdlib: false)
        try runFrontend(context)
        let (ast, branch) = try parsedIf(in: context)
        guard case let .ifExpr(_, thenID, elseID, _) = branch,
              case let .localAssign(_, value, _) = ast.arena.expr(thenID),
              case let .ifExpr(_, _, innerElseID, _) = ast.arena.expr(value)
        else {
            Issue.record("Expected an assignment of an if expression")
            return
        }
        #expect(elseID != nil)
        #expect(innerElseID != nil)
    }

    @Test
    func templateIfKeepsItsElseAndTheEnclosingElse() throws {
        let context = makeContextFromSource(#"""
        fun choose(outer: Boolean, input: Int) {
            var value = ""
            if (outer) value = "${if (input > 0) 1 else 2}" else value = "outer"
        }
        """#, includeStdlib: false)
        try runFrontend(context)
        #expect(!context.diagnostics.hasError)
        let (ast, branch) = try parsedIf(in: context)
        guard case let .ifExpr(_, thenID, elseID, _) = branch,
              case let .localAssign(_, thenValue, _) = ast.arena.expr(thenID),
              case let .stringTemplate(parts, _) = ast.arena.expr(thenValue),
              case let .expression(nestedID) = parts.first,
              case let .ifExpr(_, _, nestedElseID, _) = ast.arena.expr(nestedID),
              let elseID,
              case .localAssign = ast.arena.expr(elseID)
        else {
            Issue.record("Expected a template in the then assignment and a separate else assignment")
            return
        }
        let nestedElse = try #require(nestedElseID)
        guard case .intLiteral(2, _) = ast.arena.expr(nestedElse) else {
            Issue.record("Expected the else inside the template to belong to the nested if")
            return
        }
    }

    @Test
    func newlineElseAfterSemicolonStaysAttachedToUnbracedIf() throws {
        let context = makeContextFromSource("""
        fun choose() {
            var x = 1.0
            var n = 5.0
            if (3.14 < n) {
                if (0.0 < x)
                    x -= 1.0;
                else
                    x += 1.0;
                n += 1.0;
            }
        }
        """, includeStdlib: false)
        try runFrontend(context)
        try runSema(context)

        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
        let (ast, outerBranch) = try parsedIf(in: context)
        guard case let .ifExpr(_, thenID, _, _) = outerBranch,
              case let .blockExpr(statements, _, _) = ast.arena.expr(thenID),
              let nestedID = statements.first(where: { expression in
                  if case .ifExpr = ast.arena.expr(expression) { return true }
                  return false
              }),
              case let .ifExpr(_, _, elseID, _) = ast.arena.expr(nestedID)
        else {
            Issue.record("Expected the inner if to remain a statement in the outer block")
            return
        }
        #expect(elseID != nil)
        #expect(statements.count == 2)
    }

    @Test
    func annotatedElseBranchAssignmentPreservesIfStructure() throws {
        let context = makeContextFromSource("""
        fun choose() {
            var n = 0
            if (1 < 0) n = 5 else @Suppress("X") n = 7
        }
        """, includeStdlib: false)
        try runFrontend(context)
        let (ast, branch) = try parsedIf(in: context)
        guard case let .ifExpr(_, thenID, elseID, _) = branch,
              case let .localAssign(thenName, thenValue, _) = ast.arena.expr(thenID),
              let elseID,
              case let .localAssign(elseName, elseValue, _) = ast.arena.expr(elseID)
        else {
            Issue.record("Both branches must be parsed as assignments")
            return
        }
        #expect(context.interner.resolve(thenName) == "n")
        #expect(context.interner.resolve(elseName) == "n")
        guard case .intLiteral(5, _) = ast.arena.expr(thenValue),
              case .intLiteral(7, _) = ast.arena.expr(elseValue)
        else {
            Issue.record("Assignments must retain correct branch values")
            return
        }
        #expect(!ast.arena.expressionAnnotations(for: elseID).isEmpty)
    }

    @Test
    func annotatedThenBranchAssignmentPreservesIfStructure() throws {
        let context = makeContextFromSource("""
        fun choose() {
            var n = 0
            if (1 > 0) @Suppress("X") n = 9 else n = 2
        }
        """, includeStdlib: false)
        try runFrontend(context)
        let (ast, branch) = try parsedIf(in: context)
        guard case let .ifExpr(_, thenID, elseID, _) = branch,
              case let .localAssign(thenName, thenValue, _) = ast.arena.expr(thenID),
              let elseID,
              case let .localAssign(elseName, elseValue, _) = ast.arena.expr(elseID)
        else {
            Issue.record("Both branches must be parsed as assignments")
            return
        }
        #expect(context.interner.resolve(thenName) == "n")
        #expect(context.interner.resolve(elseName) == "n")
        guard case .intLiteral(9, _) = ast.arena.expr(thenValue),
              case .intLiteral(2, _) = ast.arena.expr(elseValue)
        else {
            Issue.record("Assignments must retain correct branch values")
            return
        }
        #expect(!ast.arena.expressionAnnotations(for: thenID).isEmpty)
    }

    @Test
    func annotatedCompoundAssignmentBranchPreservesIfStructure() throws {
        let context = makeContextFromSource("""
        fun choose() {
            var n = 0
            if (1 > 0) @Suppress("X") n += 9 else n -= 2
        }
        """, includeStdlib: false)
        try runFrontend(context)
        let (ast, branch) = try parsedIf(in: context)
        guard case let .ifExpr(_, thenID, elseID, _) = branch,
              case let .compoundAssign(thenOp, thenName, thenValue, _) = ast.arena.expr(thenID),
              let elseID,
              case let .compoundAssign(elseOp, elseName, elseValue, _) = ast.arena.expr(elseID)
        else {
            Issue.record("Both branches must be parsed as compound assignments")
            return
        }
        #expect(thenOp == .plusAssign)
        #expect(elseOp == .minusAssign)
        #expect(context.interner.resolve(thenName) == "n")
        #expect(context.interner.resolve(elseName) == "n")
        guard case .intLiteral(9, _) = ast.arena.expr(thenValue),
              case .intLiteral(2, _) = ast.arena.expr(elseValue)
        else {
            Issue.record("Compound assignments must retain correct branch values")
            return
        }
        #expect(!ast.arena.expressionAnnotations(for: thenID).isEmpty)
    }

    @Test
    func newlineAnnotatedElseBranchStaysAttachedInsideNestedBlock() throws {
        let context = makeContextFromSource("""
        fun choose(l: List<Any>) {
            val out = mutableListOf<Any>()
            fun walk(x: List<Any>) { out.add(x.size) }
            for (e in l) {
                if (e !is List<*>)
                    out.add(e)
                else
                    @Suppress("UNCHECKED_CAST")
                    walk(e as List<Any>)
            }
        }
        """, includeStdlib: false)
        try runFrontend(context)
        let ast = try #require(context.ast)
        let file = try #require(ast.files.first {
            context.sourceManager.origin(of: $0.fileID) == .user
        })
        let function = try #require(file.topLevelDecls.compactMap { declaration -> FunDecl? in
            guard case let .funDecl(function) = ast.arena.decl(declaration),
                  function.name == context.interner.intern("choose")
            else { return nil }
            return function
        }.first)
        guard case let .block(statements, _) = function.body,
              let forID = statements.first(where: { expression in
                  if case .forExpr = ast.arena.expr(expression) { return true }
                  return false
              }),
              case let .forExpr(_, _, bodyID, _, _) = ast.arena.expr(forID),
              case let .blockExpr(bodyStatements, bodyTrailing, _) = ast.arena.expr(bodyID)
        else {
            Issue.record("Expected a for loop with a block body")
            return
        }
        #expect(bodyStatements.isEmpty)
        guard let ifID = bodyTrailing,
              case let .ifExpr(_, _, elseID, _) = ast.arena.expr(ifID),
              let elseID
        else {
            Issue.record("The if must keep its annotated else branch")
            return
        }
        #expect(!ast.arena.expressionAnnotations(for: elseID).isEmpty)
    }

    private struct TestFailure: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }
}

#if canImport(Testing)
@Suite
struct ControlFlowBranchLambdaLiteralTests {
    private func bodyExpr(of name: String, in source: String) throws -> (ExprID, ASTModule) {
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        let decl = try #require(firstFunDecl(named: name, in: ast, interner: ctx.interner))
        guard case let .expr(expr, _) = decl.body else {
            Issue.record("expected expression body")
            throw CancellationError()
        }
        return (expr, ast)
    }

    @Test
    func testIfBranchBracesWithArrowParseAsLambdaLiteral() throws {
        let (expr, ast) = try bodyExpr(of: "f", in: """
        fun f(flag: Boolean): (Int) -> Int = if (flag) { x -> x + 1 } else { x -> x - 1 }
        """)
        guard case let .ifExpr(_, thenExpr, elseExpr, _) = ast.arena.expr(expr) else {
            Issue.record("expected ifExpr")
            return
        }
        for branch in [thenExpr, try #require(elseExpr)] {
            guard case let .lambdaLiteral(params, _, _, _) = ast.arena.expr(branch) else {
                Issue.record("expected lambdaLiteral branch")
                continue
            }
            #expect(params.count == 1)
        }
    }

    @Test
    func testWhenBranchBracesWithArrowParseAsLambdaLiteral() throws {
        let (expr, ast) = try bodyExpr(of: "g", in: """
        fun g(flag: Boolean): (Int) -> Int = when (flag) { true -> { x -> x + 1 }; false -> { x -> x - 1 } }
        """)
        guard case let .whenExpr(_, branches, _, _) = ast.arena.expr(expr) else {
            Issue.record("expected whenExpr")
            return
        }
        #expect(branches.count == 2)
        for branch in branches {
            guard case .lambdaLiteral = ast.arena.expr(branch.body) else {
                Issue.record("expected lambdaLiteral branch body")
                continue
            }
        }
    }

    @Test
    func testPlainBlockBranchStaysBlock() throws {
        let (expr, ast) = try bodyExpr(of: "h", in: """
        fun h(flag: Boolean): Int = if (flag) { val a = 1; a + 1 } else { 0 }
        """)
        guard case let .ifExpr(_, thenExpr, _, _) = ast.arena.expr(expr) else {
            Issue.record("expected ifExpr")
            return
        }
        if case .lambdaLiteral = ast.arena.expr(thenExpr) {
            Issue.record("plain block must not become a lambda literal")
        }
    }
}

@Suite
struct ControlFlowParenthesisRequirementTests {
    private func parse(_ source: String) -> (expr: ExprID?, diagnostics: DiagnosticEngine) {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        return (parser.parse(), lexed.diagnostics)
    }

    @Test(arguments: [
        ("if x > 5 { }", "Expected parenthesized condition after 'if'."),
        ("while x < 5 { }", "Expected parenthesized condition after 'while'."),
        ("for x in 1..5 { }", "Expected parenthesized loop header after 'for'."),
        ("do { } while x < 5", "Expected parenthesized condition after 'while'."),
        ("loop@ while x < 5 { }", "Expected parenthesized condition after 'while'."),
        ("loop@ for x in 1..5 { }", "Expected parenthesized loop header after 'for'."),
    ])
    func rejectsMissingOpeningParenthesis(_ source: String, _ message: String) throws {
        let result = parse(source)
        let diagnostic = try #require(result.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0004" && $0.message == message
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        ("if", false, "if"),
        ("while", false, "while"),
        ("do { } while", false, "while"),
        ("if x", true, "if"),
        ("while x", true, "while"),
        ("do { } while x", true, "while"),
    ])
    func missingOpeningParenthesisPreservesDiagnosticRange(
        _ source: String, _ hasCurrentToken: Bool, _ keyword: String
    ) throws {
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens,
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0004"
                && $0.message == "Expected parenthesized condition after '\(keyword)'."
        })
        let expectedToken = try #require(hasCurrentToken ? tokens.last : tokens.first)
        #expect(diagnostic.primaryRange == expectedToken.range)
    }

    @Test(arguments: [
        ("do { }", "Expected 'while' after 'do' block."),
        ("for (x) { }", "Expected 'in' in 'for' loop header."),
        ("for (x in) { }", "Expected expression."),
        ("if (x > 5) { } else", "Expected branch after 'else'."),
        ("while (x < 5", "Expected ')' after 'while' condition."),
        ("for (x in 1..5", "Expected ')' after 'for' loop header."),
        ("if (x > 5", "Expected ')' after 'if' condition."),
    ])
    func rejectsOtherMalformedControlFlow(_ source: String, _ message: String) throws {
        let result = parse(source)
        let diagnostic = try #require(result.diagnostics.diagnostics.first {
            $0.message == message
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        ("for ((a, b", "KSWIFTK-PARSE-0004", "Expected 'in' in 'for' loop header.", false),
        ("for ((a, b) xs) {}", "KSWIFTK-PARSE-0004", "Expected 'in' in 'for' loop header.", true),
        ("for ((a, b) in) {}", "KSWIFTK-PARSE-0001", "Expected expression.", true),
        ("for ((a, b) in xs)", "KSWIFTK-PARSE-0004", "Expected loop body after 'for' header.", false),
    ])
    func failedDestructuringAttemptKeepsFallbackDiagnosticRange(
        _ source: String, _ code: String, _ message: String, _ atClosingParenthesis: Bool
    ) throws {
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == code && $0.message == message
        })
        let expectedToken = try #require(atClosingParenthesis
            ? tokens.last(where: { $0.kind == .symbol(.rParen) })
            : tokens.first)
        #expect(diagnostic.primaryRange == expectedToken.range)
    }

    @Test(arguments: [
        "if (x > 5) { } else { }",
        "while (x < 5) { }",
        "for (x in 1..5) { }",
        "for ((a, b) in pairs) { }",
        "do { } while (x < 5)",
        "while (x < 5);",
        "if (x > 5) 1 else 2",
        "if (x > 5) { } else if (x > 1) { }",
    ])
    func acceptsWellFormedControlFlow(_ source: String) throws {
        let result = parse(source)
        #expect(result.expr != nil)
        #expect(result.diagnostics.diagnostics.isEmpty)
    }
}
#endif
