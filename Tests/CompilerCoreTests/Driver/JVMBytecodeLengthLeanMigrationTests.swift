#if canImport(Testing)
@testable import CompilerCore
import Testing

struct JVMBytecodeLengthLeanMigrationTests {
    @Test
    func fixedAndWideOpcodeLengthsMatchReference() {
        for opcode in UInt8.min...UInt8.max {
            let code = [opcode] + Array(repeating: UInt8(0), count: 8)
            #expect(JVMBytecode.length(of: code, at: 0) == referenceLength(of: code, at: 0), "opcode \(opcode)")
        }
    }

    @Test
    func switchAlignmentAndCountsMatchReference() {
        let table: [UInt8] = [0xAA, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0]
        let lookup: [UInt8] = [0xAB, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        let alignedTable: [UInt8] = [0, 0xAA, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0]
        for (code, pc) in [(table, 0), (lookup, 0), (alignedTable, 1)] {
            #expect(JVMBytecode.length(of: code, at: pc) == referenceLength(of: code, at: pc))
        }
        #expect(JVMBytecode.length(of: table, at: 0) == 24)
        #expect(JVMBytecode.length(of: lookup, at: 0) == 28)
        #expect(JVMBytecode.length(of: alignedTable, at: 1) == 19)
    }

    @Test
    func malformedAndTruncatedInputsMatchReference() {
        let cases: [([UInt8], Int)] = [
            ([], 0), ([0xFF], 0), ([0xB8, 0], 0), ([0xAA, 0, 0], 0),
            ([0xAB, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF], 0),
            ([0xC4], 0), ([0x00], -1), ([0x00], 1),
        ]
        for (code, pc) in cases {
            #expect(JVMBytecode.length(of: code, at: pc) == referenceLength(of: code, at: pc))
        }
    }

    private func referenceLength(of code: [UInt8], at pc: Int) -> Int? {
        guard code.indices.contains(pc) else { return nil }
        let length: Int
        switch code[pc] {
        case 0x00...0x0F, 0x1A...0x35, 0x3B...0x83, 0x85...0x98, 0xAC...0xB1, 0xBE, 0xBF, 0xC2, 0xC3: length = 1
        case 0x10, 0x12, 0x15...0x19, 0x36...0x3A, 0xA9, 0xBC: length = 2
        case 0x11, 0x13, 0x14, 0x84, 0x99...0xA8, 0xB2...0xB8, 0xBB, 0xBD, 0xC0, 0xC1, 0xC6, 0xC7: length = 3
        case 0xC5: length = 4
        case 0xB9, 0xBA, 0xC8, 0xC9: length = 5
        case 0xC4:
            guard code.indices.contains(pc + 1) else { return nil }
            length = code[pc + 1] == 0x84 ? 6 : 4
        case 0xAA:
            let base = (pc + 4) & ~3
            guard let low = referenceInt32(code, base + 4), let high = referenceInt32(code, base + 8), high >= low else { return nil }
            length = base + 12 + (Int(high) - Int(low) + 1) * 4 - pc
        case 0xAB:
            let base = (pc + 4) & ~3
            guard let pairs = referenceInt32(code, base + 4), pairs >= 0 else { return nil }
            length = base + 8 + Int(pairs) * 8 - pc
        default: return nil
        }
        return pc + length <= code.count ? length : nil
    }

    private func referenceInt32(_ code: [UInt8], _ at: Int) -> Int32? {
        guard at >= 0, at + 4 <= code.count else { return nil }
        let raw = UInt32(code[at]) << 24 | UInt32(code[at + 1]) << 16 | UInt32(code[at + 2]) << 8 | UInt32(code[at + 3])
        return Int32(bitPattern: raw)
    }
}
#endif
