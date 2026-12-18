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

    @Test
    func wasmCodeDataCountPrefixesAndSignedOffsetsCrossLEBBoundaries() {
        let bodies = [[UInt8]?](repeating: nil, count: 128)
        let expectedCode: [UInt8] = [0x80, 0x01] + Array(repeating: [2, 0, 0x0B], count: 128).flatMap { $0 }
        #expect(encodeWasmCodeSectionWithLean(bodies) == expectedCode)

        let segments: [(offset: Int64, bytes: [UInt8])] =
            [(.min, [0xFE]), (.max, [0xFF])] + Array(repeating: (0, []), count: 126)
        let expectedData: [UInt8] = [0x80, 0x01, 0, 0x41]
            + Array(repeating: 0x80, count: 9) + [0x7F, 0x0B, 1, 0xFE, 0, 0x41]
            + Array(repeating: 0xFF, count: 9) + [0, 0x0B, 1, 0xFF]
            + Array(repeating: [0, 0x41, 0, 0x0B, 0], count: 126).flatMap { $0 }
        #expect(encodeWasmDataSectionWithLean(segments) == expectedData)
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

    @Test
    func wasmNameSectionEncodesMultiByteLengthsCountsAndIndices() throws {
        let names = Array(repeating: "", count: 129)
        let payload = try #require(LeanWasmSectionEncoder.functionNames(names))
        #expect(payload.count == 269)
        #expect(payload.prefix(10).elementsEqual([4, 110, 97, 109, 101, 1, 0x85, 2, 0x81, 1]))
        #expect(payload.suffix(5).elementsEqual([127, 0, 0x80, 1, 0]))

        let longName = String(repeating: "a", count: 128)
        let expected: [UInt8] = [4, 110, 97, 109, 101, 1, 0x84, 1, 1, 0, 0x80, 1]
            + Array(repeating: 97, count: 128)
        #expect(LeanWasmSectionEncoder.functionNames([longName]) == expected)
    }
}
