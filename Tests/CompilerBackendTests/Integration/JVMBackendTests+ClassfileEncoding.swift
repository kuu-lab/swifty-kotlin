#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import RuntimeABI
import Testing

extension JVMBackendTests {
    @Test
    func classfileScalarWritesBigEndianBytes() {
        var twoBytes = JVMBytes()
        twoBytes.u2(0x1234)
        #expect(twoBytes.data == Data([0x12, 0x34]))
        var fourBytes = JVMBytes()
        fourBytes.u4(0x12345678)
        #expect(fourBytes.data == Data([0x12, 0x34, 0x56, 0x78]))
    }

    @Test
    func classfileScalarPreservesGoldenClassfileBytes() throws {
        let program = JVMProgram(internalClassName: "EndianFixtureKt", sourceFileName: "EndianFixture.kt",
                                 functions: [], hasMain: false, moduleName: "test")
        var type = JVMClass(name: "EndianFixture", superclass: "java/lang/Object", interfaces: [],
                            access: 0x0031, functions: [], properties: [])
        type.emitMetadata = false
        type.extraFields = [
            JVMField(owner: type.name, name: "pattern", type: .int, access: 0x0019, constantValue: .int(0x12345678)),
        ]

        let actual = try JVMClassFile.emit(type, program: program, classIndex: .init(program))
        let hex = """
        ca fe ba be 00 00 00 34 00 0e
        01 00 0d 45 6e 64 69 61 6e 46 69 78 74 75 72 65
        07 00 01
        01 00 10 6a 61 76 61 2f 6c 61 6e 67 2f 4f 62 6a 65 63 74
        07 00 03
        01 00 07 70 61 74 74 65 72 6e
        01 00 01 49
        01 00 04 43 6f 64 65
        01 00 0d 53 74 61 63 6b 4d 61 70 54 61 62 6c 65
        01 00 0a 53 6f 75 72 63 65 46 69 6c 65
        01 00 10 45 6e 64 69 61 6e 46 69 78 74 75 72 65 2e 6b 74
        01 00 09 53 69 67 6e 61 74 75 72 65
        01 00 0d 43 6f 6e 73 74 61 6e 74 56 61 6c 75 65
        03 12 34 56 78
        00 31 00 02 00 04 00 00 00 01
        00 19 00 05 00 06 00 01 00 0c 00 00 00 02 00 0d
        00 00 00 01 00 09 00 00 00 02 00 0a
        """
        let expected = try hex.split(whereSeparator: \.isWhitespace).map {
            try #require(UInt8($0, radix: 16))
        }
        #expect(actual == Data(expected))
    }
}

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
