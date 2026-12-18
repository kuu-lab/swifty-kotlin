@testable import CompilerBackend
@testable import CompilerCore
import Testing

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
