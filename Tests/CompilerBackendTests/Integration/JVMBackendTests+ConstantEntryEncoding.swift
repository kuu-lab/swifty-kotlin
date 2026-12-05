#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import RuntimeABI
import Testing

extension JVMBackendTests {
    @Test
    func constantPoolEntryEncodingPreservesNumericBitsAndIndices() throws {
        let pool = JVMConstantPool()
        let fixtures: [(constant: JVMConstant, index: UInt16, bytes: [UInt8])] = [
            (.int(.min), 1, [3, 0x80, 0, 0, 0]),
            (.int(.max), 2, [3, 0x7F, 0xFF, 0xFF, 0xFF]),
            (.long(.min), 3, [5, 0x80, 0, 0, 0, 0, 0, 0, 0]),
            (.long(.max), 5, [5, 0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]),
            (.float(Float(bitPattern: 0x7FC1_2345)), 7, [4, 0x7F, 0xC1, 0x23, 0x45]),
            (.float(Float(bitPattern: 0xFF81_0203)), 8, [4, 0xFF, 0x81, 0x02, 0x03]),
            (.float(-0.0), 9, [4, 0x80, 0, 0, 0]),
            (.float(0.0), 10, [4, 0, 0, 0, 0]),
            (.double(Double(bitPattern: 0x7FF8_1234_5678_9ABC)), 11, [6, 0x7F, 0xF8, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC]),
            (.double(Double(bitPattern: 0xFFF0_0102_0304_0506)), 13, [6, 0xFF, 0xF0, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06]),
            (.double(-0.0), 15, [6, 0x80, 0, 0, 0, 0, 0, 0, 0]),
            (.double(0.0), 17, [6, 0, 0, 0, 0, 0, 0, 0, 0]),
            (.boolean(false), 19, [3, 0, 0, 0, 0]),
            (.boolean(true), 20, [3, 0, 0, 0, 1]),
        ]

        for fixture in fixtures {
            #expect(try pool.constant(fixture.constant) == fixture.index)
        }
        for fixture in fixtures.reversed() {
            #expect(try pool.constant(fixture.constant) == fixture.index)
        }
        #expect(try pool.constant(.int(0)) == 19)
        #expect(try pool.constant(.int(1)) == 20)

        var bytes = JVMBytes()
        pool.write(to: &bytes)
        #expect(Array(bytes.data) == [0, 21] + fixtures.flatMap(\.bytes))
        let parsed = try JVMRawConstantPool.parse(Array(bytes.data), at: 0).pool
        for slot in [4, 6, 12, 14, 16, 18] {
            #expect(parsed.entries[slot].isEmpty)
        }
    }

    @Test
    func constantPoolEntryEncodingPreservesModifiedUTF8Reference() throws {
        let pool = JVMConstantPool()
        let seedEntry: [UInt8] = [3, 0, 0, 0, 0]
        let padding = Array(repeating: seedEntry, count: 257).flatMap { $0 }
        try pool.seed(JVMRawConstantPool.parse([0x01, 0x02] + padding, at: 0).pool)

        let literal = KotlinStringSurrogateEncoding.fromUTF16CodeUnits([0xD800, 0, 0xD83D, 0xDE00, 0xDFFF])
        #expect(try pool.constant(.string(literal)) == 0x0103)
        #expect(try pool.constant(.string(literal)) == 0x0103)

        let utf8: [UInt8] = [
            1, 0, 14, 0xED, 0xA0, 0x80, 0xC0, 0x80, 0xED, 0xA0, 0xBD, 0xED, 0xB8, 0x80, 0xED, 0xBF, 0xBF,
        ]
        var bytes = JVMBytes()
        pool.write(to: &bytes)
        let expected: [UInt8] = [0x01, 0x04] + padding + utf8 + [8, 0x01, 0x02]
        #expect(Array(bytes.data) == expected)
    }
}
#endif
