@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func narrowIntegerBoxesKeepTheirTypeWhenErased() throws {
        let arena = KIRArena()
        var fixture = WasmRuntimeKIRFixture(
            arena: arena, type: TypeSystem().anyType, interner: interner, buildWrapper: makeFunction
        )
        var body: [KIRInstruction] = []
        var expected = ""
        func int(_ n: Int64) -> KIRExprID { fixture.int(n) }
        func call(_ name: String, _ values: [KIRExprID]) -> KIRExprID {
            fixture.call(name, values, &body)
        }
        func observe(_ value: KIRExprID, _ want: Int64, tag: Int64 = 14) {
            let text = call("kk_any_to_string", [value, int(tag)])
            body.append(println(interner.intern("__kk_println_raw"), text))
            expected += "\(want)\n"
        }
        let kinds: [(name: String, token: Int64, limit: Int64, hash: Int64)] = [
            ("byte", 16, -128, -128),
            ("short", 17, -32768, -32768),
            ("uint", 7, 4294967295, -1),
            ("ubyte", 9, 255, -1),
            ("ushort", 10, 65535, -1),
        ]
        let null = int(Int64.min)
        for kind in kinds {
            let box = "kk_box_" + kind.name
            let token = int(kind.token)
            observe(call("kk_op_is", [null, token]), 0)
            observe(call("kk_op_is", [null, int(kind.token | 0x100)]), 1)
            observe(call("kk_op_eq", [call(box, [null]), null]), 1)
            for value in [0, 7, 8, kind.limit] {
                let raw = int(value)
                let first = call(box, [raw])
                let second = call("__" + box + "_static", [raw])
                for other in kinds {
                    observe(call("kk_op_is", [first, int(other.token)]), other.token == kind.token ? 1 : 0)
                }
                observe(call("kk_op_is", [first, int(3)]), 0)
                observe(call("kk_op_is", [raw, token]), 0)
                observe(call("kk_unbox_int", [first]), value, tag: kind.token == 7 ? 9 : 14)
                observe(call("kk_op_eq", [call("kk_op_safe_cast", [second, token]), second]), 1)
                observe(call("kk_op_eq", [call("kk_op_safe_cast", [raw, token]), null]), 1)
                observe(call("kk_structural_eq", [first, second]), 1)
                observe(call("kk_structural_eq", [first, raw]), 0)
                observe(call("kk_any_member_hashCode", [first]), value == kind.limit ? kind.hash : value)
                observe(second, value, tag: 1)
                let addressWord = call("kk_op_and", [first, int(0xFFFF_FFFF)])
                observe(call("kk_op_eq", [call("__kk_unbox_int_static", [addressWord]), addressWord]), 1)
                observe(call("kk_op_is", [addressWord, token]), 0)
            }
        }

        body.append(.returnUnit)
        fixture.function(1, "main", [], body)
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena
        )
        let diagnostics = DiagnosticEngine()
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: SymbolID(rawValue: 1), target: .wasmWASI, diagnostics: diagnostics
        )
        try #require(!diagnostics.hasError)
        try #require(wasm.stubbedCallees.isEmpty)
        guard let run = try runUnderNode(wasm.bytes) else { return }
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == expected)
    }
}
