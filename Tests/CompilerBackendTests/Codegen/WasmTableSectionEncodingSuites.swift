@testable import CompilerBackend
import CompilerCore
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
            module.setBody(WasmFunctionBody(bytes: [0, WasmOpcode.unreachable, WasmOpcode.end]), forFunctionIndex: functionIndex)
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

@Suite(.serialized)
struct WasmTableSlotTests {
    @Test
    func packageWasmScanEntrypointsRetainTheirPlans() throws {
        let classification = try #require(classifyWasmBoxUnboxNameWithLean("kk_box_double"))
        #expect(classification.family == .box && classification.helper == "__kk_wasm_box_double_nullable")
        let local = try #require(planWasmLocalSlotsWithLean(parameterCount: 2, bodyCount: 6, allowReuse: true,
            definitions: [(10, 0), (11, 2), (12, 4)], uses: [(10, 1), (11, 3), (12, 5)], boundaries: [], loops: []))
        #expect(local.localByExpression == [10: 2, 11: 2, 12: 2] && local.scratchLocal == 3 && local.nextLocal == 11)
        #expect(planWasmLocalSlotsWithLean(parameterCount: -1, bodyCount: 0, allowReuse: false, definitions: [], uses: [], boundaries: [], loops: []) == nil)
        let sections = try #require(encodeWasmModuleSectionsWithLean(exports: [], memoryName: nil, tableFunctions: []))
        #expect(sections.exports == [0] && sections.elements == nil)
        #expect(encodeWasmStorageSectionsWithLean(tableFunctionCount: 0, memoryMinPages: 1, globals: []) == [4, 4, 1, 0x70, 0, 1, 5, 3, 1, 0, 1])
        let slot = try #require(registerWasmTableSlotWithLean(tableFunctions: [4, 2, 4], functionIndex: 4))
        #expect(slot.slot == 0 && slot.tableFunctions == [4, 2, 4])
        #expect(registerWasmTableSlotWithLean(tableFunctions: [-1], functionIndex: 2) == nil)
    }

    private func readULEB(_ bytes: [UInt8], _ index: inout Int) -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
        }
        return result
    }

    private func sectionPayloads(_ wasm: [UInt8]) -> [UInt8: [UInt8]] {
        var result: [UInt8: [UInt8]] = [:]
        var index = 8
        while index < wasm.count {
            let id = wasm[index]
            index += 1
            let size = Int(readULEB(wasm, &index))
            result[id] = Array(wasm[index..<index + size])
            index += size
        }
        return result
    }

    private func tableMinimumAndElementFunctions(_ wasm: [UInt8]) -> (minimum: UInt64, functions: [UInt64])? {
        let sections = sectionPayloads(wasm)
        guard let table = sections[4], let element = sections[9] else { return nil }
        var tableIndex = 0
        guard readULEB(table, &tableIndex) == 1 else { return nil }
        tableIndex += 2 // funcref, min-only limits flag
        let minimum = readULEB(table, &tableIndex)

        var elementIndex = 0
        guard readULEB(element, &elementIndex) == 1 else { return nil }
        elementIndex += 1 // active table-0 segment
        elementIndex += 3 // i32.const 0, end
        let count = Int(readULEB(element, &elementIndex))
        var functions: [UInt64] = []
        for _ in 0..<count {
            functions.append(readULEB(element, &elementIndex))
        }
        return (minimum, functions)
    }

    private func makeMixedModule() -> (module: WasmModule, imported: Int, local: Int, entry: Int, targetTypeIndex: Int) {
        let module = WasmModule()
        let targetType = WasmFuncType(params: [], results: [.i64])
        let entryType = WasmFuncType(params: [.i64], results: [.i64])
        let targetTypeIndex = module.funcTypeIndex(targetType)
        let imported = module.addImportFunction(module: "env", name: "imported", type: targetType)
        let local = module.addFunction(type: targetType, name: "local")
        let entry = module.addFunction(type: entryType, name: "entry")
        return (module, imported, local, entry, targetTypeIndex)
    }

    private func finishBody(_ code: WasmCode) -> [UInt8] {
        var body: [UInt8] = [0x00]
        body.append(contentsOf: code.bytes)
        body.append(WasmOpcode.end)
        return body
    }

    @Test
    func duplicateEmptyImportAndLocalReferencesProduceRoundTrippableElementTable() throws {
        let (module, imported, local, _, _) = makeMixedModule()
        #expect(module.tableSlot(forFunction: local) == 0)
        #expect(module.tableSlot(forFunction: imported) == 1)
        #expect(module.tableSlot(forFunction: local) == 0)

        var localCode = WasmCode()
        localCode.i64Const(7)
        module.setBody(WasmFunctionBody(bytes: finishBody(localCode)), forFunctionIndex: local)

        let table = try #require(tableMinimumAndElementFunctions(module.encode()))
        #expect(table.minimum == 2)
        #expect(table.functions == [UInt64(local), UInt64(imported)])

        let emptyModule = WasmModule()
        let emptySections = sectionPayloads(emptyModule.encode())
        var emptyTableIndex = 0
        let emptyTable = try #require(emptySections[4])
        #expect(readULEB(emptyTable, &emptyTableIndex) == 1)
        emptyTableIndex += 2
        #expect(readULEB(emptyTable, &emptyTableIndex) == 1)
        #expect(emptySections[9] == nil)
    }

    @Test
    func indirectCallsUseTheSameSlotsEmittedInTheElementSection() throws {
        let (module, imported, local, entry, targetTypeIndex) = makeMixedModule()
        let localSlot = module.tableSlot(forFunction: local)
        let importedSlot = module.tableSlot(forFunction: imported)
        #expect(module.tableSlot(forFunction: local) == localSlot)

        var localCode = WasmCode()
        localCode.i64Const(7)
        module.setBody(WasmFunctionBody(bytes: finishBody(localCode)), forFunctionIndex: local)

        var entryCode = WasmCode()
        entryCode.localGet(0)
        entryCode.op(WasmOpcode.i32WrapI64)
        entryCode.callIndirect(targetTypeIndex)
        module.setBody(WasmFunctionBody(bytes: finishBody(entryCode)), forFunctionIndex: entry)
        module.addExport(name: "entry", kind: .function, index: entry)

        var nodeExecutable = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        var nodeArgumentsPrefix: [String] = []
        if nodeExecutable == nil, FileManager.default.isExecutableFile(atPath: "/usr/bin/env") {
            nodeExecutable = "/usr/bin/env"
            nodeArgumentsPrefix = ["node"]
        }
        let resolvedNodeExecutable = try #require(nodeExecutable)

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wasm-table-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let wasmPath = dir.appendingPathComponent("test.wasm").path
        let runnerPath = dir.appendingPathComponent("run.mjs").path
        try Data(module.encode()).write(to: URL(fileURLWithPath: wasmPath))
        let runner = """
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(
          fs.readFileSync(process.argv[2]),
          { env: { imported: () => 20n } }
        );
        const entry = instance.exports.entry;
        console.log(`${entry(BigInt(\(localSlot)))},${entry(BigInt(\(importedSlot)))}`);
        """
        try runner.write(toFile: runnerPath, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: resolvedNodeExecutable)
        process.arguments = nodeArgumentsPrefix + [runnerPath, wasmPath]
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()
        process.waitUntilExit()
        let stdout = String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let stderr = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(process.terminationStatus == 0, "stderr: \(stderr)")
        #expect(stdout == "7,20\n")
    }
}
