import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    static func emitTokenRecordGetBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let reg = ctx.module.addGlobal(initialValue: 0, name: "$__kk_meta_registry")
        let regL = 1, nL = 2, iL = 3
        code.globalGet(reg)
        code.localTee(regL)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(0)
        emitLoadAt(&code, baseLocal: regL, byteOffset: 0)
        code.localSet(nL)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(nL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(regL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Add)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localGet(0)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(regL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Add)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 8)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(0)
    }

    /// `object_new(11, metaRecordTypeID)` record `{token@16, s0..s3@24..48,
    /// enumEntries@56, castName@64, enumBoxHead@72, regHead@80}` on a miss.
    static func emitTokenRecordBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let reg = ctx.module.addGlobal(initialValue: 0, name: "$__kk_meta_registry")
        let recL = 1, regL = 2, nL = 3, newL = 4, capL = 5
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record_get", 1)
        code.localTee(recL)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.globalGet(reg)
        code.localTee(regL)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(16 + 8 * 16)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localTee(regL)
        code.globalSet(reg)
        emitStoreAtConst(&code, baseLocal: regL, byteOffset: 0, value: 0)
        emitStoreAtConst(&code, baseLocal: regL, byteOffset: 8, value: 8)
        code.end()
        emitLoadAt(&code, baseLocal: regL, byteOffset: 0)
        code.localSet(nL)
        emitLoadAt(&code, baseLocal: regL, byteOffset: 8)
        code.localGet(nL)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: regL, byteOffset: 8)
        code.i64Const(2)
        code.op(WasmOpcode.i64Mul)
        code.localSet(capL)
        code.i64Const(16)
        code.localGet(capL)
        code.i64Const(16)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(newL)
        code.localGet(newL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Add)
        code.localGet(regL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Add)
        code.localGet(nL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryCopySubopcode)
        code.u(0)
        code.u(0)
        emitStoreAt(&code, baseLocal: newL, byteOffset: 8, valueLocal: capL)
        code.localGet(newL)
        code.localSet(regL)
        code.localGet(newL)
        code.globalSet(reg)
        code.end()
        code.i64Const(11)
        code.i64Const(L.metaRecordTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(recL)
        emitStoreAt(&code, baseLocal: recL, byteOffset: 16, valueLocal: 0)
        code.localGet(regL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Add)
        code.localGet(nL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(0)
        code.i64Store(offset: 0)
        code.localGet(regL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Add)
        code.localGet(nL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(16)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(recL)
        code.i64Store(offset: 8)
        code.localGet(nL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(nL)
        emitStoreAt(&code, baseLocal: regL, byteOffset: 0, valueLocal: nL)
        code.end()
        code.localGet(recL)
    }

    /// `reglist_add(owner, kind, argc, a0..a7) -> node`: prepend a
    /// `regEntryTypeID` node `{kind@16, argc@24, a0@32..a7@88, next@96}` to
    /// the owner's regHead list (offset `L.regHeadOffset`).
    static func emitReglistAddBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let nodeL = 11
        code.i64Const(13)
        code.i64Const(L.regEntryTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(nodeL)
        emitStoreAt(&code, baseLocal: nodeL, byteOffset: 16, valueLocal: 1)
        emitStoreAt(&code, baseLocal: nodeL, byteOffset: 24, valueLocal: 2)
        for i in 0..<8 {
            emitStoreAt(
                &code, baseLocal: nodeL,
                byteOffset: Int64(32 + i * 8), valueLocal: 3 + i
            )
        }
        code.localGet(nodeL)
        code.op(WasmOpcode.i32WrapI64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.regHeadOffset)
        code.i64Store(offset: 96)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.regHeadOffset, valueLocal: nodeL)
        code.localGet(nodeL)
    }

    // Walk only the existing reglist links. Keep record predicates and
    // return/branch behavior at each caller.
    static func emitBeginReglistLoop(_ code: inout WasmCode, entryLocal: Int) {
        code.openBlock()
        code.openLoop()
        code.localGet(entryLocal)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
    }

    static func emitEndReglistLoop(_ code: inout WasmCode, entryLocal: Int) {
        emitLoadAt(&code, baseLocal: entryLocal, byteOffset: 96)
        code.localSet(entryLocal)
        code.br(0)
        code.end()
        code.end()
    }

    static func emitTokenRegisterBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        kind: Int64,
        argumentCount: Int
    ) {
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
        code.i64Const(kind)
        code.i64Const(Int64(min(8, argumentCount - 1)))
        for i in 1..<min(argumentCount, 9) {
            code.localGet(i)
        }
        for _ in min(argumentCount, 9)..<9 {
            code.i64Const(0)
        }
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_reglist_add", 11)
        code.op(WasmOpcode.drop)
        code.i64Const(0)
    }

    private static func emitFixedReglistAdd(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        kind: Int64,
        values: [Int]
    ) {
        code.i64Const(kind)
        code.i64Const(Int64(values.count))
        for local in values { code.localGet(local) }
        for _ in values.count..<8 { code.i64Const(0) }
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_reglist_add", 11)
        code.op(WasmOpcode.drop)
    }

    static func emitOwnerRegisterBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        kind: Int64
    ) {
        code.localGet(0)
        emitFixedReglistAdd(&code, ctx: ctx, kind: kind, values: [1])
        code.i64Const(0)
    }

    /// The compiler supplies this name only for local/anonymous classes. Keep
    /// it distinct from public KClass metadata and normalize nullable tokens
    /// exactly as the native registry does.
    static func emitKClassCastNameRegistrationBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(1)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(1)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.returnIf(0)
        code.localGet(0)
        code.i64Const(~0x100)
        code.op(WasmOpcode.i64And)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
        code.localSet(2)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.metaRecordCastNameOffset, valueLocal: 1)
        code.i64Const(0)
    }

    static func emitRegisteredKClassCastNameBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(0)
        code.i64Const(~0x100)
        code.op(WasmOpcode.i64And)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record_get", 1)
        code.localTee(1)
        code.i64Truthy()
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.metaRecordCastNameOffset)
        code.localTee(1)
        code.i64Truthy()
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 1, byteOffset: 0)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.localGet(1)
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.elseBranch()
        code.i64Const(0)
        code.end()
    }

    /// Use the qualified name already registered by the ordinary compiler
    /// constructor path, rather than deriving names from a layout or FQN guess.
    static func emitWasmCastQualifiedNameBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(0)
        code.i64Const(~0x100)
        code.op(WasmOpcode.i64And)
        code.localTee(0)
        code.i64Const(2) // String is also represented by a primitive type token.
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "kotlin.String")
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record_get", 1)
        code.localTee(1)
        code.i64Truthy()
        code.openIf()
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.regHeadOffset)
        code.localSet(1)
        emitBeginReglistLoop(&code, entryLocal: 1)
        emitLoadAt(&code, baseLocal: 1, byteOffset: 16)
        code.i64Const(1) // __kk_kclass_register_metadata, first payload is qualifiedName.
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 1, byteOffset: 32)
        code.op(WasmOpcode.return)
        code.end()
        emitEndReglistLoop(&code, entryLocal: 1)
        code.end()
        code.i64Const(0)
    }

    // These masks are the flags payload written by the existing
    // __kk_kclass_register_metadata ABI (CallLowerer+TypeOfAndMetadata).
    static let kclassMetadataFlagMasks: [String: Int64] = [
        "__kk_kclass_is_data": 1 << 0,
        "__kk_kclass_is_sealed": 1 << 1,
        "__kk_kclass_is_value": 1 << 2,
        "__kk_kclass_is_interface": 1 << 3,
        "__kk_kclass_is_object": 1 << 4,
        "__kk_kclass_is_enum": 1 << 5,
        "__kk_kclass_is_abstract": 1 << 7,
        "__kk_kclass_is_final": 1 << 8,
        "__kk_kclass_is_open": 1 << 9,
        "__kk_kclass_is_inner": 1 << 10,
        "__kk_kclass_is_companion": 1 << 11,
        "__kk_kclass_is_fun": 1 << 12,
    ]

    /// Leaves the record kind and payload-arity conjunction on the stack.
    static func emitKClassRegistrationKindAndArityMatch(
        _ code: inout WasmCode, entry: Int, kind: Int64, arity: Int64
    ) {
        emitLoadAt(&code, baseLocal: entry, byteOffset: 16)
        code.i64Const(kind)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: entry, byteOffset: 24)
        code.i64Const(arity)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
    }

    static func emitKClassRegistrationHead(
        _ code: inout WasmCode, ctx: WasmModuleContext, entry: Int, minimumBytes: Int64, missing: Int64
    ) {
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.i64Const(minimumBytes)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.returnIf(missing)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.kclassTypeID)
        code.op(WasmOpcode.i64Ne)
        code.returnIf(missing)
        // KClass metadata is keyed by its exact type token, just like
        // RuntimeKClassBox.metadata. Do not derive flags from names or tags.
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record_get", 1)
        code.localTee(entry)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(missing)
        emitLoadAt(&code, baseLocal: entry, byteOffset: L.regHeadOffset)
        code.localSet(entry)
    }

    static func emitKClassMetadataFlagBody(_ code: inout WasmCode, ctx: WasmModuleContext, mask: Int64) {
        let entry = 1
        emitKClassRegistrationHead(&code, ctx: ctx, entry: entry, minimumBytes: 24, missing: 0)
        emitBeginReglistLoop(&code, entryLocal: entry)
        // reglist_add prepends records, so the first complete metadata row
        // wins (matching register_metadata's last-write-wins registry).
        emitKClassRegistrationKindAndArityMatch(&code, entry: entry, kind: 1, arity: 7)
        code.openIf()
        // Payload a3 at 56 is the flags argument. Other row kinds and
        // incomplete records have no flag payload.
        emitLoadAt(&code, baseLocal: entry, byteOffset: 56)
        code.i64Const(mask)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.i64ExtendFromComparison()
        code.op(WasmOpcode.return)
        code.end()
        emitEndReglistLoop(&code, entryLocal: entry)
        code.i64Const(0)
    }

    static func emitKClassCreateBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let recL = 2, kL = 3
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
        code.localSet(recL)
        emitLoadAt(&code, baseLocal: recL, byteOffset: 24)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(11)
        code.i64Const(L.kclassTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(kL)
        emitStoreAt(&code, baseLocal: kL, byteOffset: 16, valueLocal: 0)
        emitStoreAt(&code, baseLocal: kL, byteOffset: 24, valueLocal: 1)
        emitStoreAtConst(&code, baseLocal: kL, byteOffset: L.kclassArrayComponentOffset, value: 0)
        emitStoreAt(&code, baseLocal: recL, byteOffset: 24, valueLocal: kL)
        code.end()
        emitLoadAt(&code, baseLocal: recL, byteOffset: 24)
    }

    // Internal cache rows reuse the exact token record and cannot collide
    // with positive metadata registration kinds. The ordinary erased box
    // keeps its own s0 slot; specialized-first creation never populates it.
    private static let arrayKClassCacheKind: Int64 = -1

    static func emitKClassCreateArrayBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let record = 3, entry = 4, box = 5
        emitIsComponent(&code, ctx: ctx, local: 2)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_kclass_create", 2)
        code.op(WasmOpcode.return)
        code.end()

        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
        code.localSet(record)
        emitLoadAt(&code, baseLocal: record, byteOffset: L.regHeadOffset)
        code.localSet(entry)
        emitBeginReglistLoop(&code, entryLocal: entry)
        emitLoadAt(&code, baseLocal: entry, byteOffset: 16)
        code.i64Const(arrayKClassCacheKind)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: entry, byteOffset: 24)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        emitLoadAt(&code, baseLocal: entry, byteOffset: 32)
        code.localGet(2)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLoadAt(&code, baseLocal: entry, byteOffset: 40)
        code.op(WasmOpcode.return)
        code.end()
        emitEndReglistLoop(&code, entryLocal: entry)

        code.i64Const(11)
        code.i64Const(L.kclassTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(box)
        emitStoreAt(&code, baseLocal: box, byteOffset: 16, valueLocal: 0)
        emitStoreAt(&code, baseLocal: box, byteOffset: 24, valueLocal: 1)
        emitStoreAt(&code, baseLocal: box, byteOffset: L.kclassArrayComponentOffset, valueLocal: 2)
        code.localGet(record)
        emitFixedReglistAdd(&code, ctx: ctx, kind: arrayKClassCacheKind, values: [2, box])
        code.localGet(box)
    }

    static func emitKTypeOfBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let kL = 4, ktL = 5
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_kclass_create", 2)
        code.localSet(kL)
        emitSmallBoxBody(
            &code, ctx: ctx, typeID: L.ktypeTypeID, slots: 5,
            fields: [16: kL, 24: 2, 32: 3], boxLocal: ktL
        )
    }

    /// Kotlin's STAR projection is a module-local singleton. Both the
    /// public factory and internal typeOf(-1) projections share it.
    static func emitKTypeProjectionStarBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let cached = ctx.module.addGlobal(initialValue: 0, name: "$__kk_ktypeprojection_star_cache")
        code.globalGet(cached)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(4)
        code.i64Const(L.ktypeProjectionTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(0)
        emitStoreAtConst(&code, baseLocal: 0, byteOffset: 16, value: 0)
        emitStoreAtConst(&code, baseLocal: 0, byteOffset: 24, value: -1)
        code.localGet(0)
        code.globalSet(cached)
        code.end()
        code.globalGet(cached)
    }

    static func emitKTypeCreateBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let ktL = 3
        emitSmallBoxBody(
            &code, ctx: ctx, typeID: L.ktypeTypeID, slots: 5,
            fields: [16: 0, 24: 1, 32: 2], boxLocal: ktL
        )
    }

    private static func emitNonStarProjectionGuard(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitBoxReceiverGuard(&code, ctx: ctx, typeID: L.ktypeProjectionTypeID, minimumWords: 4, missing: L.nullSentinel)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.returnIf(L.nullSentinel)
    }

    /// Map internal IN/OUT/INVARIANT ordinals to the Kotlin enum declaration
    /// and return its canonical boxed entry. STAR has no variance.
    static func emitKTypeProjectionVarianceBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        emitNonStarProjectionGuard(&code, ctx: ctx)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.localSet(1)
        // Internal order is IN, OUT, INVARIANT; Kotlin ordinals are
        // INVARIANT, IN, OUT. Unknown internal ordinals default invariant.
        for (internalOrdinal, ordinal, name): (Int64, Int64, String) in [
            (0, 1, "IN"), (1, 2, "OUT"),
        ] {
            code.localGet(1)
            code.i64Const(internalOrdinal)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.i64Const(ordinal)
            emitLiteralString(&code, ctx: ctx, name)
            code.i64Const(Self.stableNominalTypeID("kotlin.reflect.KVariance"))
            emitHelperCall(&code, ctx: ctx, "kk_enum_box_ordinal", 3)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.i64Const(0)
        emitLiteralString(&code, ctx: ctx, "INVARIANT")
        code.i64Const(Self.stableNominalTypeID("kotlin.reflect.KVariance"))
        emitHelperCall(&code, ctx: ctx, "kk_enum_box_ordinal", 3)
    }

    static func emitKTypeWithNullabilityBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let ktL = 2, tmpL = 3
        code.i64Const(5)
        code.i64Const(L.ktypeTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(ktL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(tmpL)
        emitStoreAt(&code, baseLocal: ktL, byteOffset: 16, valueLocal: tmpL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.localSet(tmpL)
        emitStoreAt(&code, baseLocal: ktL, byteOffset: 24, valueLocal: tmpL)
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.localSet(tmpL)
        code.elseBranch()
        code.localGet(1)
        code.localSet(tmpL)
        code.end()
        emitStoreAt(&code, baseLocal: ktL, byteOffset: 32, valueLocal: tmpL)
        code.localGet(ktL)
    }

    /// The public checked constructor accepts a nullable boxed KVariance
    /// and nullable KType, unlike the internal typeOf projection constructor.
    static func emitKTypeProjectionCheckedCreateBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let varianceNull = 2, typeNull = 3, ordinal = 4, box = 5
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.localSet(varianceNull)
        emitIsNullish(&code, local: 1)
        code.i64ExtendFromComparison()
        code.localSet(typeNull)

        // A valid source call boxes KVariance across its nullable ABI.
        // Keep the historical raw ordinal fallback for direct ABI callers;
        // only the actual typed enum tag and class authorize payload loads.
        code.localGet(0)
        code.localSet(ordinal)
        code.localGet(varianceNull)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.globalGet(ctx.heapGlobal)
        code.i64Truthy()
        code.openIf()
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.i64Const(40)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32And)
        code.localGet(0)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.enumEntryTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.i64Const(5)
        code.op(WasmOpcode.i64GeU)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(Self.stableNominalTypeID("kotlin.reflect.KVariance"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(ordinal)
        code.end()
        code.end()
        code.end()
        code.end()
        code.end()
        code.end()

        // Nullable pair validation, preserving the original exception
        // messages and checked thrown channel.
        code.localGet(varianceNull)
        code.localGet(typeNull)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.localGet(varianceNull)
        code.i64Truthy()
        code.openIf(result: .i64)
        emitLiteralString(&code, ctx: ctx, "Star projection must have no type specified.")
        code.elseBranch()
        code.localGet(ordinal)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLiteralString(&code, ctx: ctx, "The projection variance IN requires type to be specified.")
        code.elseBranch()
        code.localGet(ordinal)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLiteralString(&code, ctx: ctx, "The projection variance OUT requires type to be specified.")
        code.elseBranch()
        emitLiteralString(&code, ctx: ctx, "The projection variance INVARIANT requires type to be specified.")
        code.end()
        code.end()
        code.end()
        emitHelperCall(&code, ctx: ctx, "__kk_illegal_argument_exception_new_message", 1)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()

        // Public construction is fresh even for (null,null); the static
        // STAR singleton belongs to the separate internal factory.
        code.localGet(varianceNull)
        code.i64Truthy()
        code.openIf()
        code.i64Const(0)
        code.localSet(1)
        code.i64Const(-1)
        code.localSet(ordinal)
        code.elseBranch()
        code.localGet(ordinal)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        code.localGet(ordinal)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(1)
        code.elseBranch()
        code.i64Const(2)
        code.end()
        code.end()
        code.localSet(ordinal)
        code.end()
        emitSmallBoxBody(
            &code, ctx: ctx, typeID: L.ktypeProjectionTypeID, slots: 4,
            fields: [16: 1, 24: ordinal], boxLocal: box
        )
    }

    static func emitKParameterReflectedTypeBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        set: Bool
    ) {
        let missing = set ? 1 : L.nullSentinel
        // Mirror the Native no-op setter / absent getter for non-KParameter
        // handles before accessing either metadata field.
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64GeU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.i64Const(missing)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.kparameterTypeID)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(missing)
        code.op(WasmOpcode.return)
        code.end()
        if set {
            emitStoreAt(&code, baseLocal: 0, byteOffset: L.kparameterReflectedTypeOffset, valueLocal: 1)
            code.i64Const(1)
        } else {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.kparameterReflectedTypeOffset)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.kparameterReflectedTypeOffset)
            code.end()
        }
    }

    /// Read the existing typed projection (type@16, variance@24).
    /// Native treats the internal -1 variance as STAR regardless of the
    /// stored type, and represents an absent type with the null sentinel.
    static func emitKTypeProjectionTypeBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        emitNonStarProjectionGuard(&code, ctx: ctx)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localTee(1)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.i64Const(L.nullSentinel)
        code.elseBranch()
        code.localGet(1)
        code.end()
    }

    static func emitSmallBoxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        typeID: Int64,
        slots: Int64,
        fields: [Int64: Int],
        boxLocal bxL: Int
    ) {
        code.i64Const(slots)
        code.i64Const(typeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(bxL)
        for (offset, arg) in fields.sorted(by: { $0.key < $1.key }) {
            emitStoreAt(&code, baseLocal: bxL, byteOffset: offset, valueLocal: arg)
        }
        code.localGet(bxL)
    }

    /// `() -> i64` at `boxLocal`: allocate the 7-word LazyImpl-layout box
    /// `{header, initializer@16, mode@24, lock@32, cached@40, computed@48}`
    static func emitLazyFactoryBoxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        boxLocal: Int
    ) {
        let lazyImplTID = Self.stableNominalTypeID("kotlin.LazyImpl")
        let lazyTID = Self.stableNominalTypeID("kotlin.Lazy")
        let anyTID = Self.stableNominalTypeID("kotlin.Any")
        code.i64Const(7)
        code.i64Const(lazyImplTID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(boxLocal)
        code.i64Const(lazyImplTID)
        code.i64Const(lazyTID)
        emitHelperCall(&code, ctx: ctx, "__kk_type_register_iface", 2)
        code.op(WasmOpcode.drop)
        code.i64Const(lazyImplTID)
        code.i64Const(anyTID)
        emitHelperCall(&code, ctx: ctx, "__kk_type_register_super", 2)
        code.op(WasmOpcode.drop)
        code.localGet(boxLocal)
        code.i64Const(lazyTID)
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_iface", 3)
        code.op(WasmOpcode.drop)
        for (methodSlot, helper) in [(0, "kk_lazy_is_initialized"), (1, "kk_lazy_get_value")] {
            code.localGet(boxLocal)
            code.i64Const(0)
            code.i64Const(Int64(methodSlot))
            let fnIndex = ctx.emittedHelperIndex(for: helper, argumentCount: 1)
            code.i64Const(Int64(ctx.module.tableSlot(forFunction: fnIndex)))
            emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_method", 4)
            code.op(WasmOpcode.drop)
        }
    }

    static func emitKTypeParameterCreateBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let recL = 4, tpL = 5
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
        code.localSet(recL)
        emitLoadAt(&code, baseLocal: recL, byteOffset: 24)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(7)
        code.i64Const(L.ktypeParameterTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(tpL)
        emitStoreAt(&code, baseLocal: tpL, byteOffset: 16, valueLocal: 0)
        emitStoreAt(&code, baseLocal: tpL, byteOffset: 24, valueLocal: 1)
        emitStoreAt(&code, baseLocal: tpL, byteOffset: 32, valueLocal: 2)
        emitStoreAt(&code, baseLocal: tpL, byteOffset: 40, valueLocal: 3)
        emitStoreAt(&code, baseLocal: recL, byteOffset: 24, valueLocal: tpL)
        code.end()
        emitLoadAt(&code, baseLocal: recL, byteOffset: 24)
    }

    static func emitKConstructorCreateBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let cL = 7
        code.i64Const(11)
        code.i64Const(L.kconstructorTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(cL)
        emitStoreAt(&code, baseLocal: cL, byteOffset: 16, valueLocal: 0)
        emitStoreAt(&code, baseLocal: cL, byteOffset: 24, valueLocal: 1)
        emitStoreAt(&code, baseLocal: cL, byteOffset: 32, valueLocal: 2)
        emitStoreAt(&code, baseLocal: cL, byteOffset: 40, valueLocal: 3)
        emitStoreAt(&code, baseLocal: cL, byteOffset: 48, valueLocal: 4)
        emitStoreAt(&code, baseLocal: cL, byteOffset: 56, valueLocal: 5)
        emitStoreAt(&code, baseLocal: cL, byteOffset: 64, valueLocal: 6)
        code.localGet(6)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.localGet(6)
        emitFixedReglistAdd(&code, ctx: ctx, kind: 17, values: [cL])
        code.end()
        code.localGet(cL)
    }

    static func emitKConstructorSetParameterTypeBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        code.localGet(0)
        emitFixedReglistAdd(&code, ctx: ctx, kind: 18, values: [1, 2])
        code.i64Const(0)
    }

    static func emitEnumBoxOrdinalBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let bL = 3, record = 4, node = 5
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        // A record's independent enum-box list is keyed by the exact class
        // ID, and each node owns one original ordinal's typed entry box.
        // Do not derive identity from names or scalar/pointer bit patterns.
        code.localGet(2)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
        code.localSet(record)
        emitLoadAt(&code, baseLocal: record, byteOffset: L.metaRecordEnumBoxHeadOffset)
        code.localSet(node)
        code.openBlock()
        code.openLoop()
        code.localGet(node)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        emitLoadAt(&code, baseLocal: node, byteOffset: 0)
        code.localSet(bL)
        emitLoadAt(&code, baseLocal: bL, byteOffset: 16)
        code.localGet(0)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(bL)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: node, byteOffset: 8)
        code.localSet(node)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(5)
        code.i64Const(L.enumEntryTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(bL)
        emitStoreAt(&code, baseLocal: bL, byteOffset: 16, valueLocal: 0)
        emitStoreAt(&code, baseLocal: bL, byteOffset: 24, valueLocal: 1)
        emitStoreAt(&code, baseLocal: bL, byteOffset: 32, valueLocal: 2)
        // Separate cache node: do not change the public enum entry layout.
        code.i64Const(16)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(node)
        emitStoreAt(&code, baseLocal: node, byteOffset: 0, valueLocal: bL)
        code.localGet(node)
        code.op(WasmOpcode.i32WrapI64)
        emitLoadAt(&code, baseLocal: record, byteOffset: L.metaRecordEnumBoxHeadOffset)
        code.i64Store(offset: 8)
        emitStoreAt(&code, baseLocal: record, byteOffset: L.metaRecordEnumBoxHeadOffset, valueLocal: node)
        code.localGet(bL)
    }

    static func emitEnumRegisterValuesBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        emitObjectOverrideRegisterBody(&code, ctx: ctx, slotOffset: 40, recordLocal: 3)
    }

    static func emitEnumValuesForTokenBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let array = 1
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record_get", 1)
        code.localTee(array)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        // Match the native invariant: only an enum with registered values
        // can materialize a reified array. Never substitute an empty array.
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: array, byteOffset: 40)
        code.localTee(array)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(array)
        emitLoadAt(&code, baseLocal: array, byteOffset: L.metaOffset)
        code.localGet(0)
        // The registered nominal token packs its class ID above the low
        // nine kind/nullability bits (same encoding as the Wasm is check).
        code.i64Const(9)
        code.op(WasmOpcode.i64ShrU)
        emitHelperCall(&code, ctx: ctx, "__kk_enum_make_values_array", 3)
    }

    private static func emitEnumSafeCount(_ code: inout WasmCode, safeLocal: Int) {
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.end()
        code.localSet(safeLocal)
        code.localGet(1)
        code.localGet(safeLocal)
        code.op(WasmOpcode.i64LtS)
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64GeS)
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.localGet(1)
        code.localSet(safeLocal)
        code.end()
    }

    static func emitEnumMakeValuesArrayBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let safeL = 3, arrL = 4, iL = 5
        emitEnumSafeCount(&code, safeLocal: safeL)
        code.localGet(safeL)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.i64Const(stableNominalTypeID("kotlin.Array"))
        emitHelperCall(&code, ctx: ctx, "kk_array_tag_type", 2)
        code.localSet(arrL)
        code.localGet(2)
        code.i64Truthy()
        code.openIf()
        code.localGet(arrL)
        code.localGet(2)
        code.i64Const(9)
        code.op(WasmOpcode.i64Shl)
        code.i64Const(6)
        code.op(WasmOpcode.i64Or)
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "__kk_array_component_type", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_array_tag_component", 2)
        code.op(WasmOpcode.drop)
        code.end()
        code.i64Const(0)
        code.localSet(iL)
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.localSet(safeL)
        code.end()
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(safeL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(arrL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.i64Store(offset: 0)
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.localGet(arrL)
    }

    static func emitEnumEntriesFromArrayBody(
        _ code: inout WasmCode, ctx: WasmModuleContext
    ) {
        let count = 1, box = 2
        // The source contract passes Array<E>. Preserve its existing boxed
        // entries and share the backing storage, without keying a cache by
        // class token or interpreting raw enum ordinals. Invalid nullable
        // raw inputs produce the same empty view as the native bridge.
        code.i64Const(0)
        code.localSet(count)
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.arrayTypeID)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.Array"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.localSet(count)
        code.elseBranch()
        code.i64Const(0)
        code.localSet(0)
        code.end()
        code.elseBranch()
        code.i64Const(0)
        code.localSet(0)
        code.end()
        emitEnumEntriesListViewBody(
            &code, ctx: ctx, arrayLocal: 0, countLocal: count, objectLocal: box
        )
        code.localGet(box)
    }

    private static func emitEnumEntriesListViewBody(
        _ code: inout WasmCode, ctx: WasmModuleContext,
        arrayLocal: Int, countLocal: Int, objectLocal: Int
    ) {
        emitListBoxBody(
            &code, ctx: ctx, typeID: L.listTypeID, readOnly: true,
            arrayLocal: arrayLocal, countLocal: countLocal, objectLocal: objectLocal
        )
        // The EnumEntries check uses this flag, not a scalar value heuristic.
        emitAddress(&code, baseLocal: objectLocal, byteOffset: L.listFlagsOffset)
        emitLoadAt(&code, baseLocal: objectLocal, byteOffset: L.listFlagsOffset)
        code.i64Const(L.enumEntriesListFlag)
        code.op(WasmOpcode.i64Or)
        code.i64Store(offset: 0)
    }

    static func emitEnumMakeEntriesListCachedBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let recL = argumentCount, boxL = argumentCount + 1
        let safeL = argumentCount + 2, arrL = argumentCount + 3
        code.localGet(2)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
        code.localSet(recL)
        emitLoadAt(&code, baseLocal: recL, byteOffset: L.metaRecordEnumEntriesOffset)
        code.localTee(boxL)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitEnumSafeCount(&code, safeLocal: safeL)
        code.localGet(0)
        code.localSet(arrL)
        emitEnumEntriesListViewBody(
            &code, ctx: ctx, arrayLocal: arrL, countLocal: safeL, objectLocal: boxL
        )
        emitStoreAt(&code, baseLocal: recL, byteOffset: L.metaRecordEnumEntriesOffset, valueLocal: boxL)
        code.end()
        code.localGet(boxL)
    }

    /// the fn table-slot into `record(key)` at `slotOffset` (s0=24,
    /// s1=32, s2=40).
    static func emitObjectOverrideRegisterBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        slotOffset: Int64,
        recordLocal recL: Int = 2
    ) {
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
        code.localSet(recL)
        emitStoreAt(&code, baseLocal: recL, byteOffset: slotOffset, valueLocal: 1)
        code.i64Const(0)
    }

    static func emitMutableMapPutAllBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let itL = argumentCount, kL = argumentCount + 1, vL = argumentCount + 2
        func returnIfThrown(_ code: inout WasmCode) {
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        let entryL = argumentCount + 3, methodL = argumentCount + 4
        for map in 0 ... 1 {
            code.localGet(map)
            emitHelperCall(&code, ctx: ctx, "__kk_hash_map_storage", 1)
            code.localSet(map)
        }
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.typeIDOffset)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_class_prefix", 1)
        code.i64Const(mapBackingClassPrefix)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_map_entries_checked", 1)
        returnIfThrown(&code)
        emitHelperCall(&code, ctx: ctx, "kk_iterable_iterator", 1)
        returnIfThrown(&code)
        code.localSet(itL)
        code.openBlock()
        code.openLoop()
        code.localGet(itL)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
        returnIfThrown(&code)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(itL)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_next", 1)
        returnIfThrown(&code)
        code.localSet(entryL)
        for (slot, target) in [(Int64(0), kL), (Int64(1), vL)] {
            emitUnaryInterfaceCall(
                &code, ctx: ctx, interfaceName: "kotlin.collections.Map.Entry", methodSlot: slot,
                methodLocal: methodL, receiverLocal: entryL
            )
            returnIfThrown(&code)
            code.localSet(target)
        }
        code.localGet(0)
        code.localGet(kL)
        code.localGet(vL)
        emitHelperCall(&code, ctx: ctx, "__kk_mutable_map_put", 3)
        code.op(WasmOpcode.drop)
        returnIfThrown(&code)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_map_iterator", 1)
        code.localSet(itL)
        code.openBlock()
        code.openLoop()
        code.localGet(itL)
        emitHelperCall(&code, ctx: ctx, "__kk_map_iterator_hasNext", 1)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(itL)
        emitHelperCall(&code, ctx: ctx, "__kk_map_iterator_next", 1)
        code.localSet(kL)
        returnIfThrown(&code)
        code.localGet(1)
        code.localGet(kL)
        emitHelperCall(&code, ctx: ctx, "__kk_map_get", 2)
        code.localSet(vL)
        returnIfThrown(&code)
        code.localGet(0)
        code.localGet(kL)
        code.localGet(vL)
        emitHelperCall(&code, ctx: ctx, "__kk_mutable_map_put", 3)
        code.op(WasmOpcode.drop)
        returnIfThrown(&code)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(0)
    }

    static func emitDataClassRegisterBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int,
        withMask: Bool
    ) {
        let recL = argumentCount, tmpL = argumentCount + 1
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
        code.localSet(recL)
        emitLoadAt(&code, baseLocal: recL, byteOffset: 48)
        code.i64Const(L.dataClassMarkerBit)
        if withMask {
            code.op(WasmOpcode.i64And)
            code.localGet(1)
        }
        code.op(WasmOpcode.i64Or)
        code.localSet(tmpL)
        emitStoreAt(&code, baseLocal: recL, byteOffset: 48, valueLocal: tmpL)
        code.i64Const(0)
    }
}
