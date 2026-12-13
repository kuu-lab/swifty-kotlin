@testable import CompilerBackend
import Foundation
import Testing

struct WasmModuleSectionEncodingTests {
    @Test
    func emptyModuleWritesZeroExportCountAndOmitsElementSection() throws {
        let wasm = WasmModule().encode()
        let sections = sectionPayloads(wasm)
        #expect(sections[7] == [0])
        #expect(sections[9] == nil)
        try validate(wasm)
    }

    @Test(arguments: [nil, "", "メモリ"] as [String?], [false, true])
    func exportAndElementSectionsMatchLegacyBytes(memoryName: String?, hasElements: Bool) throws {
        let module = WasmModule()
        let type = WasmFuncType(params: [], results: [])
        #expect(module.addImportFunction(module: "env", name: "imported", type: type) == 0)
        for index in 1...128 {
            #expect(module.addFunction(type: type, name: "f\(index)") == index)
        }

        let global = module.addGlobal(name: "global")
        var exports: [(String, WasmExternalKind, Int)] = [
            ("\u{E9}", .function, 128),
            ("e\u{301}", .function, 0),
            ("table", .table, 0),
            (String(repeating: "é", count: 64), .global, global),
        ]
        exports += (1...124).map { ("export\($0)", .function, $0) }
        for (name, kind, index) in exports {
            module.addExport(name: name, kind: kind, index: index)
        }
        module.exportMemoryName = memoryName

        let functions = hasElements ? [128, 0, 127] + Array(1..<127) : []
        for (slot, index) in functions.enumerated() {
            #expect(module.tableSlot(forFunction: index) == slot)
        }

        var expectedExports = legacyULEB(exports.count + (memoryName == nil ? 0 : 1))
        for (name, kind, index) in exports {
            expectedExports += legacyName(name) + [kind.rawValue] + legacyULEB(index)
        }
        if let memoryName {
            expectedExports += legacyName(memoryName) + [0x02, 0]
        }

        let wasm = module.encode()
        let sections = sectionPayloads(wasm)
        #expect(sections[7] == expectedExports)
        if hasElements {
            let expectedElements: [UInt8] = [1, 0, 0x41, 0, 0x0B] + legacyULEB(functions.count)
                + functions.flatMap(legacyULEB)
            #expect(sections[9] == expectedElements)
        } else {
            #expect(sections[9] == nil)
        }
        try validate(wasm)
    }

    private func legacyName(_ name: String) -> [UInt8] {
        let bytes = Array(name.utf8)
        return legacyULEB(bytes.count) + bytes
    }

    private func legacyULEB(_ value: Int) -> [UInt8] {
        var remainder = value
        var bytes: [UInt8] = []
        repeat {
            let byte = UInt8(remainder & 0x7F)
            remainder >>= 7
            bytes.append(remainder == 0 ? byte : byte | 0x80)
        } while remainder != 0
        return bytes
    }

    private func sectionPayloads(_ wasm: [UInt8]) -> [UInt8: [UInt8]] {
        var sections: [UInt8: [UInt8]] = [:]
        var cursor = 8
        while cursor < wasm.count {
            let id = wasm[cursor]
            cursor += 1

            var length = 0
            var shift = 0
            while cursor < wasm.count {
                let byte = wasm[cursor]
                cursor += 1
                length |= Int(byte & 0x7F) << shift
                if byte & 0x80 == 0 { break }
                shift += 7
            }
            sections[id] = Array(wasm[cursor..<(cursor + length)])
            cursor += length
        }
        return sections
    }

    private func validate(_ wasm: [UInt8]) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wasm")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(wasm).write(to: url)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [
            "node", "-e",
            "new WebAssembly.Module(require('node:fs').readFileSync(process.argv[1]))",
            url.path,
        ]
        let stderr = Pipe()
        process.standardError = stderr
        try process.run()
        let diagnostics = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0, Comment(rawValue: diagnostics))
    }
}
