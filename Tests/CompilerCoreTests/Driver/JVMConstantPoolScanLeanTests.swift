import Foundation
import Testing
@testable import CompilerCore

@Suite struct JVMConstantPoolScanLeanTests {
    private static let entries: [[UInt8]] = [
        [1, 0, 0],
        [1, 0, 3, 0x61, 0xC0, 0x80],
        [3, 1, 2, 3, 4],
        [4, 1, 2, 3, 4],
        [5, 1, 2, 3, 4, 5, 6, 7, 8],
        [6, 1, 2, 3, 4, 5, 6, 7, 8],
        [7, 1, 2],
        [8, 1, 2],
        [9, 1, 2, 3, 4],
        [10, 1, 2, 3, 4],
        [11, 1, 2, 3, 4],
        [12, 1, 2, 3, 4],
        [15, 1, 2, 3],
        [16, 1, 2],
        [17, 1, 2, 3, 4],
        [18, 1, 2, 3, 4],
        [19, 1, 2],
        [20, 1, 2],
    ]

    @Test func allTagsAndWideSlotsMatchFixture() throws {
        let entries = Self.entries
        let slots: [[UInt8]] = [[]]
            + Array(entries.prefix(5)) + [[]]
            + [entries[5], []] + Array(entries.dropFirst(6))
        try check(slots: slots)
    }

    @Test func emptyPoolAndLargestUTF8PayloadMatchFixtures() throws {
        try check(slots: [[]])
        let utf8 = [UInt8(1), 0xFF, 0xFF] + Array(repeating: UInt8(0x61), count: 65_535)
        try check(slots: [[], utf8])
    }

    @Test func maximumSlotCountIncludesLastWideContinuation() throws {
        let emptyUTF8: [UInt8] = [1, 0, 0]
        let wide: [UInt8] = [6, 1, 2, 3, 4, 5, 6, 7, 8]
        let slots: [[UInt8]] = [[]] + Array(repeating: emptyUTF8, count: 65_532) + [wide, []]
        try check(slots: slots)
    }

    private func check(slots: [[UInt8]]) throws {
        let count = UInt16(slots.count)
        let prefix: [UInt8] = [0xFE, 0xFD, 0xFC]
        let header = [UInt8(count >> 8), UInt8(truncatingIfNeeded: count)]
        let bytes = prefix + header + slots.flatMap { $0 }
        let parsed = try JVMRawConstantPool.parse(bytes + [0xFF], at: prefix.count)
        #expect(parsed.end == bytes.count)
        #expect(parsed.pool.entries == slots.map { Data($0) })
    }

}
