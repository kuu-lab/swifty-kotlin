@testable import CompilerBackend
import CompilerCore
import Testing

struct WasmStorageSectionEncodingTests {
    @Test
    func emptyTableAndMemoryPageBoundariesMatchPreviousEncoding() throws {
        let cases: [(Int, [UInt8])] = [
            (0, [0x00]),
            (1, [0x01]),
            (127, [0x7f]),
            (128, [0x80, 0x01]),
            (16_383, [0xff, 0x7f]),
            (16_384, [0x80, 0x80, 0x01]),
            (65_536, [0x80, 0x80, 0x04]),
        ]

        let module = WasmModule()
        for (pages, pageBytes) in cases {
            module.memoryMinPages = pages
            let table: [UInt8] = [4, 4, 1, 0x70, 0, 1]
            let memory = [5, UInt8(2 + pageBytes.count), 1, 0] + pageBytes
            #expect(try storageSections(in: module.encode()) == table + memory)
        }
    }

    @Test
    func nonemptyTableAndMutableGlobalsMatchPreviousEncoding() throws {
        let module = WasmModule()
        let type = WasmFuncType(params: [], results: [])
        for index in 0..<128 {
            let function = module.addFunction(type: type, name: "f\(index)")
            _ = module.tableSlot(forFunction: function)
        }
        _ = module.addGlobal(initialValue: -65, name: "negative")
        _ = module.addGlobal(initialValue: .max, name: "maximum")
        let minimum = module.addGlobal(name: "minimum")
        module.setGlobalInitialValue(index: minimum, value: .min)

        let table: [UInt8] = [4, 5, 1, 0x70, 0, 0x80, 1]
        let memory: [UInt8] = [5, 3, 1, 0, 1]
        let globals: [UInt8] = [6, 35, 3, 0x7e, 1, 0x42, 0xbf, 0x7f, 0x0b]
            + [0x7e, 1, 0x42] + Array(repeating: 0xff, count: 9) + [0x00, 0x0b]
            + [0x7e, 1, 0x42] + Array(repeating: 0x80, count: 9) + [0x7f, 0x0b]

        #expect(try storageSections(in: module.encode()) == table + memory + globals)
    }

    @Test
    func immutableBitAndMultiByteGlobalCountAndSizeMatchPreviousEncoding() throws {
        let globals: [(mutable: Bool, initValue: Int64)] =
            Array(repeating: (false, 0), count: 127) + [(true, 0)]
        let actual = try #require(encodeWasmStorageSectionsWithLean(
            tableFunctionCount: 0, memoryMinPages: 1, globals: globals
        ))
        let expectedPrefix: [UInt8] = [
            4, 4, 1, 0x70, 0, 1,
            5, 3, 1, 0, 1,
            6, 0x82, 0x05, 0x80, 1,
        ]
        let immutable: [UInt8] = [0x7e, 0, 0x42, 0, 0x0b]
        let mutable: [UInt8] = [0x7e, 1, 0x42, 0, 0x0b]
        #expect(actual == expectedPrefix + Array(repeating: immutable, count: 127).flatMap { $0 } + mutable)
    }

    private func storageSections(in wasm: [UInt8]) throws -> [UInt8] {
        var cursor = 8
        var sections: [UInt8] = []
        while cursor < wasm.count {
            let start = cursor
            let id = wasm[cursor]
            cursor += 1
            var size = 0
            for shift in stride(from: 0, to: 35, by: 7) {
                try #require(cursor < wasm.count)
                let byte = wasm[cursor]
                cursor += 1
                size |= Int(byte & 0x7f) << shift
                if byte & 0x80 == 0 { break }
            }
            try #require(size <= wasm.count - cursor)
            cursor += size
            if (4...6).contains(id) {
                sections.append(contentsOf: wasm[start..<cursor])
            }
        }
        return sections
    }
}
