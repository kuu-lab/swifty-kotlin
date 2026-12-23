@testable import CompilerBackend
import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func boxedMapsRegisterAccessAtDeclaredConcreteSlotsUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let symbols = SymbolTable()
        let arena = KIRArena()
        let main = SymbolID(rawValue: 100)
        let getSlot = 17
        let putSlot = 31
        var body: [KIRInstruction] = []
        func define(_ names: [String], kind: SymbolKind) -> SymbolID {
            let path = names.map(interner.intern)
            return symbols.define(kind: kind, name: path[path.count - 1], fqName: path,
                                  declSite: nil, visibility: .public, flags: [.importedLibrary])
        }
        func constant(_ value: KIRExprKind) -> KIRExprID {
            let id = arena.appendExpr(value)
            body.append(.constValue(result: id, value: value))
            return id
        }

        for (className, factory) in [
            ("HashMap", "__kk_hash_map_of"), ("LinkedHashMap", "__kk_linked_hash_map_of"),
        ] {
            let path = ["kotlin", "collections", className]
            let nominal = define(path, kind: .class)
            let get = define(path + ["get"], kind: .function)
            let put = define(path + ["put"], kind: .function)
            symbols.setNominalLayout(.init(
                objectHeaderWords: 2, instanceFieldCount: 0, instanceSizeWords: 2,
                vtableSlots: [get: getSlot, put: putSlot], itableSlots: [:], superClass: nil
            ), for: nominal)

            let zero = constant(.intLiteral(0))
            let empty = arena.appendExpr(.unit)
            body.append(.call(symbol: nil, callee: interner.intern("kk_array_new"), arguments: [zero],
                              result: empty, canThrow: false, thrownResult: nil))
            let map = arena.appendExpr(.unit)
            body.append(.call(symbol: nil, callee: interner.intern(factory), arguments: [empty, empty, zero],
                              result: map, canThrow: false, thrownResult: nil))
            let key = constant(.stringLiteral(interner.intern("key")))
            let value = constant(.stringLiteral(interner.intern(className)))
            body.append(.virtualCall(symbol: put, callee: interner.intern("put"), receiver: map,
                                    arguments: [key, value], result: nil, canThrow: true, thrownResult: nil,
                                    dispatch: .vtable(slot: putSlot)))
            let read = arena.appendExpr(.unit)
            body.append(.virtualCall(symbol: get, callee: interner.intern("get"), receiver: map,
                                    arguments: [key], result: read, canThrow: true, thrownResult: nil,
                                    dispatch: .vtable(slot: getSlot)))
            body.append(println(interner.intern("__kk_println_raw"), read))
        }
        body.append(.returnUnit)
        let decl = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let diagnostics = DiagnosticEngine()
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: symbols, types: nil,
            entrySymbol: main, target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        let result = try runUnderNode(wasm.bytes)
        let output = try #require(result)
        #expect(output.status == 0, "\(output.stderr)")
        #expect(output.stdout == "HashMap\nLinkedHashMap\n")
    }
}
