import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    static func emitBoxReceiverGuard(
        _ code: inout WasmCode, ctx: WasmModuleContext, typeID: Int64, minimumWords: Int64, missing: Int64?
    ) {
        emitBoxReceiverGuard(&code, ctx: ctx, typeIDs: [typeID], minimumWords: minimumWords) { code in
            if let missing {
                code.i64Const(missing)
                code.op(WasmOpcode.return)
            } else {
                code.op(WasmOpcode.unreachable)
            }
        }
    }

    // Reuse the same extent/alignment/type checks when a typed adapter has
    // multiple compatible private layouts or a specific exception contract.
    static func emitBoxReceiverGuard(
        _ code: inout WasmCode, ctx: WasmModuleContext, typeIDs: [Int64], minimumWords: Int64,
        onInvalid: (inout WasmCode) -> Void
    ) {
        precondition(!typeIDs.isEmpty)
        func reject(_ code: inout WasmCode) {
            code.openIf()
            onInvalid(&code)
            code.end()
        }
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64Eqz)
        reject(&code)
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.i64Const(minimumWords * 8)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.localGet(0)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.op(WasmOpcode.i32Or)
        reject(&code)
        for (index, typeID) in typeIDs.enumerated() {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(typeID)
            code.op(WasmOpcode.i64Ne)
            if index != 0 { code.op(WasmOpcode.i32And) }
        }
        reject(&code)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.i64Const(minimumWords)
        code.op(WasmOpcode.i64LtU)
        reject(&code)
    }

    /// Leave an i32 condition for either supported null representation.
    static func emitIsNullish(_ code: inout WasmCode, local: Int) {
        code.localGet(local)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(local)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
    }

    /// `size -> i64`: lazy-initialized bump allocator. `size` is the number of
    /// body bytes the returned pointer may write; the 16-byte object header at
    /// `ptr-16` is reserved on top of it so the next allocation's header can
    /// never land inside the previous object's body.
    static func emitAllocBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let addressLimit: Int64 = 1 << 32
        // Unsigned comparison also rejects negative i64 sizes. Bound the
        // input before adding header and alignment bytes.
        code.localGet(0)
        code.i64Const(addressLimit - 16)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()

        // Resolve the lazy heap base locally; do not publish it until the
        // allocation (including any required memory growth) succeeds.
        code.globalGet(ctx.heapGlobal)
        code.localTee(1)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.globalGet(ctx.dataEndGlobal)
        code.localSet(1)
        code.end()
        // The returned body pointer must be representable in wasm32, even
        // for a zero-byte allocation at the end of the address space.
        code.localGet(1)
        code.i64Const(addressLimit - 16)
        code.op(WasmOpcode.i64GeU)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(1)
        code.localGet(0)
        code.i64Const(16 + 7)
        code.op(WasmOpcode.i64Add)
        code.i64Const(-8)
        code.op(WasmOpcode.i64And)
        code.localTee(2)
        code.op(WasmOpcode.i64Add)
        code.localSet(3)
        // Reject unsigned wraparound and any allocation crossing wasm32's
        // exclusive upper bound before memory.grow or heap publication.
        code.localGet(3)
        code.localGet(1)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(3)
        code.i64Const(addressLimit)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        // The bump allocator owns all memory past dataEnd; grow the linear
        // memory geometrically (at least doubling or 16 pages = 1 MiB) so
        // repeated small allocations do not trigger thousands of `memory.grow`
        // syscalls in V8/Node. Fall back to the exact `neededPages` if the
        // larger growth request is rejected.
        code.op(WasmOpcode.memorySize)
        code.u(0)
        code.i64ExtendFromComparison()
        code.localTee(5)
        code.i64Const(16)
        code.op(WasmOpcode.i64Shl)
        code.localGet(3)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        code.localGet(3)
        code.localGet(5)
        code.i64Const(16)
        code.op(WasmOpcode.i64Shl)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(65_535)
        code.op(WasmOpcode.i64Add)
        code.i64Const(16)
        code.op(WasmOpcode.i64ShrU)
        code.localTee(4)
        code.localGet(5)
        code.i64Const(16)
        code.op(WasmOpcode.i64GtU)
        code.openIf(result: .i64)
        code.localGet(5)
        code.elseBranch()
        code.i64Const(16)
        code.end()
        code.localTee(5)
        code.op(WasmOpcode.i64GtU)
        code.openIf(result: .i64)
        code.localGet(4)
        code.elseBranch()
        code.localGet(5)
        code.end()
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.memoryGrow)
        code.u(0)
        code.i32Const(-1)
        code.op(WasmOpcode.i32Eq)
        code.openIf()
        code.localGet(4)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.memoryGrow)
        code.u(0)
        code.i32Const(-1)
        code.op(WasmOpcode.i32Eq)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.end()
        code.end()
        code.localGet(3)
        code.globalSet(ctx.heapGlobal)
        code.localGet(1)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
    }

    static func emitCopyVtableBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.i64Const(Int64(16 + L.vtableSlots * 8))
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.localSet(1)
        code.localGet(0)
        code.i64Truthy()
        code.openIf()
        emitCopyDispatchBytes(&code, destination: 1, source: 0, size: L.vtableSlots * 8)
        emitAddress(&code, baseLocal: 1, byteOffset: L.vtableItablePtrOffset)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.vtableItablePtrOffset)
        code.i64Store(offset: 0)
        code.end()
        code.localGet(1)
    }

    private static func emitCopyDispatchBytes(
        _ code: inout WasmCode, destination: Int, source: Int, size: Int
    ) {
        code.localGet(destination)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(source)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(Int32(size))
        code.memoryCopy()
    }

    private static func emitSharedDispatchTable(
        _ code: inout WasmCode, ctx: WasmModuleContext, name: String, objectOffset: Int64,
        argumentCount: Int, build: (inout WasmCode, Int, Int) -> Void
    ) {
        let previous = argumentCount, table = previous + 1, bucket = previous + 2, entry = previous + 3
        let buckets = ctx.module.addGlobal(initialValue: 0, name: name)
        let bucketCount: Int64 = 128
        let key = [previous] + Array(1..<argumentCount)
        code.globalGet(buckets)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(bucketCount * 8)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.globalSet(buckets)
        code.end()

        emitLoadAt(&code, baseLocal: 0, byteOffset: objectOffset)
        code.localTee(previous)
        code.i64Const(3)
        code.op(WasmOpcode.i64ShrU)
        for argument in key.dropFirst() {
            code.localGet(argument)
            code.op(WasmOpcode.i64Xor)
        }
        code.i64Const(bucketCount - 1)
        code.op(WasmOpcode.i64And)
        code.i64Const(3)
        code.op(WasmOpcode.i64Shl)
        code.globalGet(buckets)
        code.op(WasmOpcode.i64Add)
        code.localSet(bucket)
        emitLoadAt(&code, baseLocal: bucket, byteOffset: 0)
        code.localSet(entry)
        code.openBlock()
        code.openLoop()
        code.localGet(entry)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        for (index, local) in key.enumerated() {
            emitLoadAt(&code, baseLocal: entry, byteOffset: Int64(16 + index * 8))
            code.localGet(local)
            code.op(WasmOpcode.i64Eq)
            if index > 0 { code.op(WasmOpcode.i32And) }
        }
        code.openIf()
        emitLoadAt(&code, baseLocal: entry, byteOffset: 8)
        code.localSet(table)
        emitStoreAt(&code, baseLocal: 0, byteOffset: objectOffset, valueLocal: table)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: entry, byteOffset: 0)
        code.localSet(entry)
        code.br(0)
        code.end()
        code.end()

        build(&code, previous, table)
        code.i64Const(Int64(16 + key.count * 8))
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(entry)
        emitAddress(&code, baseLocal: entry, byteOffset: 0)
        emitLoadAt(&code, baseLocal: bucket, byteOffset: 0)
        code.i64Store(offset: 0)
        emitStoreAt(&code, baseLocal: entry, byteOffset: 8, valueLocal: table)
        for (index, local) in key.enumerated() {
            emitStoreAt(&code, baseLocal: entry, byteOffset: Int64(16 + index * 8), valueLocal: local)
        }
        emitStoreAt(&code, baseLocal: bucket, byteOffset: 0, valueLocal: entry)
        emitStoreAt(&code, baseLocal: 0, byteOffset: objectOffset, valueLocal: table)
        code.i64Const(0)
    }

    private static func emitDispatchBoundsCheck(_ code: inout WasmCode, local: Int, limit: Int) {
        code.localGet(local)
        code.i64Const(Int64(limit))
        code.op(WasmOpcode.i64GeU)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
    }

    /// A word count must leave room for the 16-byte allocation header in
    /// wasm32. Unsigned comparison rejects negative counts as well.
    static func emitAllocationWordCountOutOfBounds(_ code: inout WasmCode) {
        code.localGet(0)
        code.i64Const(((1 << 32) - 16) / 8)
        code.op(WasmOpcode.i64GtU)
    }

    static func emitCheckedAllocationWordBytes(_ code: inout WasmCode) {
        emitAllocationWordCountOutOfBounds(&code)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(0)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
    }

    /// `layoutWords, classID -> i64`: header {typeID@-16, layoutWords@-8} +
    /// slots at 0... (slot 0 = iface map, slot 1 = vtable, fields at 2+).
    static func emitObjectNewBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_class_prefix", 1)
        code.localTee(3)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.elseBranch()
        code.localGet(3)
        code.i64Const(mapBackingClassPrefix)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitCheckedAllocationWordBytes(&code)
        code.i64Const(mapBackingPrefixBytes)
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.i64Const(mapBackingPrefixBytes)
        code.op(WasmOpcode.i64Add)
        code.localSet(2)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.typeIDOffset, valueLocal: 1)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.metaOffset, valueLocal: 0)
        code.localGet(2)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_throwable_new", 2)
        code.localSet(2)
        emitStoreThrowableName(&code, objectLocal: 2, nameLocal: 3)
        code.localGet(2)
        code.op(WasmOpcode.return)
        code.end()
        emitCheckedAllocationWordBytes(&code)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(2)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.typeIDOffset, valueLocal: 1)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.metaOffset, valueLocal: 0)
        code.localGet(2)
    }

    static func emitArrayStorageBytes(_ code: inout WasmCode) {
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.i64Const(8)
        code.elseBranch()
        code.localGet(0)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.end()
        code.i64Const(arrayPrefixBytes)
        code.op(WasmOpcode.i64Add)
    }

    static func emitArrayNewBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitAllocationWordCountOutOfBounds(&code)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitArrayStorageBytes(&code)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.i64Const(arrayPrefixBytes)
        code.op(WasmOpcode.i64Add)
        code.localSet(2)
        emitStoreAt(&code, baseLocal: 2, byteOffset: arrayOwnerOffset, valueLocal: 2)
        emitStoreAtConst(&code, baseLocal: 2, byteOffset: L.typeIDOffset, value: L.arrayTypeID)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.metaOffset, valueLocal: 0)
        code.localGet(2)
    }

    /// Copy storage words unchanged: a slot may hold an erased object or a
    /// scalar word. The source is a valid array, so its length and element
    /// byte count are bounded by an allocation already present in memory.
    static func emitArrayCopyBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let count = 1, copy = 2
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.localTee(count)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(copy)

        emitCopyArrayType(&code, ctx: ctx, source: 0, result: copy)

        code.localGet(copy)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(count)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryCopySubopcode)
        code.u(0)
        code.u(0)
        code.localGet(copy)
    }

    /// Flatten the compiler-produced pairs (spread marker, scalar/array)
    /// without changing the physical representation of any element word.
    static func emitVarargSpreadConcatBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let pair = 2, cursor = 3, output = 4, source = 5, count = 6, spread = 7

        func enterPairs(_ code: inout WasmCode) {
            code.i64Const(0)
            code.localSet(pair)
            code.i64Const(0)
            code.localSet(cursor)
            code.openBlock()
            code.openLoop()
            code.localGet(pair)
            code.localGet(1)
            code.op(WasmOpcode.i64GeU)
            code.brIf(1)
        }

        func emitPairField(_ code: inout WasmCode, field: UInt64) {
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(pair)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(16)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: field)
        }

        func readSpan(_ code: inout WasmCode) {
            emitPairField(&code, field: 0)
            code.i64Const(-1)
            code.op(WasmOpcode.i64Eq)
            code.i64ExtendFromComparison()
            code.localSet(spread)
            emitPairField(&code, field: 8)
            code.localSet(source)
            code.i64Const(1)
            code.localSet(count)
            code.localGet(spread)
            code.i64Truthy()
            code.openIf()
            // Only spread operands enter here: the existing ABI carries
            // array storage or an explicitly tagged packed Kotlin list.
            for (index, tag) in [L.listTypeID, L.arrayListTypeID, L.listViewTypeID].enumerated() {
                emitLoadAt(&code, baseLocal: source, byteOffset: L.typeIDOffset)
                code.i64Const(tag)
                code.op(WasmOpcode.i64Eq)
                if index != 0 { code.op(WasmOpcode.i32Or) }
            }
            code.openIf()
            emitLoadAt(&code, baseLocal: source, byteOffset: L.listCountOffset)
            code.localSet(count)
            emitLoadAt(&code, baseLocal: source, byteOffset: L.listArrayOffset)
            code.localSet(source)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: source, byteOffset: L.metaOffset)
            code.localSet(count)
            code.end()
            code.end()
        }

        func advance(_ code: inout WasmCode) {
            code.localGet(pair)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(pair)
            code.br(0)
            code.end()
            code.end()
        }

        func writeAddress(_ code: inout WasmCode) {
            code.localGet(output)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(cursor)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
        }

        func returnEmptyIf(_ code: inout WasmCode) {
            code.openIf()
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
            code.op(WasmOpcode.return)
            code.end()
        }

        // The Native ABI returns an empty array for an empty or truncated
        // pair table. Divide its size first to avoid overflowing pairCount*2.
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LeS)
        returnEmptyIf(&code)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.i64Const(1)
        code.op(WasmOpcode.i64ShrU)
        code.localGet(1)
        code.op(WasmOpcode.i64LtU)
        returnEmptyIf(&code)

        enterPairs(&code)
        readSpan(&code)
        code.localGet(cursor)
        code.localGet(count)
        code.op(WasmOpcode.i64Add)
        code.localTee(cursor)
        // The byte operands below must fit the wasm32 memory model.
        code.i64Const(Int64(UInt32.max) / 8)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        advance(&code)

        code.localGet(cursor)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(output)
        enterPairs(&code)
        readSpan(&code)
        code.localGet(spread)
        code.i64Truthy()
        code.openIf()
        writeAddress(&code)
        code.localGet(source)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(count)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryCopySubopcode)
        code.u(0)
        code.u(0)
        code.elseBranch()
        writeAddress(&code)
        code.localGet(source)
        code.i64Store(offset: 0)
        code.end()
        code.localGet(cursor)
        code.localGet(count)
        code.op(WasmOpcode.i64Add)
        code.localSet(cursor)
        advance(&code)
        code.localGet(output)
    }

    /// The vararg ABI passes a backing ShortArray and a redundant count.
    /// Native copies the actual carrier length, truncating each Short to Byte.
    static func emitImmutableBlobBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let count = 2, output = 3, index = 4
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.returnIf(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.arrayTypeID)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ShortArray"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.op(WasmOpcode.i32Eqz)
        code.returnIf(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.localTee(count)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(output)
        emitStoreAtConst(&code, baseLocal: output, byteOffset: L.typeIDOffset,
                         value: stableNominalTypeID("kotlin.native.ImmutableBlob"))
        code.i64Const(0)
        code.localSet(index)
        code.openBlock()
        code.openLoop()
        code.localGet(index)
        code.localGet(count)
        code.op(WasmOpcode.i64GeU)
        code.brIf(1)
        code.localGet(output)
        code.localGet(index)
        code.localGet(0)
        code.localGet(index)
        emitHelperCall(&code, ctx: ctx, "kk_array_get_inbounds", 2)
        code.i64Const(56)
        code.op(WasmOpcode.i64Shl)
        code.i64Const(56)
        code.op(WasmOpcode.i64ShrS)
        emitHelperCall(&code, ctx: ctx, "kk_array_set", 3)
        code.op(WasmOpcode.drop)
        code.localGet(index)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(index)
        code.br(0)
        code.end()
        code.end()
        code.localGet(output)
    }

    /// Native byte-array accessors read and write signed i64 byte slots in
    /// little-endian order. Like the Native nonthrowing ABI, invalid spans trap
    /// before any element is accessed or changed.
    static func emitNativeByteArrayIntegralBody(
        _ code: inout WasmCode, byteCount: Int, signed: Bool, store: Bool,
        allowImmutableBlob: Bool = false
    ) {
        emitIsNullish(&code, local: 0)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.arrayTypeID)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ByteArray"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        // Only the source ImmutableBlob.get bridge uses this read-only carrier.
        // It must not make the typed setter family accept immutable objects.
        if allowImmutableBlob {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(stableNominalTypeID("kotlin.native.ImmutableBlob"))
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32Or)
        }
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.i64Const(Int64(byteCount))
        code.op(WasmOpcode.i64LtS)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.i64Const(Int64(byteCount))
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        for offset in 0..<byteCount {
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(1)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(Int32(offset))
            code.op(WasmOpcode.i32Add)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            if store {
                code.localGet(2)
                code.i64Const(Int64(offset * 8))
                code.op(WasmOpcode.i64ShrU)
                code.i64Const(56)
                code.op(WasmOpcode.i64Shl)
                code.i64Const(56)
                code.op(WasmOpcode.i64ShrS)
                code.i64Store(offset: 0)
            } else {
                code.i64Load(offset: 0)
                code.i64Const(255)
                code.op(WasmOpcode.i64And)
                code.i64Const(Int64(offset * 8))
                code.op(WasmOpcode.i64Shl)
                if offset != 0 { code.op(WasmOpcode.i64Or) }
            }
        }
        if store {
            code.i64Const(0)
        } else if signed && byteCount < 8 {
            code.i64Const(Int64(64 - byteCount * 8))
            code.op(WasmOpcode.i64Shl)
            code.i64Const(Int64(64 - byteCount * 8))
            code.op(WasmOpcode.i64ShrS)
        }
    }

    static func emitArrayGetInboundsBody(_ code: inout WasmCode) {
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(1)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
    }

    static func emitArrayGetBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitBoundsCheck(&code, ctx: ctx, indexLocal: 1, baseLocal: 0, checked: true)
        emitArrayGetInboundsBody(&code)
    }

    static func emitArraySetBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitBoundsCheck(&code, ctx: ctx, indexLocal: 1, baseLocal: 0, checked: false)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(1)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(2)
        code.i64Store(offset: 0)
        code.localGet(2)
    }

    private static func emitBoundsCheck(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        indexLocal: Int,
        baseLocal: Int,
        checked: Bool
    ) {
        code.localGet(indexLocal)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(indexLocal)
        emitLoadAt(&code, baseLocal: baseLocal, byteOffset: L.metaOffset)
        code.op(WasmOpcode.i64GeS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        if checked {
            // The checked array getter throws the nominal exception with the
            // signed Int index and logical length, not an untyped flag.
            emitLiteralString(&code, ctx: ctx, "Index ")
            code.localGet(indexLocal)
            code.i64Const(14)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitLiteralString(&code, ctx: ctx, " out of bounds for length ")
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitLoadAt(&code, baseLocal: baseLocal, byteOffset: L.metaOffset)
            code.i64Const(14)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_array_index_out_of_bounds_exception_new_message", 1)
        } else {
            // Both setter routes keep their existing failure behavior.
            code.i64Const(1)
        }
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
    }

    static func emitLoadMetaBody(_ code: inout WasmCode) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
    }

    static func emitLoadTypeIDBody(_ code: inout WasmCode) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    }

    private static func skipUnchangedMethod(
        _ code: inout WasmCode, table: Int, slot: Int, method: Int
    ) {
        code.localGet(table)
        code.i64Truthy()
        code.openIf()
        code.elementAddress(array: table, index: slot)
        code.i64Load(offset: 0)
        code.localGet(method)
        code.op(WasmOpcode.i64Eq)
        code.returnIf(0)
        code.end()
    }

    static func emitRegisterVtableBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        skipNullRegistration(&code)
        emitDispatchBoundsCheck(&code, local: 1, limit: L.vtableSlots)
        emitSharedDispatchTable(
            &code, ctx: ctx, name: "$vtable_updates", objectOffset: L.vtableSlotOffset, argumentCount: 3
        ) { code, previous, table in
            skipUnchangedMethod(&code, table: previous, slot: 1, method: 2)
            code.localGet(previous)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_copy_vtable", 1)
            code.localSet(table)
            code.elementAddress(array: table, index: 1)
            code.localGet(2)
            code.i64Store(offset: 0)
        }
    }

    // Nullable enum boxing leaves null in the result slot. Compiler-emitted
    // metadata registration must not treat that sentinel as an object.
    private static func skipNullRegistration(_ code: inout WasmCode) {
        emitIsNullReceiver(&code)
        code.returnIf(0)
    }

    private static func emitIsNullReceiver(_ code: inout WasmCode) {
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
    }

    static func emitRegisterItableMethodBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        skipNullRegistration(&code)
        let methods = 8, oldMethods = 9, slot = 10
        emitDispatchBoundsCheck(&code, local: 1, limit: L.itableBlocks)
        emitDispatchBoundsCheck(&code, local: 2, limit: L.itableSlots)
        code.localGet(1)
        code.i64Const(Int64(L.itableStride))
        code.op(WasmOpcode.i64Mul)
        code.localGet(2)
        code.op(WasmOpcode.i64Add)
        code.localSet(slot)
        emitDispatchBoundsCheck(&code, local: slot, limit: L.itableSlots)
        emitSharedDispatchTable(
            &code, ctx: ctx, name: "$itable_updates", objectOffset: L.vtableSlotOffset, argumentCount: 4
        ) { code, previous, table in
            code.localGet(previous)
            code.i64Truthy()
            code.openIf()
            emitLoadAt(&code, baseLocal: previous, byteOffset: L.vtableItablePtrOffset)
            code.localSet(oldMethods)
            skipUnchangedMethod(&code, table: oldMethods, slot: slot, method: 3)
            code.end()
            code.localGet(previous)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_copy_vtable", 1)
            code.localSet(table)
            code.i64Const(Int64(L.itableSlots * 8))
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
            code.localSet(methods)
            code.localGet(oldMethods)
            code.i64Truthy()
            code.openIf()
            emitCopyDispatchBytes(&code, destination: methods, source: oldMethods, size: L.itableSlots * 8)
            code.end()
            emitStoreAt(&code, baseLocal: table, byteOffset: L.vtableItablePtrOffset, valueLocal: methods)
            code.elementAddress(array: methods, index: slot)
            code.localGet(3)
            code.i64Store(offset: 0)
        }
    }

    static func emitRegisterItableIfaceBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        skipNullRegistration(&code)
        let count = 7, tail = 8
        emitSharedDispatchTable(
            &code, ctx: ctx, name: "$interface_updates", objectOffset: 0, argumentCount: 3
        ) { code, previous, table in
            code.localGet(previous)
            code.i64Truthy()
            code.openIf()
            emitLoadAt(&code, baseLocal: previous, byteOffset: 0)
            code.localSet(count)
            code.beginCountedLoop(index: tail, limit: count, unsigned: true)
            code.localGet(tail)
            code.i64Const(16)
            code.op(WasmOpcode.i64Mul)
            code.localGet(previous)
            code.op(WasmOpcode.i64Add)
            code.localSet(table)
            emitLoadAt(&code, baseLocal: table, byteOffset: 16)
            code.localGet(1)
            code.op(WasmOpcode.i64Eq)
            emitLoadAt(&code, baseLocal: table, byteOffset: 24)
            code.localGet(2)
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32And)
            code.returnIf(0)
            code.endCountedLoop(index: tail)
            code.end()
            code.localGet(count)
            code.i64Const(16)
            code.op(WasmOpcode.i64Mul)
            code.i64Const(16)
            code.op(WasmOpcode.i64Add)
            code.localTee(tail)
            code.i64Const(16)
            code.op(WasmOpcode.i64Add)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
            code.localSet(table)
            code.localGet(previous)
            code.i64Truthy()
            code.openIf()
            for local in [table, previous, tail] {
                code.localGet(local)
                code.op(WasmOpcode.i32WrapI64)
            }
            code.memoryCopy()
            code.end()
            code.localGet(table)
            code.localGet(tail)
            code.op(WasmOpcode.i64Add)
            code.localSet(tail)
            emitStoreAt(&code, baseLocal: tail, byteOffset: 0, valueLocal: 1)
            emitStoreAt(&code, baseLocal: tail, byteOffset: 8, valueLocal: 2)
            code.increment(count)
            emitStoreAt(&code, baseLocal: table, byteOffset: 0, valueLocal: count)
            emitStoreAt(&code, baseLocal: table, byteOffset: 8, valueLocal: count)
        }
    }

    static func emitItableLookupBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        // KUU-4385: flat String boxes ({data, length, byteCount, hash}) carry
        // no object header — body slot 0 is the UTF-8 data pointer, not an
        // iface map, so the generic path below would read string bytes as a
        // map count and walk off the end of linear memory. Every String
        // shares one CharSequence implementation, so resolve those slots
        // straight to the string helpers (same contract as the native
        // runtime's `runtimeRegisterCharSequenceItable`: get=0,
        // subSequence=1, length getter=2). Any other interface on a flat box
        // is a clean miss (0 → trap at the call site) rather than a wild read.
        let getSlot = ctx.module.tableSlot(forFunction: ctx.emittedHelperIndex(
            for: "kk_string_get", argumentCount: 2
        ))
        let subSequenceSlot = ctx.module.tableSlot(forFunction: ctx.emittedHelperIndex(
            for: "__kk_wasm_string_substring_to", argumentCount: 3
        ))
        let lengthSlot = ctx.module.tableSlot(forFunction: ctx.emittedHelperIndex(
            for: "kk_string_length", argumentCount: 1
        ))
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(1)
        code.i64Const(Self.stableNominalTypeID("kotlin.CharSequence"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        for (method, slot) in [getSlot, subSequenceSlot, lengthSlot].enumerated() {
            code.localGet(2)
            code.i64Const(Int64(method))
            code.op(WasmOpcode.i64Eq)
            code.returnIf(Int64(slot))
        }
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localTee(3)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(0)
        emitLoadAt(&code, baseLocal: 3, byteOffset: 0)
        code.localSet(4)
        code.i64Const(0)
        code.localSet(5)
        code.openLoop()
        code.localGet(5)
        code.localGet(4)
        code.op(WasmOpcode.i64GeS)
        code.returnIf(0)
        code.localGet(3)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(5)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 16)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(3)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(5)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 24)
        code.localSet(6)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.vtableSlotOffset)
        code.localTee(7)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(0)
        code.localGet(7)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(Int32(L.vtableItablePtrOffset))
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localTee(8)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(0)
        code.localGet(8)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(6)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(Int32(L.itableStride))
        code.op(WasmOpcode.i32Mul)
        code.localGet(2)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(5)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(5)
        code.br(0)
        code.end()
        code.i64Const(0)
    }

    private enum NominalEdge {
        static let source: Int64 = 0
        static let target: Int64 = 8
        static let next: Int64 = 16
        static let visitedEpoch: Int64 = 24
        static let pendingNext: Int64 = 32
        static let size: Int64 = 40
    }

    static func emitRegisterTypeEdgeBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.i64Const(NominalEdge.size)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(2)
        emitStoreAt(&code, baseLocal: 2, byteOffset: NominalEdge.source, valueLocal: 0)
        emitStoreAt(&code, baseLocal: 2, byteOffset: NominalEdge.target, valueLocal: 1)
        emitAddress(&code, baseLocal: 2, byteOffset: NominalEdge.next)
        code.globalGet(ctx.edgeHeadGlobal)
        code.i64Store(offset: 0)
        emitStoreAtConst(&code, baseLocal: 2, byteOffset: NominalEdge.visitedEpoch, value: 0)
        code.localGet(2)
        code.globalSet(ctx.edgeHeadGlobal)
        code.i64Const(0)
    }

    static func emitIsAssignableBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        // Flat strings carry a storage tag instead of the nominal type ID
        // used by ordinary objects. Their declared interfaces do not depend
        // on a constructor adding object type edges.
        code.localGet(0)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        for (index, nominalType) in ["kotlin.String", "kotlin.CharSequence", "kotlin.Comparable"].enumerated() {
            code.localGet(1)
            code.i64Const(stableNominalTypeID(nominalType))
            code.op(WasmOpcode.i64Eq)
            if index != 0 { code.op(WasmOpcode.i32Or) }
        }
        code.returnIf(1)
        code.end()
        // Opaque floating range storage has fixed Kotlin interface edges.
        // The low-level probes, not fabricated itables, handle member calls.
        for (tags, interfaces) in [
            ([L.listTypeID, L.arrayListTypeID, L.listViewTypeID],
             ["kotlin.collections.List", "kotlin.collections.Collection", "kotlin.collections.Iterable"]),
            ([L.arrayListTypeID],
             ["kotlin.collections.ArrayList", "kotlin.collections.MutableList",
              "kotlin.collections.MutableCollection", "kotlin.collections.MutableIterable",
              "kotlin.collections.RandomAccess"]),
            ([L.bidirectionalListIteratorTypeID],
             ["kotlin.collections.ListIterator", "kotlin.collections.Iterator"]),
            ([L.closedDoubleRangeTypeID, L.closedFloatRangeTypeID],
             ["kotlin.ranges.ClosedFloatingPointRange", "kotlin.ranges.ClosedRange"]),
            ([L.openDoubleRangeTypeID, L.openFloatRangeTypeID],
             ["kotlin.ranges.OpenEndRange"]),
        ] {
            code.equalsAny(0, tags)
            code.openIf()
            for (index, nominalType) in interfaces.enumerated() {
                code.localGet(1)
                code.i64Const(stableNominalTypeID(nominalType))
                code.op(WasmOpcode.i64Eq)
                if index != 0 { code.op(WasmOpcode.i32Or) }
            }
            code.returnIf(1)
            code.end()
        }
        // KClass metadata handles use a private storage tag. Preserve the
        // class/interface edges needed by the source companionObject safe cast.
        code.localGet(0)
        code.i64Const(L.kclassTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        for (index, target) in [
            "kotlin.reflect.KClass", "kotlin.reflect.KClassifier",
            "kotlin.reflect.KAnnotatedElement", "kotlin.reflect.KDeclarationContainer",
        ].enumerated() {
            code.localGet(1)
            code.i64Const(stableNominalTypeID(target))
            code.op(WasmOpcode.i64Eq)
            if index != 0 { code.op(WasmOpcode.i32Or) }
        }
        code.returnIf(1)
        code.end()
        let pending = 2
        let edge = 3
        let current = 4
        let epoch = 5
        code.localGet(0)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.returnIf(1)

        // Scanning the whole set of outgoing edges keeps both superclass
        // and interface branches. A per-query mark and intrusive worklist
        // visit each edge at most once, even through diamond or cycle paths.
        // The walk calls no user code, so a single query owns the scratch
        // links for its duration; no Wasm call-stack or heap growth is needed.
        code.globalGet(ctx.typeEdgeEpochGlobal)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localTee(epoch)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        // Epoch zero is reserved for never-visited edges.
        code.globalGet(ctx.edgeHeadGlobal)
        code.localSet(edge)
        code.openBlock()
        code.openLoop()
        code.localGet(edge)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        emitStoreAtConst(&code, baseLocal: edge, byteOffset: NominalEdge.visitedEpoch, value: 0)
        emitLoadAt(&code, baseLocal: edge, byteOffset: NominalEdge.next)
        code.localSet(edge)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(1)
        code.localSet(epoch)
        code.end()
        code.localGet(epoch)
        code.globalSet(ctx.typeEdgeEpochGlobal)

        code.localGet(0)
        code.localSet(current)
        code.openLoop()
        code.globalGet(ctx.edgeHeadGlobal)
        code.localSet(edge)
        code.openBlock()
        code.openLoop()
        code.localGet(edge)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        emitLoadAt(&code, baseLocal: edge, byteOffset: NominalEdge.source)
        code.localGet(current)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: edge, byteOffset: NominalEdge.visitedEpoch)
        code.localGet(epoch)
        code.op(WasmOpcode.i64Ne)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitStoreAt(&code, baseLocal: edge, byteOffset: NominalEdge.visitedEpoch, valueLocal: epoch)
        emitLoadAt(&code, baseLocal: edge, byteOffset: NominalEdge.target)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.returnIf(1)
        emitStoreAt(&code, baseLocal: edge, byteOffset: NominalEdge.pendingNext, valueLocal: pending)
        code.localGet(edge)
        code.localSet(pending)
        code.end()
        emitLoadAt(&code, baseLocal: edge, byteOffset: NominalEdge.next)
        code.localSet(edge)
        code.br(0)
        code.end()
        code.end()
        code.localGet(pending)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(0)
        emitLoadAt(&code, baseLocal: pending, byteOffset: NominalEdge.target)
        code.localSet(current)
        emitLoadAt(&code, baseLocal: pending, byteOffset: NominalEdge.pendingNext)
        code.localSet(pending)
        code.br(0)
        code.end()
        code.i64Const(0)
    }

    private static func emitNullIsResult(_ code: inout WasmCode) {
        code.localGet(1)
        code.i64Const(0x100)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.i64Const(1)
        code.elseBranch()
        code.localGet(1)
        code.i64Const(0xFF)
        code.op(WasmOpcode.i64And)
        code.i64Const(5) // nullBase
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.end()
        code.op(WasmOpcode.return)
    }

    /// `value, typeToken -> i64`: token layout mirrors
    /// RuntimeTypeTokenEncoding — base = token & 0xFF, nullable = token & 0x100,
    /// payload = token >> 9.
    static func emitOpIsBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitNullIsResult(&code)
        code.end()
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitNullIsResult(&code)
        code.end()
        code.localGet(1)
        code.i64Const(0xFF)
        code.op(WasmOpcode.i64And)
        code.localSet(2)
        code.localGet(1)
        code.i64Const(9)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(3)
        code.localGet(2)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.returnIf(1)
        for base: Int64 in [5, 15] {
            code.localGet(2)
            code.i64Const(base)
            code.op(WasmOpcode.i64Eq)
            code.returnIf(0)
        }
        // FunctionN casts check the closure carrier and its arity. The
        // argument's own type is checked later by the erased adapter.
        code.localGet(2)
        code.i64Const(18)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitIsHeapObject(&code, ctx: ctx, valueLocal: 0)
        code.op(WasmOpcode.i32Eqz)
        code.returnIf(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.functionValueTypeID)
        code.op(WasmOpcode.i64Ne)
        code.returnIf(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.functionArityOffset)
        code.localGet(3)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.op(WasmOpcode.return)
        code.end()
        // An erased narrow integer must match its exact runtime type.
        // Raw Ints (including words equal to heap addresses) have no kind.
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_narrow_kind", 1)
        code.localTee(4)
        code.i64Truthy()
        code.equalsAny(2, narrowBoxes.map(\.base))
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.localGet(4)
        code.localGet(2)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.i64ExtendFromComparison()
        code.localSet(4)
        code.localGet(2)
        code.i64Const(6)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(4)
        code.i64Truthy()
        code.openIf()
        // Enum objects use a shared storage tag, while their Kotlin class
        // ID lives in the boxed entry payload. Only the checked enum object
        // tag authorizes this load; an arbitrary scalar is not a box.
        // An EnumEntries view shares the ordinary List storage tag, but only
        // its own constructor sets the nominal flag. Check the storage tag
        // before loading the list-specific flags slot.
        code.localGet(3)
        code.i64Const(Self.stableNominalTypeID("kotlin.enums.EnumEntries"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.listTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.i64Const(L.enumEntriesListFlag)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.i64ExtendFromComparison()
        code.op(WasmOpcode.return)
        code.end()
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localTee(2)
        code.i64Const(L.enumEntryTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.elseBranch()
        code.localGet(2)
        code.end()
        code.localGet(3)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_is_assignable", 2)
        code.op(WasmOpcode.return)
        code.elseBranch()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.end()
        code.localGet(2)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(4)
        code.i64Truthy()
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.op(WasmOpcode.return)
        code.end()
        // Int and Boolean retain the existing raw ABI.
        code.equalsAny(2, [3, 4])
        code.openIf()
        // tagged odd value → only Int/Bool; even non-heap → raw (unsound match,
        // mirroring the native fallback for unboxed primitives); heap → 0.
        code.localGet(0)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.equalsAny(2, [3, 4])
        code.i64ExtendFromComparison()
        code.op(WasmOpcode.return)
        code.elseBranch()
        code.localGet(4)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        code.i64Const(1)
        code.end()
        code.op(WasmOpcode.return)
        code.end()
        // A result-typed `if` pushes its result at `end` even when both arms
        // returned; swallow it so the enclosing void `if` balances.
        code.op(WasmOpcode.drop)
        code.end()
        // KUU-4385: ulong(8)/long(11)/char(14) stay raw i64 on wasm
        // (`kk_box_*` is identity) and double(12)/float(13) travel as raw
        // bits unless boxed — mirror the native kk_op_is fallback where an
        // unboxed value can't be distinguished and matches. Heap objects only
        // match double/float through their nominal numeric boxes.
        code.equalsAny(2, [8, 11, 12, 13, 14])
        code.openIf()
        code.localGet(4)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.localGet(2)
        code.i64Const(12) // doubleBase
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(Self.stableNominalTypeID("kotlin.Double"))
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.elseBranch()
        code.localGet(2)
        code.i64Const(13) // floatBase
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(Self.stableNominalTypeID("kotlin.Float"))
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.end()
        code.elseBranch()
        code.i64Const(1)
        code.end()
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        code.localGet(4)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        code.i64Const(1)
        code.end()
        code.end()
    }

    static func emitOpCastBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let sourceToken = 2, sourceName = 3, targetName = 4
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "kk_op_is", 2)
        code.i64Truthy()
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()

        // A thrown value is a Kotlin exception object, not a boolean. Only
        // the canonical null sentinel is null here; Int zero is not a null
        // object merely because a failed type check compared equal to zero.
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "null cannot be cast to a non-null type")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_null_pointer_exception_new_message")
        code.end()

        // Only consult names for actual heap objects with known class metadata.
        // The fallback below remains available for unrelated (e.g. raw
        // primitive, array-component, or incomplete external metadata) casts.
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.localGet(0)
        code.op(WasmOpcode.i64LeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localTee(sourceToken)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(2)
        code.localSet(sourceToken)
        code.elseBranch()
        code.localGet(sourceToken)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        code.localGet(sourceToken)
        code.i64Const(9)
        code.op(WasmOpcode.i64Shl)
        code.i64Const(6) // nominalBase
        code.op(WasmOpcode.i64Or)
        code.localSet(sourceToken)
        code.elseBranch()
        code.i64Const(0)
        code.localSet(sourceToken)
        code.end()
        code.end()
        for (token, name) in [(sourceToken, sourceName), (1, targetName)] {
            code.localGet(token)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_registered_cast_name", 1)
            code.localSet(name)
        }
        code.localGet(sourceName)
        code.localGet(targetName)
        code.op(WasmOpcode.i64Or)
        code.i64Truthy()
        code.openIf()
        for (token, name) in [(sourceToken, sourceName), (1, targetName)] {
            code.localGet(name)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.localGet(token)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_cast_qualified_name", 1)
            code.localSet(name)
            code.end()
        }
        code.localGet(sourceName)
        code.i64Truthy()
        code.localGet(targetName)
        code.i64Truthy()
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "class ")
        code.localGet(sourceName)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, " cannot be cast to class ")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localGet(targetName)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_class_cast_exception_new_message")
        code.end()
        code.end()
        code.end()

        emitLiteralString(&code, ctx: ctx, "value cannot be cast to the requested type")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_class_cast_exception_new_message")
    }

    static func emitArrayNewSameComponentBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let source = 0, size = 1, result = 2, index = 3
        code.localGet(size)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        emitIsNullish(&code, local: source)
        code.op(WasmOpcode.i32Or)
        code.returnIf(L.nullSentinel)
        code.localGet(size)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(result)
        emitCopyArrayType(&code, ctx: ctx, source: source, result: result)
        code.i64Const(0)
        code.localSet(index)
        code.openBlock()
        code.openLoop()
        code.localGet(index)
        code.localGet(size)
        code.op(WasmOpcode.i64GeU)
        code.brIf(1)
        code.localGet(result)
        code.localGet(index)
        code.i64Const(L.nullSentinel)
        emitHelperCall(&code, ctx: ctx, "kk_array_set", 3)
        code.op(WasmOpcode.drop)
        code.localGet(index)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(index)
        code.br(0)
        code.end()
        code.end()
        code.localGet(result)
    }

    static func emitArrayTagTypeBody(_ code: inout WasmCode) {
        emitIsNullReceiver(&code)
        code.openIf()
        code.elseBranch()
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset, valueLocal: 1)
        code.end()
        code.localGet(0)
    }
}
