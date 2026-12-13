@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func memberThunkSelectsHelperAndChecksArity() {
        let symbols = SymbolTable()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner, symbols: symbols, types: nil, isWASI: true
        )
        let cases: [(path: [String], arity: Int, helper: String)] = [
            (["Any", "hashCode"], 1, "__kk_wasm_identity_hash"),
            (["collections", "AbstractMutableSet", "equals"], 2, "__kk_wasm_elem_eq"),
            (["collections", "ArrayList", "subList"], 3, "kk_list_subList"),
            (["collections", "MutableIterable", "iterator"], 1, "kk_iterable_iterator"),
            (["collections", "HashMap", "get"], 2, "__kk_map_get"),
            (["collections", "HashMap", "contains\u{212A}ey"], 2, "__kk_map_contains_key"),
            (["collections", "MutableMap", "put"], 3, "__kk_mutable_map_put"),
            (["collections", "Map", "Entry", "component1"], 1, "__kk_pair_first"),
            (["collections", "MutableMap", "MutableEntry", "setValue"], 2, "__kk_mutable_map_entry_setValue"),
        ]
        let valueType = TypeID(rawValue: 0)
        for (path, arity, helper) in cases {
            let symbol = defineThunkSymbol(["kotlin"] + path, in: symbols)
            #expect(context.memberThunkInfo(for: symbol)?.helper == helper)
            symbols.setFunctionSignature(
                FunctionSignature(
                    parameterTypes: Array(repeating: valueType, count: arity - 1),
                    returnType: valueType
                ),
                for: symbol
            )
            let thunk = context.memberThunkInfo(for: symbol)
            #expect(thunk?.helper == helper)
            #expect(thunk?.arity == arity)
            symbols.setFunctionSignature(
                FunctionSignature(
                    parameterTypes: Array(repeating: valueType, count: arity),
                    returnType: valueType
                ),
                for: symbol
            )
            #expect(context.memberThunkInfo(for: symbol) == nil)
        }
        for path in [
            ["custom", "List", "get"],
            ["kotlin", "List"],
            ["kotlin", "collections", "Map", "iterator"],
            ["kotlin", "collections", "NotMap", "Entry", "key"],
            ["kotlin", "collections", "MutableMap", "Entry", "key"],
            ["kotlin", "collections", "Map", "MutableEntry", "setValue"],
            ["kotlin", "collections", "List", "containsKey"],
            ["kotlin", "collections", "List", "get\0"],
        ] {
            let symbol = defineThunkSymbol(path, in: symbols)
            #expect(context.memberThunkInfo(for: symbol) == nil)
        }
        #expect(context.memberThunkInfo(for: .invalid) == nil)
    }

    @Test
    func memberThunkResolvesRegisteredAndSyntheticAccessors() {
        let symbols = SymbolTable()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner, symbols: symbols, types: nil, isWASI: true
        )
        let key = defineThunkSymbol(["kotlin", "collections", "Map", "Entry", "key"], kind: .property, in: symbols)
        let value = defineThunkSymbol(
            ["kotlin", "collections", "MutableMap", "MutableEntry", "value"], kind: .property, in: symbols
        )
        let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: key)
        let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: value)
        #expect(context.memberThunkInfo(for: getter)?.helper == "__kk_pair_first")
        #expect(context.memberThunkInfo(for: setter)?.helper == "__kk_pair_second")

        symbols.setAccessorOwnerProperty(value, for: getter)
        #expect(context.memberThunkInfo(for: getter)?.helper == "__kk_pair_second")
    }

    @Test
    func memberThunkEmitsCallableVtableSlotUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let symbols = SymbolTable()
        let main = defineThunkSymbol(["main"], in: symbols)
        let equals = defineThunkSymbol(["kotlin", "Any", "equals"], in: symbols)
        let valueType = TypeID(rawValue: 0)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [valueType], returnType: valueType), for: equals)

        let words = arena.appendExpr(.unit)
        let typeID = arena.appendExpr(.unit)
        let object = arena.appendExpr(.unit)
        let slot = arena.appendExpr(.unit)
        let reference = arena.appendExpr(.unit)
        let result = arena.appendExpr(.unit)
        let rendered = arena.appendExpr(.unit)

        let body: [KIRInstruction] = [
            .constValue(result: words, value: .intLiteral(3)),
            .constValue(result: typeID, value: .intLiteral(100)),
            .call(callee: interner.intern("kk_object_new"), arguments: [words, typeID], result: object, canThrow: false),
            .constValue(result: slot, value: .intLiteral(0)),
            .constValue(result: reference, value: .symbolRef(equals)),
            .call(
                callee: interner.intern("kk_object_register_vtable_method"),
                arguments: [object, slot, reference], result: nil, canThrow: false
            ),
            .virtualCall(
                symbol: nil, callee: interner.intern("equals"), receiver: object,
                arguments: [object], result: result, canThrow: false, thrownResult: nil, dispatch: .vtable(slot: 0)
            ),
            .call(callee: interner.intern("kk_any_to_string"), arguments: [result], result: rendered, canThrow: false),
            println(interner.intern("__kk_println_raw"), rendered),
            .returnUnit,
        ]
        let function = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [function])], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: symbols, types: nil,
            entrySymbol: main, target: .wasmWASI, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        let run = try #require(try runUnderNode(emission.bytes))
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "1\n")
    }

    private func defineThunkSymbol(
        _ path: [String], kind: SymbolKind = .function, in symbols: SymbolTable
    ) -> SymbolID {
        let fqName = path.map(interner.intern)
        return symbols.define(kind: kind, name: fqName.last!, fqName: fqName, declSite: nil, visibility: .public)
    }
}
