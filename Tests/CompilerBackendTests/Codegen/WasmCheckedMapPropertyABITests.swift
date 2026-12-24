@testable import CompilerBackend
@testable import CompilerCore
import RuntimeABI
import Testing

@Suite
struct WasmCheckedMapPropertyABITests {
    @Test(arguments: ["__kk_map_size_checked", "__kk_map_entries_checked", "__kk_set_iterator_checked"])
    func declaredCheckedPropertyProducesRealHelperWithNormalReceiverABI(name: String) throws {
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(spec.isThrowing)
        #expect(spec.parameters.filter { !$0.isThrownResult }.count == 1)

        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let receiverSymbol = SymbolID(rawValue: 2)
        let receiver = arena.appendExpr(.symbolRef(receiverSymbol), type: types.anyType)
        let result = arena.appendTemporary(type: types.intType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("readMapProperty"),
            params: [KIRParameter(symbol: receiverSymbol, type: types.anyType)],
            returnType: types.intType,
            body: [
                .constValue(result: receiver, value: .symbolRef(receiverSymbol)),
                .call(callee: interner.intern(spec.name), arguments: [receiver], result: result, canThrow: true),
                .returnValue(result),
            ],
            isSuspend: false,
            isInline: false
        )
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let diagnostics = DiagnosticEngine()
        let emission = try WasmEmitter().emitModule(
            module: module,
            interner: interner,
            symbols: nil,
            types: types,
            entrySymbol: nil,
            target: .wasmWASI,
            diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        // This is a backend ABI invariant: a selected valid checked getter
        // cannot be emitted as a zero-return unresolved runtime stub.
        #expect(emission.stubbedCallees.isEmpty)
    }
}
