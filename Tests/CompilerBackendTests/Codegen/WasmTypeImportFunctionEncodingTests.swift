@testable import CompilerBackend
import Foundation
import Testing

struct WasmTypeImportFunctionEncodingTests {
    @Test
    func emptyTypeAndFunctionVectorsOmitImportSection() throws {
        let wasm = WasmModule().encode()
        let sections = sectionPayloads(wasm)
        #expect(sections[1] == [0])
        #expect(sections[2] == nil)
        #expect(sections[3] == [0])
        try validate(wasm)
    }

    @Test
    func duplicateImportSignaturesShareOneType() throws {
        let module = WasmModule()
        let signature = WasmFuncType(params: [], results: [.i64])
        #expect(module.addImportFunction(module: "env", name: "a", type: signature) == 0)
        #expect(module.addImportFunction(module: "env", name: "b", type: signature) == 1)
        let wasm = module.encode()
        let sections = sectionPayloads(wasm)
        #expect(sections[1] == [1, 0x60, 0, 1, 0x7E])
        #expect(sections[2] == [2, 3, 0x65, 0x6E, 0x76, 1, 0x61, 0, 0, 3, 0x65, 0x6E, 0x76, 1, 0x62, 0, 0])
        #expect(sections[3] == [0])
        try validate(wasm)
    }

    @Test
    func mixedModulePreservesUTF8LengthsValueTypesAndNonmonotonicIndices() throws {
        let module = WasmModule()
        let types = (0..<130).map { count in
            WasmFuncType(params: Array(repeating: .i32, count: count), results: [.i64, .f32, .f64, .funcref, .externref])
        }
        for (index, type) in types.enumerated() {
            #expect(module.funcTypeIndex(type) == index)
        }

        let importTypes = (0..<128).map { [128, 0, 127][$0 % 3] }
        var importPayload = legacyULEB(importTypes.count)
        for (index, typeIndex) in importTypes.enumerated() {
            let namespace = index == 0 ? String(repeating: "界", count: 43) : "env"
            let name = index == 0 ? String(repeating: "é", count: 64) : "import\(index)"
            #expect(module.addImportFunction(module: namespace, name: name, type: types[typeIndex]) == index)
            importPayload += legacyBytes(Array(namespace.utf8))
            importPayload += legacyBytes(Array(name.utf8))
            importPayload += [0] + legacyULEB(typeIndex)
        }

        let localTypes = (0..<130).map { [129, 0, 128, 127, 129][$0 % 5] }
        for (index, typeIndex) in localTypes.enumerated() {
            let functionIndex = module.addFunction(type: types[typeIndex], name: "local\(index)")
            #expect(functionIndex == importTypes.count + index)
            module.setBody([0, WasmOpcode.unreachable, WasmOpcode.end], forFunctionIndex: functionIndex)
        }

        let wasm = module.encode()
        let sections = sectionPayloads(wasm)
        let typePayload = legacyULEB(types.count) + types.flatMap { type in
            [0x60] + legacyBytes(type.params.map(\.rawValue)) + legacyBytes(type.results.map(\.rawValue))
        }
        #expect(sections[1] == typePayload)
        #expect(sections[2] == importPayload)
        #expect(sections[3] == legacyULEB(localTypes.count) + localTypes.flatMap(legacyULEB))
        try validate(wasm)
    }

    private func legacyBytes(_ bytes: [UInt8]) -> [UInt8] {
        legacyULEB(bytes.count) + bytes
    }

    private func legacyULEB(_ value: Int) -> [UInt8] {
        if value < 128 { return [UInt8(value)] }
        return [UInt8(value & 127) | 128] + legacyULEB(value >> 7)
    }

    private func sectionPayloads(_ wasm: [UInt8]) -> [UInt8: [UInt8]] {
        var sections: [UInt8: [UInt8]] = [:]
        var offset = 8
        while offset < wasm.count {
            let id = wasm[offset]
            offset += 1
            var size = 0
            var shift = 0
            while offset < wasm.count {
                let byte = wasm[offset]
                offset += 1
                size |= (Int(byte & 127) << shift)
                if byte < 128 { break }
                shift += 7
            }
            guard size <= wasm.count - offset else { break }
            sections[id] = Array(wasm[offset..<offset + size])
            offset += size
        }
        return sections
    }

    private func validate(_ wasm: [UInt8]) throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("wasm-sections-\(UUID().uuidString).wasm")
        try Data(wasm).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let process = Process()
        if let node = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        {
            process.executableURL = URL(fileURLWithPath: node)
            process.arguments = []
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["node"]
        }
        process.arguments? += [
            "-e", "new WebAssembly.Module(require('node:fs').readFileSync(process.argv[1]))", file.path,
        ]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }
}
