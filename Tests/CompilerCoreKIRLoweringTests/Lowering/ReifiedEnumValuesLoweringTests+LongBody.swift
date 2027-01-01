@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ReifiedEnumValuesLoweringTests {
    @Test
    func longCopySequenceKeepsEarlyTokenBindingsAndRowOrder() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let intrinsic = defineEnumValuesIntrinsic(symbols: symbols, sema: sema, interner: interner)
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 100)
        let root = arena.appendExpr(.symbolRef(parameter), type: types.intType)
        let literal = arena.appendTemporary(type: types.intType)
        let callee = interner.intern("enumValues")
        func call(_ token: KIRExprID) -> KIRInstruction {
            .call(symbol: intrinsic, callee: callee, arguments: [token],
                  result: arena.appendTemporary(type: types.anyType), canThrow: false)
        }

        var body: [KIRInstruction] = [
            .constValue(result: root, value: .symbolRef(parameter)),
            .constValue(result: literal, value: .intLiteral(77)),
            call(literal),
        ]
        var last = root
        for _ in 0 ..< 32_768 {
            let next = arena.appendTemporary(type: types.intType)
            body.append(.copy(from: last, to: next))
            last = next
        }
        body.append(call(last))
        body.append(call(literal))
        body.append(call(root))
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 101), name: interner.intern("probe"),
            params: [KIRParameter(symbol: parameter, type: types.intType)],
            returnType: types.unitType, body: body, isSuspend: false, isInline: false
        )
        let rows = try #require(LeanReifiedEnumValuesPlanner.plan(
            function: function, arena: arena, sema: sema, concreteTokens: [77],
            captureLoad: interner.intern("kk_array_get_inbounds"), pairFirst: interner.intern("__kk_pair_first")
        ))
        try #require(rows.count == body.count)
        #expect(rows[2].action == .concreteEnum)
        #expect(rows.dropFirst(3).dropLast(3).allSatisfy { $0.action == .passThrough })
        #expect(rows.suffix(3).map(\.action) == [.runtimeToken, .concreteEnum, .runtimeToken])
        #expect(rows.suffix(3).map(\.token) == [nil, 77, nil])
    }
}
