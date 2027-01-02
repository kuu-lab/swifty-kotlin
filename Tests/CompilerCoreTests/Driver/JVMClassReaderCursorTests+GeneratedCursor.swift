@testable import CompilerCore
import Testing

extension JVMClassReaderCursorTests {
    @Test
    func truncatedReadsConsumeOnlyTheAvailableTail() {
        for width in [LeanParser.JVMClassCursorWidth.u1, .u2, .u4] {
            for remaining in 0 ..< Int(width.rawValue) {
                let bytes = [UInt8](repeating: 0xFF, count: remaining + 1)
                var position = 1
                #expect(LeanParser.scanJVMClassCursor(bytes, position: &position, width: width) == nil)
                #expect(position == bytes.count)
            }
        }
    }

    @Test
    func invalidOffsetsDoNotMoveTheCursor() {
        let bytes: [UInt8] = [1, 2, 3, 4]
        for offset in [Int.min, -1, 5, Int.max] {
            var position = offset
            #expect(LeanParser.scanJVMClassCursor(bytes, position: &position, width: .u4) == nil)
            #expect(LeanParser.scanJVMClassCursor(bytes, position: &position, width: .skip) == nil)
            #expect(position == offset)
        }
    }

    @Test
    func emptyCursorIsADomainResultAndNotATransportFailure() throws {
        let invalid = JVMClassCursorInput(
            size: 0, offset: 0, width: 1, distance: 0, b0: 1, b1: 2, b2: 3, b3: 4
        )
        let transport = try #require(LeanParser.wordTransport)
        let result = try transport.call(invalid)
        #expect(!result.valid)
        #expect(result.value == UInt64(UInt32.max) + 1)
        #expect(result.next == 0)
        var position = 0
        #expect(LeanParser.scanJVMClassCursor([], position: &position, width: .skip) == 0)
        #expect(position == 0)
    }
}
