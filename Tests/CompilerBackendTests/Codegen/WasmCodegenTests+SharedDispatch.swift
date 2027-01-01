import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test
    func sharedDispatchTablesReuseIdenticalRegistrationsAndIsolateUpdates() throws {
        let arena = KIRArena()
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations(
            [
                ("newObject", "kk_object_new", 2),
                ("register", "__kk_object_register_vtable_method", 3),
                ("registerIface", "kk_object_register_itable_iface", 3),
                ("registerMethod", "kk_object_register_itable_method", 4),
                ("lookup", "__kk_wasm_itable_lookup", 3),
            ],
            arena: arena, type: TypeSystem().anyType, interner: interner,
            declarations: &declarations, buildWrapper: makeFunction
        )
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const e = instance.exports;
        const load = address => new DataView(e.memory.buffer).getBigInt64(Number(address), true);
        const vtable = obj => load(obj + 8n);
        const direct = (obj, slot) => load(vtable(obj) + 8n * slot);
        const allocate = () => e.newObject(3n, 42n);
        function register(obj, method = 7n) {
            e.register(obj, 0n, method);
            e.register(obj, 527n, 9n);
            e.registerIface(obj, 100n, 0n);
            e.registerMethod(obj, 0n, 1n, 10n);
            return obj;
        }
        const a = register(allocate()), b = register(allocate());
        assert.equal(vtable(a), vtable(b));
        assert.equal(load(a), load(b));
        const start = allocate(), next = allocate();
        for (let i = 0; i < 2048; i++) {
            register(allocate());
            register(a);
        }
        assert.equal(allocate() - next, 2049n * (next - start));
        const variant = register(allocate(), 135n);
        assert.equal(direct(variant, 0n), 135n);
        assert.equal(direct(b, 0n), 7n);
        assert.equal(vtable(register(allocate())), vtable(b));
        e.register(a, 0n, 11n);
        assert.equal(direct(a, 0n), 11n);
        assert.equal(direct(a, 527n), 9n);
        assert.equal(e.lookup(a, 100n, 1n), 10n);
        assert.equal(direct(b, 0n), 7n);
        e.registerMethod(a, 0n, 1n, 12n);
        e.registerIface(a, 228n, 15n);
        e.registerMethod(a, 15n, 31n, 13n);
        assert.equal(e.lookup(a, 100n, 1n), 12n);
        assert.equal(e.lookup(a, 228n, 31n), 13n);
        assert.equal(direct(a, 0n), 11n);
        assert.equal(e.lookup(b, 100n, 1n), 10n);
        assert.equal(e.lookup(b, 228n, 31n), 0n);
        for (const absent of [0n, -(1n << 63n)]) register(absent);
        assert.throws(() => e.register(b, 528n, 1n), WebAssembly.RuntimeError);
        assert.throws(() => e.registerMethod(b, 16n, 0n, 1n), WebAssembly.RuntimeError);
        assert.equal(direct(b, 0n), 7n);
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
    }
}
