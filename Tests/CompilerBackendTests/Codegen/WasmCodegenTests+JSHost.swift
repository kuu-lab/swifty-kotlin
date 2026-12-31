@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    private func emitHostModule(
        _ wrappers: [(String, String, Int)], clocks: Set<WasmJSClock> = [], randomSeed: Bool = false,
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
            entrySymbol: nil, target: target, diagnostics: diagnostics, jsClocks: clocks, jsRandomSeed: randomSeed
        )
    }

    private func checkJSHost(_ bytes: [UInt8], body: String) throws {
        guard nodePath() != nil else { return }
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let host = root.appendingPathComponent("Scripts/wasm_js_clocks.mjs")
        let random = root.appendingPathComponent("Scripts/wasm_js_random.mjs")
        let script = """
        import fs from "node:fs";
        import assert from "node:assert/strict";
        import { setTimeout } from "node:timers/promises";
        import * as clocks from "\(host.absoluteString)";
        import { random_seed } from "\(random.absoluteString)";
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
        let disabled = try emitHostModule([("read", name, 0)], clocks: [], diagnostics: diagnostics)
        #expect(disabled.unresolvedCallees == [
            WasmStubRecord(callee: name, argumentCount: 0, target: .wasmJS, reason: .targetUnavailable),
        ])
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-WASM-0001" })
        let invalid = try emitHostModule([("read", name, 1)], clocks: [.monotonic])
        #expect(invalid.unresolvedCallees == [
            WasmStubRecord(callee: name, argumentCount: 1, target: .wasmJS, reason: .invalidArity),
        ])
        let unused = try emitHostModule([("size", "kk_array_size", 1)], clocks: [.monotonic])
        #expect(unused.unresolvedCallees.isEmpty)
        for result in [disabled, invalid, unused] {
            #expect(!String(decoding: result.bytes, as: UTF8.self).contains("monotonic_nanos"))
        }
        let wasi = try emitHostModule([("read", name, 0)], clocks: [.monotonic], target: .wasmWASI)
        #expect(wasi.unresolvedCallees.isEmpty)
        #expect(String(decoding: wasi.bytes, as: UTF8.self).contains("clock_time_get"))
        #expect(!String(decoding: wasi.bytes, as: UTF8.self).contains("monotonic_nanos"))
    }

    @Test
    func jsMonotonicClockUsesOneUnsignedHostReadingPerCall() throws {
        let module = try emitHostModule([
            ("mark", "__kk_time_source_monotonic_mark_now", 1),
            ("read", "__kk_time_mark_now_reading_nanos", 0),
        ], clocks: [.monotonic])
        #expect(module.unresolvedCallees.isEmpty)
        try checkJSHost(module.bytes, body: """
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
            let single = try emitHostModule([enabled], clocks: both)
            #expect(single.unresolvedCallees.isEmpty)
            let partial = try emitHostModule([enabled, disabled], clocks: [clock])
            #expect(partial.unresolvedCallees == [
                WasmStubRecord(callee: disabled.1, argumentCount: 0, target: .wasmJS, reason: .targetUnavailable),
            ])
            for result in [single, partial] {
                let bytes = String(decoding: result.bytes, as: UTF8.self)
                #expect(bytes.contains("monotonic_nanos") == (clock == .monotonic))
                #expect(bytes.contains("realtime_nanos") == (clock == .realtime))
            }
        }
        let instant = try emitHostModule([("now", "kk_clock_system_now", 0)], clocks: [.monotonic])
        #expect(instant.unresolvedCallees == [
            WasmStubRecord(callee: "kk_clock_system_now", argumentCount: 0, target: .wasmJS, reason: .targetUnavailable),
        ])
        #expect(!String(decoding: instant.bytes, as: UTF8.self).contains("realtime_instant"))
        let invalid = try emitHostModule([("now", "kk_clock_system_now", 1)], clocks: [.realtime])
        #expect(invalid.unresolvedCallees == [
            WasmStubRecord(callee: "kk_clock_system_now", argumentCount: 1, target: .wasmJS, reason: .invalidArity),
        ])
        #expect(!String(decoding: invalid.bytes, as: UTF8.self).contains("realtime_instant"))
    }

    @Test
    func jsSystemClocksPreserveUnitsAndUnsignedBounds() throws {
        let module = try emitHostModule([
            ("millis", "__kk_system_getTimeMillis", 0),
            ("currentMillis", "__kk_system_currentTimeMillis", 0),
            ("nanos", "__kk_system_getTimeNanos", 0),
            ("nanoTime", "__kk_system_nanoTime", 0),
            ("micros", "__kk_system_getTimeMicros", 0),
            ("read", "__kk_time_mark_now_reading_nanos", 0),
        ], clocks: [.monotonic, .realtime])
        #expect(module.unresolvedCallees.isEmpty)
        try checkJSHost(module.bytes, body: """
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

    @Test
    func jsRealtimeInstantNormalizesOneSignedHostReading() throws {
        let module = try emitHostModule([
            ("now", "kk_clock_system_now", 0),
            ("seconds", "kk_instant_epoch_seconds", 1),
            ("nanos", "kk_instant_nano_of_second", 1),
            ("isType", "kk_op_is", 2),
            ("size", "kk_array_size", 1),
        ], clocks: [.realtime])
        #expect(module.unresolvedCallees.isEmpty)
        let instant = WasmRuntimeHelpers.stableNominalTypeID("kotlin.time.Instant")
        try checkJSHost(module.bytes, body: """
        assert.deepEqual(WebAssembly.Module.imports(module), [
          {module: "kswiftk", name: "realtime_instant", kind: "function"},
        ]);
        assert.throws(() => load({realtime_nanos: clocks.realtime_nanos}), WebAssembly.LinkError);
        function read(e) {
          const h = e.now();
          assert.equal(e.isType(h, (\(instant)n << 9n) | 6n), 1n);
          assert.equal(e.size(h), 4n);
          return [e.seconds(h), e.nanos(h)];
        }
        const live = load(clocks);
        const before = BigInt(Date.now()) - 60000n;
        const [sec, nano] = read(live);
        const millis = sec * 1000n + nano / 1000000n;
        assert(millis >= before && millis <= BigInt(Date.now()) + 60000n);
        assert(nano >= 0n && nano < 1000000000n && nano % 1000000n === 0n);
        const rows = [
          [0n, 0n, 0n, 0n],
          [0n, -1n, -1n, 999999999n],
          [-2n, 123456789n, -2n, 123456789n],
          [1n, -1000000001n, -1n, 999999999n],
          [7n, 2000000001n, 9n, 1n],
          [-(1n << 63n), -1n, -31557014167219200n, 0n],
          [(1n << 63n) - 1n, 1000000000n, 31556889864403199n, 999999999n],
        ];
        let calls = 0;
        const failure = new Error("instant unavailable");
        const fake = load({realtime_instant() {
          const row = rows[calls++];
          if (!row) throw failure;
          return row.slice(0, 2);
        }});
        for (const row of rows) assert.deepEqual(read(fake), row.slice(2));
        assert.throws(() => fake.now(), error => error === failure);
        assert.equal(calls, rows.length + 1);
        const at = ms => load({realtime_instant: () => clocks.realtime_instant({Date: {now: () => ms}})});
        assert.deepEqual(read(at(-1001)), [-2n, 999000000n]);
        assert.deepEqual(read(at(1234)), [1n, 234000000n]);
        for (const bad of [1.5, NaN, 2 ** 53]) assert.throws(() => at(bad).now(), RangeError);
        assert.throws(() => load({realtime_instant: () => [0n]}).now(), TypeError);
        """)
    }

    @Test
    func jsRandomSeedRequiresItsOwnFlagAndAValidCall() throws {
        let name = "__kk_random_seed_entropy"
        let diagnostics = DiagnosticEngine()
        let disabled = try emitHostModule(
            [("seed", name, 0)], clocks: [.monotonic, .realtime], diagnostics: diagnostics
        )
        #expect(disabled.unresolvedCallees == [
            WasmStubRecord(callee: name, argumentCount: 0, target: .wasmJS, reason: .targetUnavailable),
        ])
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-WASM-0001" })
        let invalid = try emitHostModule([("seed", name, 1)], randomSeed: true)
        #expect(invalid.unresolvedCallees == [
            WasmStubRecord(callee: name, argumentCount: 1, target: .wasmJS, reason: .invalidArity),
        ])
        let unused = try emitHostModule([("size", "kk_array_size", 1)], randomSeed: true)
        #expect(unused.unresolvedCallees.isEmpty)
        for result in [disabled, invalid, unused] {
            try checkJSHost(result.bytes, body: "assert.deepEqual(WebAssembly.Module.imports(module), []);")
        }
        let wasi = try emitHostModule([("seed", name, 0)], randomSeed: true, target: .wasmWASI)
        #expect(wasi.unresolvedCallees.isEmpty)
        #expect(String(decoding: wasi.bytes, as: UTF8.self).contains("random_get"))
        #expect(!String(decoding: wasi.bytes, as: UTF8.self).contains("kswiftk"))
    }

    @Test
    func jsRandomSeedUsesAllWebCryptoBytesAndPropagatesErrors() throws {
        let module = try emitHostModule([("seed", "__kk_random_seed_entropy", 0)], randomSeed: true)
        #expect(module.unresolvedCallees.isEmpty)
        try checkJSHost(module.bytes, body: """
        const {webcrypto} = await import("node:crypto");
        assert.deepEqual(WebAssembly.Module.imports(module), [
          {module: "kswiftk", name: "random_seed", kind: "function"},
        ]);
        assert.throws(() => load({}), WebAssembly.LinkError);
        let buffer, expected, calls = 0;
        const from = getRandomValues => load({random_seed: () => random_seed({crypto: {getRandomValues}})});
        const real = from(bytes => {
          calls++;
          buffer = webcrypto.getRandomValues(bytes);
          assert.equal(buffer.length, 8);
          expected = new DataView(buffer.buffer).getBigInt64(0, true);
          return buffer;
        });
        for (let i = 0; i < 2; i++) {
          assert.equal(real.seed(), expected);
          assert.deepEqual(buffer, new Uint8Array(8));
        }
        assert.equal(calls, 2);
        const values = [0n, 0x0123456789abcdefn, 0x8000000000000000n, 0xffffffffffffffffn];
        const failure = new Error("entropy unavailable");
        let index = 0;
        const fake = from(bytes => {
          buffer = bytes;
          bytes.fill(255);
          const value = values[index++];
          if (value === undefined) throw failure;
          new DataView(bytes.buffer).setBigUint64(0, value, true);
          return bytes;
        });
        for (const value of values) assert.equal(fake.seed(), BigInt.asIntN(64, value));
        assert.throws(() => fake.seed(), error => error === failure);
        assert.deepEqual(buffer, new Uint8Array(8));
        assert.equal(index, values.length + 1);
        assert.throws(() => from(undefined).seed(), /unavailable/);
        assert.throws(() => from(() => null).seed(), /Invalid/);
        assert.throws(() => load({random_seed: () => 0}).seed(), TypeError);
        """)
    }
}
