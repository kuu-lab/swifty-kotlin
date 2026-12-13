@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func selectsUniqueWasmExportsForKotlinMain() throws {
        guard nodePath() != nil else { return }
        try withTemporaryFile(contents: "fun main() {}") { input in
            let output = URL(fileURLWithPath: input).deletingPathExtension().appendingPathExtension("wasm")
            defer { try? FileManager.default.removeItem(at: output) }
            let options = CompilerOptions(
                moduleName: "WasmExportTest", inputs: [input], outputPath: output.path,
                emit: .executable, target: .wasmJS, includeStdlib: false
            )
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

            let script = """
            import assert from "node:assert/strict";
            import fs from "node:fs";
            const module = new WebAssembly.Module(fs.readFileSync(process.argv[2]));
            const mains = WebAssembly.Module.exports(module).filter(({ name }) => name === "main");
            assert.deepEqual(mains, [{ name: "main", kind: "function" }]);
            assert.equal(new WebAssembly.Instance(module).exports.main(), undefined);
            """
            let bytes = try Data(contentsOf: output)
            let result = try runUnderNode(Array(bytes), script: script)
            let run = try #require(result)
            #expect(run.status == 0, "\(run.stderr)")
        }
    }

    @Test(arguments: [false, true], [false, true])
    func selectsUniqueWasmExports(isWASI: Bool, hasEntry: Bool) throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let marker = SymbolID(rawValue: 100)
        let entry = SymbolID(rawValue: 1)
        let type = TypeID(rawValue: 0)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: marker, type: type)))]

        let rawExports = ["main", "-start", "_start", "memory", "a.b", "a-b", "", "e\u{0301}", "é", "x💡١$"]
        for (offset, name) in rawExports.enumerated() {
            let symbol = SymbolID(rawValue: Int32(offset + 1))
            let value = arena.appendExpr(.unit)
            var body: [KIRInstruction] = [.constValue(result: value, value: .intLiteral(Int64(offset + 20)))]
            if symbol == entry {
                body.append(.storeGlobal(value: value, symbol: marker))
            }
            body.append(.returnValue(value))
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: symbol, name: name, params: [], body: body
            ))))
        }
        let current = arena.appendExpr(.unit)
        declarations.append(arena.appendDecl(.function(makeFunction(
            symbol: SymbolID(rawValue: 50), name: "readMarker", params: [],
            body: [.loadGlobal(result: current, symbol: marker), .returnValue(current)]
        ))))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        let bytes = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: hasEntry ? entry : nil, target: isWASI ? .wasmWASI : .wasmJS, diagnostics: nil
        ).bytes

        let script = """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        import { WASI } from "node:wasi";
        const isWASI = \(isWASI), hasEntry = \(hasEntry);
        const bytes = fs.readFileSync(process.argv[2]);
        assert.equal(WebAssembly.validate(bytes), true);
        const module = new WebAssembly.Module(bytes);
        const exports = WebAssembly.Module.exports(module);
        const entry = isWASI ? "_start" : "main";
        const names = ["main", "_start", "a_b", "e\\u0301", "x_١$", "readMarker"];
        if (hasEntry) names.push(...names.splice(names.indexOf(entry), 1));
        names.push("memory");
        assert.deepEqual(exports.map(item => item.name), names);
        assert.equal(exports.at(-1).kind, "memory");

        const wasi = isWASI ? new WASI({ version: "preview1", returnOnExit: true }) : null;
        const instance = new WebAssembly.Instance(module, wasi ? { wasi_snapshot_preview1: wasi.wasiImport } : {});
        const api = instance.exports;
        assert.ok(api.memory instanceof WebAssembly.Memory);
        assert.equal(api.readMarker(), 0n);
        if (hasEntry) {
            assert.equal(api[entry].length, 0);
            assert.equal(isWASI ? (wasi.start(instance) ?? 0) : api[entry](), isWASI ? 0 : undefined);
            assert.equal(api.readMarker(), 20n);
        }
        if (!hasEntry || isWASI) assert.equal(api.main(), 20n);
        if (!hasEntry || !isWASI) assert.equal(api._start(), 21n);
        assert.equal(api.a_b(), 24n);
        assert.equal(api["e\\u0301"](), 27n);
        assert.equal(api["x_١$"](), 29n);
        """
        let result = try runUnderNode(bytes, script: script)
        let run = try #require(result)
        #expect(run.status == 0, "\(run.stderr)")
    }
}
