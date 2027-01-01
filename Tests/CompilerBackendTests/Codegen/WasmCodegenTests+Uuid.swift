@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test(arguments: [TargetTriple.wasmJS, .wasmWASI])
    func uuidFactoriesPreserveBitsAndUnsignedOrdering(target: TargetTriple) throws {
        let arena = KIRArena()
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations([
            ("fromLongs", "__kk_uuid_fromLongs", 2),
            ("lexicalOrder", "__kk_uuid_lexicalOrder", 0),
            ("read", "kk_array_get", 2),
            ("size", "kk_array_size", 1),
            ("typeID", "kk_object_type_id", 1),
            ("same", "__kk_wasm_identity_eq", 2),
            ("equal", "kk_structural_eq", 2),
            ("hash", "kk_any_hashCode", 1),
            ("lookup", "__kk_wasm_itable_lookup", 3),
            ("compare", "__kk_wasm_compare_values", 2),
            ("invoke", "__kk_wasm_invoke_comparator", 3),
            ("newObject", "kk_object_new", 2),
            ("isType", "kk_op_is", 2),
        ], arena: arena, type: TypeSystem().anyType, interner: interner,
           declarations: &declarations, buildWrapper: makeFunction)
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        let result = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: target, diagnostics: nil
        )
        #expect(result.unresolvedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let script = """
        import fs from "node:fs";
        import { WASI } from "node:wasi";
        const binary = fs.readFileSync(process.argv[2]);
        if (WebAssembly.Module.imports(new WebAssembly.Module(binary)).some(
            i => i.name === "clock_time_get" || i.name === "random_get"))
            throw Error("deterministic UUID creation requires a clock or random host");
        const wasi = \(target.isWASI) ? new WASI({version:"preview1", args:[], env:{}}) : null;
        const {instance} = await WebAssembly.instantiate(binary, wasi ? {wasi_snapshot_preview1:wasi.wasiImport} : {});
        if (wasi) wasi.initialize(instance);
        const e = instance.exports;
        const uuid = \(WasmRuntimeHelpers.stableNominalTypeID("kotlin.uuid.Uuid"))n;
        const comparable = \(WasmRuntimeHelpers.stableNominalTypeID("kotlin.Comparable"))n;
        const comparator = \(WasmRuntimeHelpers.stableNominalTypeID("kotlin.Comparator"))n;
        const nil = e.fromLongs(0n, 0n), order = e.lexicalOrder();
        if (!nil || !order || !e.lookup(order, comparator, 0n))
            throw Error("missing NIL or callable comparator");
        const handlesAsBits = e.fromLongs(nil, order);
        if (e.read(handlesAsBits, 2n) !== nil || e.read(handlesAsBits, 3n) !== order ||
            e.hash(handlesAsBits) !== BigInt.asIntN(32, nil ^ order))
            throw Error("UUID bit fields were treated as object references");
        const stock = [
            [0n, 0n, 0n, 0n, 0n, 0n, true, true],
            [0n, -1n, 0n, 1n, 0n, 1n, false, false],
            [0n, 0n, 0n, -1n, 0n, -1n, false, true],
            [1n, 0n, 0n, -1n, 1n, 1n, false, false],
            [-1n, 0n, 1n, 0n, 0n, 1n, false, false],
            [-9223372036854775808n, 9223372036854775807n, 9223372036854775807n, -9223372036854775808n, 0n, 1n, false, false],
            [9223372036854775807n, -9223372036854775808n, 9223372036854775807n, 9223372036854775807n, 0n, 1n, false, false],
            [81985529216486895n, -81985529216486896n, 81985529216486895n, -81985529216486896n, 0n, 0n, true, false],
            [81985529216486895n, 81985529216486896n, 81985529216486895n, -81985529216486896n, 31n, -1n, false, false],
            [-9223372036854775808n, 0n, -9223372036854775808n, 0n, -2147483648n, 0n, true, false],
            [-1n, -1n, -1n, -1n, 0n, 0n, true, false],
        ];
        for (const [high, low, rhsHigh, rhsLow, hash, comparison, equal, same] of stock) {
            const a = e.fromLongs(high, low), b = e.fromLongs(rhsHigh, rhsLow);
            const copy = e.fromLongs(high, low);
            if (!a || e.typeID(a) !== uuid || e.size(a) !== 4n ||
                e.read(a, 2n) !== high || e.read(a, 3n) !== low)
                throw Error("wrong nominal UUID or fields");
            if (!e.lookup(a, comparable, 0n) || !e.isType(a, (comparable << 9n) | 6n))
                throw Error("UUID is not Comparable");
            if (e.equal(a, b) !== BigInt(equal) || !e.equal(a, copy) ||
                e.same(a, copy) !== BigInt(same) || e.hash(a) !== hash || e.hash(copy) !== hash)
                throw Error("wrong UUID equality, identity or hash");
            if (e.invoke(order, a, b) !== comparison || e.compare(a, b) !== comparison ||
                e.invoke(order, b, a) !== -comparison)
                throw Error("wrong unsigned order");
        }
        for (const bad of [e.newObject(4n, 999n), e.newObject(3n, uuid)]) {
            let trapped = false;
            try { e.invoke(order, nil, bad) } catch (err) { trapped = err instanceof WebAssembly.RuntimeError }
            if (!trapped) throw Error("invalid UUID operand did not trap");
        }
        console.log("ok");
        """
        let run = try runUnderNode(result.bytes, script: script)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "ok\n")
    }

    @Test
    func uuidHelpersRejectInvalidArity() {
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let context = WasmModuleContext(
                kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target
            )
            let invalid = [("__kk_uuid_fromLongs", 1), ("__kk_uuid_fromLongs", 3), ("__kk_uuid_lexicalOrder", 1)]
            for (name, arity) in invalid {
                _ = context.emittedHelperIndex(for: name, argumentCount: arity)
            }
            #expect(context.unresolvedCallees == invalid.map {
                WasmStubRecord(callee: $0.0, argumentCount: $0.1, target: target, reason: .invalidArity)
            })
        }
    }
}
