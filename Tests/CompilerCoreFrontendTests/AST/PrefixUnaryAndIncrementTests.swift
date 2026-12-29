import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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

@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
