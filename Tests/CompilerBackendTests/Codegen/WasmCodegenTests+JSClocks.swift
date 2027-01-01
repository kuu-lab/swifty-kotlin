@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    private func emitClockModule(
        _ wrappers: [(String, String, Int)], clocks: Set<WasmJSClock>,
        target: TargetTriple = .wasmJS, diagnostics: DiagnosticEngine? = nil
    ) throws -> WasmEmissionResult {
        let arena = KIRArena()
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations(
            wrappers, arena: arena, type: TypeSystem().anyType, interner: interner,
            declarations: &declarations, buildWrapper: makeFunction
        )
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        return try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: target, diagnostics: diagnostics, jsClocks: clocks
        )
    }

    private func checkJSClocks(_ bytes: [UInt8], body: String) throws {
        guard nodePath() != nil else { return }
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let host = root.appendingPathComponent("Scripts/wasm_js_clocks.mjs")
        let script = """
        import fs from "node:fs";
        import assert from "node:assert/strict";
        import { setTimeout } from "node:timers/promises";
        import * as clocks from "\(host.absoluteString)";
        const module = new WebAssembly.Module(fs.readFileSync(process.argv[2]));
        const load = kswiftk => new WebAssembly.Instance(module, {kswiftk}).exports;
        \(body)
        console.log("ok");
        """
        let run = try runUnderNode(bytes, script: script)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "ok\n")
    }

    @Test
    func jsMonotonicClockRequiresExplicitOptInAndAValidCall() throws {
        let name = "__kk_time_mark_now_reading_nanos"
        let diagnostics = DiagnosticEngine()
        let disabled = try emitClockModule([("read", name, 0)], clocks: [], diagnostics: diagnostics)
        #expect(disabled.unresolvedCallees == [
            WasmStubRecord(callee: name, argumentCount: 0, target: .wasmJS, reason: .targetUnavailable),
        ])
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-WASM-0001" })
        let invalid = try emitClockModule([("read", name, 1)], clocks: [.monotonic])
        #expect(invalid.unresolvedCallees == [
            WasmStubRecord(callee: name, argumentCount: 1, target: .wasmJS, reason: .invalidArity),
        ])
        let unused = try emitClockModule([("size", "kk_array_size", 1)], clocks: [.monotonic])
        #expect(unused.unresolvedCallees.isEmpty)
        for result in [disabled, invalid, unused] {
            #expect(!String(decoding: result.bytes, as: UTF8.self).contains("monotonic_nanos"))
        }
        let wasi = try emitClockModule([("read", name, 0)], clocks: [.monotonic], target: .wasmWASI)
        #expect(wasi.unresolvedCallees.isEmpty)
        #expect(String(decoding: wasi.bytes, as: UTF8.self).contains("clock_time_get"))
        #expect(!String(decoding: wasi.bytes, as: UTF8.self).contains("monotonic_nanos"))
    }

    @Test
    func jsMonotonicClockUsesOneUnsignedHostReadingPerCall() throws {
        let module = try emitClockModule([
            ("mark", "__kk_time_source_monotonic_mark_now", 1),
            ("read", "__kk_time_mark_now_reading_nanos", 0),
        ], clocks: [.monotonic])
        #expect(module.unresolvedCallees.isEmpty)
        try checkJSClocks(module.bytes, body: """
        assert.deepEqual(WebAssembly.Module.imports(module), [
          {module: "kswiftk", name: "monotonic_nanos", kind: "function"},
        ]);
        assert.throws(() => load({}), WebAssembly.LinkError);
        const real = load(clocks);
        const start = real.mark(0n);
        await setTimeout(10);
        assert(real.read() > start);
        const max = (1n << 63n) - 1n;
        const values = [0n, 123n, max, max + 1n, (1n << 64n) - 1n];
        const failure = new Error("clock failed");
        let calls = 0;
        const fake = load({monotonic_nanos() {
          if (++calls > values.length) throw failure;
          return values[calls - 1];
        }});
        assert.equal(fake.mark(7n), 0n);
        assert.equal(fake.read(), 123n);
        assert.equal(fake.mark(7n), max);
        assert.equal(fake.read(), max);
        assert.equal(fake.read(), max);
        assert.throws(() => fake.mark(7n), error => error === failure);
        assert.equal(calls, 6);
        assert.equal(clocks.monotonic_nanos({performance: {now: () => 123.125}}), 123125000n);
        assert.throws(() => clocks.monotonic_nanos({Date}), /unavailable/);
        assert.throws(() => clocks.monotonic_nanos({performance: {now: () => NaN}}), RangeError);
        for (const bad of [-1n, 1n << 64n, 1]) {
          assert.throws(() => clocks.monotonic_nanos({process: {hrtime: {bigint: () => bad}}}), RangeError);
        }
        """)
    }
}
