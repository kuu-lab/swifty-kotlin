@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func wasmCodeDataPresentEmptyBodyRemainsDistinctFromMissingBody() throws {
        let module = WasmModule()
        let emptyWasm = module.encode()
        #expect(try wasmSection(10, in: emptyWasm)?.elementsEqual([0]) == true)
        #expect(try wasmSection(11, in: emptyWasm) == nil)
        try expectWasmValidation(emptyWasm, valid: true)

        let type = WasmFuncType(params: [], results: [])
        let empty = module.addFunction(type: type, name: "empty")
        _ = module.addFunction(type: type, name: "default")
        module.setBody([], forFunctionIndex: empty)
        let wasm = module.encode()
        #expect(try wasmSection(10, in: wasm)?.elementsEqual([2, 0, 2, 0, 0x0B]) == true)
        #expect(try wasmSection(11, in: wasm) == nil)
        try expectWasmValidation(wasm, valid: false)
    }

    private func expectWasmValidation(_ bytes: [UInt8], valid: Bool) throws {
        guard let node = nodePath() else { return }
        let result = try CommandRunner.run(executable: node, arguments: [
            "-e", "console.log(WebAssembly.validate(Buffer.from(process.argv[1], 'base64')))",
            Data(bytes).base64EncodedString(),
        ])
        #expect(result.stdout == "\(valid)\n")
    }
}

extension WasmCodegenTests {
    @Test
    func wasmNameSectionIndexesImportsBeforeDefinitionsAndCountsUTF8Bytes() throws {
        let module = WasmModule()
        let header: [UInt8] = [4, 110, 97, 109, 101, 1]
        #expect(try wasmSection(0, in: module.encode())?.elementsEqual(header + [1, 0]) == true)

        let type = WasmFuncType(params: [], results: [])
        _ = module.addImportFunction(module: "env", name: "é", type: type)
        _ = module.addFunction(type: type, name: "")
        _ = module.addFunction(type: type, name: "a\0b")
        let expected: [UInt8] = header + [12, 3, 0, 2, 0xC3, 0xA9, 1, 0, 2, 3, 97, 0, 98]
        #expect(try wasmSection(0, in: module.encode())?.elementsEqual(expected) == true)
    }

}
