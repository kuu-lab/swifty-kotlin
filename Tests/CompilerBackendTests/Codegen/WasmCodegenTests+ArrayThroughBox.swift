@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func arrayIsEmptyHelperProducesI64Result() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let size = arena.appendExpr(.unit)
        let array = arena.appendExpr(.unit)
        let empty = arena.appendExpr(.unit)
        let body: [KIRInstruction] = [
            .constValue(result: size, value: .intLiteral(0)),
            .call(callee: interner.intern("kk_array_new"), arguments: [size], result: array, canThrow: false),
            .call(callee: interner.intern("kk_array_is_empty"), arguments: [array], result: empty, canThrow: false),
            .returnUnit,
        ]
        let function = KIRFunction(
            symbol: mainSymbol,
            name: interner.intern("main"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: body,
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])],
            arena: arena
        )
        let bytes = try emit(module, entry: mainSymbol)
        let run = try runUnderNode(bytes)
        #expect(run?.status == 0)
    }

}

extension WasmCodegenTests {
    @Test
    func boxUnboxInlineEmissionPreservesKnownAndUnknownHelperShapes() {
        var knownBox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_box_double", code: &knownBox.code,
            ctx: knownBox.emission.ctx, emission: knownBox.emission
        )
        #expect(knownBox.code.bytes == [WasmOpcode.call, 0])

        var unknownBox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_box_unknown", code: &unknownBox.code,
            ctx: unknownBox.emission.ctx, emission: unknownBox.emission
        )
        #expect(unknownBox.code.bytes.isEmpty)

        var knownUnbox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_unbox_float", code: &knownUnbox.code,
            ctx: knownUnbox.emission.ctx, emission: knownUnbox.emission
        )
        #expect(knownUnbox.code.bytes == [WasmOpcode.call, 0])

        var unknownUnbox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_unbox_unknown", code: &unknownUnbox.code,
            ctx: unknownUnbox.emission.ctx, emission: unknownUnbox.emission
        )
        #expect(unknownUnbox.code.bytes.isEmpty)
    }

    private func makeBoxUnboxEmission() -> (emission: WasmFunctionEmission, code: WasmCode) {
        let interner = StringInterner()
        let arena = KIRArena()
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("boxUnboxProbe"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: [],
            isSuspend: false,
            isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])],
            arena: arena
        )
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        context.thrownGlobal = context.module.addGlobal(initialValue: 0, name: "thrown")
        context.heapGlobal = context.module.addGlobal(initialValue: 0, name: "heap")
        context.dataEndGlobal = context.module.addGlobal(initialValue: 0, name: "dataEnd")
        return (WasmFunctionEmission(ctx: context, function: function), WasmCode())
    }
}
