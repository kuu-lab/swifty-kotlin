@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct EnumEntriesRewriteTests {
    enum Entries: CaseIterable {
        case syntheticWithBothGetters
        case syntheticWithCompanionGetter
        case syntheticWithoutGetter
        case syntheticWithoutEnumOwner
        case userDeclared
        case differentName
        case wrongKind
    }

    @Test(arguments: Entries.allCases)
    func rewritesOnlySyntheticEnumEntriesForEachInstruction(_ entries: Entries) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let enumName = interner.intern("Direction")
        let companionName = interner.intern("Companion")
        let entriesName = interner.intern("entries")
        let getterName = interner.intern("entries$get")
        let enumSymbol = symbols.define(
            kind: .enumClass, name: enumName, fqName: [enumName], declSite: nil, visibility: .public
        )
        let companion = symbols.define(
            kind: .object, name: companionName, fqName: [enumName, companionName], declSite: nil, visibility: .public
        )
        symbols.setParentSymbol(enumSymbol, for: companion)
        symbols.setCompanionObjectSymbol(companion, for: enumSymbol)

        let propertyName = entries == .differentName ? interner.intern("other") : entriesName
        let property = symbols.define(
            kind: entries == .wrongKind ? .field : .property,
            name: propertyName, fqName: [enumName, companionName, propertyName],
            declSite: nil, visibility: .public, flags: entries == .userDeclared ? [] : [.synthetic]
        )
        if entries != .syntheticWithoutEnumOwner {
            symbols.setParentSymbol(companion, for: property)
        }

        let classGetter = entries == .syntheticWithoutGetter || entries == .syntheticWithCompanionGetter
            ? nil
            : symbols.define(
                kind: .function, name: getterName, fqName: [enumName, getterName], declSite: nil, visibility: .public
            )
        let companionGetter = entries == .syntheticWithoutGetter
            ? nil
            : symbols.define(
                kind: .function, name: getterName, fqName: [enumName, companionName, getterName],
                declSite: nil, visibility: .public
            )

        let arena = KIRArena()
        let callResult = arena.appendExpr(.symbolRef(property), type: types.anyType)
        let constResult = arena.appendExpr(.symbolRef(property), type: types.anyType)
        let globalResult = arena.appendExpr(.symbolRef(property), type: types.anyType)
        let literalResult = arena.appendTemporary(type: types.intType)
        let body: [KIRInstruction] = [
            .call(symbol: property, callee: propertyName, arguments: [], result: callResult, canThrow: false),
            .constValue(result: constResult, value: .symbolRef(property)),
            .loadGlobal(result: globalResult, symbol: property),
            .call(symbol: property, callee: propertyName, arguments: [], result: nil, canThrow: false),
            .call(callee: entriesName, arguments: [], result: nil, canThrow: false),
            .constValue(result: literalResult, value: .intLiteral(1)),
        ]
        let fileID = FileID(rawValue: 0)
        let locations: [SourceRange?] = body.indices.map { index in
            SourceRange(
                start: SourceLocation(file: fileID, offset: index),
                end: SourceLocation(file: fileID, offset: index + 1)
            )
        }
        let functionName = interner.intern("readEntries")
        let function = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 100), name: functionName, params: [], returnType: types.unitType,
            body: body, isSuspend: false, isInline: false, instructionLocations: locations
        )))
        let module = KIRModule(files: [KIRFile(fileID: fileID, decls: [function])], arena: arena)

        try EnumEntriesLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let lowered = try #require(arena.decl(function)?.function)
        #expect(lowered.instructionLocations == locations)

        let expectedGetter: SymbolID?
        switch entries {
        case .syntheticWithBothGetters:
            expectedGetter = classGetter
        case .syntheticWithCompanionGetter:
            expectedGetter = companionGetter
        default:
            expectedGetter = nil
        }
        let results = [callResult, constResult, globalResult]
        if let expectedGetter {
            let generatedResult = try #require(loweringCalls(in: lowered.body)
                .filter { $0.symbol == expectedGetter }.last?.result)
            #expect(arena.expr(generatedResult) == .temporary(generatedResult.rawValue))
            #expect(arena.exprType(generatedResult) == types.anyType)
            #expect(!results.contains(generatedResult))
            let rewritten = (results + [generatedResult]).map { result in
                KIRInstruction.call(
                    symbol: expectedGetter, callee: getterName, arguments: [], result: result, canThrow: false
                )
            }
            #expect(lowered.body == rewritten + Array(body.suffix(2)))
            for result in results {
                #expect(arena.expr(result) == .temporary(result.rawValue))
            }
        } else {
            #expect(lowered.body == body)
            for result in results {
                #expect(arena.expr(result) == .symbolRef(property))
            }
        }
    }
}

@Suite
struct ExternalObjectPropertyLoweringTests {
    @Test(arguments: [SymbolKind.package, .object], [false, true])
    func externalGetterUsesOwnerReceiverOnlyForObjects(ownerKind: SymbolKind, symbolReference: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let ownerName = interner.intern("Owner")
        let owner = symbols.define(
            kind: ownerKind, name: ownerName, fqName: [ownerName],
            declSite: nil, visibility: .public, flags: [.synthetic]
        )
        let name = interner.intern("value")
        let property = symbols.define(
            kind: .property, name: name, fqName: [ownerName, name],
            declSite: nil, visibility: .public, flags: [.synthetic]
        )
        symbols.setParentSymbol(owner, for: property)
        symbols.setPropertyType(types.intType, for: property)
        symbols.setExternalLinkName("external_value", for: property)
        let result = arena.appendTemporary(type: types.intType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("caller"),
            params: [], returnType: types.intType,
            body: [
                symbolReference ? .constValue(result: result, value: .symbolRef(property))
                    : .loadGlobal(result: result, symbol: property),
                .returnValue(result),
            ], isSuspend: false, isInline: false
        )
        let id = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [id])], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        try PropertyLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let lowered = try #require(arena.decl(id)?.function)
        let calls = loweringCalls(in: lowered.body)
        let call = try #require(calls.first)
        #expect(calls.count == 1)
        #expect(interner.resolve(call.callee) == "external_value")
        #expect(call.result == result)
        #expect(call.arguments.count == (ownerKind == .object ? 1 : 0))
        if ownerKind == .object {
            let receiver = try #require(call.arguments.first)
            #expect(arena.expr(receiver) == .symbolRef(owner))
            #expect(lowered.body.contains(.constValue(result: receiver, value: .symbolRef(owner))))
        }
    }
}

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
        #expect(calls.contains { interner.resolve($0.callee) == "kk_enum_values_for_token" }
                == (source.isParameterToken && !isInline))
        #expect(calls.contains { $0.symbol == enumValues } == (!source.isParameterToken || isInline))
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-INL-0001" }
                == !source.isParameterToken)
    }


    private func defineEnumValuesIntrinsic(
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
            interner.resolve($0.callee) == "kk_enum_make_values_array"
        })
        #expect(valuesCall.arguments.count == 3)
        #expect(calls.filter { interner.resolve($0.callee) == "kk_enum_box_ordinal" }.count == 2)
        #expect(!calls.contains { $0.symbol == enumValues })
        #expect(!calls.contains { interner.resolve($0.callee) == "kk_enum_values_for_token" })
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
        #expect(calls.contains { interner.resolve($0.callee) == "kk_enum_make_values_array" })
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
        #expect(calls.contains { interner.resolve($0.callee) == "kk_enum_make_values_array" })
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
        #expect(!calls.contains { interner.resolve($0.callee) == "kk_enum_make_values_array" })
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
        #expect(calls.contains { interner.resolve($0.callee) == "kk_enum_values_for_token" } == !isInline)
        #expect(calls.contains { $0.symbol == enumValues } == isInline)
        #expect(!lowered.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-INL-0001" })
    }

}

@Suite
struct ValueClassReadPlannerTests {
    private static func inputFromFlags(_ flags: UInt64) -> LeanValueClassReadPlanner.Input {
        .init(
            executingConstructorThis: flags & 1 != 0,
            valueClassReceiver: flags & 2 != 0,
            nullableUnderlyingReceiver: flags & 4 != 0,
            nullableUnderlyingRepresentation: flags & 8 != 0,
            primitivePayloadUnbox: flags & 16 != 0,
            nullableReferenceBackedReceiver: flags & 32 != 0,
            nonNullValueClassReceiver: flags & 64 != 0,
            receiverAlreadyRawPayload: flags & 128 != 0
        )
    }

    @Test
    func leanPlanMatchesLegacyFallbackForEveryInputCombination() throws {
        for flags in UInt64(0)..<UInt64(256) {
            let input = Self.inputFromFlags(flags)
            let leanPlan = try #require(LeanValueClassReadPlanner.plan(input))
            let fallback = LeanValueClassReadPlanner.fallbackPlan(input)
            #expect(leanPlan.action == fallback.action)
            #expect(leanPlan.usesZeroClassID == fallback.usesZeroClassID)
            #expect(leanPlan.marksRawPayload == fallback.marksRawPayload)
        }
    }

    @Test
    func zeroClassIDOnlyForRawPrimitivePayload() throws {
        let rawPrimitive = try #require(LeanValueClassReadPlanner.plan(.init(
            executingConstructorThis: false,
            valueClassReceiver: true,
            nullableUnderlyingReceiver: false,
            nullableUnderlyingRepresentation: false,
            primitivePayloadUnbox: true,
            nullableReferenceBackedReceiver: false,
            nonNullValueClassReceiver: false,
            receiverAlreadyRawPayload: true
        )))
        #expect(rawPrimitive.usesZeroClassID)

        let boxedPrimitive = try #require(LeanValueClassReadPlanner.plan(.init(
            executingConstructorThis: false,
            valueClassReceiver: true,
            nullableUnderlyingReceiver: false,
            nullableUnderlyingRepresentation: false,
            primitivePayloadUnbox: true,
            nullableReferenceBackedReceiver: false,
            nonNullValueClassReceiver: false,
            receiverAlreadyRawPayload: false
        )))
        #expect(!boxedPrimitive.usesZeroClassID)
    }

    @Test
    func copyPayloadMarksRawOnlyForNonNullValueClassReceiver() throws {
        func input(nonNull: Bool) -> LeanValueClassReadPlanner.Input {
            .init(
                executingConstructorThis: false,
                valueClassReceiver: true,
                nullableUnderlyingReceiver: false,
                nullableUnderlyingRepresentation: false,
                primitivePayloadUnbox: false,
                nullableReferenceBackedReceiver: false,
                nonNullValueClassReceiver: nonNull,
                receiverAlreadyRawPayload: false
            )
        }
        let nonNullPlan = try #require(LeanValueClassReadPlanner.plan(input(nonNull: true)))
        #expect(nonNullPlan.marksRawPayload)
        let otherPlan = try #require(LeanValueClassReadPlanner.plan(input(nonNull: false)))
        #expect(!otherPlan.marksRawPayload)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = ValueClassReadPlanScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(ValueClassReadPlanScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = ValueClassReadPlanScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(ValueClassReadPlanInput(executingConstructorThis: 1, valueClassReceiver: 0, nullableUnderlyingReceiver: 0, nullableUnderlyingRepresentation: 0, primitivePayloadUnbox: 0, nullableReferenceBackedReceiver: 0, nonNullValueClassReceiver: 0, receiverAlreadyRawPayload: 0))?.action == 0)
    }

}

private extension LeanValueClassReadPlanner {
    static func fallbackPlan(_ input: Input) -> Plan {
        let action: Action
        if input.executingConstructorThis || !input.valueClassReceiver || input.nullableUnderlyingReceiver {
            action = .keepRuntimeRead
        } else if input.nullableUnderlyingRepresentation {
            action = .copyNullableUnderlyingRawPayload
        } else if input.primitivePayloadUnbox {
            action = .normalizePrimitivePayload
        } else if input.nullableReferenceBackedReceiver {
            action = .unboxNullableReferenceBox
        } else {
            action = .copyPayload
        }
        return Plan(
            action: action,
            usesZeroClassID: action == .normalizePrimitivePayload && input.receiverAlreadyRawPayload,
            nonNullCopyMarksRawPayload: input.nonNullValueClassReceiver
        )
    }
}
