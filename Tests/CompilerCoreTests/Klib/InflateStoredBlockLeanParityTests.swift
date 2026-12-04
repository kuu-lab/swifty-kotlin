@testable import CompilerCore
import Foundation
import Testing

@Suite
struct InflateStoredBlockLeanParityTests {
    private func plan(
        bitCount: UInt64,
        index: UInt64,
        inputCount: UInt64,
        outputRemaining: UInt64,
        len: UInt16
    ) -> [UInt64]? {
        let nlen = ~len
        return LeanParser.klibStoredBlock([
            bitCount,
            index,
            inputCount,
            outputRemaining,
            UInt64(len & 0xFF),
            UInt64(len >> 8),
            UInt64(nlen & 0xFF),
            UInt64(nlen >> 8),
        ])
    }

    @Test
    func leanPlanComputesAlignedCopyRangeAndNextPosition() {
        #expect(plan(bitCount: 5, index: 1, inputCount: 7, outputRemaining: 2, len: 2) == [0, 1, 2, 5, 7, 7])
        #expect(plan(bitCount: 13, index: 2, inputCount: 7, outputRemaining: 2, len: 2) == [0, 1, 2, 5, 7, 7])
        #expect(plan(bitCount: 5, index: 1, inputCount: 5, outputRemaining: 2, len: 0) == [0, 1, 0, 5, 5, 5])
    }

    @Test
    func leanPlanRejectsBadRangesInLegacyOrder() {
        #expect(plan(bitCount: 5, index: 1, inputCount: 6, outputRemaining: 2, len: 2) == [1])
        #expect(plan(bitCount: 5, index: 1, inputCount: 7, outputRemaining: 1, len: 2) == [3])
        #expect(LeanParser.klibStoredBlock([5, 1, 7, 2, 1, 0, 0, 0]) == [2])
        #expect(LeanParser.klibStoredBlock([5, 1, 4, 0, 0, 0, 255, 255]) == [1])
    }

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
