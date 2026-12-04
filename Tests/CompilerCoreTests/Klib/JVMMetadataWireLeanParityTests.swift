@testable import CompilerCore
import Testing

@Suite
struct JVMMetadataWireLeanParityTests {
    @Test(arguments: [
        [0x80],
        Array(repeating: 0x80, count: 9) + [0x02],
        Array(repeating: 0x80, count: 9) + [0x01],
        [0x01],
        [0x00, 0x08, 0x80],
        [0x00, 0x0A] + Array(repeating: 0x80, count: 9) + [0x01],
        [0x00, 0x0A, 0x02, 0x00],
        [0x00, 0x09, 0x00],
        [0x00, 0x0D, 0x00],
        [0x00, 0x0B],
        [0x05, 0x0A, 0x03, 0x22, 0x01, 0x80],
    ] as [[UInt8]])
    func malformedWireRetainsInvalidClassError(_ bytes: [UInt8]) {
        #expect(throws: JVMClassReader.Invalid.self) {
            try JVMKotlinClassMetadata.read(annotation(bytes))
        }
    }

    @Test
    func preservesJVMFieldHandlingAcrossSkippedFixedFields() throws {
        let bytes: [UInt8] = [
            0x80, 0x00,
            0x08, 0x2A,
            0x0D, 0, 0, 0, 0,
            0x09, 0, 0, 0, 0, 0, 0, 0, 0,
            0x80, 0x80, 0x80, 0x80, 0x10, 0
        ]
        let decoded = try JVMKotlinClassMetadata.read(annotation(bytes))
        let metadata = try #require(decoded)
        #expect(metadata.classFlags == 42)
    }

    @Test
    func lengthDelimitedCursorMatchesKlibScannerRange() throws {
        let length = 130
        let payload = Array(repeating: UInt8(0xA5), count: length)
        let bytes = [0, 0, 0x0A, 0x82, 0x01] + payload + [0x10, 0x2A]
        let message = bytes[2...]
        let fields = try ProtoFields(message)
        var cursor = ProtoCursor(bytes[3...])
        let consumed = try cursor.readLengthDelimited()
        #expect(fields.wireValues(1) == [.bytes(consumed)])
        guard case .bytes(let scanned) = try #require(fields.wireValues(1).first) else {
            Issue.record("expected a length-delimited field")
            return
        }
        #expect(consumed.startIndex == scanned.startIndex)
        #expect(cursor.position == scanned.endIndex)
        #expect(try cursor.readVarint() == 0x10)
        #expect(try cursor.readVarint() == fields.varint(2))
    }

    private func annotation(_ bytes: [UInt8]) -> JVMAnnotation {
        let data = String(decoding: [0] + bytes.map(UInt16.init), as: UTF16.self)
        return JVMAnnotation(descriptor: "Lkotlin/Metadata;", values: [
            ("d1", .array([.constant(.string(data))])),
            ("d2", .array([.constant(.string("name"))])),
        ])
    }
}
