@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func staticDataPlannerMatchesLegacyLayoutAndRejections() {
        let lastHeapBase: Int64 = 4_293_984_240
        let cursors: [Int64] = Array(0...32) + [
            .min, -1, 1024, 65_520, 65_535, 65_536, 65_537,
            Int64(Int32.max) - 1, Int64(Int32.max), Int64(Int32.max) + 1,
            lastHeapBase - 16, lastHeapBase - 1, lastHeapBase, lastHeapBase + 1, .max,
        ]
        let lengths: [Int] = [
            .min, -1, 0, 1, 15, 16, 65_536, Int(lastHeapBase) - 1024,
            Int(lastHeapBase) - 1023, .max,
        ]

        for cursor in cursors {
            let heap = LeanWasmStaticDataLayout.finish(cursor: cursor)
            #expect(heap.map { [$0.base, Int64($0.pages)] } == legacyHeap(cursor: cursor))

            for length in lengths {
                let placement = LeanWasmStaticDataLayout.place(cursor: cursor, length: length)
                let end = legacySegmentEnd(cursor: cursor, length: length)
                #expect(placement.map { [$0.offset, $0.nextCursor] } == end.map { [cursor, $0] })
            }
        }
    }

    @Test
    func staticDataSectionAndWASIOutputMatchLegacyLayout() throws {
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
            0, 0x41, 0x80, 0x08, 0x0B, 1, 0x41, // "A" at 1024
            0, 0x41, 0x20, 0x0B, 1, 0x0A, // Fixed stdout newline
            0, 0x41, 0x81, 0x08, 0x0B, 6, // Multibyte literal at 1025
            0xC3, 0xA9, 0xF0, 0x9F, 0x99, 0x82,
            0, 0x41, 0x87, 0x08, 0x0B, 0, // Empty literal at 1031
            0, 0x41, 0x87, 0x08, 0x0B, 27, // WASI exception prefix at 1031
        ] + Array("Uncaught Kotlin exception: ".utf8) + [
            0, 0x41, 0xA2, 0x08, 0x0B, 2, 0x3A, 0x20, // Throwable separator at 1058
            0, 0x41, 0x20, 0x0B, 1, 0x0A, // Fixed stderr newline
        ]
        let dataSection = try wasmSection(11, in: bytes)
        let section = try #require(dataSection)
        #expect(section.elementsEqual(expected))
        if let run = try runUnderNode(bytes) {
            #expect(run.status == 0)
            #expect(run.stdout == "A\né🙂\n\nA\n")
        }
    }

    private func legacyHeap(cursor: Int64) -> [Int64]? {
        guard cursor >= 0 else { return nil }
        let (biased, alignmentOverflow) = cursor.addingReportingOverflow(16)
        guard !alignmentOverflow else { return nil }
        let base = (biased - 1) / 16 * 16
        let (memory, memoryOverflow) = base.addingReportingOverflow(16 * 65_536)
        guard !memoryOverflow, memory / 65_536 <= 65_536 else { return nil }
        return [base, memory / 65_536]
    }

    private func legacySegmentEnd(cursor: Int64, length: Int) -> Int64? {
        guard cursor >= 0, cursor <= Int32.max, length >= 0 else { return nil }
        let (end, overflow) = cursor.addingReportingOverflow(Int64(length))
        guard !overflow, legacyHeap(cursor: end) != nil else { return nil }
        return end
    }

    private func wasmSection(_ id: UInt8, in bytes: [UInt8]) throws -> ArraySlice<UInt8>? {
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
