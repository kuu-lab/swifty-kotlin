@testable import CompilerBackend
@testable import CompilerCore
import RuntimeABI
import Testing

@Suite
struct FlatRuntimeCallShapeTests {
    @Test
    func flatRoutesPreserveArgumentOrderAliasesAndRealThrownChannels() throws {
        let strings = NativeEmitter.flatStringReturnCallSpecs
        let scalars = NativeEmitter.flatScalarReturnCallSpecs
        let concat = try #require(strings["__kk_string_concat_flat"])
        #expect(concat.stringArgumentPositions == [0, 1])
        #expect(concat.extraArgumentCount == 0)
        #expect(!concat.canThrow)

        let format = try #require(strings["__kk_string_format_locale_flat"])
        #expect(format.stringArgumentPositions == [1])
        #expect(format.extraArgumentCount == 2)
        #expect(format.canThrow)

        // Lowercase is registered without a thrown channel, matching its
        // actual flat ABI; locale formatting above keeps a real thrown slot.
        let lowercase = try #require(strings["kk_string_lowercase_flat"])
        #expect(RuntimeABISpec.byName[lowercase.flatName]?.isThrowing == false)
        #expect(!lowercase.canThrow)

        let legacy = try #require(scalars["__kk_string_builder_append_obj"])
        let flat = try #require(scalars[legacy.flatName])
        #expect(legacy.flatName == "__kk_string_builder_append_obj_flat")
        #expect(legacy.stringArgumentPositions == [1])
        #expect(legacy.extraArgumentCount == 1)
        #expect(legacy.stringArgumentPositions == flat.stringArgumentPositions)
        #expect(legacy.extraArgumentCount == flat.extraArgumentCount)
        #expect(legacy.canThrow == flat.canThrow)

        let search = try #require(scalars["__kk_string_search_flat"])
        #expect(search.stringArgumentPositions == [0, 1])
        #expect(search.extraArgumentCount == 2)
        #expect(!search.canThrow)

        let scalar = try #require(scalars["__kk_string_toInt_radix_flat"])
        #expect(scalar.stringArgumentPositions == [0])
        #expect(scalar.extraArgumentCount == 1)
        #expect(scalar.canThrow)
    }

    @Test
    func unsupportedABIStructuresAreRejectedRatherThanFlattenedAsScalars() {
        func abi(_ parameters: [RuntimeABIParameter], returnType: RuntimeABICType = .intptr,
                 isThrowing: Bool = false) -> RuntimeABIFunctionSpec {
            RuntimeABIFunctionSpec(
                name: "test", parameters: parameters, returnType: returnType,
                section: "test", isThrowing: isThrowing
            )
        }
        let data = RuntimeABIParameter(name: "receiverData", type: .nullableConstUInt8Pointer)
        let length = RuntimeABIParameter(name: "receiverLength", type: .intptr)
        let bytes = RuntimeABIParameter(name: "receiverByteCount", type: .intptr)
        let hash = RuntimeABIParameter(name: "receiverHash", type: .intptr)
        let thrown = RuntimeABIParameter(name: "outThrown", type: .nullableIntptrPointer)
        let group = [data, length, bytes, hash]
        #expect(NativeEmitter.FlatRuntimeCallShape(abi: abi(group), returnsString: false) != nil)
        #expect(NativeEmitter.FlatRuntimeCallShape(abi: abi([data, bytes, length, hash]), returnsString: false) == nil)
        #expect(NativeEmitter.FlatRuntimeCallShape(abi: abi([data, length, bytes]), returnsString: false) == nil)
        #expect(NativeEmitter.FlatRuntimeCallShape(abi: abi(group + [thrown]), returnsString: false) == nil)
        #expect(NativeEmitter.FlatRuntimeCallShape(
            abi: abi(group, returnType: .nullableUInt8Pointer), returnsString: true
        ) == nil)
    }
}

@Suite
struct RuntimeCallbackExpansionShapeTests {
    @Test
    func catalogMatchesExistingExpansionEligibilityForEveryRuntimeABI() {
        let catalog = NativeEmitter.runtimeCallbackExpansionShapes
        let specs = RuntimeABISpec.allFunctions
        for spec in specs {
            let values = spec.parameters.filter { $0.name != "outThrown" }
            let first = values.firstIndex {
                $0.name == "fnPtr" || $0.name.hasSuffix("FnPtr")
            }
            let expected = first.flatMap { index -> Int? in
                guard index + 1 < values.count,
                      values[index + 1].name == (values[index].name == "fnPtr"
                          ? "closureRaw" : String(values[index].name.dropLast(5)) + "ClosureRaw")
                else { return nil }
                return index
            }
            let shape = catalog[spec.name]
            #expect(shape?.callbackIndex == expected, "callback index for \(spec.name)")
            #expect(shape?.valueParameterCount == expected.map { _ in values.count })
        }
        #expect(catalog.keys.allSatisfy { RuntimeABISpec.byName[$0] != nil })
    }

    @Test
    func callbackPositionCollectionUsesEachContextsInternerAndKIRStringArity() throws {
        let future = try runtimeABICallee("future_invoke")
        let flat = try runtimeABICallee("string_ifBlank_flat")
        let excluded = try runtimeABICallee("object_register_vtable_method")

        for offset in [0, 7] {
            let interner = StringInterner()
            for index in 0 ..< offset { _ = interner.intern("unrelated_\(index)") }
            let arena = KIRArena()
            let types = TypeSystem()
            let futureSymbol = SymbolID(rawValue: 1)
            let flatSymbol = SymbolID(rawValue: 2)
            let decoySymbol = SymbolID(rawValue: 3)
            let excludedSymbol = SymbolID(rawValue: 4)
            let futureRef = arena.appendExpr(.symbolRef(futureSymbol))
            let flatRef = arena.appendExpr(.symbolRef(flatSymbol))
            let decoy = arena.appendExpr(.symbolRef(decoySymbol))
            let excludedRef = arena.appendExpr(.symbolRef(excludedSymbol))
            let zero = arena.appendExpr(.intLiteral(0))
            for (symbol, name) in [(futureSymbol, "futureCallback"), (flatSymbol, "flatCallback"),
                                   (decoySymbol, "decoyCallback"), (excludedSymbol, "excludedCallback")] {
                _ = arena.appendDecl(.function(KIRFunction(
                    symbol: symbol, name: interner.intern(name), params: [],
                    returnType: symbol == futureSymbol ? types.make(.stringStruct(.nonNull)) : types.unitType,
                    body: [.returnUnit], isSuspend: false, isInline: false
                )))
            }
            _ = arena.appendDecl(.function(KIRFunction(
                symbol: SymbolID(rawValue: 5), name: interner.intern("caller"), params: [],
                returnType: types.unitType, body: [
                    .call(callee: interner.intern(future), arguments: [futureRef, decoy, zero],
                          result: nil, canThrow: true),
                    .call(callee: interner.intern(flat), arguments: [zero, flatRef, decoy],
                          result: nil, canThrow: true),
                    .call(callee: interner.intern(excluded), arguments: [zero, zero, excludedRef],
                          result: nil, canThrow: false),
                    .returnUnit,
                ], isSuspend: false, isInline: false
            )))
            let module = KIRModule(files: [], arena: arena)
            var fact: Set<SymbolID>?
            let timer = PhaseTimer()
            timer.beginPhase("Codegen")
            #expect(NativeEmitter.collectRuntimeCallbackRawABISymbols(
                module: module, interner: interner, phaseTimer: timer,
                reportLibraryRawSymbols: { fact = $0 }
            ) == [futureSymbol, flatSymbol])
            #expect(fact == [futureSymbol, flatSymbol])
            #expect(NativeEmitter.collectRuntimeCallbackRawStringReturnSymbols(
                module: module, interner: interner, typeSystem: types,
                libraryRawSymbols: fact, phaseTimer: timer
            ) == [futureSymbol])
            timer.endPhase()
            #expect(timer.phaseRecords[0].subRecords.filter {
                $0.name == "runtime callback ABI discovery"
            }.count == 1)
            #expect(NativeEmitter.collectRuntimeCallbackRawStringReturnSymbols(
                module: module, interner: interner, typeSystem: types
            ) == [futureSymbol])
        }
    }

    @Test(arguments: [false, true])
    func callbackAliasDemandPreservesForwardCyclesAndRestrictedRoots(hasRestrictedCallbacks: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let future = try runtimeABICallee("future_invoke")
        let callback = SymbolID(rawValue: 1)
        let lambda = SymbolID(rawValue: 2)
        let thunk = SymbolID(rawValue: 3)
        let decoy = SymbolID(rawValue: 4)
        let global = SymbolID(rawValue: 5)
        for (symbol, name) in [
            (callback, "futureCallback"),
            (lambda, hasRestrictedCallbacks ? "kk_lambda_2" : "ordinaryLambdaDecoy"),
            (thunk, hasRestrictedCallbacks ? "kk_top_level_string_callable_ref_3" : "ordinaryThunkDecoy"),
            (decoy, "ordinaryReturnDecoy"),
        ] {
            _ = arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: interner.intern(name), params: [],
                returnType: types.unitType, body: [.returnUnit], isSuspend: false, isInline: false
            )))
        }
        _ = arena.appendDecl(.global(KIRGlobal(symbol: global, type: types.anyType)))
        let callbackRef = arena.appendExpr(.symbolRef(callback))
        let lambdaRef = arena.appendExpr(.symbolRef(lambda))
        let thunkRef = arena.appendExpr(.symbolRef(thunk))
        let decoyRef = arena.appendExpr(.symbolRef(decoy))
        let globalRef = arena.appendExpr(.symbolRef(global))
        let first = arena.appendTemporary()
        let second = arena.appendTemporary()
        let lambdaAlias = arena.appendTemporary()
        let thunkAlias = arena.appendTemporary()
        let zero = arena.appendExpr(.intLiteral(0))
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 6), name: interner.intern("caller"), params: [],
            returnType: types.anyType, body: [
                // The first actual callback root precedes its alias edges.
                // The cycle may not prevent visiting the concrete symbol.
                .call(callee: interner.intern(future), arguments: [first, zero, zero],
                      result: nil, canThrow: true),
                .copy(from: second, to: first),
                .copy(from: first, to: second),
                .nullAssert(operand: callbackRef, result: second),
                .copy(from: lambdaRef, to: lambdaAlias),
                .call(callee: interner.intern("kk_array_set"), arguments: [zero, zero, lambdaAlias],
                      result: nil, canThrow: false),
                .copy(from: thunkRef, to: thunkAlias),
                .copy(from: thunkAlias, to: globalRef),
                .storeGlobal(value: thunkAlias, symbol: global),
                .returnValue(lambdaAlias),
            ], isSuspend: false, isInline: false
        )))
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 7), name: interner.intern("decoyCaller"), params: [],
            returnType: types.anyType, body: [
                .copy(from: decoyRef, to: globalRef),
                .storeGlobal(value: decoyRef, symbol: global),
                .returnValue(decoyRef),
            ], isSuspend: false, isInline: false
        )))
        let expected: Set<SymbolID> = hasRestrictedCallbacks ? [callback, lambda, thunk] : [callback]
        #expect(NativeEmitter.collectRuntimeCallbackRawABISymbols(
            module: KIRModule(files: [], arena: arena), interner: interner
        ) == expected)
    }

    @Test(arguments: [false, true], [false, true])
    func libraryCallbackFactRequiresResolvedNamesAndNonlazySymbols(lazy: Bool, unresolved: Bool) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        if lazy { symbols.setLazyImportedMetadataLoader { _ in } }
        let arena = KIRArena()
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: unresolved ? InternedString(rawValue: Int32.max) : interner.intern("callback"),
            params: [], returnType: TypeSystem().unitType, body: [.returnUnit],
            isSuspend: false, isInline: false
        )))
        var called = false
        var fact: Set<SymbolID>?
        let module = KIRModule(files: [], arena: arena)
        let selected = NativeEmitter.collectRuntimeCallbackRawABISymbols(
            module: module, interner: interner, symbols: symbols,
            reportLibraryRawSymbols: { called = true; fact = $0 }
        )
        #expect(called)
        #expect(selected.isEmpty)
        #expect((fact != nil) == (!lazy && !unresolved))
    }

    @Test
    func onlyFirstAdjacentCallbackPairQualifiesAfterNameBasedThrownRemoval() {
        func shape(_ names: [String]) -> NativeEmitter.RuntimeCallbackExpansionShape? {
            NativeEmitter.RuntimeCallbackExpansionShape(abi: RuntimeABIFunctionSpec(
                name: "test", parameters: names.map {
                    RuntimeABIParameter(name: $0, type: .intptr)
                }, returnType: .intptr, section: "test", isThrowing: false
            ))
        }

        let standard = shape(["receiver", "fnPtr", "outThrown", "closureRaw"])
        #expect(standard?.callbackIndex == 1)
        #expect(standard?.valueParameterCount == 3)

        let named = shape(["firstFnPtr", "firstClosureRaw", "secondFnPtr", "secondClosureRaw"])
        #expect(named?.callbackIndex == 0)
        #expect(named?.valueParameterCount == 4)
        #expect(shape(["firstFnPtr", "wrong", "secondFnPtr", "secondClosureRaw"]) == nil)
        #expect(shape(["fnPtr", "wrongClosureRaw"]) == nil)
        #expect(shape(["receiver", "fnPtr"]) == nil)
        #expect(shape(["outThrown", "closureRaw"]) == nil)
        #expect(shape([]) == nil)
    }
}
