import Foundation
import CompilerCore
import RuntimeABI

extension WasmRuntimeHelpers {
    static let mapBackingSlotOffset: Int64 = -24
    static let mapBackingPrefixBytes: Int64 = 8
    static let mapBackingClassPrefix: Int64 = 1

    static let mapBoxClassNames = [
        "kotlin.collections.Map", "kotlin.collections.HashMap", "kotlin.collections.LinkedHashMap",
    ]

    static let hashMapReceiverRoutes: [String: (interface: String, slot: Int64)?] = [
        "__kk_map_is_empty": ("kotlin.collections.Map", 0),
        "__kk_map_get": ("kotlin.collections.Map", 1),
        "__kk_map_contains_key": ("kotlin.collections.Map", 2),
        "__kk_map_contains_value": ("kotlin.collections.Map", 3),
        "__kk_map_entries": ("kotlin.collections.Map", 4),
        "__kk_map_keys": ("kotlin.collections.Map", 5),
        "__kk_map_size": ("kotlin.collections.Map", 6),
        "__kk_map_values": ("kotlin.collections.Map", 7),
        "__kk_mutable_map_remove": ("kotlin.collections.MutableMap", 2),
        "__kk_mutable_map_clear": ("kotlin.collections.MutableMap", 3),
        "__kk_wasm_map_to_string": nil,
    ]

    static func emitForHashMapClassObject(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        local: Int,
        _ body: (inout WasmCode) -> Void
    ) {
        code.i64Const(L.dataStart)
        code.localGet(local)
        code.op(WasmOpcode.i64LeU)
        code.globalGet(ctx.heapGlobal)
        code.localGet(local)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32And)
        code.openIf()
        for (index, name) in mapBoxClassNames.enumerated() {
            emitLoadAt(&code, baseLocal: local, byteOffset: L.typeIDOffset)
            code.i64Const(stableNominalTypeID(name))
            code.op(WasmOpcode.i64Ne)
            if index > 0 { code.op(WasmOpcode.i32And) }
        }
        code.openIf()
        emitLoadAt(&code, baseLocal: local, byteOffset: L.typeIDOffset)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_class_prefix", 1)
        code.i64Const(mapBackingClassPrefix)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        body(&code)
        code.end()
        code.end()
        code.end()
    }

    static func emitHashMapReceiverPrologue(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String,
        argumentCount: Int
    ) {
        guard let route = hashMapReceiverRoutes[name] else { return }
        emitForHashMapClassObject(&code, ctx: ctx, local: 0) { code in
            if let route {
                func lookUpMethod(_ code: inout WasmCode) {
                    code.localGet(0)
                    code.i64Const(stableNominalTypeID(route.interface))
                    code.i64Const(route.slot)
                    emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
                }
                lookUpMethod(&code)
                code.i64Truthy()
                code.openIf()
                for argument in 0 ..< argumentCount {
                    code.localGet(argument)
                }
                lookUpMethod(&code)
                code.op(WasmOpcode.i32WrapI64)
                code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(argumentCount)))
                code.op(WasmOpcode.return)
                code.end()
            }
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_hash_map_storage", 1)
            code.localSet(0)
        }
    }

    static let hashMapMemberPrefix = "$__kk_wasm_hash_member:"
    static let hashMapMemberHelpers = [
        "__kk_wasm_elem_eq", "__kk_wasm_collection_hash", "__kk_wasm_obj_to_string",
        "__kk_map_size", "__kk_map_is_empty", "__kk_map_get", "__kk_map_keys", "__kk_map_values",
        "__kk_map_entries", "__kk_map_contains_key", "__kk_map_contains_value",
        "__kk_mutable_map_put", "__kk_mutable_map_remove", "__kk_mutable_map_clear",
    ]

    static func emitHashMapMemberBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String,
        argumentCount: Int
    ) {
        var helper = String(name.dropFirst(hashMapMemberPrefix.count))
        if helper == "__kk_mutable_map_put" {
            helper = "__kk_wasm_mutable_map_put_storage"
        }
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_hash_map_storage", 1)
        for argument in 1 ..< max(1, argumentCount) {
            code.localGet(argument)
        }
        emitHelperCall(&code, ctx: ctx, helper, argumentCount)
    }

    static func emitClassPrefixBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let classes = prefixedClasses(ctx: ctx)
        func search(_ range: Range<Int>) {
            guard range.count > 4 else {
                for entry in classes[range] {
                    code.localGet(0)
                    code.i64Const(entry.classID)
                    code.op(WasmOpcode.i64Eq)
                    code.openIf()
                    if let name = entry.throwableName {
                        emitLiteralString(&code, ctx: ctx, name)
                    } else {
                        code.i64Const(mapBackingClassPrefix)
                    }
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

    private static func prefixedClasses(ctx: WasmModuleContext) -> [(classID: Int64, throwableName: String?)] {
        var entries: [Int64: String?] = [:]
        for name in mapBoxClassNames {
            entries[stableNominalTypeID(name)] = .some(nil)
        }
        if let symbols = ctx.symbols {
            let isThrowable = derivationTest(from: ["kotlin", "Throwable"], ctx: ctx, symbols: symbols)
            let isHashMap = derivationTest(from: ["kotlin", "collections", "HashMap"], ctx: ctx, symbols: symbols)
            for symbol in symbols.allSymbols() where symbol.kind == .class || symbol.kind == .object {
                let components = symbol.fqName.map(ctx.interner.resolve)
                let classID = stableNominalTypeID(components.joined(separator: "."))
                if isThrowable(symbol.id) {
                    entries[classID] = runtimeJVMExceptionFQName(
                        from: jvmBinaryName(of: symbol.id, components: components, symbols: symbols)
                    )
                } else if isHashMap(symbol.id) {
                    entries[classID] = .some(nil)
                }
            }
        }
        return entries.sorted { $0.key < $1.key }.map { (classID: $0.key, throwableName: $0.value) }
    }

    private static func derivationTest(
        from path: [String],
        ctx: WasmModuleContext,
        symbols: SymbolTable
    ) -> (SymbolID) -> Bool {
        guard let root = symbols.lookup(fqName: path.map(ctx.interner.intern)) else { return { _ in false } }
        var derives: [SymbolID: Bool] = [root: true]
        func test(_ symbol: SymbolID) -> Bool {
            if let known = derives[symbol] { return known }
            derives[symbol] = false
            let result = symbols.directSupertypes(for: symbol).contains(where: test)
            derives[symbol] = result
            return result
        }
        return test
    }

    static func emitHashMapStorageBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let storageLocal = 1
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_class_prefix", 1)
        code.i64Const(mapBackingClassPrefix)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: mapBackingSlotOffset)
        code.localTee(storageLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_hash_map_of", 0)
        code.localSet(storageLocal)
        emitStoreAt(&code, baseLocal: 0, byteOffset: mapBackingSlotOffset, valueLocal: storageLocal)
        code.end()
        code.localGet(storageLocal)
    }
}
