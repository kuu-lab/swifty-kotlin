@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func emptyNeedleReplaceStreamsCanonicalUTF16BoundariesWithoutMutatingInput() throws {
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
            symbols: nil, types: nil, isWASI: false, target: .wasmJS
        )
        context.dataEndGlobal = context.module.addGlobal(initialValue: 8192, name: "dataEnd")
        context.heapGlobal = context.module.addGlobal(name: "heap")
        context.module.addExport(name: "heap", kind: .global, index: context.heapGlobal)
        context.module.exportMemoryName = "memory"
        context.module.memoryMinPages = 1
        for (name, helper, arity) in [
            ("replace", "__kk_wasm_string_replace", 4),
            ("replaceChar", "__kk_wasm_string_replace_char", 4),
            ("equals", "__kk_string_equals_flat", 2),
            ("length", "kk_string_length", 1),
        ] {
            let index = context.emittedHelperIndex(for: helper, argumentCount: arity)
            context.module.addExport(name: name, kind: .function, index: index)
        }
        #expect(context.unresolvedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let tag = WasmModuleContext.WasmLayout.stringTypeID
        let run = try runUnderNode(context.module.encode(), script: #"""
        import fs from "node:fs";
        import assert from "node:assert/strict";
        const module = new WebAssembly.Module(fs.readFileSync(process.argv[2]));
        const fresh = () => new WebAssembly.Instance(module).exports;
        const view = e => new DataView(e.memory.buffer);
        const snapshot = e => Buffer.from(new Uint8Array(e.memory.buffer, 0, 8192));
        function flat(e, p, text) {
          const bytes = [];
          for (const char of text) {
            const cp = char.codePointAt(0);
            if (cp >= 0xd800 && cp <= 0xdfff) {
              bytes.push(0xed, 0x80 | (cp >> 6 & 63), 0x80 | (cp & 63));
            } else {
              bytes.push(...Buffer.from(char));
            }
          }
          const v = view(e);
          v.setBigInt64(p - 16, \#(tag)n, true);
          v.setBigInt64(p, BigInt(p + 32), true);
          v.setBigInt64(p + 8, BigInt(bytes.length), true);
          v.setBigInt64(p + 16, BigInt(bytes.length), true);
          new Uint8Array(e.memory.buffer, p + 32, bytes.length).set(bytes);
          return BigInt(p);
        }
        const high = "\ud83d", low = "\ude00";
        const sources = ["", "ABC", "\0", "é", "あ", "😀", high, low, high + "A" + low, "β😀é"];
        const insertions = ["", "*", "\0", "é", "😀", high, low, low + high, low + "X" + high];
        for (const source of sources) for (const insertion of insertions) for (const mode of [0n, 1n]) {
          const e = fresh();
          const input = flat(e, 128, source), empty = flat(e, 1024, ""), value = flat(e, 2048, insertion);
          const text = source.length ? insertion + source.split("").join(insertion) + insertion : insertion;
          const expected = flat(e, 4096, text);
          const before = snapshot(e);
          const result = e.replace(input, empty, value, mode);
          assert.equal(e.equals(result, expected), 1n);
          assert.deepEqual(snapshot(e), before);
          if (text.length) {
            const size = view(e).getBigUint64(Number(expected) + 16, true);
            assert.equal(e.heap.value, 8192n + 48n + ((size + 7n) & -8n));
            assert.equal(view(e).getBigUint64(Number(result) + 8, true), BigInt(text.length));
          }
          assert.equal(e.length(result), BigInt(text.length));
        }
        const e = fresh();
        const text = flat(e, 128, "aéA"), needle = flat(e, 1024, "A"), value = flat(e, 2048, "Z");
        for (const mode of [0n, 1n]) {
          const expected = flat(e, 4096, mode ? "ZéZ" : "aéZ");
          assert.equal(e.equals(e.replace(text, needle, value, mode), expected), 1n);
          assert.equal(e.equals(e.replaceChar(text, 65n, 90n, mode), expected), 1n);
        }
        const empty = flat(e, 1024, "");
        const heap = e.heap.value, address = view(e).getBigUint64(Number(text), true);
        view(e).setBigUint64(Number(text), address + (1n << 32n), true);
        assert.throws(() => e.replace(text, empty, value, 0n), WebAssembly.RuntimeError);
        assert.equal(e.heap.value, heap);
        view(e).setBigUint64(Number(text), address, true);
        e.heap.value = (1n << 32n) - 16n;
        const before = snapshot(e);
        assert.throws(() => e.replace(text, empty, value, 0n), WebAssembly.RuntimeError);
        assert.equal(e.heap.value, (1n << 32n) - 16n);
        assert.deepEqual(snapshot(e), before);
        console.log("ok");
        """#)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "ok\n")
    }
}
