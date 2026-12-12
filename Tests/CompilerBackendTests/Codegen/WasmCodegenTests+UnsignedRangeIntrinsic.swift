@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func unsignedRangeIntrinsicSelection() {
        let uintReceivers: [WasmUnsignedRangeReceiver] = [
            .uint, .ubyte, .ushort,
            .nominal(["kotlin", "ranges", "UIntRange"]),
            .nominal(["kotlin", "ranges", "UIntProgression"]),
            .nominal(["kotlin", "ranges", "UIntProgression", "Companion"]),
        ]
        let ulongReceivers: [WasmUnsignedRangeReceiver] = [
            .ulong,
            .nominal(["kotlin", "ranges", "ULongRange"]),
            .nominal(["kotlin", "ranges", "ULongProgression"]),
            .nominal(["kotlin", "ranges", "ULongProgression", "Companion"]),
        ]
        let unsupportedReceivers: [WasmUnsignedRangeReceiver] = [
            .nominal(["custom", "ranges", "UIntRange"]),
            .nominal(["kotlin.ranges", "ULongProgression", "Companion"]),
            .nominal(["kotlin", "ranges", "UIntRange", "Companion"]),
            .nominal(["kotlin", "ranges", "IntRange"]),
        ]
        let members = [
            ("iterator", 1, "__kk_uint_range_iterator", "__kk_ulong_range_iterator"),
            ("step", 1, "__kk_uint_range_step", "__kk_ulong_range_step"),
            ("step", 2, "__kk_uint_step", "__kk_ulong_step"),
            ("rangeTo", 2, "__kk_uint_rangeTo", "__kk_ulong_rangeTo"),
            ("until", 2, "__kk_uint_rangeUntil", "__kk_op_ulong_rangeUntil"),
            ("rangeUntil", 2, "__kk_uint_rangeUntil", "__kk_op_ulong_rangeUntil"),
            ("downTo", 2, "__kk_uint_downTo", "__kk_ulong_downTo"),
            ("fromClosedRange", 4, "__kk_uint_progression_fromClosedRange", "__kk_ulong_progression_fromClosedRange"),
        ]
        for (member, arity, uintHelper, ulongHelper) in members {
            for receiver in uintReceivers {
                #expect(selectWasmUnsignedRangeIntrinsicWithLean(
                    receiver: receiver, member: member, argumentCount: arity
                ) == uintHelper)
            }
            for receiver in ulongReceivers {
                #expect(selectWasmUnsignedRangeIntrinsicWithLean(
                    receiver: receiver, member: member, argumentCount: arity
                ) == ulongHelper)
            }
            for receiver in unsupportedReceivers {
                #expect(selectWasmUnsignedRangeIntrinsicWithLean(
                    receiver: receiver, member: member, argumentCount: arity
                ) == nil)
            }
        }
        #expect(selectWasmUnsignedRangeIntrinsicWithLean(receiver: .uint, member: "step", argumentCount: 3) == nil)
        #expect(selectWasmUnsignedRangeIntrinsicWithLean(receiver: .ulong, member: "fromClosedRange", argumentCount: 3) == nil)
        #expect(selectWasmUnsignedRangeIntrinsicWithLean(receiver: .uint, member: "contains", argumentCount: 2) == nil)
    }

    @Test
    func unsignedRangeIntrinsicEmitsAndRunsULongRangeUntil() throws {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let member = interner.intern("rangeUntil")
        let rangeUntil = symbols.define(
            kind: .function, name: member,
            fqName: ["kotlin", "ranges", "rangeUntil"].map(interner.intern),
            declSite: nil, visibility: .public
        )
        symbols.setFunctionSignature(
            FunctionSignature(receiverType: types.ulongType, parameterTypes: [types.ulongType], returnType: types.anyType),
            for: rangeUntil
        )
        let main = symbols.define(
            kind: .function, name: interner.intern("main"), fqName: [interner.intern("main")],
            declSite: nil, visibility: .public
        )
        let arena = KIRArena()
        let start = arena.appendExpr(.unit)
        let end = arena.appendExpr(.unit)
        let range = arena.appendExpr(.unit)
        let last = arena.appendExpr(.unit)
        let primitiveFlag = arena.appendExpr(.unit)
        let text = arena.appendExpr(.unit)
        let decl = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: [
            .constValue(result: start, value: .ulongLiteral(10)),
            .constValue(result: end, value: .ulongLiteral(13)),
            .call(symbol: rangeUntil, callee: member, arguments: [start, end], result: range, canThrow: false, thrownResult: nil),
            .call(callee: interner.intern("__kk_range_last"), arguments: [range], result: last, canThrow: false),
            .constValue(result: primitiveFlag, value: .intLiteral(1)),
            .call(callee: interner.intern("kk_any_to_string"), arguments: [last, primitiveFlag], result: text, canThrow: false),
            println(interner.intern("__kk_println_raw"), text),
            .returnUnit,
        ])))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let diagnostics = DiagnosticEngine()
        let result = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: symbols, types: types,
            entrySymbol: main, target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        #expect(String(decoding: result.bytes, as: UTF8.self).contains("$__kk_op_ulong_rangeUntil"))
        if let run = try runUnderNode(result.bytes) {
            #expect(run.status == 0)
            #expect(run.stdout == "12\n")
        }
    }
}
