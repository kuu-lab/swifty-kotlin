@testable import CompilerBackend
import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func resolvesFunctionValueAdapterWithoutRetainedSymbolUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let adapter = SymbolID(rawValue: -60000001)
        let parameter = SymbolID(rawValue: -60000002)
        let name = "kk_function_value_adapter_11_-60000001"
        let inputKind = KIRExprKind.stringLiteral(interner.intern("adapter executed"))
        let input = arena.appendExpr(inputKind)
        let value = arena.appendExpr(.symbolRef(parameter))
        let result = arena.appendExpr(.unit)
        let mainDecl = arena.appendDecl(.function(makeFunction(
            symbol: main, name: "main", params: [], body: [
                .constValue(result: input, value: inputKind),
                .call(symbol: nil, callee: interner.intern(name), arguments: [input],
                      result: result, canThrow: false, thrownResult: nil),
                println(interner.intern("__kk_println_raw"), result),
                .returnUnit,
            ]
        )))
        let adapterDecl = arena.appendDecl(.function(makeFunction(
            symbol: adapter, name: name,
            params: [KIRParameter(symbol: parameter, type: TypeID(rawValue: 0))],
            body: [.constValue(result: value, value: .symbolRef(parameter)), .returnValue(value)]
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [mainDecl, adapterDecl])], arena: arena)
        let wasm = try emit(module, entry: main)
        #expect(!String(decoding: wasm, as: UTF8.self).contains("$stub_" + name))
        let run = try runUnderNode(wasm)
        let output = try #require(run)
        #expect(output.status == 0, "\(output.stderr)")
        #expect(output.stdout == "adapter executed\n")
    }
}
