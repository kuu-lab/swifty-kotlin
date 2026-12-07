@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func wasmCodeDataMixedBodiesAndActiveSegmentsMatchLegacyBytes() throws {
        let module = WasmModule()
        let type = WasmFuncType(params: [], results: [])
        _ = module.addImportFunction(module: "env", name: "external", type: type)
        let first = module.addFunction(type: type, name: "first")
        _ = module.addFunction(type: type, name: "default")
        let last = module.addFunction(type: type, name: "last")
        let longBody: [UInt8] = [0] + Array(repeating: 0x01, count: 128) + [0x0B]
        module.setBody(longBody, forFunctionIndex: last)
        module.setBody([0, 0x01, 0x0B], forFunctionIndex: first)

        let payload = (0..<260).map { UInt8(truncatingIfNeeded: $0) }
        module.addDataSegment(offset: 0x4000_0000, bytes: payload)
        module.addDataSegment(offset: 4, bytes: [0xFF, 0x00, 0x41, 0x0B])
        module.addDataSegment(offset: 64, bytes: [])
        let wasm = module.encode()

        let expectedCode: [UInt8] = [3, 3, 0, 0x01, 0x0B, 2, 0, 0x0B, 0x82, 0x01] + longBody
        let expectedData: [UInt8] = [
            3,
            0, 0x41, 0x80, 0x80, 0x80, 0x80, 0x04, 0x0B, 0x84, 0x02,
        ] + payload + [
            0, 0x41, 4, 0x0B, 4, 0xFF, 0x00, 0x41, 0x0B,
            0, 0x41, 0xC0, 0x00, 0x0B, 0,
        ]
        #expect(try wasmSection(10, in: wasm)?.elementsEqual(expectedCode) == true)
        #expect(try wasmSection(11, in: wasm)?.elementsEqual(expectedData) == true)
        try expectWasmValidation(wasm, valid: true)
    }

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
