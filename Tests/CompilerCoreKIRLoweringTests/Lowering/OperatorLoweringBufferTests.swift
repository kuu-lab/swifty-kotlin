@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OperatorLoweringBufferTests {
    @Test
    func preservesAlignedControlFlowBuffersInAMixedModule() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let input = arena.appendExpr(.temporary(0))
        let result = arena.appendExpr(.temporary(1))
        let error = arena.appendExpr(.temporary(2))
        var untouched = makeInlineFixtureFunction(
            "control", symbol: 1, interner: interner, types: types,
            body: [
                .call(callee: interner.intern("work"), arguments: [], result: nil, canThrow: true, thrownResult: error),
                .jumpIfNotNull(value: error, target: 8),
                .returnUnit,
                .label(8),
                .rethrow(value: error),
            ]
        )
        untouched.instructionLocations = untouched.body.indices.map { makeRange(start: $0, end: $0 + 1) }
        var affected = makeInlineFixtureFunction(
            "unary", symbol: 2, interner: interner, types: types,
            body: [.label(4), .unary(op: .not, operand: input, result: result), .returnUnit]
        )
        affected.instructionLocations = [nil, makeRange(), nil]
        let ids = [untouched, affected].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: ids)], arena: arena)
        let pass = OperatorLoweringPass()
        let ctx = makeKIRContext(interner: interner)
        #expect(pass.shouldRun(module: module, ctx: ctx))
        try pass.run(module: module, ctx: ctx)

        let retained = try #require(arena.function(for: untouched.symbol))
        #expect(retained.body == untouched.body)
        #expect(retained.instructionLocations == untouched.instructionLocations)
        let sharesBody = untouched.body.withUnsafeBufferPointer { original in
            retained.body.withUnsafeBufferPointer { original.baseAddress == $0.baseAddress }
        }
        let sharesLocations = untouched.instructionLocations.withUnsafeBufferPointer { original in
            retained.instructionLocations.withUnsafeBufferPointer { original.baseAddress == $0.baseAddress }
        }
        #expect(sharesBody)
        #expect(sharesLocations)
        let lowered = try #require(arena.function(for: affected.symbol))
        #expect(lowered.body == [
            .label(4),
            .call(callee: interner.intern("kk_op_not"), arguments: [input], result: result, canThrow: false),
            .returnUnit,
        ])
        #expect(lowered.instructionLocations == affected.instructionLocations)
    }

    @Test(arguments: [1, 3])
    func realignsMismatchedLocationsWithoutOperators(count: Int) throws {
        let interner = StringInterner()
        var function = makeInlineFixtureFunction(
            "unaligned", symbol: 1, interner: interner, types: TypeSystem(),
            body: [.label(1), .returnUnit]
        )
        let location = makeRange()
        function.instructionLocations = Array(repeating: location, count: count)
        let module = makeInlineFixtureModule([function])
        try OperatorLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner))

        let repaired = try #require(module.arena.function(for: function.symbol))
        #expect(repaired.body == function.body)
        #expect(repaired.instructionLocations == [location, count == 1 ? nil : location])
    }
}

#if canImport(Testing)
@Suite
struct RetainedFloatingModuloTests {
    @Test
    func safeWideningModuloUsesUnboxedReceiverAfterNullGuard() throws {
        let ctx = try loweringContext(from: """
        fun other(): Double = 3.0
        fun direct(a: Float): Double = a.mod(other())
        fun safe(a: Float?): Double? = a?.mod(other = other())
        """, moduleName: "RetainedFloatingModulo", includeStdlib: false)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "safe", in: module, interner: ctx.interner)
        let guardIndex = try #require(body.firstIndex {
            if case .jumpIfNotNull = $0 { return true }
            return false
        })
        let unboxIndex = try #require(body.firstIndex {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "__kk_unbox_float_static"
        })
        let argumentIndex = try #require(body.firstIndex {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "other"
        })
        let wideningIndex = try #require(body.firstIndex {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "__kk_float_to_double_bits"
        })
        #expect(guardIndex < unboxIndex)
        #expect(unboxIndex < argumentIndex)
        #expect(argumentIndex < wideningIndex)
        guard case let .call(_, _, _, unboxed?, _, _, _, _) = body[unboxIndex],
              case let .call(_, _, wideningArgs, _, _, _, _, _) = body[wideningIndex]
        else {
            Issue.record("Expected unboxed receiver value and widening call.")
            return
        }
        #expect(wideningArgs == [unboxed])
        #expect(body.contains {
            guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "__kk_op_dfloor_mod" && args.count == 2
        })
    }
}
#endif
