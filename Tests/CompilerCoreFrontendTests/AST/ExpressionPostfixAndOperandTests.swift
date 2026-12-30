@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct ASTExpressionParsingTests {
    @Test
    func precedenceAndElvisAssociativityShapeASTs() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun multiplicationWins() = 1 + 2 * 3
        fun elvisChainsRight() = a ?: b ?: c
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let multiplication = try #require(topLevelFunction(named: "multiplicationWins", in: ast, interner: ctx.interner))
        guard case let .expr(multiplicationBody, _) = multiplication.body,
              case let .binary(.add, _, multiplicationRHS, _) = ast.arena.expr(multiplicationBody),
              case let .binary(.multiply, _, _, _) = ast.arena.expr(multiplicationRHS)
        else {
            Issue.record("Expected `*` to bind inside the right operand of `+`")
            return
        }

        let elvis = try #require(topLevelFunction(named: "elvisChainsRight", in: ast, interner: ctx.interner))
        guard case let .expr(elvisBody, _) = elvis.body,
              case let .binary(.elvis, _, elvisRHS, _) = ast.arena.expr(elvisBody),
              case let .binary(.elvis, _, _, _) = ast.arena.expr(elvisRHS)
        else {
            Issue.record("Expected Elvis chaining to remain right associative")
            return
        }
    }

    @Test(arguments: [("or", "or"), ("`or`", "or"), ("`when`", "when"), ("`a b`", "a b"),
                      ("`downTo`", "downTo"), ("`step`", "step")])
    func modifierKeywordRemainsAvailableAsInfixRHS(spelling: String, name: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test() = 0 \(spelling) value
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case let .memberCall(_, callee, _, args, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected the modifier-like identifier to remain a valid infix RHS")
            return
        }
        #expect(ctx.interner.resolve(callee) == name)
        #expect(args.count == 1)
    }

    @Test
    func indexedAccessParsesSingleAndMultipleIndices() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun single() = values[1]
        fun multiple() = values[row, column]
        fun trailingComma() = values[row,]
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        for (name, count) in [("single", 1), ("multiple", 2), ("trailingComma", 1)] {
            let function = try #require(topLevelFunction(named: name, in: ast, interner: ctx.interner))
            guard case let .expr(body, _) = function.body,
                  case let .indexedAccess(_, indices, _) = ast.arena.expr(body)
            else {
                Issue.record("Expected indexed access for \(name)")
                continue
            }
            #expect(indices.count == count, Comment(rawValue: name))
        }
    }
}

#if canImport(Testing)
@Suite
struct PostfixExpressionParsingTests {

    @Test
    func suffixStartPredicateAcceptsOnlySupportedTokens() {
        let lexed = lex("x")
        let parser = BuildASTPhase.ExpressionParser(
            tokens: [], interner: lexed.interner,
            astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        #expect(parser.isPostfixSuffixStart(.symbol(.lParen)))
        #expect(parser.isPostfixSuffixStart(.symbol(.lBrace)))
        #expect(parser.isPostfixSuffixStart(.symbol(.lBracket)))
        #expect(parser.isPostfixSuffixStart(.symbol(.plusPlus)))
        #expect(parser.isPostfixSuffixStart(.symbol(.minusMinus)))
        #expect(parser.isPostfixSuffixStart(.symbol(.bangBang)))
        #expect(parser.isPostfixSuffixStart(.symbol(.doubleColon)))
        #expect(parser.isPostfixSuffixStart(.symbol(.dot)))
        #expect(parser.isPostfixSuffixStart(.symbol(.questionDot)))
        #expect(parser.isPostfixSuffixStart(.symbol(.lessThan)))
        #expect(!parser.isPostfixSuffixStart(.symbol(.question)))
        #expect(!parser.isPostfixSuffixStart(.symbol(.semicolon)))
        #expect(!parser.isPostfixSuffixStart(.symbol(.at)))
        #expect(!parser.isPostfixSuffixStart(lexed.tokens[0].kind))
        #expect(!parser.isPostfixSuffixStart(.eof))
    }

    private func parseExpression(_ source: String) throws -> (arena: ASTArena, expr: ExprID, diagnosticsCount: Int) {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let expr = try #require(parser.parse())
        #expect(parser.current() == nil)
        return (arena, expr, lexed.diagnostics.diagnostics.count)
    }

    @Test
    func invocationDispatchBuildsCallAST() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo(1)")
        guard case let .call(_, typeArgs, args, _) = arena.expr(expr) else {
            Issue.record("Expected a call expression")
            return
        }
        #expect(typeArgs.isEmpty)
        #expect(args.count == 1)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func indexedDispatchBuildsIndexedAccessAST() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo[1]")
        guard case let .indexedAccess(_, indices, _) = arena.expr(expr) else {
            Issue.record("Expected an indexed access")
            return
        }
        #expect(indices.count == 1)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func memberAndSafeMemberDispatchBuildMemberASTs() throws {
        let (memberArena, memberExpr, memberDiagnostics) = try parseExpression("foo.bar")
        guard case .memberCall = memberArena.expr(memberExpr) else {
            Issue.record("Expected a member access")
            return
        }
        #expect(memberDiagnostics == 0)

        let (safeArena, safeExpr, safeDiagnostics) = try parseExpression("foo?.bar")
        guard case .safeMemberCall = safeArena.expr(safeExpr) else {
            Issue.record("Expected a safe member access")
            return
        }
        #expect(safeDiagnostics == 0)
    }

    @Test
    func typeArgumentCandidateStillBuildsExplicitCallAST() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo<Int>(1)")
        guard case let .call(_, typeArgs, args, _) = arena.expr(expr) else {
            Issue.record("Expected an explicitly typed call")
            return
        }
        #expect(typeArgs.count == 1)
        #expect(args.count == 1)
        #expect(diagnosticsCount == 0)
    }

    @Test
    func trailingAndLabeledTrailingLambdaDispatchBuildCallASTs() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("foo { 1 }")
        guard case let .call(_, _, args, _) = arena.expr(expr) else {
            Issue.record("Expected a trailing-lambda call")
            return
        }
        #expect(args.count == 1)
        #expect(args.first?.isTrailingLambda == true)
        #expect(diagnosticsCount == 0)

        let (labeledArena, labeledExpr, labeledDiagnostics) = try parseExpression("foo label@ { 1 }")
        guard case let .call(_, _, labeledArgs, _) = labeledArena.expr(labeledExpr) else {
            Issue.record("Expected a labeled trailing-lambda call")
            return
        }
        #expect(labeledArgs.count == 1)
        #expect(labeledArgs.first?.isTrailingLambda == true)
        #expect(labeledDiagnostics == 0)
    }

    @Test(arguments: [
        ("val ref = String?::receiverNullable", true),
        ("val ref = String ?::toString", true),
        ("val ref = String? ::toString", true),
        ("val ref = String?:: toString", true),
        ("val ref = String ? :: toString", true),
        ("val ref = String? /* c */ ::toString", true),
        ("val ref = String /* c */ ?::toString", true),
        ("val ref = String?::\n    toString", true),
        ("val ref = BooleanArray? ::contentEquals", true),
        ("val ref = String\n    ?::toString", false),
        ("val ref = String? ::class", false),
        ("val ref = Int?::toString", true),
        ("val ref = Boolean?::toString", true),
        ("val ref = A?::foo", true),
        ("val ref = String::toString", true),
        ("val ref = nullableValue::toString", true),
        ("val x = a ?: b", true),
        ("val x = a?.b", true),
        ("val ref = String?::1", false),
        ("val ref = String?::", false),
        ("val ref = make()?::toString", false),
        ("val ref = 1?::toString", false),
    ])
    func validatesJVMAdjacentNullableCallableReference(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func nullableTypeReceiverAndCallableReferenceStillParse() throws {
        let (arena, expr, diagnosticsCount) = try parseExpression("Array<Int>?::class")
        guard case .callableRef = arena.expr(expr) else {
            Issue.record("Expected a nullable type callable reference")
            return
        }
        #expect(diagnosticsCount == 0)
    }
}
#endif

#if canImport(Testing)
@Suite
struct PendingInfixOperatorLeanTests {

    @Test
    func pendingInfixNewlinePreservesFollowingDeclarationAndDiagnostics() {
        let parsed = parse("""
        fun values() {
            val result = left or
                right
            val qualified = receiver.member or
                other
            val called = invoke() or
                next
            val grouped = (left + right) or
                another
            val after = 2
        }
        """)

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .propertyDecl } == 5)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test
    func lambdaBoundaryKeepsPendingInfixRightOperandInCST() throws {
        let source = "fun mask(): Int { return run { 1 } or (2) or\n    4 }"
        let parsed = parse(source)
        #expect(parsed.diagnostics.diagnostics.isEmpty)

        let returnOffset = try #require(parsed.tokens.first { $0.kind == .keyword(.return) }?.range.start.offset)
        let rightOperandOffset = try #require(parsed.tokens.first { $0.kind == .intLiteral("4") }?.range.start.offset)

        func tokenOffsets(in nodeID: NodeID) -> [Int] {
            parsed.arena.children(of: nodeID).flatMap { child in
                switch child {
                case let .token(tokenID):
                    return parsed.arena.token(tokenID).map { [$0.range.start.offset] } ?? []
                case let .node(childID):
                    return tokenOffsets(in: childID)
                }
            }
        }

        let returnStatement = try #require(parsed.arena.nodes.enumerated().first { index, node in
            guard node.kind == .statement else { return false }
            let offsets = tokenOffsets(in: NodeID(rawValue: Int32(index)))
            return offsets.contains(returnOffset) && offsets.contains(rightOperandOffset)
        })
        #expect(returnStatement.element.kind == .statement)
    }

    @Test
    func lambdaBoundaryKeepsPendingInfixRightOperandInAST() throws {
        let (ast, context) = try buildASTModule(
            from: """
            fun mask(): Int {
                return run { 1 } or (2) or
                    4
            }
            """,
            includeStdlib: false
        )
        #expect(context.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "mask", in: ast, interner: context.interner))
        guard case let .block(statements, _) = function.body,
              let returnStatement = statements.first,
              case let .returnExpr(value?, _, _) = ast.arena.expr(returnStatement)
        else {
            Issue.record("Expected a return statement with a value in mask().")
            return
        }
        guard case let .memberCall(_, callee, _, arguments, _) = ast.arena.expr(value) else {
            Issue.record("Expected the final infix call in the return value.")
            return
        }
        #expect(context.interner.resolve(callee) == "or")
        let rightOperand = try #require(arguments.first).expr
        guard case let .intLiteral(value, _) = ast.arena.expr(rightOperand) else {
            Issue.record("Expected 4 as the final infix call's right operand.")
            return
        }
        #expect(value == 4)
    }
}
#endif

#if canImport(Testing)
@Suite
struct MissingBinaryOperandParsingTests {
    @Test
    func rejectsMissingRightOperandBeforeClosingBrace() throws {
        let (_, context) = try buildASTModule(
            from: "fun main() { val x = 1 + }",
            includeStdlib: false
        )

        let diagnostic = try #require(context.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0001"
        })
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "Expected expression.")
    }

    @Test(arguments: [
        "1 +",
        "1 -",
        "1 *",
        "1 /",
        "1 %",
        "1 ..",
        "1 ..<",
        "1 step",
        "1 downTo",
        "1 downTo 0 step",
        "1 == ",
        "1 === ",
        "a &&",
        "a ||",
        "a ?:",
        "1 <",
        "1 <=",
        "1 >",
        "1 >=",
        "1 !=",
        "1 !==",
    ])
    func rejectsBinaryOperatorWithoutRightOperand(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        _ = parser.parse()

        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0001"
        })
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "Expected expression.")
    }

    @Test(arguments: [
        "1 + 2",
        "1 - 2",
        "1 * 2 / 3 % 4",
        "1 .. 5",
        "1 ..< 5",
        "1..5 step 2",
        "10 downTo 0",
        "10 downTo 0 step 3",
        "a ?: 0",
        "a ?: 0 ?: 5",
        "a && b",
        "a || b && c",
        "1 == 2",
        "1 === 2",
        "1 != 2",
        "1 !== 2",
        "1 < 2",
        "1 <= 2",
        "1 > 2",
        "1 >= 2",
        "1 + 2 * 3 - 4",
        "-a + +b",
    ])
    func acceptsCompleteBinaryExpressions(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parse() != nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct MissingInfixOperandParsingTests {
    private func parse(_ source: String) -> DiagnosticEngine {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        return lexed.diagnostics
    }

    @Test(arguments: [
        "1 as",
        "1 as )",
        "1 as? )",
        "x as + y",
    ])
    func rejectsMissingAsCastType(_ source: String) throws {
        let diagnostics = parse(source)
        let diagnostic = try #require(diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0005" && $0.message == "Expected type after 'as'."
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "1 is",
        "1 is )",
        "1 !is )",
    ])
    func rejectsMissingIsCheckType(_ source: String) throws {
        let diagnostics = parse(source)
        let diagnostic = try #require(diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0005" && $0.message == "Expected type after 'is'."
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "1 in",
        "1 !in )",
        "x in ,",
    ])
    func rejectsMissingInOperand(_ source: String) throws {
        let diagnostics = parse(source)
        let diagnostic = try #require(diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0001" && $0.message == "Expected expression after 'in'."
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "1 as Int",
        "1 as? Int",
        "1 is Int",
        "x !is String",
        "x in 1..5",
        "x !in list",
    ])
    func acceptsCompleteInfixOperands(_ source: String) {
        let diagnostics = parse(source)
        #expect(diagnostics.diagnostics.isEmpty)
    }
}
#endif
