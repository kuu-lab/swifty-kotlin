@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ReifiedEnumValuesLoweringTests {
    enum TokenSource: CaseIterable {
        case parameter, capturedPair, packedCapture, packedValue, unrelatedCall, localPair, componentToken

        var isParameterToken: Bool {
            self == .parameter || self == .capturedPair || self == .packedCapture
        }
    }

    @Test(arguments: TokenSource.allCases, [false, true])
    func tracksCapturedClassToken(source: TokenSource, isInline: Bool) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let enumValues = symbols.define(
            kind: .function, name: interner.intern("enumValues"),
            fqName: ["kotlin", "enumValues"].map(interner.intern),
            declSite: nil, visibility: .public, flags: [.synthetic]
        )
        sema.wellKnownSymbols = WellKnownSymbols(
            symbols: symbols, interner: interner, sourceManager: SourceManager()
        )
        let arena = KIRArena()
        let parameter = SymbolID(rawValue: 100)
        let root = arena.appendExpr(.symbolRef(parameter), type: types.anyType)
        let extracted = arena.appendTemporary(type: types.intType)
        let token = arena.appendTemporary(type: types.intType)
        let result = arena.appendTemporary(type: types.anyType)
        var body: [KIRInstruction] = [.constValue(result: root, value: .symbolRef(parameter))]
        var input = root
        if source == .packedCapture || source == .packedValue {
            let offset = arena.appendExpr(.intLiteral(2), type: types.intType)
            let packed = arena.appendTemporary(type: types.anyType)
            body.append(.constValue(result: offset, value: .intLiteral(2)))
            body.append(.call(callee: interner.intern("kk_array_get_inbounds"),
                              arguments: [root, offset], result: packed, canThrow: false))
            input = packed
        } else if source == .localPair {
            input = arena.appendTemporary(type: types.anyType)
            let value = arena.appendExpr(.intLiteral(0), type: types.intType)
            body.append(.constValue(result: value, value: .intLiteral(0)))
            body.append(.call(callee: interner.intern("__kk_pair_new"),
                              arguments: [value, value], result: input, canThrow: false))
        }
        if source == .parameter || source == .packedValue {
            body.append(.copy(from: input, to: extracted))
        } else {
            let callee = source == .unrelatedCall ? "unrelated" :
                source == .componentToken ? "__kk_pair_second" : "__kk_pair_first"
            body.append(.call(callee: interner.intern(callee), arguments: [input],
                              result: extracted, canThrow: false))
        }
        body.append(.copy(from: extracted, to: token))
        body.append(.call(symbol: enumValues, callee: interner.intern("enumValues"), arguments: [token],
                          result: result, canThrow: false))
        body.append(.returnValue(result))
        let functionID = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 101), name: interner.intern("factoryLambda"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)], returnType: types.anyType,
            body: body, isSuspend: false, isInline: isInline
        )))
        let module = KIRModule(files: [], arena: arena)
        let diagnostics = DiagnosticEngine()
        let ctx = makeKIRContext(interner: interner, sema: sema, diagnostics: diagnostics)
        try ReifiedEnumValuesLoweringPass().run(module: module, ctx: ctx)
        let lowered = try #require(arena.decl(functionID)?.function)
        let calls = loweringCalls(in: lowered.body)
        #expect(calls.contains { interner.resolve($0.callee) == "__kk_enum_values_for_token" }
                == (source.isParameterToken && !isInline))
        #expect(calls.contains { $0.symbol == enumValues } == (!source.isParameterToken || isInline))
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-INL-0001" }
                == !source.isParameterToken)
    }

    func defineEnumValuesIntrinsic(
        symbols: SymbolTable,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID {
        let enumValues = symbols.define(
            kind: .function,
            name: interner.intern("enumValues"),
            fqName: ["kotlin", "enumValues"].map(interner.intern),
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        sema.wellKnownSymbols = WellKnownSymbols(
            symbols: symbols,
            interner: interner,
            sourceManager: SourceManager()
        )
        return enumValues
    }

    private func defineConcreteEnumToken(
        entries: [String],
        symbols: SymbolTable,
        types: TypeSystem,
        sema: SemaModule,
        interner: StringInterner
    ) -> Int64 {
        let enumName = interner.intern("Color")
        let enumSymbol = symbols.define(
            kind: .enumClass,
            name: enumName,
            fqName: [enumName],
            declSite: nil,
            visibility: .public
        )
        for entry in entries {
            let entryName = interner.intern(entry)
            let entrySymbol = symbols.define(
                kind: .field,
                name: entryName,
                fqName: [enumName, entryName],
                declSite: nil,
                visibility: .public
            )
            symbols.setParentSymbol(enumSymbol, for: entrySymbol)
        }
        let enumType = types.make(.classType(ClassType(classSymbol: enumSymbol)))
        return RuntimeTypeCheckToken.encode(type: enumType, sema: sema, interner: interner)
    }

    private func lowerSingleFunction(
        body: [KIRInstruction],
        params: [KIRParameter],
        isInline: Bool,
        sema: SemaModule,
        interner: StringInterner,
        arena: KIRArena
    ) throws -> (function: KIRFunction, diagnostics: DiagnosticEngine) {
        let functionID = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 101),
            name: interner.intern("probe"),
            params: params,
            returnType: sema.types.anyType,
            body: body,
            isSuspend: false,
            isInline: isInline
        )))
        let module = KIRModule(files: [], arena: arena)
        let diagnostics = DiagnosticEngine()
        let ctx = makeKIRContext(interner: interner, sema: sema, diagnostics: diagnostics)
        try ReifiedEnumValuesLoweringPass().run(module: module, ctx: ctx)
        return (try #require(arena.decl(functionID)?.function), diagnostics)
    }

    @Test
    func lowersConcreteEnumTokenToValuesArray() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let enumValues = defineEnumValuesIntrinsic(symbols: symbols, sema: sema, interner: interner)
        let tokenValue = defineConcreteEnumToken(
            entries: ["RED", "GREEN"],
            symbols: symbols,
            types: types,
            sema: sema,
            interner: interner
        )
        let arena = KIRArena()
        let token = arena.appendExpr(.intLiteral(tokenValue), type: types.intType)
        let result = arena.appendTemporary(type: types.anyType)
        let lowered = try lowerSingleFunction(
            body: [
                .constValue(result: token, value: .intLiteral(tokenValue)),
                .call(symbol: enumValues, callee: interner.intern("enumValues"), arguments: [token],
                      result: result, canThrow: false),
                .returnValue(result),
            ],
            params: [],
            isInline: false,
            sema: sema,
            interner: interner,
            arena: arena
        )
        let calls = loweringCalls(in: lowered.function.body)
        let valuesCall = try #require(calls.first {
            interner.resolve($0.callee) == "__kk_enum_make_values_array"
        })
        #expect(valuesCall.arguments.count == 3)
        #expect(calls.filter { interner.resolve($0.callee) == "kk_enum_box_ordinal" }.count == 2)
        #expect(!calls.contains { $0.symbol == enumValues })
        #expect(!calls.contains { interner.resolve($0.callee) == "__kk_enum_values_for_token" })
        #expect(lowered.function.body.contains { instruction in
            if case let .copy(source, destination) = instruction {
                return source == valuesCall.result && destination == result
            }
            return false
        })
        #expect(!lowered.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-INL-0001" })
    }

    @Test
    func directConcreteLiteralTokenLowersWithoutConstInstruction() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let enumValues = defineEnumValuesIntrinsic(symbols: symbols, sema: sema, interner: interner)
        let tokenValue = defineConcreteEnumToken(
            entries: ["RED"],
            symbols: symbols,
            types: types,
            sema: sema,
            interner: interner
        )
        let arena = KIRArena()
        let token = arena.appendExpr(.intLiteral(tokenValue), type: types.intType)
        let result = arena.appendTemporary(type: types.anyType)
        let lowered = try lowerSingleFunction(
            body: [
                .call(symbol: enumValues, callee: interner.intern("enumValues"), arguments: [token],
                      result: result, canThrow: false),
                .returnValue(result),
            ],
            params: [],
            isInline: false,
            sema: sema,
            interner: interner,
            arena: arena
        )
        let calls = loweringCalls(in: lowered.function.body)
        #expect(calls.contains { interner.resolve($0.callee) == "__kk_enum_make_values_array" })
        #expect(!lowered.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-INL-0001" })
    }

    @Test
    func copiedConcreteTokenShadowsDirectLiteral() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let enumValues = defineEnumValuesIntrinsic(symbols: symbols, sema: sema, interner: interner)
        let concreteToken = defineConcreteEnumToken(
            entries: ["RED"],
            symbols: symbols,
            types: types,
            sema: sema,
            interner: interner
        )
        let nonConcreteToken = RuntimeTypeCheckToken.encode(type: types.intType, sema: sema, interner: interner)
        let arena = KIRArena()
        let copied = arena.appendTemporary(type: types.intType)
        let token = arena.appendExpr(.intLiteral(nonConcreteToken), type: types.intType)
        let result = arena.appendTemporary(type: types.anyType)
        let lowered = try lowerSingleFunction(
            body: [
                .constValue(result: copied, value: .intLiteral(concreteToken)),
                .copy(from: copied, to: token),
                .call(symbol: enumValues, callee: interner.intern("enumValues"), arguments: [token],
                      result: result, canThrow: false),
                .returnValue(result),
            ],
            params: [],
            isInline: false,
            sema: sema,
            interner: interner,
            arena: arena
        )
        let calls = loweringCalls(in: lowered.function.body)
        #expect(calls.contains { interner.resolve($0.callee) == "__kk_enum_make_values_array" })
        #expect(!lowered.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-INL-0001" })
    }

    @Test
    func copyWithoutConstantErasesCopiedToken() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let enumValues = defineEnumValuesIntrinsic(symbols: symbols, sema: sema, interner: interner)
        let concreteToken = defineConcreteEnumToken(
            entries: ["RED"],
            symbols: symbols,
            types: types,
            sema: sema,
            interner: interner
        )
        let nonConcreteToken = RuntimeTypeCheckToken.encode(type: types.intType, sema: sema, interner: interner)
        let arena = KIRArena()
        let copied = arena.appendTemporary(type: types.intType)
        let unproven = arena.appendTemporary(type: types.intType)
        let token = arena.appendExpr(.intLiteral(nonConcreteToken), type: types.intType)
        let result = arena.appendTemporary(type: types.anyType)
        let lowered = try lowerSingleFunction(
            body: [
                .constValue(result: copied, value: .intLiteral(concreteToken)),
                .copy(from: copied, to: token),
                .copy(from: unproven, to: token),
                .call(symbol: enumValues, callee: interner.intern("enumValues"), arguments: [token],
                      result: result, canThrow: false),
                .returnValue(result),
            ],
            params: [],
            isInline: false,
            sema: sema,
            interner: interner,
            arena: arena
        )
        let calls = loweringCalls(in: lowered.function.body)
        #expect(!calls.contains { interner.resolve($0.callee) == "__kk_enum_make_values_array" })
        #expect(calls.contains { $0.symbol == enumValues })
        #expect(lowered.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-INL-0001" })
    }

    @Test(arguments: [false, true])
    func syntheticReifiedTypeTokenTransfersThroughCopies(isInline: Bool) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let enumValues = defineEnumValuesIntrinsic(symbols: symbols, sema: sema, interner: interner)
        let typeParameterName = interner.intern("T")
        let typeParameter = symbols.define(
            kind: .typeParameter,
            name: typeParameterName,
            fqName: [interner.intern("choose"), typeParameterName],
            declSite: nil,
            visibility: .private,
            flags: [.reifiedTypeParameter]
        )
        let hiddenToken = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typeParameter)
        let arena = KIRArena()
        let root = arena.appendExpr(.symbolRef(hiddenToken), type: types.intType)
        let firstCopy = arena.appendTemporary(type: types.intType)
        let secondCopy = arena.appendTemporary(type: types.intType)
        let result = arena.appendTemporary(type: types.anyType)
        let lowered = try lowerSingleFunction(
            body: [
                .constValue(result: root, value: .symbolRef(hiddenToken)),
                .copy(from: root, to: firstCopy),
                .copy(from: firstCopy, to: secondCopy),
                .call(symbol: enumValues, callee: interner.intern("$reifiedEnumValues"), arguments: [secondCopy],
                      result: result, canThrow: false),
                .returnValue(result),
            ],
            params: [KIRParameter(symbol: hiddenToken, type: types.intType)],
            isInline: isInline,
            sema: sema,
            interner: interner,
            arena: arena
        )
        let calls = loweringCalls(in: lowered.function.body)
        #expect(calls.contains { interner.resolve($0.callee) == "__kk_enum_values_for_token" } == !isInline)
        #expect(calls.contains { $0.symbol == enumValues } == isInline)
        #expect(!lowered.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-INL-0001" })
    }

}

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
