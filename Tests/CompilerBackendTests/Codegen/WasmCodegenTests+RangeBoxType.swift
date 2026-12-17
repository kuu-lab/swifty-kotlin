@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func wasmRangeBoxHelpersPreserveNominalTypes() {
        let families = [
            ("IntRange", ["__kk_op_rangeTo", "__kk_op_rangeUntil"]),
            ("LongRange", ["__kk_long_rangeTo", "__kk_long_rangeUntil"]),
            ("CharRange", ["__kk_char_rangeTo", "__kk_char_rangeUntil"]),
            ("UIntRange", ["__kk_uint_rangeTo", "__kk_uint_rangeUntil"]),
            ("ULongRange", ["__kk_ulong_rangeTo", "__kk_op_ulong_rangeUntil"]),
            ("IntProgression", ["__kk_op_downTo", "__kk_op_step", "__kk_int_progression_fromClosedRange"]),
            ("LongProgression", ["__kk_long_progression_fromClosedRange"]),
            ("CharProgression", ["__kk_char_range_step", "__kk_char_progression_fromClosedRange"]),
            ("UIntProgression", ["__kk_uint_downTo", "__kk_uint_step", "__kk_uint_progression_fromClosedRange"]),
            ("ULongProgression", ["__kk_ulong_downTo", "__kk_ulong_step", "__kk_ulong_progression_fromClosedRange"]),
        ]
        for (type, helpers) in families {
            for helper in helpers {
                #expect(wasmRangeBoxNominalNameWithLean(helper) == "kotlin.ranges.\(type)")
            }
        }
        for helper in ["", "__kk_uint_range_step", "__kk_ulong_range_step", "__kk_ulong_rangeUntil", "__kk_uint_rangeTo_"] {
            #expect(wasmRangeBoxNominalNameWithLean(helper) == "kotlin.ranges.IntProgression")
        }
    }

    @Test
    func wasmRangeBoxesPassRuntimeIsChecksUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        var body: [KIRInstruction] = []

        func literal(_ value: Int64) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.constValue(result: result, value: .intLiteral(value)))
            return result
        }

        func call(_ helper: String, _ arguments: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(helper), arguments: arguments, result: result, canThrow: false))
            return result
        }

        let one = literal(1)
        let three = literal(3)
        let charA = literal(97)
        let charC = literal(99)
        let boxes = [
            (call("__kk_op_rangeTo", [one, three]), "IntRange", "CharRange"),
            (call("__kk_long_rangeUntil", [one, three]), "LongRange", "IntRange"),
            (call("__kk_char_rangeTo", [charA, charC]), "CharRange", "IntRange"),
            (call("__kk_uint_rangeUntil", [one, three]), "UIntRange", "ULongRange"),
            (call("__kk_op_ulong_rangeUntil", [one, three]), "ULongRange", "UIntRange"),
            (call("__kk_op_downTo", [three, one]), "IntProgression", "IntRange"),
            (call("__kk_long_progression_fromClosedRange", [one, three, one]), "LongProgression", "IntProgression"),
            (call("__kk_char_progression_fromClosedRange", [charA, charC, one]), "CharProgression", "CharRange"),
            (call("__kk_uint_downTo", [three, one]), "UIntProgression", "UIntRange"),
            (call("__kk_ulong_progression_fromClosedRange", [literal(0), one, three, one]), "ULongProgression", "ULongRange"),
        ]

        for (box, expectedType, differentType) in boxes {
            for type in [expectedType, differentType] {
                let typeID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.ranges.\(type)")
                let token = RuntimeTypeCheckToken.encode(base: RuntimeTypeCheckToken.nominalBase, nullable: false, payload: typeID)
                let matches = call("kk_op_is", [box, literal(token)])
                let text = call("kk_any_to_string", [matches, one])
                body.append(println(interner.intern("__kk_println_raw"), text))
            }
        }
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try #require(try runUnderNode(emit(module, entry: mainSymbol)))
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == String(repeating: "1\n0\n", count: boxes.count))
    }
}
