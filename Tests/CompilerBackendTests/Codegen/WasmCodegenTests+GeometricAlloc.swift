@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func allocatorTrapsWithoutPublishingHeapOnInvalidSizeOrFailedGrowth() throws {
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
            symbols: nil, types: nil, isWASI: false, target: .wasmJS
        )
        context.heapGlobal = context.module.addGlobal(initialValue: 0, name: "heap")
        context.dataEndGlobal = context.module.addGlobal(initialValue: 32, name: "dataEnd")
        let index = context.module.addFunction(type: .i64Signature(1), name: "alloc")
        var code = WasmCode()
        WasmRuntimeHelpers.emitAllocBody(&code, ctx: context)
        context.module.setBody(WasmRuntimeHelpers.finish(code: &code, extraLocals: 5), forFunctionIndex: index)
        context.module.addExport(name: "alloc", kind: .function, index: index)
        context.module.addExport(name: "heap", kind: .global, index: context.heapGlobal)
        context.module.exportMemoryName = "memory"
        context.module.memoryMinPages = 1
        context.module.addDataSegment(offset: 0, bytes: [17, 34, 51, 68])

        // Limit just this test module to two pages so geometric growth fails
        // deterministically, exact fallback can succeed once, then fail.
        // No multi-GiB backing memory is allocated.
        let script = """
        import fs from "node:fs";
        const bytes = fs.readFileSync(process.argv[2]);
        function limitedMemory(bytes) {
          let at = 8;
          while (at < bytes.length) {
            const start = at, id = bytes[at++];
            let length = 0, shift = 0, octet;
            do {
              octet = bytes[at++];
              length += (octet & 127) * 2 ** shift;
              shift += 7;
            } while (octet & 128);
            const end = at + length;
            if (id === 5) {
              // section 5, payload length 4, one memory, min/max flags, 1/2 pages
              return Uint8Array.from([...bytes.subarray(0, start), 5, 4, 1, 1, 1, 2, ...bytes.subarray(end)]);
            }
            at = end;
          }
          throw new Error("missing memory section");
        }
        const module = new WebAssembly.Module(limitedMemory(bytes));
        function fresh() { return new WebAssembly.Instance(module).exports; }
        function check(ok, message) { if (!ok) throw new Error(message); }
        function sentinel(e) { return new Uint8Array(e.memory.buffer, 0, 4).join(","); }
        function trapsUnchanged(e, size) {
          const heap = e.heap.value, memorySize = e.memory.buffer.byteLength;
          let trapped = false;
          try { e.alloc(size); } catch (error) {
            if (!(error instanceof WebAssembly.RuntimeError)) throw error;
            trapped = true;
          }
          check(trapped, "allocation did not trap");
          check(e.heap.value === heap, "heap changed after failure");
          check(e.memory.buffer.byteLength === memorySize, "memory grew after failure");
          check(sentinel(e) === "17,34,51,68", "static data changed");
        }
        const invalid = fresh();
        for (const size of [-1n, -0x8000000000000000n, 0x7fffffffffffffffn, 0x100000000n]) {
          trapsUnchanged(invalid, size);
        }
        check(invalid.heap.value === 0n, "failed first allocation initialized heap");
        trapsUnchanged(fresh(), 131072n);
        trapsUnchanged(fresh(), 0x100000000n - 16n);

        const normal = fresh();
        check(normal.alloc(0n) === 48n && normal.heap.value === 48n, "zero allocation");
        check(normal.alloc(8n) === 64n && normal.heap.value === 72n, "aligned allocation");
        check(normal.alloc(9n) === 88n && normal.heap.value === 104n, "unaligned allocation");

        const growth = fresh();
        check(growth.alloc(65536n) === 48n && growth.heap.value === 65584n, "exact fallback");
        check(growth.memory.buffer.byteLength === 2 * 65536, "fallback page count");
        trapsUnchanged(growth, 65536n);

        // Set the exported test-only cursor near the wasm32 boundary without
        // reserving 4 GiB, then verify crossing and wrapped cursors trap.
        const boundary = fresh();
        boundary.heap.value = 0x100000000n - 24n;
        trapsUnchanged(boundary, 9n);
        boundary.heap.value = 0x100000000n - 16n;
        trapsUnchanged(boundary, 0n);
        boundary.heap.value = -8n;
        trapsUnchanged(boundary, 0n);
        console.log("ok");
        """
        if let run = try runUnderNode(context.module.encode(), script: script) {
            #expect(run.status == 0, "\(run.stderr)")
            #expect(run.stdout == "ok\n")
        }
    }

    @Test
    func repeatedAllocationsCompleteUnderNodeWithoutPageByPageGrow() throws {
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)

        let counter = arena.appendExpr(.unit)
        let zero = arena.appendExpr(.unit)
        let one = arena.appendExpr(.unit)
        let limit = arena.appendExpr(.unit)
        let cond = arena.appendExpr(.unit)
        let wordCount = arena.appendExpr(.unit)
        let typeID = arena.appendExpr(.unit)
        let obj = arena.appendExpr(.unit)
        let nextCounter = arena.appendExpr(.unit)
        let okStr = arena.appendExpr(.unit)

        let loopLabel: Int32 = 100
        let exitLabel: Int32 = 101

        let body: [KIRInstruction] = [
            .constValue(result: zero, value: .intLiteral(0)),
            .constValue(result: one, value: .intLiteral(1)),
            .constValue(result: limit, value: .intLiteral(2000)),
            .constValue(result: wordCount, value: .intLiteral(256)),
            .constValue(result: typeID, value: .intLiteral(1)),
            .copy(from: zero, to: counter),
            .label(loopLabel),
            .call(
                callee: interner.intern("kk_op_lt"),
                arguments: [counter, limit],
                result: cond,
                canThrow: false
            ),
            .jumpIfEqual(lhs: cond, rhs: zero, target: exitLabel),
            .call(
                callee: interner.intern("kk_object_new"),
                arguments: [wordCount, typeID],
                result: obj,
                canThrow: false
            ),
            .call(
                callee: interner.intern("kk_op_add"),
                arguments: [counter, one],
                result: nextCounter,
                canThrow: false
            ),
            .copy(from: nextCounter, to: counter),
            .jump(loopLabel),
            .label(exitLabel),
            .constValue(result: okStr, value: .stringLiteral(interner.intern("ok"))),
            .call(
                callee: interner.intern("__kk_println_raw"),
                arguments: [okStr],
                result: nil,
                canThrow: false
            ),
            .returnUnit,
        ]

        let function = KIRFunction(
            symbol: mainSymbol,
            name: interner.intern("main"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: body,
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])],
            arena: arena
        )

        let bytes = try emit(module, entry: mainSymbol)
        if let run = try runUnderNode(bytes) {
            #expect(run.status == 0)
            #expect(run.stdout == "ok\n")
        }
    }
}
