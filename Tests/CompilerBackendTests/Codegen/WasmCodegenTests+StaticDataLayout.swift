@testable import CompilerCore
import Testing

extension WasmCodegenTests {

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
