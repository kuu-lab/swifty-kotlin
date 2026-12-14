#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct StringTemplateLoweringLeanTests {
    @Test func convertsEachPartBeforeEvaluatingTheNextAndConcatenatesLeftToRight() throws {
        let ctx = try kirContext(from: """
        fun first(value: String?): String? = value
        fun second(value: Double?): Double? = value
        fun render(text: String?, number: Double?): String = "a${first(text)}b${second(number)}c"
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let concat = runtimeCallee(.stringConcatFlat)
        let stringify = runtimeCallee(.anyToString)
        #expect(extractCallees(from: body, interner: ctx.interner) == [
            "first", "second", stringify, concat, concat, concat, concat,
        ])

        let literals = body.compactMap { instruction -> (String, KIRExprID)? in
            guard case let .constValue(id, .stringLiteral(text)) = instruction else { return nil }
            let string = ctx.interner.resolve(text)
            return string == "null" ? nil : (string, id)
        }
        try #require(literals.map(\.0) == ["a", "b", "c"])
        let firstCall = try #require(body.firstIndex { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(callee) == "first"
        })
        let secondCall = try #require(body.firstIndex { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(callee) == "second"
        })
        guard case let .call(_, _, _, firstResult?, _, _, _, _) = body[firstCall],
              case let .call(_, _, _, secondResult?, _, _, _, _) = body[secondCall] else {
            Issue.record("Both interpolations must produce a KIR value")
            return
        }
        try #require(firstCall < secondCall)
        #expect(body[(firstCall + 1)..<secondCall].contains {
            guard case let .jumpIfNotNull(value, _) = $0 else { return false }
            return value == firstResult
        })
        let firstCopies = body[(firstCall + 1)..<secondCall].compactMap { instruction -> KIRExprID? in
            guard case let .copy(from, to) = instruction, from == firstResult else { return nil }
            return to
        }
        let firstGuardResult = try #require(firstCopies.first)
        let stringifyCall = try #require(body.firstIndex { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(callee) == stringify
        })
        try #require(secondCall < stringifyCall)
        #expect(body[(secondCall + 1)..<stringifyCall].contains {
            guard case let .jumpIfNotNull(value, _) = $0 else { return false }
            return value == secondResult
        })
        guard case let .call(_, _, _, stringifyResult?, _, _, _, _) = body[stringifyCall] else {
            Issue.record("String conversion must produce a KIR value")
            return
        }
        let secondCopies = body.dropFirst(stringifyCall + 1).compactMap { instruction -> KIRExprID? in
            guard case let .copy(from, to) = instruction, from == stringifyResult else { return nil }
            return to
        }
        let secondGuardResult = try #require(secondCopies.first)
        let concatCalls = body.compactMap { instruction -> (arguments: [KIRExprID], result: KIRExprID)? in
            guard case let .call(_, name, arguments, result?, _, _, _, _) = instruction,
                  ctx.interner.resolve(name) == concat else { return nil }
            return (arguments, result)
        }
        try #require(concatCalls.count == 4)
        #expect(concatCalls.map(\.arguments) == [
            [literals[0].1, firstGuardResult],
            [concatCalls[0].result, literals[1].1],
            [concatCalls[1].result, secondGuardResult],
            [concatCalls[2].result, literals[2].1],
        ])
        #expect(body.contains(.returnValue(concatCalls[3].result)))
    }

    @Test func usesLoweredOperandTypeWhenSemaTypeIsMissing() throws {
        let source = """
        fun render(value: String): String = "${7}$value"
        """
        let original = try kirContext(from: source, includeStdlib: false)
        let missingType = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(missingType.ast)
        let sema = try #require(missingType.sema)
        let literals = ast.arena.exprs.compactMap { expr -> ExprID? in
            guard case let .stringTemplate(parts, _) = expr else { return nil }
            return parts.compactMap { part -> ExprID? in
                guard case let .expression(id) = part, case .intLiteral(7, _)? = ast.arena.expr(id) else { return nil }
                return id
            }.first
        }
        let literal = try #require(literals.first)
        #expect(sema.bindings.exprTypes[literal] == sema.types.intType)
        sema.bindings.removeExprBindings(literal)
        try BuildKIRPhase().run(missingType)

        let originalModule = try #require(original.kir)
        let missingTypeModule = try #require(missingType.kir)
        let body = try findKIRFunctionBody(named: "render", in: originalModule, interner: original.interner)
        #expect(extractCallees(from: body, interner: original.interner) == [
            runtimeCallee(.anyToString), runtimeCallee(.stringConcatFlat),
        ])
        #expect(
            missingTypeModule.dump(interner: missingType.interner, symbols: sema.symbols)
                == originalModule.dump(interner: original.interner, symbols: original.sema?.symbols)
        )
    }

    @Test func keepsFoldedLiteralsInternedAndReturnsSingleStringPartDirectly() throws {
        let ctx = try kirContext(from: #"""
        const val suffix = "b"
        fun folded(): String = "a$suffix"
        fun literal(): String = "ab"
        fun empty(): String = ""
        fun single(value: String): String = "$value"
        """#, includeStdlib: false)
        let module = try #require(ctx.kir)
        let bodies = try ["folded", "literal", "empty", "single"].map {
            try findKIRFunctionBody(named: $0, in: module, interner: ctx.interner)
        }
        for body in bodies {
            #expect(extractCallees(from: body, interner: ctx.interner).isEmpty)
        }
        let foldedSymbol = bodies[0].compactMap { instruction -> InternedString? in
            guard case let .constValue(_, .stringLiteral(symbol)) = instruction else { return nil }
            return symbol
        }.first
        let literalSymbol = bodies[1].compactMap { instruction -> InternedString? in
            guard case let .constValue(_, .stringLiteral(symbol)) = instruction else { return nil }
            return symbol
        }.first
        #expect(foldedSymbol == literalSymbol)
        #expect(bodies[0].contains {
            guard case let .constValue(_, .stringLiteral(symbol)) = $0 else { return false }
            return symbol == ctx.interner.intern("ab")
        })
        #expect(bodies[2].contains {
            guard case let .constValue(_, .stringLiteral(symbol)) = $0 else { return false }
            return symbol == ctx.interner.intern("")
        })
        #expect(bodies[3].contains { instruction in
            guard case let .returnValue(id) = instruction,
                  case .symbolRef? = module.arena.expr(id) else { return false }
            return true
        })
    }
}
#endif
