import CompilerCore

extension WasmRuntimeHelpers {
    enum AtomicScalar: Int64 {
        case boolean = -9_037
        case int32 = -9_038
        case int64 = -9_039
        case reference = -9_042
    }

    enum AtomicScalarOperation {
        case create, load, store, exchange, compareAndSet, compareAndExchange
        case fetchAndAdd, addAndFetch, fetchAndIncrement, fetchAndDecrement, incrementAndFetch, decrementAndFetch

        var arity: Int {
            switch self {
            case .create, .load, .fetchAndIncrement, .fetchAndDecrement, .incrementAndFetch, .decrementAndFetch: 1
            case .store, .exchange, .fetchAndAdd, .addAndFetch: 2
            case .compareAndSet, .compareAndExchange: 3
            }
        }
    }

    static let atomicScalars: [String: (word: AtomicScalar, operation: AtomicScalarOperation)] = [
        "kk_atomic_ref_create": (.reference, .create),
        "__kk_atomic_ref_load": (.reference, .load),
        "__kk_atomic_ref_store": (.reference, .store),
        "__kk_atomic_ref_exchange": (.reference, .exchange),
        "kk_atomic_bool_create": (.boolean, .create),
        "__kk_atomic_bool_load": (.boolean, .load),
        "__kk_atomic_bool_store": (.boolean, .store),
        "__kk_atomic_bool_exchange": (.boolean, .exchange),
        "__kk_atomic_bool_compareAndExchange": (.boolean, .compareAndExchange),
        "kk_atomic_int_create": (.int32, .create),
        "__kk_atomic_int_load": (.int32, .load),
        "__kk_atomic_int_store": (.int32, .store),
        "__kk_atomic_int_exchange": (.int32, .exchange),
        "kk_atomic_int_compareAndSet": (.int32, .compareAndSet),
        "__kk_atomic_int_compareAndExchange": (.int32, .compareAndExchange),
        "__kk_atomic_int_fetchAndAdd": (.int32, .fetchAndAdd),
        "__kk_atomic_int_addAndFetch": (.int32, .addAndFetch),
        "__kk_atomic_int_fetchAndIncrement": (.int32, .fetchAndIncrement),
        "__kk_atomic_int_fetchAndDecrement": (.int32, .fetchAndDecrement),
        "__kk_atomic_int_incrementAndFetch": (.int32, .incrementAndFetch),
        "__kk_atomic_int_decrementAndFetch": (.int32, .decrementAndFetch),
        "kk_atomic_long_create": (.int64, .create),
        "__kk_atomic_long_load": (.int64, .load),
        "__kk_atomic_long_store": (.int64, .store),
        "__kk_atomic_long_exchange": (.int64, .exchange),
        "kk_atomic_long_compareAndSet": (.int64, .compareAndSet),
        "__kk_atomic_long_compareAndExchange": (.int64, .compareAndExchange),
        "__kk_atomic_long_fetchAndAdd": (.int64, .fetchAndAdd),
        "__kk_atomic_long_addAndFetch": (.int64, .addAndFetch),
        "__kk_atomic_long_fetchAndIncrement": (.int64, .fetchAndIncrement),
        "__kk_atomic_long_fetchAndDecrement": (.int64, .fetchAndDecrement),
        "__kk_atomic_long_incrementAndFetch": (.int64, .incrementAndFetch),
        "__kk_atomic_long_decrementAndFetch": (.int64, .decrementAndFetch),
    ]

    static func emitAtomicScalarBody(
        ctx: WasmModuleContext, word: AtomicScalar, operation: AtomicScalarOperation
    ) -> WasmFunctionBody {
        var code = WasmCode()
        let old = operation.arity
        let updated = old + 1
        func value(_ local: Int) {
            code.localGet(local)
            switch word {
            case .boolean:
                code.i64Truthy()
                code.op(WasmOpcode.i64ExtendI32U)
            case .int32:
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.i64ExtendI32S)
            case .int64, .reference:
                break
            }
        }
        func store(_ local: Int, in box: Int = 0) {
            emitAddress(&code, baseLocal: box, byteOffset: 16)
            value(local)
            code.i64Store(offset: 0)
        }

        if operation != .create {
            emitBoxReceiverGuard(&code, ctx: ctx, typeID: word.rawValue, minimumWords: 3, missing: 0)
        }
        switch operation {
        case .create:
            code.i64Const(3)
            code.i64Const(word.rawValue)
            emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
            code.localSet(old)
            store(0, in: old)
            code.localGet(old)
        case .load:
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        case .store:
            store(1)
            code.i64Const(0)
        case .exchange:
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.localSet(old)
            store(1)
            code.localGet(old)
        case .compareAndSet, .compareAndExchange:
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.localTee(old)
            value(1)
            code.op(WasmOpcode.i64Eq)
            if word != .boolean {
                code.op(WasmOpcode.i64ExtendI32U)
                code.localTee(updated)
                code.i64Truthy()
            }
            code.openIf()
            store(2)
            code.end()
            code.localGet(operation == .compareAndSet ? updated : old)
        case .fetchAndAdd, .addAndFetch, .fetchAndIncrement, .fetchAndDecrement, .incrementAndFetch, .decrementAndFetch:
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.localTee(old)
            let delta = operation == .fetchAndDecrement || operation == .decrementAndFetch ? -1 : 1
            if word == .int32 {
                code.op(WasmOpcode.i32WrapI64)
                if operation.arity == 2 {
                    code.localGet(1)
                    code.op(WasmOpcode.i32WrapI64)
                } else {
                    code.i32Const(Int32(delta))
                }
                code.op(WasmOpcode.i32Add)
                code.op(WasmOpcode.i64ExtendI32S)
            } else {
                if operation.arity == 2 {
                    code.localGet(1)
                } else {
                    code.i64Const(Int64(delta))
                }
                code.op(WasmOpcode.i64Add)
            }
            code.localSet(updated)
            store(updated)
            let fetchFirst = operation == .fetchAndAdd || operation == .fetchAndIncrement || operation == .fetchAndDecrement
            code.localGet(fetchFirst ? old : updated)
        }
        let numeric = word == .int32 || word == .int64
        return finish(code: &code, extraLocals: numeric && operation != .create ? 2 : 1)
    }
}
