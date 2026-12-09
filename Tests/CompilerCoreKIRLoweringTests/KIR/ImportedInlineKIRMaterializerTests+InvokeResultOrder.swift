#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ImportedInlineKIRMaterializerTests {
    @Test
    func importsCallbackTypesInDefinitionOrder() {
        let types = TypeSystem()
        let interner = StringInterner()
        let arena = KIRArena()
        let closure = SymbolID(rawValue: -20)
        let direct = SymbolID(rawValue: -21)
        let closureRef = KIRExprID(rawValue: -100)
        let copy = KIRExprID(rawValue: .min)
        let preferred = KIRExprID(rawValue: .max)
        let cleared = KIRExprID(rawValue: 2)
        let fallback = KIRExprID(rawValue: 3)
        let invoke = KIRRuntimeFunction.functionInvoke(arity: 0).name(in: interner)
        let otherCall = interner.intern("otherCall")
        let body: [KIRInstruction] = [
            .constValue(result: closureRef, value: .symbolRef(closure)),
            .copy(from: closureRef, to: copy),
            .copy(from: copy, to: copy),
            .call(symbol: direct, callee: invoke, arguments: [copy], result: preferred, canThrow: false),
            .call(symbol: direct, callee: otherCall, arguments: [], result: cleared, canThrow: false),
            .virtualCall(
                callee: otherCall, receiver: copy, arguments: [], result: nil, canThrow: true,
                thrownResult: cleared, dispatch: .vtable(slot: 0)
            ),
            .call(callee: otherCall, arguments: [], result: nil, canThrow: true, thrownResult: copy),
            .call(symbol: direct, callee: invoke, arguments: [copy], result: fallback, canThrow: false),
            .call(callee: invoke, arguments: [closureRef], result: closureRef, canThrow: false),
        ]
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("imported"),
            params: [
                KIRParameter(symbol: closure, type: types.make(.functionType(FunctionType(
                    params: [], returnType: types.booleanType
                )))),
                KIRParameter(symbol: direct, type: types.make(.functionType(FunctionType(
                    params: [], returnType: types.intType
                )))),
            ],
            returnType: types.intType, body: body, isSuspend: false, isInline: true
        )

        let materialized = ImportedInlineKIRMaterializer.materializeOne(
            function, arena: arena, types: types, interner: interner
        )
        let results = materialized.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, _, _, result, _, _, _, _) = instruction else { return nil }
            return result
        }
        #expect(results.map { arena.exprType($0) } == [types.booleanType, nil, types.intType, nil])
    }
}
#endif
