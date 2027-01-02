extension WasmRuntimeHelpers {
    static let arrayPrefixBytes: Int64 = 8
    static let arrayOwnerOffset = L.typeIDOffset - arrayPrefixBytes
    private static let arrayComponentOffset = arrayOwnerOffset + 4

    private enum Component {
        static let typeID: Int64 = -9_043
        static let classifier: Int64 = 0
        static let element: Int64 = 8
        static let size: Int64 = 16
        static let arrayToken = (stableNominalTypeID("kotlin.Array") << 9) | 6
    }

    private static func emitHeapRecordCheck(
        _ code: inout WasmCode, ctx: WasmModuleContext, local: Int, size: Int64, typeID: Int64,
        header: Int64 = 16
    ) {
        emitIsHeapObject(&code, ctx: ctx, valueLocal: local)
        code.localGet(local)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(header)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64GeU)
        code.op(WasmOpcode.i32And)
        code.localGet(local)
        code.i64Const(size)
        code.op(WasmOpcode.i64Add)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i32)
        emitLoadAt(&code, baseLocal: local, byteOffset: L.typeIDOffset)
        code.i64Const(typeID)
        code.op(WasmOpcode.i64Eq)
        code.elseBranch()
        code.i32Const(0)
        code.end()
    }

    static func emitIsComponent(_ code: inout WasmCode, ctx: WasmModuleContext, local: Int) {
        emitHeapRecordCheck(
            &code, ctx: ctx, local: local, size: Component.size, typeID: Component.typeID
        )
    }

    private static func emitIsReferenceArray(_ code: inout WasmCode, ctx: WasmModuleContext, local: Int) {
        emitHeapRecordCheck(
            &code, ctx: ctx, local: local, size: 8, typeID: stableNominalTypeID("kotlin.Array"),
            header: -arrayOwnerOffset
        )
        code.openIf(result: .i32)
        emitAddress(&code, baseLocal: local, byteOffset: arrayOwnerOffset)
        code.i32Load(offset: 0, align: 2)
        code.localGet(local)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Eq)
        code.elseBranch()
        code.i32Const(0)
        code.end()
    }

    private static func emitLoadArrayComponent(_ code: inout WasmCode, array: Int) {
        emitAddress(&code, baseLocal: array, byteOffset: arrayComponentOffset)
        code.i32Load(offset: 0, align: 2)
    }

    static func emitCopyArrayType(
        _ code: inout WasmCode, ctx: WasmModuleContext, source: Int, result: Int
    ) {
        emitAddress(&code, baseLocal: result, byteOffset: L.typeIDOffset)
        emitLoadAt(&code, baseLocal: source, byteOffset: L.typeIDOffset)
        code.i64Store(offset: 0)
        emitIsReferenceArray(&code, ctx: ctx, local: source)
        code.openIf()
        emitAddress(&code, baseLocal: result, byteOffset: arrayComponentOffset)
        emitLoadArrayComponent(&code, array: source)
        code.i32Store(offset: 0, align: 2)
        code.end()
    }

    static func emitArrayTagComponentBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitIsReferenceArray(&code, ctx: ctx, local: 0)
        emitIsComponent(&code, ctx: ctx, local: 1)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLoadArrayComponent(&code, array: 0)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        emitAddress(&code, baseLocal: 0, byteOffset: arrayComponentOffset)
        code.localGet(1)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store(offset: 0, align: 2)
        code.end()
        code.end()
        code.localGet(0)
    }

    static func emitArrayComponentTypeBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let head = ctx.module.addGlobal(initialValue: 0, name: "$__kk_array_component_head")
        let record = 2
        code.localGet(0)
        code.i64Const(~0x100)
        code.op(WasmOpcode.i64And)
        code.localTee(0)
        code.i64Const(0xFF)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(0)
        code.localGet(0)
        code.i64Const(Component.arrayToken)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitIsComponent(&code, ctx: ctx, local: 1)
        code.op(WasmOpcode.i32Eqz)
        code.returnIf(0)
        code.elseBranch()
        code.localGet(1)
        code.i64Truthy()
        code.returnIf(0)
        code.end()

        code.globalGet(head)
        code.localSet(record)
        code.openBlock()
        code.openLoop()
        code.localGet(record)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        emitLoadAt(&code, baseLocal: record, byteOffset: Component.classifier)
        code.localGet(0)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: record, byteOffset: Component.element)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.localGet(record)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: record, byteOffset: L.metaOffset)
        code.localSet(record)
        code.br(0)
        code.end()
        code.end()

        code.i64Const(Component.size)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(record)
        emitStoreAtConst(&code, baseLocal: record, byteOffset: L.typeIDOffset, value: Component.typeID)
        emitStoreAt(&code, baseLocal: record, byteOffset: Component.classifier, valueLocal: 0)
        emitStoreAt(&code, baseLocal: record, byteOffset: Component.element, valueLocal: 1)
        emitAddress(&code, baseLocal: record, byteOffset: L.metaOffset)
        code.globalGet(head)
        code.i64Store(offset: 0)
        code.localGet(record)
        code.globalSet(head)
        code.localGet(record)
    }

    static func emitArrayComponentElementBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitIsComponent(&code, ctx: ctx, local: 0)
        code.op(WasmOpcode.i32Eqz)
        code.returnIf(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: Component.element)
    }

    static func emitArrayComponentAssignableBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let source = 2, target = 3
        emitIsComponent(&code, ctx: ctx, local: 1)
        code.op(WasmOpcode.i32Eqz)
        code.returnIf(0)

        code.openLoop()
        emitLoadAt(&code, baseLocal: 1, byteOffset: Component.classifier)
        code.localTee(target)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.returnIf(1)
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(0)
        code.localGet(0)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.returnIf(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: Component.classifier)
        code.localTee(source)
        code.i64Const(Component.arrayToken)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(target)
        code.i64Const(Component.arrayToken)
        code.op(WasmOpcode.i64Ne)
        code.returnIf(0)
        for local in 0...1 {
            emitLoadAt(&code, baseLocal: local, byteOffset: Component.element)
            code.localSet(local)
        }
        code.br(1)
        code.end()
        code.end()

        code.localGet(target)
        code.i64Const(0xFF)
        code.op(WasmOpcode.i64And)
        code.i64Const(6)
        code.op(WasmOpcode.i64Ne)
        code.returnIf(0)
        code.localGet(target)
        code.i64Const(9)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(target)
        for (types, name): ([Int64], String) in [
            ([2], "kotlin.CharSequence"),
            ([3, 11, 12, 13, 16, 17], "kotlin.Number"),
            ([2, 3, 4, 7, 8, 9, 10, 11, 12, 13, 14, 16, 17], "kotlin.Comparable"),
        ] {
            code.equalsAny(source, types)
            code.localGet(target)
            code.i64Const(stableNominalTypeID(name))
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32And)
            code.returnIf(1)
        }
        code.openBlock()
        code.localGet(source)
        code.i64Const(0xFF)
        code.op(WasmOpcode.i64And)
        code.i64Const(6)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(source)
        code.i64Const(9)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(source)
        code.br(1)
        code.end()
        for (base, name): (Int64, String) in [
            (1, "Any"), (2, "String"), (3, "Int"), (4, "Boolean"), (7, "UInt"),
            (8, "ULong"), (9, "UByte"), (10, "UShort"), (11, "Long"), (12, "Double"),
            (13, "Float"), (14, "Char"), (15, "Unit"), (16, "Byte"), (17, "Short"),
        ] {
            code.localGet(source)
            code.i64Const(base)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.i64Const(stableNominalTypeID("kotlin.\(name)"))
            code.localSet(source)
            code.br(1)
            code.end()
        }
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(source)
        code.localGet(target)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_is_assignable", 2)
    }

    static func emitKTypeComponentBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let classifier = 2, token = 3, element = 4, first = 5

        func loadFirst(of local: Int, at offset: Int64) {
            emitLoadAt(&code, baseLocal: local, byteOffset: offset)
            code.localSet(first)
            emitHeapRecordCheck(&code, ctx: ctx, local: first, size: 32, typeID: L.listTypeID)
            emitHeapRecordCheck(&code, ctx: ctx, local: first, size: 32, typeID: L.arrayListTypeID)
            code.op(WasmOpcode.i32Or)
            code.openIf()
            emitLoadAt(&code, baseLocal: first, byteOffset: L.listCountOffset)
            code.i64Truthy()
            code.openIf()
            code.localGet(first)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_list_get", 2)
            code.localSet(first)
            code.end()
            code.end()
        }

        func descend() {
            code.localGet(1)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_ktype_component", 2)
        }

        func anyComponent() {
            code.i64Const(1)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_array_component_type", 2)
        }

        code.localGet(1)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(0)
        emitHeapRecordCheck(&code, ctx: ctx, local: 0, size: 40, typeID: L.ktypeTypeID)
        code.op(WasmOpcode.i32Eqz)
        code.returnIf(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(classifier)
        emitHeapRecordCheck(&code, ctx: ctx, local: classifier, size: 24, typeID: L.kclassTypeID)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        emitHeapRecordCheck(&code, ctx: ctx, local: classifier, size: 56, typeID: L.ktypeParameterTypeID)
        code.openIf()
        loadFirst(of: classifier, at: 48)
        emitHeapRecordCheck(&code, ctx: ctx, local: first, size: 40, typeID: L.ktypeTypeID)
        code.openIf()
        code.localGet(first)
        descend()
        code.op(WasmOpcode.return)
        code.end()
        code.end()
        anyComponent()
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: classifier, byteOffset: 16)
        code.i64Const(~0x100)
        code.op(WasmOpcode.i64And)
        code.localTee(token)
        code.i64Const(Component.arrayToken)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        anyComponent()
        code.localSet(element)
        loadFirst(of: 0, at: 24)
        emitHeapRecordCheck(&code, ctx: ctx, local: first, size: 32, typeID: L.ktypeProjectionTypeID)
        code.openIf()
        emitLoadAt(&code, baseLocal: first, byteOffset: 24)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        emitLoadAt(&code, baseLocal: first, byteOffset: 16)
        code.i64Truthy()
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLoadAt(&code, baseLocal: first, byteOffset: 16)
        descend()
        code.localSet(element)
        code.end()
        code.end()
        code.end()
        code.localGet(token)
        code.localGet(element)
        emitHelperCall(&code, ctx: ctx, "__kk_array_component_type", 2)
    }

    static func emitKClassIsInstanceBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let component = 2
        // Native returns false for a non-KClass receiver, and checks the
        // stored token before applying the optional reference-array constraint.
        emitBoxReceiverGuard(&code, ctx: ctx, typeID: L.kclassTypeID, minimumWords: 11, missing: 0)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitHelperCall(&code, ctx: ctx, "kk_op_is", 2)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.kclassArrayComponentOffset)
        code.localTee(component)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(1)
        emitIsReferenceArray(&code, ctx: ctx, local: 1)
        code.op(WasmOpcode.i32Eqz)
        code.returnIf(0)
        emitLoadArrayComponent(&code, array: 1)
        code.i64ExtendFromComparison()
        code.localGet(component)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_array_component_assignable", 2)
    }

    static func emitArrayOpCastBody(_ code: inout WasmCode, ctx: WasmModuleContext, safe: Bool) {
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "kk_op_is", 2)
        code.op(WasmOpcode.i64Eqz)
        emitIsNullish(&code, local: 0)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, safe ? "kk_op_safe_cast" : "kk_op_cast", 2)
        code.op(WasmOpcode.return)
        code.end()
        emitIsReferenceArray(&code, ctx: ctx, local: 0)
        code.openIf()
        emitLoadArrayComponent(&code, array: 0)
        code.i64ExtendFromComparison()
        code.localGet(2)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_array_component_assignable", 2)
        code.i64Truthy()
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        code.end()
        if safe {
            code.i64Const(L.nullSentinel)
        } else {
            emitLiteralString(&code, ctx: ctx, "value cannot be cast to the requested type")
            emitThrow(&code, ctx: ctx, ctorName: "__kk_class_cast_exception_new_message")
        }
    }
}
