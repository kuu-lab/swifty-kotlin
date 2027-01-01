@testable import CompilerBackend
import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func arrayListSetAndRemoveAtReportSignedBoundsWithoutMutating() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let printlnRaw = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func printInt(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, int(14)])))
        }

        let list = call("__kk_array_list_of", [call("kk_array_new", [int(0)]), int(0)])
        for value: Int64 in [7, 8, 9] {
            _ = call("__kk_mutable_list_add", [list, int(value)])
        }
        let version = call("__kk_wasm_list_modcount", [list])
        let type = WasmRuntimeHelpers.stableNominalTypeID("kotlin.IndexOutOfBoundsException")
        let token = int(Int64(bitPattern: UInt64(type) << 9 | 6))
        var expected = ""
        for index in [Int64(Int32.min), -1, 3, Int64(Int32.max)] {
            for (name, args) in [
                ("__kk_mutable_list_set", [list, int(index), int(42)]),
                ("__kk_mutable_list_removeAt", [list, int(index)]),
            ] {
                let thrown = arena.appendExpr(.unit)
                printInt(call(name, args, thrown: thrown))
                printInt(call("kk_op_is", [thrown, token]))
                body.append(println(printlnRaw, call("__kk_throwable_message", [thrown])))
                expected += "0\n1\nIndex \(index) out of bounds for length 3\n"
            }
        }
        printInt(call("kk_op_eq", [version, call("__kk_wasm_list_modcount", [list])]))
        printInt(call("__kk_mutable_list_set", [list, int(1), int(42)]))
        printInt(call("__kk_mutable_list_removeAt", [list, int(0)]))
        printInt(call("__kk_list_size", [list]))
        printInt(call("__kk_list_get", [list, int(0)]))
        printInt(call("__kk_list_get", [list, int(1)]))
        body.append(.returnUnit)

        let decl = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let bytes = try emit(module, entry: main)
        let output = try runUnderNode(bytes)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == expected + "1\n8\n7\n2\n42\n9\n")
    }
}
