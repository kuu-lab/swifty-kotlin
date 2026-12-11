@testable import CompilerCore
import Testing

@Suite
struct InflateDynamicCodeLengthsLeanParityTests {
    private static let dynamicCompressed: [UInt8] = [
        0x05, 0xC1, 0x01, 0x01, 0x00, 0x00, 0x08, 0xC3, 0xA0, 0xAC, 0xEC, 0xF6, 0xCF, 0x20,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x55,
        0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x6D, 0xDB, 0xB6,
        0x6D, 0xDB, 0xB6, 0x6D, 0xDB, 0xB6, 0xED, 0xEE, 0xEE, 0x01,
    ]

    @Test
    func existingDynamicBlockStillInflates() throws {
        let expected = String(repeating: "a", count: 100) + String(repeating: "b", count: 50)
            + String(repeating: "c", count: 25) + "dddd"
        let output = try Inflater.inflate(Self.dynamicCompressed[...])
        #expect(String(decoding: output, as: UTF8.self) == expected)
    }

    private struct BitWriter {
        private(set) var bytes: [UInt8] = []
        private var current: UInt8 = 0
        private var used = 0

        mutating func write(_ value: Int, count: Int) {
            for shift in 0 ..< count {
                if value & (1 << shift) != 0 {
                    current |= 1 << used
                }
                used += 1
                if used == 8 {
                    bytes.append(current)
                    current = 0
                    used = 0
                }
            }
        }

        mutating func finish() -> [UInt8] {
            if used != 0 {
                bytes.append(current)
                current = 0
                used = 0
            }
            return bytes
        }
    }

    @Test
    func dynamicBlockBeginningWithRepeatIsRejected() {
        var writer = BitWriter()
        writer.write(1, count: 1) // final block
        writer.write(2, count: 2) // dynamic Huffman block
        writer.write(0, count: 5) // 257 literal lengths
        writer.write(0, count: 5) // one distance length
        writer.write(0, count: 4) // four code-length-code lengths
        writer.write(1, count: 3) // symbol 16 has a one-bit code
        writer.write(0, count: 3) // symbol 17
        writer.write(0, count: 3) // symbol 18
        writer.write(1, count: 3) // symbol 0 has a one-bit code
        writer.write(1, count: 1) // canonical code 1: symbol 16
        let bytes = writer.finish()
        #expect(throws: KlibFormatError.corruptDeflateStream("repeat with no previous length")) {
            try Inflater.inflate(bytes[...])
        }
    }
}
