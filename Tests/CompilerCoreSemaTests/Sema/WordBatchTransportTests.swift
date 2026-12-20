@testable import CompilerCore
import Testing

@Suite
struct WordBatchTransportTests {
    // ClosureCapturePlan uses 5 words per row and a 1-word dispatch key.
    // 51 rows fill the 2 KiB temporary allocation; 52 cross into the heap.
    @Test(arguments: [1, 51, 52, 80])
    func preservesRowContentsAndOrdering(count: Int) throws {
        let inputs = (0 ..< count).map { index in
            ClosureCapturePlanInput(captureCount: UInt64(index + 1), captureIndex: UInt64(index))
        }
        let results = try #require(LeanParser.runWordBatch(inputs))
        #expect(results.count == count)
        for (index, result) in results.enumerated() {
            #expect(result.valid)
            #expect(result.slotCount == UInt64(index + 3))
            #expect(result.fieldOffset == UInt64(index + 2))
        }
    }

    private struct RejectedRequest: LeanWordRequest {
        // No generated typed operation has a dispatch key of zero.
        static let key: UInt64 = 0
        static let inputWidth = 1
        static let outputWidth = 1

        func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
            words[start] = 0
        }

        static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> UInt64? {
            words[start]
        }
    }

    private struct OverflowingRequest: LeanWordRequest {
        static let key: UInt64 = 0
        static let inputWidth = Int.max
        static let outputWidth = 1

        func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
            Issue.record("An overflowing request must not be encoded")
        }

        static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> UInt64? {
            Issue.record("An overflowing request must not be decoded")
            return nil
        }
    }

    @Test
    func preservesUnavailableResultsAndRejectsOverflow() {
        #expect(LeanParser.runWordBatch([] as [ClosureCapturePlanInput]) == nil)
        #expect(LeanParser.runWordBatch([RejectedRequest()]) == nil)
        #expect(LeanParser.runWordBatch(Array(repeating: RejectedRequest(), count: 128)) == nil)
        #expect(LeanParser.runWordBatch([OverflowingRequest()]) == nil)
        #expect(LeanParser.runWordBatch([OverflowingRequest(), OverflowingRequest()]) == nil)
    }
}
