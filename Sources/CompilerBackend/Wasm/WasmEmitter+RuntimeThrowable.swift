import Foundation
import CompilerCore
import RuntimeABI

extension WasmRuntimeHelpers {
    enum ThrowableHelperKind {
        case ctor(fqName: String, messageArg: Int?, causeArg: Int?)
        case message
        case setMessage
        case cause
        case setCause
        /// `__kk_throwable_initCause(obj, cause)` — JVM-guarded initCause on
        /// the native runtime; the wasm MVP has no initialized flag, so this
        /// stores the cause like `setCause` and returns the receiver.
        case initCause
        case adoptCause
        case toString
        case suppressedRaw
        case suppressedList
        case appendSuppressed
        case rawStackFrames
        case setOptions
    }

    private static let throwableMessageSlotOffset: Int64 = -48
    private static let throwableCauseSlotOffset: Int64 = -40
    private static let throwableFqNameSlotOffset: Int64 = -32
    private static let throwableSuppressedSlotOffset: Int64 = -24
    static let throwablePrefixBytes: Int64 = 32
    private static let throwableSuppressedCapacity: Int64 = 8

    private static let throwableTypeByCalleePrefix: [(prefix: String, fqName: String)] = [
        ("__kk_throwable", "kotlin.Throwable"),
        ("kk_throwable", "kotlin.Throwable"),
        ("__kk_error", "kotlin.Error"),
        ("__kk_exception", "kotlin.Exception"),
        ("__kk_runtime_exception", "kotlin.RuntimeException"),
        ("__kk_illegal_argument_exception", "kotlin.IllegalArgumentException"),
        ("__kk_illegal_state_exception", "kotlin.IllegalStateException"),
        ("__kk_index_out_of_bounds_exception", "kotlin.IndexOutOfBoundsException"),
        ("__kk_array_index_out_of_bounds_exception", "kotlin.ArrayIndexOutOfBoundsException"),
        ("__kk_string_index_out_of_bounds_exception", "java.lang.StringIndexOutOfBoundsException"),
        ("__kk_null_pointer_exception", "kotlin.NullPointerException"),
        ("__kk_class_cast_exception", "kotlin.ClassCastException"),
        ("__kk_type_cast_exception", "kotlin.TypeCastException"),
        ("__kk_arithmetic_exception", "kotlin.ArithmeticException"),
        ("__kk_number_format_exception", "kotlin.NumberFormatException"),
        ("__kk_no_when_branch_matched_exception", "kotlin.NoWhenBranchMatchedException"),
        ("__kk_uninitialized_property_access_exception", "kotlin.UninitializedPropertyAccessException"),
        ("__kk_assertion_error", "kotlin.AssertionError"),
        ("__kk_concurrent_modification_exception", "kotlin.ConcurrentModificationException"),
        ("__kk_unsupported_operation_exception", "kotlin.UnsupportedOperationException"),
        ("__kk_no_such_element_exception", "kotlin.NoSuchElementException"),
        ("kk_negative_array_size_exception", "kotlin.NegativeArraySizeException"),
        ("__kk_negative_array_size_exception", "kotlin.NegativeArraySizeException"),
        ("__kk_not_implemented_error", "kotlin.NotImplementedError"),
        ("__kk_out_of_memory_error", "kotlin.OutOfMemoryError"),
        ("__kk_stack_overflow_error", "kotlin.StackOverflowError"),
        ("__kk_cancellation_exception", "kotlin.coroutines.cancellation.CancellationException"),
        ("__kk_closed_receive_channel_exception", "kotlinx.coroutines.channels.ClosedReceiveChannelException"),
        ("__kk_closed_send_channel_exception", "kotlinx.coroutines.channels.ClosedSendChannelException"),
        ("__kk_invalid_mutability_exception", "kotlin.native.concurrent.InvalidMutabilityException"),
        ("__kk_invalid_parameter_exception", "kotlin.InvalidParameterException"),
        ("__kk_kotlin_nothing_value_exception", "kotlin.KotlinNothingValueException"),
    ]

    private static let throwableHierarchyEdges: [(child: String, parent: String)] = [
        ("kotlin.Error", "kotlin.Throwable"),
        ("kotlin.Exception", "kotlin.Throwable"),
        ("kotlin.RuntimeException", "kotlin.Exception"),
        ("kotlin.AssertionError", "kotlin.Error"),
        ("kotlin.NotImplementedError", "kotlin.Error"),
        ("kotlin.OutOfMemoryError", "kotlin.Error"),
        ("kotlin.StackOverflowError", "kotlin.Error"),
        ("kotlin.IllegalArgumentException", "kotlin.RuntimeException"),
        ("kotlin.IllegalStateException", "kotlin.RuntimeException"),
        ("kotlin.IndexOutOfBoundsException", "kotlin.RuntimeException"),
        ("kotlin.ArrayIndexOutOfBoundsException", "kotlin.IndexOutOfBoundsException"),
        ("java.lang.StringIndexOutOfBoundsException", "kotlin.IndexOutOfBoundsException"),
        ("kotlin.NullPointerException", "kotlin.RuntimeException"),
        ("kotlin.ClassCastException", "kotlin.RuntimeException"),
        ("kotlin.TypeCastException", "kotlin.ClassCastException"),
        ("kotlin.ArithmeticException", "kotlin.RuntimeException"),
        ("kotlin.NumberFormatException", "kotlin.IllegalArgumentException"),
        ("kotlin.NoWhenBranchMatchedException", "kotlin.RuntimeException"),
        ("kotlin.UninitializedPropertyAccessException", "kotlin.RuntimeException"),
        ("kotlin.ConcurrentModificationException", "kotlin.RuntimeException"),
        ("kotlin.UnsupportedOperationException", "kotlin.RuntimeException"),
        ("kotlin.NoSuchElementException", "kotlin.RuntimeException"),
        ("kotlin.NegativeArraySizeException", "kotlin.RuntimeException"),
        ("kotlin.coroutines.cancellation.CancellationException", "kotlin.IllegalStateException"),
        ("kotlin.native.concurrent.InvalidMutabilityException", "kotlin.RuntimeException"),
        ("kotlin.InvalidParameterException", "kotlin.IllegalArgumentException"),
        ("kotlin.KotlinNothingValueException", "kotlin.RuntimeException"),
    ]

    static func throwableHelperKind(for name: String) -> ThrowableHelperKind? {
        switch name {
        case "__kk_array_store_exception_new":
            return .ctor(fqName: "java.lang.ArrayStoreException", messageArg: nil, causeArg: nil)
        case "__kk_array_store_exception_new_message":
            return .ctor(fqName: "java.lang.ArrayStoreException", messageArg: 0, causeArg: nil)
        case "__kk_jdbc_sql_exception_new":
            return .ctor(fqName: "java.sql.SQLException", messageArg: nil, causeArg: nil)
        case "__kk_jdbc_sql_exception_new_message":
            return .ctor(fqName: "java.sql.SQLException", messageArg: 0, causeArg: nil)
        case "$__kk_wasm_io_exception_new_message":
            return .ctor(fqName: "kotlinx.io.IOException", messageArg: 0, causeArg: nil)
        case "$__kk_wasm_malformed_input_exception_new_message":
            return .ctor(fqName: "java.nio.charset.MalformedInputException", messageArg: 0, causeArg: nil)
        case "__kk_throwable_message", "__kkThrowableMessage": return .message
        case "__kk_throwable_setMessage", "__kkThrowableSetMessage": return .setMessage
        case "__kk_throwable_cause", "__kkThrowableCause": return .cause
        case "__kk_throwable_setCause", "__kkThrowableSetCause": return .setCause
        case "__kk_throwable_initCause", "__kkThrowableInitCause": return .initCause
        case "__kk_throwable_adoptCause", "__kkThrowableAdoptCause": return .adoptCause
        case "__kk_throwable_toString", "__kkThrowableToString": return .toString
        case "__kk_throwable_suppressedRaw", "__kkThrowableSuppressedRaw": return .suppressedRaw
        case "__kk_throwable_suppressed_list": return .suppressedList
        case "__kk_throwable_appendSuppressed", "__kkThrowableAppendSuppressed": return .appendSuppressed
        case "__kk_throwable_rawStackFrames", "__kkThrowableRawStackFrames": return .rawStackFrames
        case "__kk_throwable_set_options", "__kkThrowableSetOptions": return .setOptions
        default: break
        }
        // Suffixes carry the argument layout; check longest first.
        let suffixes: [(String, message: Int?, cause: Int?)] = [
            ("_new_message_cause", 0, 1),
            ("_new_with_cause", 0, 1),
            ("_new_cause", nil, 0),
            ("_new_message", 0, nil),
            ("_new", 0, nil),
        ]
        for (suffix, message, cause) in suffixes where name.hasSuffix(suffix) {
            let prefix = String(name.dropLast(suffix.count))
            guard let pair = throwableTypeByCalleePrefix.first(where: { $0.prefix == prefix }) else {
                return nil
            }
            return .ctor(fqName: pair.fqName, messageArg: message, causeArg: cause)
        }
        return nil
    }

    static func emitStoreThrowableName(_ code: inout WasmCode, objectLocal: Int, nameLocal: Int) {
        emitStoreAt(&code, baseLocal: objectLocal, byteOffset: throwableFqNameSlotOffset, valueLocal: nameLocal)
    }

    static func emitThrowableNewBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitCheckedAllocationWordBytes(&code)
        code.i64Const(throwablePrefixBytes)
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.i64Const(throwablePrefixBytes)
        code.op(WasmOpcode.i64Add)
        code.localSet(2)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.typeIDOffset, valueLocal: 1)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.metaOffset, valueLocal: 0)
        code.localGet(2)
    }

    static func emitThrowableClassNameBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let classes = throwableClasses(ctx: ctx)
        func search(_ range: Range<Int>) {
            guard range.count > 4 else {
                for entry in classes[range] {
                    code.localGet(0)
                    code.i64Const(entry.classID)
                    code.op(WasmOpcode.i64Eq)
                    code.openIf()
                    emitLiteralString(&code, ctx: ctx, entry.name)
                    code.op(WasmOpcode.return)
                    code.end()
                }
                return
            }
            let middle = range.lowerBound + range.count / 2
            code.localGet(0)
            code.i64Const(classes[middle].classID)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            search(range.lowerBound ..< middle)
            code.end()
            search(middle ..< range.upperBound)
        }
        search(classes.indices)
        code.i64Const(0)
    }

    private static func throwableClasses(ctx: WasmModuleContext) -> [(classID: Int64, name: String)] {
        guard let symbols = ctx.symbols,
              let throwable = symbols.lookup(fqName: ["kotlin", "Throwable"].map(ctx.interner.intern))
        else { return [] }
        var derives: [SymbolID: Bool] = [throwable: true]
        func isThrowable(_ symbol: SymbolID) -> Bool {
            if let known = derives[symbol] { return known }
            derives[symbol] = false
            let result = symbols.directSupertypes(for: symbol).contains(where: isThrowable)
            derives[symbol] = result
            return result
        }
        var names: [Int64: String] = [:]
        for symbol in symbols.allSymbols()
        where (symbol.kind == .class || symbol.kind == .object) && isThrowable(symbol.id) {
            let components = symbol.fqName.map(ctx.interner.resolve)
            names[stableNominalTypeID(components.joined(separator: "."))] = runtimeJVMExceptionFQName(
                from: jvmBinaryName(of: symbol.id, components: components, symbols: symbols)
            )
        }
        return names.sorted { $0.key < $1.key }.map { (classID: $0.key, name: $0.value) }
    }

    private static func jvmBinaryName(of symbol: SymbolID, components: [String], symbols: SymbolTable) -> String {
        var classDepth = 1
        var parent = symbols.parentSymbol(for: symbol)
        while let current = parent,
              let kind = symbols.symbol(current)?.kind,
              kind == .class || kind == .object || kind == .interface || kind == .enumClass {
            classDepth += 1
            parent = symbols.parentSymbol(for: current)
        }
        let packageName = components.dropLast(classDepth).map { $0 + "." }.joined()
        return packageName + components.suffix(classDepth).joined(separator: "$")
    }

    // Throwable object slots are zero-initialized, while nullable source
    // properties use the canonical null sentinel at the ABI boundary.
    // Preserve a real empty String and every non-null cause unchanged.
    private static func emitNullableThrowableField(_ code: inout WasmCode, offset: Int64) {
        emitIsNullish(&code, local: 0)
        code.openIf(result: .i64)
        code.i64Const(L.nullSentinel)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
        code.localTee(1)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.i64Const(L.nullSentinel)
        code.elseBranch()
        code.localGet(1)
        code.end()
        code.end()
    }

    static func emittedThrowableBody(
        for name: String,
        argumentCount: Int,
        context ctx: WasmModuleContext
    ) -> WasmFunctionBody? {
        guard let kind = throwableHelperKind(for: name) else { return nil }
        var code = WasmCode()
        var extraLocals = 1
        switch kind {
        case let .ctor(fqName, messageArg, causeArg):
            // Materialize the superclass edges this type can be checked
            // against — user classes do this in their ctor callables, but an
            // intrinsic ctor has no lowered body to carry the registrations.
            let edgeHelper = ctx.emittedHelperIndex(
                for: "kk_type_register_super",
                argumentCount: 2
            )
            let ioEdges = fqName == "kotlinx.io.IOException" ? [
                ("kotlinx.io.IOException", "java.io.IOException"),
                ("java.io.IOException", "kotlin.Exception"),
            ] : []
            let codingEdges = fqName == "java.nio.charset.MalformedInputException" ? [
                ("java.nio.charset.MalformedInputException", "java.nio.charset.CharacterCodingException"),
                ("java.nio.charset.CharacterCodingException", "kotlin.text.CharacterCodingException"),
                ("kotlin.text.CharacterCodingException", "kotlin.Exception"),
            ] : []
            let platformEdges: [(String, String)]
            switch fqName {
            case "java.lang.ArrayStoreException":
                platformEdges = [("java.lang.ArrayStoreException", "kotlin.RuntimeException")]
            case "java.sql.SQLException":
                platformEdges = [("java.sql.SQLException", "kotlin.Exception")]
            default:
                platformEdges = []
            }
            emitTypeEdges(
                &code, edgeHelper: edgeHelper,
                edges: throwableHierarchyEdges + ioEdges + codingEdges + platformEdges
            )
            code.i64Const(2)
            code.i64Const(stableNominalTypeID(fqName))
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_throwable_new", 2)
            code.localSet(argumentCount)
            emitAddress(&code, baseLocal: argumentCount, byteOffset: throwableFqNameSlotOffset)
            emitLiteralString(&code, ctx: ctx, runtimeJVMExceptionFQName(from: fqName))
            code.i64Store(offset: 0)
            // `getStackTrace`/`toString`/`message`/`cause` dispatch through the
            // vtable, and intrinsic throwables would otherwise trap on an empty
            // slot. The stdlib Throwable layout puts `getStackTrace` at
            // vtable[0], `toString` at vtable[1], `message` at vtable[2],
            // `cause` at vtable[3]; point all at the accessor helpers
            // (receiver-in-arg0 matches call shape).
            let registerVtable = ctx.emittedHelperIndex(
                for: "kk_object_register_vtable_method",
                argumentCount: 3
            )
            for (slot, helper) in [
                (0, "__kk_throwable_rawStackFrames"),
                (1, "__kk_throwable_toString"),
                (2, "__kk_throwable_message"),
                (3, "__kk_throwable_cause"),
            ] {
                code.localGet(argumentCount)
                code.i64Const(Int64(slot))
                code.i64Const(Int64(ctx.module.tableSlot(
                    forFunction: ctx.emittedHelperIndex(for: helper, argumentCount: 1)
                )))
                code.call(registerVtable)
                code.op(WasmOpcode.drop)
            }
            if let messageArg, messageArg < argumentCount {
                emitStoreAt(
                    &code,
                    baseLocal: argumentCount,
                    byteOffset: throwableMessageSlotOffset,
                    valueLocal: messageArg
                )
            }
            if let causeArg, causeArg < argumentCount {
                emitStoreAt(
                    &code,
                    baseLocal: argumentCount,
                    byteOffset: throwableCauseSlotOffset,
                    valueLocal: causeArg
                )
            }
            code.localGet(argumentCount)
        case .message:
            emitNullableThrowableField(&code, offset: throwableMessageSlotOffset)
        case .setMessage:
            emitStoreAt(&code, baseLocal: 0, byteOffset: throwableMessageSlotOffset, valueLocal: 1)
            code.i64Const(0)
        case .cause:
            emitNullableThrowableField(&code, offset: throwableCauseSlotOffset)
        case .setCause:
            emitStoreAt(&code, baseLocal: 0, byteOffset: throwableCauseSlotOffset, valueLocal: 1)
            code.i64Const(0)
        case .initCause:
            emitStoreAt(&code, baseLocal: 0, byteOffset: throwableCauseSlotOffset, valueLocal: 1)
            code.localGet(0)
        case .adoptCause:
            emitLoadAt(&code, baseLocal: 1, byteOffset: throwableCauseSlotOffset)
            code.localSet(argumentCount)
            emitStoreAt(&code, baseLocal: 0, byteOffset: throwableCauseSlotOffset, valueLocal: argumentCount)
            code.i64Const(0)
        case .toString:
            extraLocals = 2
            emitLoadAt(&code, baseLocal: 0, byteOffset: throwableFqNameSlotOffset)
            code.localSet(1)
            emitLoadAt(&code, baseLocal: 0, byteOffset: throwableMessageSlotOffset)
            code.localTee(2)
            // Both zero-initialized fields and Kotlin's null sentinel mean no
            // message. A real empty string is a non-null object, so it still
            // produces the class name followed by ": ".
            code.op(WasmOpcode.i64Eqz)
            code.localGet(2)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32Or)
            code.openIf(result: .i64)
            code.localGet(1)
            code.elseBranch()
            code.localGet(1)
            emitLiteralString(&code, ctx: ctx, ": ")
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            code.localGet(2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            code.end()
        case .suppressedRaw, .appendSuppressed, .suppressedList:
            // Lazily allocate the suppressed array into slot 5; its meta slot
            // is the logical count (capacity stays hidden).
            extraLocals = 3
            emitLoadAt(&code, baseLocal: 0, byteOffset: throwableSuppressedSlotOffset)
            code.localTee(argumentCount)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.i64Const(throwableSuppressedCapacity)
            emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
            code.localSet(argumentCount)
            emitStoreAt(
                &code,
                baseLocal: 0,
                byteOffset: throwableSuppressedSlotOffset,
                valueLocal: argumentCount
            )
            emitAddress(&code, baseLocal: argumentCount, byteOffset: L.metaOffset)
            code.i64Const(0)
            code.i64Store(offset: 0)
            code.end()
            if case .suppressedRaw = kind {
                code.localGet(argumentCount)
                break
            }
            if case .suppressedList = kind {
                emitLoadAt(&code, baseLocal: argumentCount, byteOffset: L.metaOffset)
                code.localSet(argumentCount + 1)
                emitListBoxBody(
                    &code, ctx: ctx,
                    typeID: L.listTypeID, readOnly: true,
                    arrayLocal: argumentCount,
                    countLocal: argumentCount + 1,
                    objectLocal: argumentCount + 2
                )
                code.localGet(argumentCount + 2)
                break
            }
            emitLoadAt(&code, baseLocal: argumentCount, byteOffset: L.metaOffset)
            code.localTee(argumentCount + 1)
            code.i64Const(throwableSuppressedCapacity)
            code.op(WasmOpcode.i64GeS)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.localGet(argumentCount)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(argumentCount + 1)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.localGet(1)
            code.i64Store(offset: 0)
            emitAddress(&code, baseLocal: argumentCount, byteOffset: L.metaOffset)
            code.localGet(argumentCount + 1)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.i64Store(offset: 0)
            code.i64Const(0)
        case .rawStackFrames:
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        case .setOptions:
            code.i64Const(0)
        }
        return finish(code: &code, extraLocals: extraLocals)
    }
}
