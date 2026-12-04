@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct WasmTableSlotTests {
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
        module.setBody(finishBody(localCode), forFunctionIndex: local)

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
        module.setBody(finishBody(localCode), forFunctionIndex: local)

        var entryCode = WasmCode()
        entryCode.localGet(0)
        entryCode.op(WasmOpcode.i32WrapI64)
        entryCode.callIndirect(targetTypeIndex)
        module.setBody(finishBody(entryCode), forFunctionIndex: entry)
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
