#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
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
    func classfileScalarRejectsOutOfRangeWords() {
        #expect(LeanJVMClassfileScalar.checkedEncoding(width: 2, value: UInt64(UInt16.max)) != nil)
        #expect(LeanJVMClassfileScalar.checkedEncoding(width: 4, value: UInt64(UInt32.max)) != nil)
        #expect(LeanJVMClassfileScalar.checkedEncoding(width: 2, value: UInt64(UInt16.max) + 1) == nil)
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
#endif
