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

    @Test func truncatedTailOfEachSupportedTagIsRejected() throws {
        for entry in Self.entries {
            let count: UInt8 = entry[0] == 5 || entry[0] == 6 ? 4 : 3
            for length in entry.indices {
                try checkRejected([0, count, 1, 0, 0] + entry.prefix(length))
            }
        }
    }

    @Test func invalidTagsAndOutOfRangeSlotsAreRejected() throws {
        let validTags = Set(Self.entries.map { $0[0] })
        for tag in UInt8.min...UInt8.max where !validTags.contains(tag) {
            try checkRejected([0, 2, tag] + Array(repeating: 0, count: 8))
        }
        for tag: UInt8 in [5, 6] {
            try checkRejected([0, 2, tag] + Array(repeating: 0, count: 8))
        }
        try checkRejected([0, 0])
        try checkRejected([0])
        try checkRejected([])
        for start in [-1, 1, 2, Int.max] {
            #expect(throws: JVMRawConstantPool.Invalid.self) {
                try JVMRawConstantPool.parse([0, 1], at: start)
            }
        }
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

    private func checkRejected(_ bytes: [UInt8]) throws {
        let response = try #require(LeanParser.runScan(JVMConstantPoolScanInput(bytes: bytes, start: 0)))
        #expect(response.endOffset == 0)
        #expect(response.sizes.isEmpty)
        #expect(throws: JVMRawConstantPool.Invalid.self) {
            try JVMRawConstantPool.parse(bytes, at: 0)
        }
    }
}
