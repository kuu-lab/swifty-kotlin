import Foundation
@testable import CompilerCore
import Testing

@Suite
struct InflateStoredBlockLeanParityTests {

    @Test
    func inflateStoredEmptyAndExactOutputLimit() throws {
        let empty: [UInt8] = [0x01, 0x00, 0x00, 0xFF, 0xFF]
        #expect(try Inflater.inflate(empty[...], uncompressedSize: 0).isEmpty)

        let exact: [UInt8] = [0x01, 0x02, 0x00, 0xFD, 0xFF, 0x41, 0x42]
        #expect(try Inflater.inflate(exact[...], uncompressedSize: 2) == [0x41, 0x42])
    }

    @Test
    func inflateStoredRejectsLengthMismatchAndTruncation() {
        let mismatch: [UInt8] = [0x01, 0x01, 0x00, 0x00, 0x00, 0x41]
        #expect(throws: KlibFormatError.corruptDeflateStream("stored block LEN/NLEN mismatch")) {
            _ = try Inflater.inflate(mismatch[...])
        }

        let shortPayload: [UInt8] = [0x01, 0x02, 0x00, 0xFD, 0xFF, 0x41]
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input in stored block")) {
            _ = try Inflater.inflate(shortPayload[...])
        }

        let shortHeader: [UInt8] = [0x01, 0x02]
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input in stored block")) {
            _ = try Inflater.inflate(shortHeader[...])
        }
    }
}
