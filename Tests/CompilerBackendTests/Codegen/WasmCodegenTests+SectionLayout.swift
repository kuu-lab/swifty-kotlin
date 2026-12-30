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
        module.setBody(WasmFunctionBody(bytes: []), forFunctionIndex: empty)
        let wasm = module.encode()
        #expect(try wasmSection(10, in: wasm)?.elementsEqual([2, 0, 2, 0, 0x0B]) == true)
        #expect(try wasmSection(11, in: wasm) == nil)
        try expectWasmValidation(wasm, valid: false)
    }

    @Test
    func codeSectionConcatenatesPresentBodiesInOrderAcrossMissingAndEmptyBodies() throws {
        let first: [UInt8] = [0, 0x01, 0x0B]
        let large: [UInt8] = [0] + Array(repeating: 0x01, count: 128) + [0x0B]
        let last: [UInt8] = [0, 0x0B]
        let code = try #require(encodeWasmCodeSectionWithLean([first, nil, [], large, nil, last]))
        let expected: [UInt8] = [6, 3] + first + [2, 0, 0x0B, 0, 0x82, 0x01]
            + large + [2, 0, 0x0B, 2] + last
        #expect(code == expected)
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

extension WasmCodegenTests {

    @Test
    func typedStaticDataLayoutPreservesWasm32Bounds() throws {
        let offsetLimit = Int64(Int32.max)
        let heapLimit: Int64 = 0xFFF0FFF0
        let placement = try #require(LeanWasmStaticDataLayout.place(cursor: offsetLimit, length: Int(heapLimit - offsetLimit)))
        #expect(placement.offset == offsetLimit)
        #expect(placement.nextCursor == heapLimit)
        #expect(LeanWasmStaticDataLayout.place(cursor: offsetLimit + 1, length: 0) == nil)
        #expect(LeanWasmStaticDataLayout.place(cursor: offsetLimit, length: Int(heapLimit - offsetLimit) + 1) == nil)
        #expect(LeanWasmStaticDataLayout.place(cursor: -1, length: 0) == nil)
        #expect(LeanWasmStaticDataLayout.place(cursor: 0, length: -1) == nil)

        let heap = try #require(LeanWasmStaticDataLayout.finish(cursor: heapLimit))
        #expect(heap.base == heapLimit)
        #expect(heap.pages == 65_536)
        #expect(LeanWasmStaticDataLayout.finish(cursor: heapLimit + 1) == nil)
        #expect(LeanWasmStaticDataLayout.finish(cursor: -1) == nil)
    }

    @Test
    func staticDataSectionLayoutAndWASIOutput() throws {
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let print = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        for literal in ["A", "é🙂", "", "A"] {
            let result = arena.appendExpr(.unit)
            body.append(.constValue(result: result, value: .stringLiteral(interner.intern(literal))))
            body.append(println(print, result))
        }
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)

        let bytes = try emit(module, entry: mainSymbol)
        let expected: [UInt8] = [
            7,
            0, 0x41, 0x80, 0x08, 0x0B, 1, 0x41,
            0, 0x41, 0x20, 0x0B, 1, 0x0A,
            0, 0x41, 0x81, 0x08, 0x0B, 6,
            0xC3, 0xA9, 0xF0, 0x9F, 0x99, 0x82,
            0, 0x41, 0x87, 0x08, 0x0B, 0,
            0, 0x41, 0x87, 0x08, 0x0B, 27,
        ] + Array("Uncaught Kotlin exception: ".utf8) + [
            0, 0x41, 0xA2, 0x08, 0x0B, 2, 0x3A, 0x20,
            0, 0x41, 0x20, 0x0B, 1, 0x0A,
        ]
        let dataSection = try wasmSection(11, in: bytes)
        let section = try #require(dataSection)
        #expect(section.elementsEqual(expected))
        if let run = try runUnderNode(bytes) {
            #expect(run.status == 0)
            #expect(run.stdout == "A\né🙂\n\nA\n")
        }
    }

    func wasmSection(_ id: UInt8, in bytes: [UInt8]) throws -> ArraySlice<UInt8>? {
        var offset = 8
        while offset < bytes.count {
            let sectionID = bytes[offset]
            offset += 1
            var length: Int?
            var value = 0
            for shift in stride(from: 0, through: 28, by: 7) {
                try #require(offset < bytes.count)
                let byte = bytes[offset]
                offset += 1
                value |= Int(byte & 0x7F) << shift
                if byte & 0x80 == 0 {
                    length = value
                    break
                }
            }
            let end = try offset + #require(length)
            try #require(end <= bytes.count)
            if sectionID == id { return bytes[offset..<end] }
            offset = end
        }
        return nil
    }
}
