@testable import CompilerCore
import Testing

@Suite
struct JVMClassReaderCursorTests {
    @Test
    func readsBigEndianWordsFromTheCurrentPosition() throws {
        var reader = JVMClassReader(bytes: [
            0, 0x80, 0xFE, 0xDC, 0xCA, 0xFE, 0xBA, 0xBE, 0xFF, 0xFF, 0xFF, 0xFF,
        ], offset: 1)
        #expect(try reader.u1() == 0x80)
        #expect(reader.offset == 2)
        #expect(try reader.u2() == 0xFEDC)
        #expect(reader.offset == 4)
        #expect(try reader.u4() == 0xCAFEBABE)
        #expect(reader.offset == 8)
        #expect(try reader.u4() == UInt32.max)
        #expect(reader.offset == reader.bytes.count)
    }

    @Test(arguments: 0...3)
    func commitsOnlyAvailableBytesAtEOF(_ remaining: Int) throws {
        let bytes: [UInt8] = [0, 0xCA, 0xFE, 0xBA]
        var reader = JVMClassReader(bytes: Array(bytes.prefix(remaining + 1)), offset: 1)
        #expect(throws: JVMClassReader.Invalid.self) { try reader.u4() }
        #expect(reader.offset == remaining + 1)
        #expect(throws: JVMClassReader.Invalid.self) { try reader.u1() }
        #expect(reader.offset == remaining + 1)
    }

    @Test(arguments: 0...1)
    func commitsOnlyAvailableBytesForTruncatedU2(_ remaining: Int) throws {
        let bytes: [UInt8] = [0, 0xFF]
        var reader = JVMClassReader(bytes: Array(bytes.prefix(remaining + 1)), offset: 1)
        #expect(throws: JVMClassReader.Invalid.self) { try reader.u2() }
        #expect(reader.offset == remaining + 1)
    }

    @Test(arguments: [-1, Int.min, 3, Int.max])
    func rejectedSkipKeepsTheOriginalPosition(_ distance: Int) throws {
        var reader = JVMClassReader(bytes: [0, 0x12, 0x34], offset: 1)
        #expect(throws: JVMClassReader.Invalid.self) { try reader.skip(distance) }
        #expect(reader.offset == 1)
        #expect(try reader.u2() == 0x1234)
    }

    @Test
    func allowsExactAndZeroLengthSkips() throws {
        var reader = JVMClassReader(bytes: [0x12, 0x34, 0xFF])
        try reader.skip(0)
        #expect(reader.offset == 0)
        #expect(try reader.u1() == 0x12)
        try reader.skip(2)
        #expect(reader.offset == 3)
        try reader.skip(0)
        #expect(reader.offset == 3)
        #expect(throws: JVMClassReader.Invalid.self) { try reader.skip(1) }
        #expect(reader.offset == 3)
    }

    @Test
    func preservesThePositionAtAndPastEmptyInput() throws {
        var reader = JVMClassReader(bytes: [])
        try reader.skip(0)
        #expect(throws: JVMClassReader.Invalid.self) { try reader.u1() }
        #expect(reader.offset == 0)

        reader.offset = 1
        #expect(throws: JVMClassReader.Invalid.self) { try reader.u4() }
        #expect(throws: JVMClassReader.Invalid.self) { try reader.skip(0) }
        #expect(reader.offset == 1)
    }

    @Test
    func readsConstantPoolFieldsMethodsAndAttributes() throws {
        func utf8(_ text: String) -> [UInt8] {
            [1, 0, UInt8(text.utf8.count)] + Array(text.utf8)
        }

        var bytes: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52, 0, 12]
        bytes += utf8("example/Cursor")
        bytes += [7, 0, 1]
        bytes += utf8("java/lang/Object")
        bytes += [7, 0, 3]
        bytes += utf8("number")
        bytes += utf8("I")
        bytes += [3, 0x12, 0x34, 0x56, 0x78]
        bytes += utf8("ConstantValue")
        bytes += utf8("method")
        bytes += utf8("()V")
        bytes += utf8("Opaque")
        let header: [UInt8] = [0x04, 0x21, 0, 2, 0, 4, 0, 0]
        let fields: [UInt8] = [0, 1, 0, 0x19, 0, 5, 0, 6, 0, 1, 0, 8, 0, 0, 0, 2, 0, 7]
        let methods: [UInt8] = [0, 1, 0x04, 0x01, 0, 9, 0, 10, 0, 1, 0, 11, 0, 0, 0, 1, 0xEF]
        let attributes: [UInt8] = [0, 1, 0, 11, 0, 0, 0, 2, 0xAB, 0xCD]
        bytes += header + fields + methods + attributes

        var reader = JVMClassReader(bytes: bytes)
        let result = try reader.read()
        #expect(result.name == "example/Cursor")
        #expect(result.superclass == "java/lang/Object")
        let field = try #require(result.fields.first)
        #expect(field.name == "number")
        guard case let .int(value)? = field.constantValue else {
            Issue.record("Expected an integer ConstantValue")
            return
        }
        #expect(value == 0x12345678)
        let method = try #require(result.methods.first)
        #expect(method.name == "method")
        #expect(method.descriptor == "()V")
        #expect(reader.offset == bytes.count)

        var truncated = JVMClassReader(bytes: Array(bytes.dropLast()))
        #expect(throws: JVMClassReader.Invalid.self) { try truncated.read() }
        #expect(truncated.offset == bytes.count - 2)
    }
}
