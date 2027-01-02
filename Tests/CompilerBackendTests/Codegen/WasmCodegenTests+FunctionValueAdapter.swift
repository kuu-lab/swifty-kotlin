@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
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

    @Test
    func sourceCapturedSAMClosureUsesSelectedModuleWrapper() throws {
        let source = """
        fun interface Ordering {
            fun compare(a: Int, b: Int): Int
        }
        fun by(selector: (Int) -> Int): Ordering =
            Ordering { a, b -> selector(a) - selector(b) }
        fun make(scale: Int): Ordering = by { value -> value * scale }
        fun main(): Int {
            val order = make(3)
            return order.compare(9, 2) - order.compare(2, 9) + order.compare(5, 5)
        }
        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent("wasm-owned-closure-\(UUID().uuidString)").path
            let wasmPath = output + ".wasm"
            defer { try? FileManager.default.removeItem(atPath: wasmPath) }
            let options = CompilerOptions(
                moduleName: "WasmOwnedClosure", inputs: [input], outputPath: output,
                emit: .executable, target: .wasmWASI, includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToLowering(context)
            try #require(!context.diagnostics.hasError)
            let module = try #require(context.kir)
            let sema = try #require(context.sema)
            let functions = module.arena.declarations.compactMap { $0.function }
            let selected = functions.flatMap { function in
                function.body.compactMap { instruction -> (SymbolID, InternedString, Int)? in
                    guard case let .call(symbol?, callee, arguments, _, _, _, _, _) = instruction,
                          context.interner.resolve(callee).hasPrefix("kk_closure_invoke_") else { return nil }
                    return (symbol, callee, arguments.count)
                }
            }
            try #require(!selected.isEmpty, "Source lowering must actually exercise a closure wrapper")
            for (symbol, callee, arity) in selected {
                let body = try #require(module.arena.function(for: symbol))
                #expect(body.name == callee && body.params.count == arity)
                #expect(!body.isInlineOnly)
                let name = context.interner.resolve(callee)
                let resolver = WasmModuleContext(
                    kir: module, interner: context.interner, symbols: sema.symbols,
                    types: sema.types, isWASI: true
                )
                // Exact maps for the actually lowered declaration, then
                // independently remove/mismatch each required identity.
                let index = try #require(functions.firstIndex { $0.symbol == body.symbol })
                let key = "\(name)/\(arity)"
                resolver.functionIndexBySymbol[symbol] = index
                resolver.functionIndexByNameArity[key] = index
                func isSelected(_ name: String, _ symbol: SymbolID?, _ arity: Int) -> Bool {
                    if case let .direct(actual) = resolver.resolveCallee(
                        name: name, symbol: symbol, argumentCount: arity
                    ) { return actual == index }
                    return false
                }
                #expect(isSelected(name, symbol, arity))
                #expect(!isSelected(name, nil, arity))
                #expect(!isSelected(name, SymbolID.invalid, arity))
                #expect(!isSelected(name, symbol, arity + 1))
                #expect(!isSelected(name + "_other", symbol, arity))
                resolver.functionIndexByNameArity.removeValue(forKey: key)
                #expect(!isSelected(name, symbol, arity))
            }
            try CodegenPhase().run(context)
            try #require(!context.diagnostics.hasError)
            let wasm = try Data(contentsOf: URL(fileURLWithPath: wasmPath))
            for (_, callee, _) in selected {
                #expect(!String(decoding: wasm, as: UTF8.self).contains(
                    "$stub_" + context.interner.resolve(callee)
                ))
            }
            let script = """
            import { WASI } from "node:wasi";
            import fs from "node:fs";
            const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
            const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
              { wasi_snapshot_preview1: wasi.wasiImport });
            console.log(instance.exports.main().toString());
            """
            if let run = try runUnderNode(Array(wasm), script: script) {
                #expect(run.status == 0, Comment(rawValue: run.stderr))
                #expect(run.stdout == "42\n")
            }
        }
    }
}
