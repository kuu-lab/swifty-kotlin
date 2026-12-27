#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test(arguments: [false, true])
    func byteSearchNeedleRetainsLoadAndAllocationPrefix(charNeedle: Bool) throws {
        let argumentCount = 4
        let interner = StringInterner()
        let module = KIRModule(files: [], arena: KIRArena())
        let ctx = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        ctx.thrownGlobal = ctx.module.addGlobal(initialValue: 0, name: "thrown")
        ctx.heapGlobal = ctx.module.addGlobal(initialValue: 0, name: "heap")
        ctx.dataEndGlobal = ctx.module.addGlobal(initialValue: 0, name: "dataEnd")

        var actual = WasmCode()
        WasmRuntimeHelpers.emitStringIndexOfBody(
            &actual, ctx: ctx, argumentCount: argumentCount, charNeedle: charNeedle
        )

        // The legacy emitted load order is observable in the bytecode.
        var expected = WasmCode()
        WasmRuntimeHelpers.emitLoadAt(&expected, baseLocal: 0, byteOffset: 0)
        expected.localSet(argumentCount)
        WasmRuntimeHelpers.emitLoadAt(&expected, baseLocal: 0, byteOffset: 16)
        expected.localSet(argumentCount + 1)
        if charNeedle {
            let allocation = try #require(ctx.helperIndexByName["$__kk_wasm_alloc/1"])
            expected.i64Const(4)
            expected.call(allocation)
            expected.localSet(argumentCount + 2)
        } else {
            #expect(ctx.helperIndexByName.isEmpty)
            WasmRuntimeHelpers.emitLoadAt(&expected, baseLocal: 1, byteOffset: 0)
            expected.localSet(argumentCount + 2)
            WasmRuntimeHelpers.emitLoadAt(&expected, baseLocal: 1, byteOffset: 16)
            expected.localSet(argumentCount + 3)
        }
        #expect(Array(actual.bytes.prefix(expected.bytes.count)) == expected.bytes)
        #expect(actual.bytes.count > expected.bytes.count)
    }
}
#endif
