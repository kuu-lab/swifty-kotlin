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


    @Test
    func resolvesDirectAndIndirectReferencesWithTwoByteIndices() throws {
        let modifiedUTF8: [UInt8] = [0xC0, 0x80, 0xED, 0xA0, 0xBD, 0xED, 0xB8, 0x80]
        let slots = Array(repeating: utf8("pad"), count: 255) + [
            utf8("pkg/Owner"),
            [7] + u2(256),
            utf8("method"),
            utf8("()V"),
            [12] + u2(258) + u2(259),
            [8] + u2(258),
            [9] + u2(257) + u2(260),
            [10] + u2(257) + u2(260),
            [11] + u2(257) + u2(260),
            utf8(modifiedUTF8),
            [8] + u2(265),
            utf8(""),
            utf8("名前"),
        ]
        let pool = try parse(slots)
        #expect(pool.className(257) == "pkg/Owner")
        #expect(pool.string(261) == "method")
        for index in 262...264 {
            let member = try #require(pool.memberReference(index))
            #expect(member.owner == "pkg/Owner")
            #expect(member.name == "method")
            #expect(member.descriptor == "()V")
        }
        #expect(pool.utf8(265) == String(decoding: modifiedUTF8, as: UTF8.self))
        #expect(pool.string(266) == pool.utf8(265))
        #expect(pool.utf8(267) == "")
        #expect(pool.utf8(268) == "名前")
    }

    @Test(arguments: [0, 1, 2, 3, 4, 5, 12, 65_535])
    func rejectsInvalidReferencesInEachLink(target: Int) throws {
        let slots = [
            [5, 0, 0, 0, 0, 0, 0, 0, 1],
            [],
            [6, 0, 0, 0, 0, 0, 0, 0, 0],
            [],
            [3, 0, 0, 0, 42],
            [7] + u2(7),
            utf8("pkg/Owner"),
            utf8("field"),
            utf8("I"),
            [12] + u2(8) + u2(9),
            [9] + u2(6) + u2(10),
            [8] + u2(8),
        ]
        let pool = try parse(slots)
        #expect(pool.entries[2].isEmpty)
        #expect(pool.entries[4].isEmpty)
        #expect(pool.integer(5) == 42)

        for (index, offset) in [(6, 1), (11, 1), (11, 3), (10, 1), (10, 3), (12, 1)] {
            var broken = slots
            broken[index - 1].replaceSubrange(offset...offset + 1, with: u2(target))
            let malformed = try parse(broken)
            if index != 12 {
                #expect(malformed.memberReference(11) == nil)
            }
            if index == 6 { #expect(malformed.className(6) == nil) }
            if index == 12 { #expect(malformed.string(12) == nil) }
        }
    }

    @Test
    func emptyPoolAndWideEntries() throws {
        for empty in [JVMRawConstantPool(), try parse([])] {
            #expect(empty.utf8(1) == nil)
            #expect(empty.className(1) == nil)
            #expect(empty.string(1) == nil)
            #expect(empty.memberReference(1) == nil)
        }
        let slots = [
            [5, 0, 0, 0, 0, 0, 0, 0, 1],
            [],
            [6, 0, 0, 0, 0, 0, 0, 0, 0],
            [],
            utf8("after wide entries"),
            [7] + u2(5),
            [8] + u2(2),
            [8] + u2(4),
        ]
        let pool = try parse(slots)
        #expect(pool.className(6) == "after wide entries")
        #expect(pool.string(7) == nil)
        #expect(pool.string(8) == nil)
    }

    private func u2(_ value: Int) -> [UInt8] {
        [UInt8(value >> 8), UInt8(truncatingIfNeeded: value)]
    }

    private func utf8(_ string: String) -> [UInt8] {
        utf8(Array(string.utf8))
    }

    private func utf8(_ bytes: [UInt8]) -> [UInt8] {
        [1] + u2(bytes.count) + bytes
    }

    private func parse(_ slots: [[UInt8]]) throws -> JVMRawConstantPool {
        let bytes = [0xCA, 0xFE, 0xBA, 0xBE] + u2(slots.count + 1) + slots.flatMap { $0 }
        let (pool, end) = try JVMRawConstantPool.parse(bytes + [0xFE], at: 4)
        #expect(end == bytes.count)
        #expect(pool.entries == [Data()] + slots.map { Data($0) })
        return pool
    }
}
