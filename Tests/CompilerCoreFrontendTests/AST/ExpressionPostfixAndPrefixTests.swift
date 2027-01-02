@testable import CompilerCore
import JVMFrontend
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
        ("val ref = String??::toString", true),
        ("val ref = String? ?::toString", true),
        ("val ref = String?\n    ::toString", true),
        ("val ref = kotlin.String? /*c*/ ?\n::toString", true),
        ("val ref = List<Int>??::toString", true),
        ("val ref = make()??::toString", false),
        ("val ref = String??::", false),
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

@Suite
struct PrefixUnaryExpressionParsingTests {
    @Test
    func prefixUnaryExpressionsParseWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int, b: Boolean) {
            val a = -x
            val c = +x
            val d = !b
            val e = !!b
            val f = -2147483648
            val g = -(-x)
            val h = -2_147_483_648
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func prefixIncrementAndDecrementParseWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo() {
            var x = 1
            ++x
            --x
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func bangBeforeIsRemainsNonPrefixOperatorContext() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Any) {
            if (x !is String) println(x)
            if (x !in listOf(1, 2)) println(x)
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

@Suite
struct IncrementDecrementDesugaringTests {
    @Test(arguments: [false, true], [false, true])
    func compoundAssignmentPreservesAnnotationAndRanges(isPrefix: Bool, isMember: Bool) throws {
        let target = isMember ? "owner().value" : "value"
        let source = isPrefix ? "++(@Keep \(target))" : "(@Keep \(target))--"
        let (arena, body) = try parse(source)
        let targetStart = isPrefix ? 9 : 7
        let targetOffsets = targetStart ..< targetStart + target.utf8.count
        let operatorOffsets = isPrefix ? 0 ..< 2 : source.utf8.count - 2 ..< source.utf8.count
        let bodyOffsets = isPrefix ? 0 ..< targetOffsets.upperBound : targetStart ..< source.utf8.count

        guard case let .blockExpr(statements, trailing, _) = arena.expr(body) else {
            Issue.record("Expected an increment/decrement block")
            return
        }
        try #require(statements.count == (isMember ? 3 : 2))
        let assignment = statements[statements.count - (isPrefix ? 2 : 1)]
        let snapshot = statements[statements.count - (isPrefix ? 1 : 2)]
        guard case let .localDecl(resultName, false, nil, read?, false, false, _) = arena.expr(snapshot),
              case let .nameRef(trailingName, _) = trailing.flatMap(arena.expr)
        else {
            Issue.record("Expected the saved value to be the block result")
            return
        }
        #expect(trailingName == resultName)
        #expect(arena.incrementDecrementReturnsValue(assignment) == isPrefix)
        #expect(arena.incrementDecrementCachedValue(for: assignment) == (isPrefix ? read : trailing))
        #expect(arena.expressionAnnotations(for: read).map(\.name) == ["Keep"])
        #expect(offsets(arena, body) == bodyOffsets)
        #expect(offsets(arena, read) == targetOffsets)
        #expect(offsets(arena, assignment) == targetOffsets)
        #expect(offsets(arena, snapshot) == targetOffsets)

        let expectedOp: CompoundAssignOp = isPrefix ? .plusAssign : .minusAssign
        let one: ExprID
        if isMember {
            guard case let .localDecl(receiverName, false, nil, initializer?, false, false, _) = arena.expr(statements[0]),
                  case let .memberCompoundAssign(op, receiver, _, value, _) = arena.expr(assignment),
                  case let .memberCall(readReceiver, _, _, _, _) = arena.expr(read),
                  case let .nameRef(assignReceiverName, _) = arena.expr(receiver)
            else {
                Issue.record("Expected a shared member receiver")
                return
            }
            #expect(receiver == readReceiver)
            #expect(assignReceiverName == receiverName)
            #expect(offsets(arena, initializer) == targetStart ..< targetStart + "owner()".utf8.count)
            #expect(op == expectedOp)
            one = value
        } else {
            guard case let .compoundAssign(op, _, value, _) = arena.expr(assignment) else {
                Issue.record("Expected a name assignment")
                return
            }
            #expect(op == expectedOp)
            one = value
        }
        #expect(offsets(arena, one) == operatorOffsets)
    }

    @Test(arguments: [false, true])
    func indexedAssignmentCapturesOperandsInSourceOrderAndAnnotatesReads(isPrefix: Bool) throws {
        let target = "receiver()[row, @Index 2, column()]"
        let source = isPrefix ? "--(@Keep \(target))" : "(@Keep \(target))++"
        let (arena, body) = try parse(source)
        let targetStart = isPrefix ? 9 : 7
        let targetOffsets = targetStart ..< targetStart + target.utf8.count
        let bodyOffsets = isPrefix ? 0 ..< targetOffsets.upperBound : targetStart ..< source.utf8.count

        guard case let .blockExpr(statements, trailing?, _) = arena.expr(body) else {
            Issue.record("Expected an indexed increment/decrement block")
            return
        }
        try #require(statements.count == (isPrefix ? 4 : 5))
        let captures = statements.prefix(3).compactMap { statement -> (InternedString, Range<Int>?)? in
            guard case let .localDecl(name, false, nil, initializer?, false, false, _) = arena.expr(statement) else {
                return nil
            }
            #expect(arena.exprRange(statement) == arena.exprRange(initializer))
            return (name, offsets(arena, initializer))
        }
        #expect(captures.map(\.1) == [
            targetStart ..< targetStart + 10,
            targetStart + 11 ..< targetStart + 14,
            targetStart + 26 ..< targetStart + 34,
        ])
        let assignment = try #require(statements.last)
        guard case let .indexedAssign(receiver, indices, call, _) = arena.expr(assignment),
              case let .memberCall(callOperand, _, _, args, _) = arena.expr(call)
        else {
            Issue.record("Expected a write using the indexed operator call")
            return
        }
        #expect(args.isEmpty)
        #expect(arena.isExplicitCall(call))
        #expect(offsets(arena, call) == bodyOffsets)
        #expect(offsets(arena, assignment) == bodyOffsets)
        #expect(offsets(arena, body) == bodyOffsets)
        try expectIndexedAddress(arena, receiver: receiver, indices: indices, captures: captures.map(\.0))

        let firstRead: ExprID
        if isPrefix {
            firstRead = callOperand
            try expectIndexedRead(arena, id: trailing, range: targetOffsets, captures: captures.map(\.0))
        } else {
            guard case let .localDecl(name, false, nil, initializer?, false, false, _) = arena.expr(statements[3]),
                  case let .nameRef(operandName, _) = arena.expr(callOperand),
                  case let .nameRef(trailingName, _) = arena.expr(trailing)
            else {
                Issue.record("Expected the old value to feed both the operator and the result")
                return
            }
            #expect(operandName == name)
            #expect(trailingName == name)
            firstRead = initializer
        }
        try expectIndexedRead(arena, id: firstRead, range: targetOffsets, captures: captures.map(\.0))
    }

    @Test(arguments: [
        ("items[i]++", false, true),
        ("items[i]--", false, true),
        ("++items[i]", true, true),
        ("--items[i]", true, true),
        ("++x", true, false),
        ("x = y++", false, false),
    ])
    func trailingMutationRetainsIndexedCallsAndSpeculationRollback(
        _ source: String, _ prefix: Bool, _ accepted: Bool
    ) {
        let lexed = lex(source)
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
        )
        let before = lexed.diagnostics.diagnostics.count
        let result = prefix
            ? parser.parseTrailingPrefixMutation(tokens)
            : parser.parseTrailingPostfixMutation(tokens)
        #expect((result != nil) == accepted)
        #expect(lexed.diagnostics.diagnostics.count == before)
        if let result {
            guard case let .blockExpr(statements, trailing?, _)? = arena.expr(result),
                  let mutation = statements.last
            else {
                Issue.record("Expected a block ending in the indexed mutation")
                return
            }
            #expect(parser.isIndexedIncDec(mutation))
            if prefix {
                guard case .indexedAccess? = arena.expr(trailing) else {
                    Issue.record("Expected indexed read after the prefix mutation")
                    return
                }
            }
        }
    }

    @Test(arguments: [
        ("(1 + 2)++", "KSWIFTK-PARSE-0018"),
        ("++factory()", "KSWIFTK-PARSE-0001"),
        ("owner().value()++", "KSWIFTK-PARSE-0018"),
        ("--owner().value()", "KSWIFTK-PARSE-0001"),
    ])
    func rejectsNonAssignableTargets(_ source: String, code: String) {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: ASTArena(), diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        #expect(lexed.diagnostics.diagnostics.map(\.code) == [code])
    }

    private func parse(_ source: String) throws -> (ASTArena, ExprID) {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let body = try #require(parser.parse())
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        return (arena, body)
    }

    private func offsets(_ arena: ASTArena, _ id: ExprID) -> Range<Int>? {
        arena.exprRange(id).map { $0.start.offset ..< $0.end.offset }
    }

    private func expectIndexedRead(
        _ arena: ASTArena, id: ExprID, range: Range<Int>, captures: [InternedString]
    ) throws {
        guard case let .indexedAccess(receiver, indices, _) = arena.expr(id) else {
            Issue.record("Expected an indexed read")
            return
        }
        #expect(offsets(arena, id) == range)
        #expect(arena.expressionAnnotations(for: id).map(\.name) == ["Keep"])
        try expectIndexedAddress(arena, receiver: receiver, indices: indices, captures: captures)
    }

    private func expectIndexedAddress(
        _ arena: ASTArena, receiver: ExprID, indices: [ExprID], captures: [InternedString]
    ) throws {
        try #require(indices.count == 3)
        let names = [receiver, indices[0], indices[2]].compactMap { id -> InternedString? in
            guard case let .nameRef(name, _) = arena.expr(id) else { return nil }
            return name
        }
        #expect(names == captures)
        #expect(arena.expressionAnnotations(for: indices[1]).map(\.name) == ["Index"])
        guard case .intLiteral(2, _) = arena.expr(indices[1]) else {
            Issue.record("Expected the replayable index literal")
            return
        }
    }
}
