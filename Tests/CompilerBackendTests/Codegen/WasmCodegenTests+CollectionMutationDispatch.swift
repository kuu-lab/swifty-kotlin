@testable import CompilerBackend
import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func invokesSourceMapPutAndListMutationsBeforeBoxedStorageUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let put = SymbolID(rawValue: 2)
        let add = SymbolID(rawValue: 3)
        let throwingPut = SymbolID(rawValue: 4)
        let throwingAdd = SymbolID(rawValue: 5)
        let set = SymbolID(rawValue: 6)
        let throwingSet = SymbolID(rawValue: 7)
        let printlnRaw = interner.intern("__kk_println_raw")

        func constant(_ kind: KIRExprKind, into body: inout [KIRInstruction]) -> KIRExprID {
            let id = arena.appendExpr(kind)
            body.append(.constValue(result: id, value: kind))
            return id
        }

        func call(
            _ name: String, _ args: [KIRExprID],
            thrownResult: KIRExprID? = nil, into body: inout [KIRInstruction]
        ) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(name), arguments: args, result: result,
                canThrow: thrownResult != nil, thrownResult: thrownResult
            ))
            return result
        }

        func implementation(
            _ symbol: SymbolID, arity: Int, result: String, throwsError: Bool, returnsResult: Bool = false
        ) -> KIRDeclID {
            let parameters = (0..<arity).map { i in
                KIRParameter(symbol: SymbolID(rawValue: 10 + Int32(i)), type: TypeID(rawValue: 0))
            }
            var body: [KIRInstruction] = []
            let message = constant(.stringLiteral(interner.intern(result)), into: &body)
            if throwsError {
                let error = call("__kk_exception_new_message", [message], into: &body)
                body.append(.rethrow(value: error))
            } else if returnsResult {
                body.append(.returnValue(message))
            } else {
                body.append(println(printlnRaw, message))
                let zero = constant(.intLiteral(0), into: &body)
                body.append(.returnValue(zero))
            }
            return arena.appendDecl(.function(makeFunction(
                symbol: symbol, name: "customMutation\(symbol.rawValue)", params: parameters, body: body
            )))
        }

        var body: [KIRInstruction] = []
        func install(_ interface: String, slot: Int64, implementation: SymbolID) -> KIRExprID {
            let zero = constant(.intLiteral(0), into: &body)
            let type = constant(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID("test.\(interface)")), into: &body)
            let receiver = call("kk_object_new", [zero, type], into: &body)
            let iface = constant(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID(interface)), into: &body)
            let slotID = constant(.intLiteral(slot), into: &body)
            let function = constant(.symbolRef(implementation), into: &body)
            _ = call("kk_object_register_itable_iface", [receiver, iface, zero], into: &body)
            _ = call("kk_object_register_itable_method", [receiver, zero, slotID, function], into: &body)
            return receiver
        }

        func emitInteger(_ value: KIRExprID) {
            let tag = constant(.intLiteral(1), into: &body)
            let text = call("kk_any_to_string", [value, tag], into: &body)
            body.append(println(printlnRaw, text))
        }

        let zero = constant(.intLiteral(0), into: &body)
        let one = constant(.intLiteral(1), into: &body)
        let two = constant(.intLiteral(2), into: &body)
        let emptyArray = call("kk_array_new", [zero], into: &body)
        let key = constant(.stringLiteral(interner.intern("key")), into: &body)
        let value = constant(.stringLiteral(interner.intern("value")), into: &body)
        let map = call("__kk_linked_hash_map_of_pairs", [emptyArray, zero], into: &body)
        _ = call("__kk_mutable_map_put", [map, key, value], into: &body)
        let oldValue = call("__kk_map_get", [map, key], into: &body)
        body.append(println(printlnRaw, oldValue))
        emitInteger(call("__kk_map_size", [map], into: &body))
        let list = call("__kk_array_list_of", [emptyArray, zero], into: &body)
        _ = call("__kk_mutable_list_add", [list, value], into: &body)
        let oldElement = call("__kk_list_get", [list, zero], into: &body)
        body.append(println(printlnRaw, oldElement))
        emitInteger(call("__kk_list_size", [list], into: &body))
        let view = call("kk_list_subList", [list, zero, one], into: &body)
        let previous = call("__kk_mutable_list_set", [list, zero, key], into: &body)
        body.append(println(printlnRaw, previous))
        let observedInView = call("__kk_list_get", [view, zero], into: &body)
        body.append(println(printlnRaw, observedInView))
        let oldView = call("__kk_mutable_list_set", [view, zero, value], into: &body)
        body.append(println(printlnRaw, oldView))
        let replacementInParent = call("__kk_list_get", [list, zero], into: &body)
        body.append(println(printlnRaw, replacementInParent))
        let ordinaryMap = install("kotlin.collections.MutableMap", slot: 0, implementation: put)
        let ordinaryList = install("kotlin.collections.MutableList", slot: 2, implementation: add)
        let failingMap = install("kotlin.collections.MutableMap", slot: 0, implementation: throwingPut)
        let failingList = install("kotlin.collections.MutableList", slot: 2, implementation: throwingAdd)
        let ordinarySet = install("kotlin.collections.MutableList", slot: 1, implementation: set)
        let failingSet = install("kotlin.collections.MutableList", slot: 1, implementation: throwingSet)
        _ = call("__kk_mutable_map_put", [ordinaryMap, one, two], into: &body)
        _ = call("__kk_mutable_list_add", [ordinaryList, two], into: &body)
        let sourcePrevious = call("__kk_mutable_list_set", [ordinarySet, zero, value], into: &body)
        body.append(println(printlnRaw, sourcePrevious))
        let elements = call("kk_array_new", [one], into: &body)
        _ = call("kk_array_set", [elements, zero, value], into: &body)
        let readOnly = call("__kk_list_of", [elements, one], into: &body)

        for (index, mutation) in [
            ("__kk_mutable_map_put", [failingMap, one, two], "caught put"),
            ("__kk_mutable_list_add", [failingList, two], "caught add"),
            ("__kk_mutable_list_set", [failingSet, zero, value], "caught source set"),
            ("__kk_mutable_list_set", [list, two, value], "caught out-of-bounds set"),
            ("__kk_mutable_list_set", [readOnly, zero, key], "caught read-only set"),
        ].enumerated() {
            let exception = arena.appendExpr(.unit)
            _ = call(mutation.0, mutation.1, thrownResult: exception, into: &body)
            let caught = Int32(100 + index * 2)
            body.append(.jumpIfNotNull(value: exception, target: caught))
            let missed = constant(.stringLiteral(interner.intern("missed exception")), into: &body)
            body.append(println(printlnRaw, missed))
            body.append(.jump(caught + 1))
            body.append(.label(caught))
            let message = constant(.stringLiteral(interner.intern(mutation.2)), into: &body)
            body.append(println(printlnRaw, message))
            body.append(.label(caught + 1))
        }

        let unchangedElement = call("__kk_list_get", [readOnly, zero], into: &body)
        body.append(println(printlnRaw, unchangedElement))
        body.append(.returnUnit)

        let declarations = [
            arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body))),
            implementation(put, arity: 3, result: "custom put", throwsError: false),
            implementation(add, arity: 2, result: "custom add", throwsError: false),
            implementation(throwingPut, arity: 3, result: "put", throwsError: true),
            implementation(throwingAdd, arity: 2, result: "add", throwsError: true),
            implementation(set, arity: 3, result: "custom old value", throwsError: false, returnsResult: true),
            implementation(throwingSet, arity: 3, result: "set", throwsError: true),
        ]
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let wasm = try emit(module, entry: main)
        let names = String(decoding: wasm, as: UTF8.self)
        #expect(!names.contains("$stub___kk_wasm_mutable"))
        #expect(!names.contains("$stub___kk_mutable_list_set"))
        let output = try runUnderNode(wasm)
        let result = try #require(output)
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout == [
            "value", "1", "value", "1", "value", "key", "key", "value",
            "custom put", "custom add", "custom old value", "caught put", "caught add",
            "caught source set", "caught out-of-bounds set", "caught read-only set", "value", "",
        ].joined(separator: "\n"))
    }
}
