@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func erasedScalarsKeepTheirKindAcrossBoxingAndNullChecks() throws {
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
        func observe(_ value: KIRExprID, _ want: String, tag: Int64 = 14) {
            let text = call("kk_any_to_string", [value, int(tag)])
            body.append(println(interner.intern("__kk_println_raw"), text))
            expected += want + "\n"
        }
        let kinds: [(name: String, token: Int64, value: Int64, rendered: String)] = [
            ("int", 3, 65, "65"), ("bool", 4, 0, "false"), ("char", 14, 65, "A"),
            ("long", 11, 65, "65"), ("ulong", 8, 65, "65"), ("unit", 15, 0, "kotlin.Unit"),
        ]
        let null = int(.min)
        var boxes: [KIRExprID] = []
        for kind in kinds {
            let helper = "kk_box_" + kind.name
            let box = call(helper, [int(kind.value)])
            boxes.append(box)
            let twin = call(kind.name == "unit" ? helper : helper + "_static", [int(kind.value)])
            for other in kinds {
                observe(call("kk_op_is", [box, int(other.token)]), other.token == kind.token ? "1" : "0")
            }
            observe(call("kk_op_eq", [call(helper, [null]), null]), "1")
            observe(call("kk_structural_eq", [box, twin]), "1")
            observe(call("kk_structural_eq", [box, null]), "0")
            if kind.name != "ulong" {
                observe(call("kk_op_eq", [box, twin]), "1")
            }
            if kind.name != "unit" {
                let raw = call("kk_unbox_" + kind.name + "_static", [box])
                observe(call("kk_op_eq", [raw, int(kind.value)]), "1")
            }
            observe(box, kind.rendered, tag: 1)
        }
        for (i, box) in boxes.enumerated() {
            for (j, peer) in boxes.enumerated() {
                observe(call("kk_structural_eq", [box, peer]), i == j ? "1" : "0")
            }
        }
        for name in ["long", "ulong", "double"] {
            let helper = "kk_box_" + name + "_nonnull_static"
            let unbox = "kk_unbox_" + name + "_static"
            let first = call(helper, [int(0)])
            let second = call(helper, [first])
            observe(call("kk_op_eq", [call(unbox, [second]), first]), "1")
            observe(call("kk_structural_eq", [first, null]), "0")
            let minimum = call(helper, [null])
            observe(call("kk_op_eq", [minimum, null]), "0")
            observe(call("kk_op_eq", [call(unbox, [minimum]), null]), "1")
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
