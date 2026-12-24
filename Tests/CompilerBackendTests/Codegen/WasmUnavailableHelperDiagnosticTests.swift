@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct WasmUnavailableHelperDiagnosticTests {
    @Test
    func consoleWithoutWASIReportsTheUnavailableHelper() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let entry = SymbolID(rawValue: 1)
        let value = arena.appendExpr(.unit)
        let call = KIRInstruction.call(
            callee: interner.intern("__kk_println_raw"), arguments: [value], result: nil, canThrow: false
        )
        // An explicit no-op helper has a real body and is not unavailable.
        let noop = KIRInstruction.call(
            callee: interner.intern("__kk_wasm_noop"), arguments: [], result: nil, canThrow: false
        )
        let function = KIRFunction(
            symbol: entry, name: interner.intern("main"), params: [], returnType: TypeID(rawValue: 0),
            body: [.constValue(result: value, value: .stringLiteral(interner.intern("hello"))), call, call, noop, .returnUnit],
            isSuspend: false, isInline: false
        )
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let diagnostics = DiagnosticEngine()
            let result = try WasmEmitter().emitModule(module: module, interner: interner, symbols: nil, types: nil,
                                                      entrySymbol: entry, target: target, diagnostics: diagnostics)
            #expect(!diagnostics.hasError)
            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-WASM-0001" }
            if target.isWASI {
                #expect(warnings.isEmpty)
                #expect(result.stubbedCallees.isEmpty)
            } else {
                #expect(warnings.count == 1)
                #expect(warnings.first?.severity == .warning)
                #expect(warnings.first?.message.contains("were stubbed to return 0") == true)
                #expect(result.stubbedCallees == ["__kk_println_raw"])
            }
        }
    }
}
