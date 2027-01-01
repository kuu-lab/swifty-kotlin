@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import RuntimeABI
import Testing

extension WasmCodegenTests {
    @Test
    func erasedValueClassesRecoverPrimitiveAndStringPayloadsUnderNodeWASI() throws {
        let source = """
        value class Signed(val bits: Long)
        value class Unsigned(val bits: ULong)
        value class Text(val value: String)

        fun boxSigned(value: Signed): Any = value
        fun boxUnsigned(value: Unsigned): Any = value
        fun erase(value: Any?): Any? = value

        fun main(): Int {
            val minimum = -9223372036854775807L - 1L
            val high = 9223372036854775808uL
            val signed = boxSigned(Signed(minimum))
            val unsigned = boxUnsigned(Unsigned(high))
            val original = "payload"
            val text = erase(Text(original))
            var flags = 0
            if ((signed as Signed).bits == minimum) flags += 1
            if (signed == erase(Signed(minimum))) flags += 2
            if ((unsigned as Unsigned).bits == high) flags += 4
            if (unsigned == erase(Unsigned(high))) flags += 8
            if (signed != unsigned) flags += 16
            if (text is Text) flags += 32
            if ((text as Text).value == original) flags += 64
            if (text != erase(original)) flags += 128
            return flags
        }
        """
        try withTemporaryFile(contents: source) { input in
            let context = makeCompilationContext(
                inputs: [input], moduleName: "WasmErasedValues", emit: .executable, target: .wasmWASI
            )
            try runToLowering(context)
            try #require(!context.diagnostics.hasError)
            let module = try #require(context.kir)
            let sema = try #require(context.sema)
            let emission = try WasmEmitter().emitModule(
                module: module, interner: context.interner, symbols: sema.symbols, types: sema.types,
                entrySymbol: nil, target: .wasmWASI, diagnostics: context.diagnostics
            )
            try #require(!context.diagnostics.hasError)
            guard nodePath() != nil else { return }
            let run = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            import { WASI } from 'node:wasi';
            const wasi = new WASI({ version: 'preview1', args: [], env: {}, returnOnExit: true });
            const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
              { wasi_snapshot_preview1: wasi.wasiImport });
            console.log(instance.exports.main().toString());
            """)
            let output = try #require(run)
            #expect(output.status == 0, Comment(rawValue: output.stderr))
            #expect(output.stdout == "255\n")
        }
    }

    @Test
    func arrayAndObjectWordCountsAreCheckedBeforeMultiplication() throws {
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
            symbols: nil, types: nil, isWASI: false, target: .wasmJS
        )
        context.heapGlobal = context.module.addGlobal(initialValue: 0, name: "heap")
        context.edgeHeadGlobal = context.module.addGlobal(initialValue: 0, name: "typeEdges")
        context.typeEdgeEpochGlobal = context.module.addGlobal(initialValue: 0, name: "typeEdgeEpoch")
        context.dataEndGlobal = context.module.addGlobal(initialValue: 32, name: "dataEnd")
        context.thrownGlobal = context.module.addGlobal(initialValue: 0, name: "thrown")
        for (helper, name, arity) in [
            ("kk_array_new", "array", 1), ("kk_array_new_checked", "checkedArray", 1),
            ("kk_object_new", "object", 2), ("kk_array_of_nulls", "nullableArray", 1),
        ] {
            let index = context.emittedHelperIndex(for: helper, argumentCount: arity)
            context.module.addExport(name: name, kind: .function, index: index)
        }
        #expect(context.unresolvedCallees.isEmpty)
        let heap = try #require(LeanWasmStaticDataLayout.finish(cursor: context.dataCursor))
        context.module.setGlobalInitialValue(index: context.dataEndGlobal, value: heap.base)
        context.module.addExport(name: "dataEnd", kind: .global, index: context.dataEndGlobal)
        context.module.addExport(name: "heap", kind: .global, index: context.heapGlobal)
        context.module.addExport(name: "thrown", kind: .global, index: context.thrownGlobal)
        context.module.exportMemoryName = "memory"
        context.module.memoryMinPages = 1
        context.module.addDataSegment(offset: 0, bytes: [17, 34, 51, 68])

        let script = """
        import fs from "node:fs";
        const bytes = fs.readFileSync(process.argv[2]);
        // Cap the test memory to one page; an unguarded regression cannot
        // reserve multi-GiB memory while checking the word-count boundary.
        function cappedMemory(bytes) {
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
            if (id === 5) return Uint8Array.from([...bytes.subarray(0, start), 5, 4, 1, 1, 1, 1, ...bytes.subarray(end)]);
            at = end;
          }
          throw new Error("missing memory section");
        }
        const module = new WebAssembly.Module(cappedMemory(bytes));
        function fresh() { return new WebAssembly.Instance(module).exports; }
        function check(ok, message) { if (!ok) throw new Error(message); }
        function read(e, ptr, offset) { return new DataView(e.memory.buffer).getBigInt64(Number(ptr) + offset, true); }
        function snapshot(e) { return new Uint8Array(e.memory.buffer).join(","); }
        const bad = [-1n, -0x8000000000000000n, ((1n << 32n) - 16n) / 8n + 1n, 1n << 61n];
        for (const name of ["array", "checkedArray", "object", "nullableArray"]) {
          for (const count of bad) {
            const e = fresh(), before = snapshot(e);
            if ((name === "checkedArray" || name === "nullableArray") && count < 0n) {
              check(e[name](count, 123n) === 0n && e.thrown.value > 1n, "negative size was not thrown");
              continue;
            }
            if (name === "nullableArray") {
              check(e[name](count) === 0n && e.thrown.value === 1n, "managed failure changed");
            } else {
              let trapped = false;
              try { e[name](count, 123n); } catch (error) {
                if (!(error instanceof WebAssembly.RuntimeError)) throw error;
                trapped = true;
              }
              check(trapped, name + " returned a pointer for an invalid count");
            }
            check(e.heap.value === 0n, "invalid count advanced heap");
            check(snapshot(e) === before, "invalid count changed memory/header");
          }
          for (const count of [0n, 1n, 3n]) {
            const e = fresh(), ptr = e[name](count, 123n);
            const body = e.dataEnd.value + 16n;
            check(ptr === body && e.heap.value === body + count * 8n, "valid allocation changed");
            check(read(e, ptr, -8) === count, "header count changed");
            check(read(e, ptr, -16) === (name === "object" ? 123n : -9001n), "header type changed");
            check(e.thrown.value === 0n, "valid allocation reported failure");
            if (name === "nullableArray" && count !== 0n) {
              check(read(e, ptr, 0) === -0x8000000000000000n, "nullable fill changed");
            }
          }
        }
        console.log("ok");
        """
        if let run = try runUnderNode(context.module.encode(), script: script) {
            #expect(run.status == 0, "\(run.stderr)")
            #expect(run.stdout == "ok\n")
        }
    }

    @Test
    func arrayIsEmptyHelperProducesI64Result() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let size = arena.appendExpr(.unit)
        let array = arena.appendExpr(.unit)
        let empty = arena.appendExpr(.unit)
        let body: [KIRInstruction] = [
            .constValue(result: size, value: .intLiteral(0)),
            .call(callee: interner.intern("kk_array_new"), arguments: [size], result: array, canThrow: false),
            .call(callee: interner.intern("kk_array_is_empty"), arguments: [array], result: empty, canThrow: false),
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
        let run = try runUnderNode(bytes)
        #expect(run?.status == 0)
    }

}

extension WasmCodegenTests {
    @Test
    func staticCarrierInlineEmissionUsesTheDeclaredWasmHelpers() throws {
        let helpers = [
            "__kk_box_long_nonnull_static": "__kk_wasm_box_long_sentinel",
            "__kk_box_ulong_nonnull_static": "__kk_wasm_box_ulong_sentinel",
            "__kk_box_double_static": "__kk_wasm_box_double_nullable",
            "__kk_box_double_nonnull_static": "__kk_wasm_box_double",
            "__kk_box_float_static": "__kk_wasm_box_float",
            "__kk_unbox_long_static": "__kk_wasm_unbox_long",
            "__kk_unbox_ulong_static": "__kk_wasm_unbox_ulong",
            "__kk_unbox_double_static": "__kk_wasm_unbox_double",
            "__kk_unbox_double_nonnull_static": "__kk_wasm_unbox_double",
            "__kk_unbox_float_static": "__kk_wasm_unbox_float",
        ]
        for spec in RuntimeABISpec.staticPrimitiveBoxingFunctions {
            let plan = try #require(WasmRuntimeHelpers.boxUnboxClassificationIfCandidate(for: spec.name))
            #expect(plan.family == (spec.name.hasPrefix("__kk_box_") ? .box : .unbox))
            #expect(plan.helper == helpers[spec.name])
            #expect(WasmRuntimeHelpers.isInlineCallee(spec.name))
        }
        #expect(!WasmRuntimeHelpers.isInlineCallee("__kk_box_unknown_static"))
        #expect(!WasmRuntimeHelpers.isInlineCallee("__kk_unbox_int"))
        #expect(WasmRuntimeHelpers.isInlineCallee("kk_unbox_int"))
    }

    @Test
    func boxUnboxInlineEmissionPreservesKnownAndUnknownHelperShapes() {
        var knownBox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_box_double", code: &knownBox.code,
            ctx: knownBox.emission.ctx, emission: knownBox.emission
        )
        #expect(knownBox.code.bytes == [WasmOpcode.call, 0])

        var unknownBox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_box_unknown", code: &unknownBox.code,
            ctx: unknownBox.emission.ctx, emission: unknownBox.emission
        )
        #expect(unknownBox.code.bytes.isEmpty)

        var knownUnbox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_unbox_float", code: &knownUnbox.code,
            ctx: knownUnbox.emission.ctx, emission: knownUnbox.emission
        )
        #expect(knownUnbox.code.bytes == [WasmOpcode.call, 0])

        var unknownUnbox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_unbox_unknown", code: &unknownUnbox.code,
            ctx: unknownUnbox.emission.ctx, emission: unknownUnbox.emission
        )
        #expect(unknownUnbox.code.bytes.isEmpty)

        // Heap membership is an unsigned range check followed by alignment.
        // Pin the stack-producing ABI sequence for both argument and scratch locals.
        for valueLocal in [0, 3] {
            var actual = WasmCode()
            let ctx = knownBox.emission.ctx
            WasmRuntimeHelpers.emitIsHeapObject(&actual, ctx: ctx, valueLocal: valueLocal)
            var expected = WasmCode()
            expected.localGet(valueLocal)
            expected.globalGet(ctx.dataEndGlobal)
            expected.op(WasmOpcode.i64GeU)
            expected.localGet(valueLocal)
            expected.globalGet(ctx.heapGlobal)
            expected.op(WasmOpcode.i64LtU)
            expected.op(WasmOpcode.i32And)
            expected.localGet(valueLocal)
            expected.i64Const(7)
            expected.op(WasmOpcode.i64And)
            expected.op(WasmOpcode.i64Eqz)
            expected.op(WasmOpcode.i32And)
            #expect(actual.bytes == expected.bytes)
        }
    }

    private func makeBoxUnboxEmission() -> (emission: WasmFunctionEmission, code: WasmCode) {
        let interner = StringInterner()
        let arena = KIRArena()
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("boxUnboxProbe"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: [],
            isSuspend: false,
            isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])],
            arena: arena
        )
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        context.thrownGlobal = context.module.addGlobal(initialValue: 0, name: "thrown")
        context.heapGlobal = context.module.addGlobal(initialValue: 0, name: "heap")
        context.dataEndGlobal = context.module.addGlobal(initialValue: 0, name: "dataEnd")
        return (WasmFunctionEmission(ctx: context, function: function), WasmCode())
    }
}

extension WasmCodegenTests {
    @Test
    func runsNullablePrimitiveEqualityHelpersUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { e(.intLiteral(value)) }
        func call(_ name: String, _ arguments: [KIRExprID]) -> KIRExprID {
            let result = e()
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: arguments, result: result,
                              canThrow: false, thrownResult: nil))
            return result
        }
        func printInt(_ value: KIRExprID) {
            let text = call("kk_any_to_string", [value, int(1)])
            body.append(println(interner.intern("__kk_println_raw"), text))
        }
        func compare(_ name: String, _ lhs: KIRExprID, _ rhs: KIRExprID, _ flag: Int64) {
            printInt(call(name, [lhs, rhs, int(flag)]))
        }

        let null = int(Int64.min)
        let five = int(5)
        compare("kk_nullable_primitive_eq", null, null, 1)
        compare("kk_nullable_primitive_ne", null, null, 1)
        compare("kk_nullable_primitive_eq", null, five, 1)
        compare("kk_nullable_primitive_ne", null, five, 1)
        compare("kk_nullable_primitive_eq", five, five, 0)
        compare("kk_nullable_primitive_eq", five, null, 0)

        let negativeZeroDouble = call("kk_box_double_nonnull", [e(.doubleLiteral(-0.0))])
        let positiveZeroDoubleBits = int(0)
        let doubleNaNBits = int(Int64(bitPattern: Double.nan.bitPattern))
        let boxedDoubleNaN = call("kk_box_double_nonnull", [doubleNaNBits])
        compare("kk_nullable_primitive_eq", negativeZeroDouble, positiveZeroDoubleBits, 2)
        compare("kk_nullable_primitive_ne", negativeZeroDouble, positiveZeroDoubleBits, 2)
        compare("kk_nullable_primitive_eq", boxedDoubleNaN, doubleNaNBits, 2)
        compare("kk_nullable_primitive_ne", boxedDoubleNaN, doubleNaNBits, 2)
        compare("kk_nullable_primitive_eq", null, positiveZeroDoubleBits, 2)
        let positiveZeroDouble = call("kk_box_double_nonnull", [positiveZeroDoubleBits])
        compare("kk_nullable_primitive_eq", negativeZeroDouble, positiveZeroDouble, 4)
        compare("kk_nullable_primitive_eq", boxedDoubleNaN, boxedDoubleNaN, 4)
        compare("kk_nullable_primitive_eq", null, null, 4)

        let negativeZeroFloat = call("kk_box_float", [int(Int64(Int32.min))])
        let positiveZeroFloatBits = int(0)
        let floatNaNBits = int(Int64(Float.nan.bitPattern))
        let boxedFloatNaN = call("kk_box_float", [floatNaNBits])
        compare("kk_nullable_primitive_eq", negativeZeroFloat, positiveZeroFloatBits, 3)
        compare("kk_nullable_primitive_eq", boxedFloatNaN, floatNaNBits, 3)
        let positiveZeroFloat = call("kk_box_float", [positiveZeroFloatBits])
        compare("kk_nullable_primitive_eq", negativeZeroFloat, positiveZeroFloat, 5)
        compare("kk_nullable_primitive_eq", boxedFloatNaN, boxedFloatNaN, 5)
        compare("kk_nullable_primitive_eq", null, null, 5)
        compare("kk_nullable_primitive_eq", null, positiveZeroFloat, 5)

        let boxedLongMinimum = call("kk_box_long_nonnull", [int(Int64.min)])
        compare("kk_nullable_primitive_eq", boxedLongMinimum, null, 1)
        compare("kk_nullable_primitive_ne", boxedLongMinimum, null, 1)
        compare("kk_nullable_primitive_eq", boxedLongMinimum, int(Int64.min), 0)
        let unboxedLongMinimum = call("kk_unbox_long", [boxedLongMinimum])
        compare("kk_nullable_primitive_eq", call("kk_op_add", [unboxedLongMinimum, int(1)]), int(Int64.min + 1), 0)
        let boxedULongHighBit = call("kk_box_ulong_nonnull", [int(Int64.min)])
        compare("kk_nullable_primitive_eq", boxedULongHighBit, null, 1)
        compare("kk_nullable_primitive_eq", boxedULongHighBit, int(Int64.min), 0)
        let unboxedULongHighBit = call("kk_unbox_ulong", [boxedULongHighBit])
        compare("kk_nullable_primitive_eq", call("kk_op_add", [unboxedULongHighBit, int(1)]), int(Int64.min + 1), 0)

        let counterClassID = int(7_001)
        let otherClassID = int(7_002)
        let counterOne = call("kk_tag_value_class_box", [int(1), counterClassID])
        let counterOneCopy = call("kk_tag_value_class_box", [int(1), counterClassID])
        let counterTwo = call("kk_tag_value_class_box", [int(2), counterClassID])
        let otherCounterOne = call("kk_tag_value_class_box", [int(1), otherClassID])
        compare("kk_nullable_primitive_eq", counterOne, counterOneCopy, 0)
        compare("kk_nullable_primitive_eq", counterOne, counterTwo, 0)
        compare("kk_nullable_primitive_eq", counterOne, otherCounterOne, 0)
        let boxedNullCounter = call("kk_value_class_box", [null, counterClassID])
        let boxedNullCounterCopy = call("kk_value_class_box", [null, counterClassID])
        compare("kk_nullable_primitive_eq", boxedNullCounter, null, 1)
        compare("kk_nullable_primitive_eq", boxedNullCounter, boxedNullCounterCopy, 0)
        let retaggedCounter = call("kk_tag_value_class_box", [counterOne, counterClassID])
        compare("kk_nullable_primitive_eq", counterOne, retaggedCounter, 0)
        let unboxedCounter = call("kk_value_class_unbox", [counterOne, counterClassID])
        compare("kk_nullable_primitive_eq", unboxedCounter, int(1), 0)

        let boxedNegativeZeroDouble = call("kk_box_double_nonnull", [int(Int64(bitPattern: Double(-0.0).bitPattern))])
        let boxedPositiveZeroDouble = call("kk_box_double_nonnull", [int(0)])
        compare("kk_nullable_primitive_eq", boxedNegativeZeroDouble, boxedPositiveZeroDouble, 0)
        compare("kk_nullable_primitive_ne", boxedNegativeZeroDouble, boxedPositiveZeroDouble, 0)
        let boxedDoubleNaNOne = call("kk_box_double_nonnull", [doubleNaNBits])
        let boxedDoubleNaNTwo = call("kk_box_double_nonnull", [int(Int64(bitPattern: 0x7ff8_0000_0000_0001))])
        compare("kk_nullable_primitive_eq", boxedDoubleNaNOne, boxedDoubleNaNTwo, 0)

        let boxedNegativeZeroFloat = call("kk_box_float", [int(Int64(Float(-0.0).bitPattern))])
        let boxedPositiveZeroFloat = call("kk_box_float", [int(0)])
        compare("kk_nullable_primitive_eq", boxedNegativeZeroFloat, boxedPositiveZeroFloat, 0)
        let boxedFloatNaNOne = call("kk_box_float", [floatNaNBits])
        let boxedFloatNaNTwo = call("kk_box_float", [int(Int64(0x7fc0_0001))])
        compare("kk_nullable_primitive_eq", boxedFloatNaNOne, boxedFloatNaNTwo, 0)

        let addressPayload = int(4096)
        let taggedAddressPayload = call("kk_value_class_box_primitive", [
            addressPayload, counterClassID, int(0), int(0),
        ])
        let taggedAddressPayloadCopy = call("kk_value_class_box_primitive", [
            int(4096), counterClassID, int(0), int(1),
        ])
        let taggedMinimumPayload = call("kk_value_class_box_primitive", [
            null, counterClassID, int(0), int(0),
        ])
        compare("kk_nullable_primitive_eq", taggedAddressPayload, taggedAddressPayloadCopy, 0)
        compare("kk_nullable_primitive_eq", taggedAddressPayload, taggedMinimumPayload, 0)
        let distinctRawWord = int(-17)
        for boxed in [boxedLongMinimum, boxedULongHighBit, boxedDoubleNaN] {
            compare("kk_nullable_primitive_eq", boxed, distinctRawWord, 0)
            compare("kk_nullable_primitive_eq", distinctRawWord, boxed, 0)
        }

        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0, "Node stderr: \(run?.stderr ?? "")")
        #expect(run?.stdout == "1\n0\n0\n1\n1\n0\n1\n0\n0\n1\n0\n1\n0\n1\n1\n0\n1\n0\n1\n0\n0\n1\n1\n1\n0\n1\n1\n1\n0\n0\n0\n1\n1\n1\n0\n1\n1\n0\n1\n1\n0\n0\n0\n0\n0\n0\n0\n")
    }

    @Test
    func arrayOfNullsUsesErasedNullWithoutChangingZeroElements() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        var body: [KIRInstruction] = []
        func call(_ name: String, _ arguments: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: arguments, result: result, canThrow: false))
            return result
        }
        func readAndPrint(_ array: KIRExprID, _ index: Int64) {
            let value = call("kk_array_get", [array, int(index)])
            let text = call("kk_any_to_string", [value, int(1)])
            body.append(println(interner.intern("__kk_println_raw"), text))
        }

        let empty = call("kk_array_of_nulls", [int(2)])
        readAndPrint(empty, 0)
        _ = call("kk_array_set", [empty, int(0), int(0)])
        readAndPrint(empty, 0)
        readAndPrint(empty, 1)
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try #require(try runUnderNode(emit(module, entry: mainSymbol)))
        #expect(run.status == 0, "Node stderr: \(run.stderr)")
        #expect(run.stdout == "null\n0\nnull\n")
    }

}
