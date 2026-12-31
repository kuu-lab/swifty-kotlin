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

    @Test
    func jsSystemClockImportsAreIndependentAndDemandDriven() throws {
        let wall = ("millis", "__kk_system_currentTimeMillis", 0)
        let elapsed = ("nanos", "__kk_system_nanoTime", 0)
        let both: Set<WasmJSClock> = [.monotonic, .realtime]
        for (enabled, disabled, clock) in [(wall, elapsed, WasmJSClock.realtime), (elapsed, wall, .monotonic)] {
            let single = try emitClockModule([enabled], clocks: both)
            #expect(single.unresolvedCallees.isEmpty)
            let partial = try emitClockModule([enabled, disabled], clocks: [clock])
            #expect(partial.unresolvedCallees == [
                WasmStubRecord(callee: disabled.1, argumentCount: 0, target: .wasmJS, reason: .targetUnavailable),
            ])
            for result in [single, partial] {
                let bytes = String(decoding: result.bytes, as: UTF8.self)
                #expect(bytes.contains("monotonic_nanos") == (clock == .monotonic))
                #expect(bytes.contains("realtime_nanos") == (clock == .realtime))
            }
        }
        let instant = try emitClockModule([("now", "kk_clock_system_now", 0)], clocks: both)
        #expect(instant.unresolvedCallees == [
            WasmStubRecord(callee: "kk_clock_system_now", argumentCount: 0, target: .wasmJS, reason: .targetUnavailable),
        ])
        #expect(!String(decoding: instant.bytes, as: UTF8.self).contains("realtime_nanos"))
    }

    @Test
    func jsSystemClocksPreserveUnitsAndUnsignedBounds() throws {
        let module = try emitClockModule([
            ("millis", "__kk_system_getTimeMillis", 0),
            ("currentMillis", "__kk_system_currentTimeMillis", 0),
            ("nanos", "__kk_system_getTimeNanos", 0),
            ("nanoTime", "__kk_system_nanoTime", 0),
            ("micros", "__kk_system_getTimeMicros", 0),
            ("read", "__kk_time_mark_now_reading_nanos", 0),
        ], clocks: [.monotonic, .realtime])
        #expect(module.unresolvedCallees.isEmpty)
        try checkJSClocks(module.bytes, body: """
        assert.deepEqual(WebAssembly.Module.imports(module), [
          {module: "kswiftk", name: "monotonic_nanos", kind: "function"},
          {module: "kswiftk", name: "realtime_nanos", kind: "function"},
        ]);
        assert.throws(() => load({monotonic_nanos: clocks.monotonic_nanos}), WebAssembly.LinkError);
        const live = load(clocks);
        const before = BigInt(Date.now()) - 60000n;
        const start = live.nanoTime();
        await setTimeout(10);
        assert(live.nanos() > start);
        assert(live.micros() >= start / 1000n);
        const now = live.currentMillis();
        assert(now >= before && now <= BigInt(Date.now()) + 60000n);
        const max = (1n << 63n) - 1n;
        const unsignedMax = (1n << 64n) - 1n;
        const wall = [1234567890123n, unsignedMax, 0n];
        const elapsed = [4567890n, unsignedMax, 9876543n, unsignedMax, 123n];
        const failure = new Error("realtime failed");
        let wallCalls = 0, elapsedCalls = 0;
        const fake = load({
          realtime_nanos() {
            if (++wallCalls > wall.length) throw failure;
            return wall[wallCalls - 1];
          },
          monotonic_nanos() { return elapsed[elapsedCalls++]; },
        });
        assert.equal(fake.millis(), 1234567n);
        assert.equal(fake.currentMillis(), 18446744073709n);
        assert.equal(fake.millis(), 0n);
        assert.equal(fake.nanos(), 4567890n);
        assert.equal(fake.nanoTime(), max);
        assert.equal(fake.micros(), 9876n);
        assert.equal(fake.micros(), max / 1000n);
        assert.equal(fake.read(), 123n);
        assert.throws(() => fake.currentMillis(), error => error === failure);
        assert.deepEqual([wallCalls, elapsedCalls], [4, 5]);
        assert.equal(clocks.realtime_nanos({Date: {now: () => 18446744073709}}), 18446744073709000000n);
        assert.throws(() => clocks.realtime_nanos({performance}), /unavailable/);
        for (const bad of [-1, 1.5, NaN, 18446744073710]) {
          assert.throws(() => clocks.realtime_nanos({Date: {now: () => bad}}), RangeError);
        }
        """)
    }
}
