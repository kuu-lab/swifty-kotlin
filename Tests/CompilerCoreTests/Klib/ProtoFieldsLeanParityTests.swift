@testable import CompilerCore
import Testing

@Suite
struct ProtoFieldsLeanParityTests {
    @Test
    func productReaderPreservesFieldOrderAndByteRanges() throws {
        let message: [UInt8] = [
            0x0A, 0x02, 0xAA, 0xBB, // Field 1, length-delimited.
            0x08, 0x07, // Field 1, varint.
            0x0A, 0x01, 0xCC, // Field 1, length-delimited.
        ]
        let proto = try ProtoFields(message)
        let values = proto.wireValues(1)
        #expect(values.count == 3)
        guard case .bytes(let first) = values[0],
              case .varint(let scalar) = values[1],
              case .bytes(let second) = values[2] else {
            Issue.record("unexpected wire values: \(values)")
            return
        }
        #expect(Array(first) == [0xAA, 0xBB])
        #expect(scalar == 7)
        #expect(Array(second) == [0xCC])
    }
}
