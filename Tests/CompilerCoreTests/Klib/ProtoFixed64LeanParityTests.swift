@testable import CompilerCore
import Testing

@Suite
struct ProtoFixed64LeanParityTests {
    @Test
    func truncatedReadsLeaveCursorInPlace() throws {
        let field: [UInt8] = [0xCC, 0x11, 1, 2, 3, 4, 5, 6, 7]
        for remaining in 0 ..< 8 {
            let message = field.dropFirst().prefix(1 + remaining)
            var cursor = ProtoCursor(message)
            #expect(try cursor.readVarint() == 0x11)
            let start = cursor.position
            #expect(throws: KlibFormatError.corruptProto("truncated fixed64")) {
                try cursor.readFixed64()
            }
            #expect(cursor.position == start)
            #expect(throws: KlibFormatError.corruptProto("truncated fixed64")) {
                try ProtoFields(message)
            }
        }
    }

}
