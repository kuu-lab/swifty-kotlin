import Foundation
import Testing
@testable import CompilerCore

@Suite
struct JVMRawConstantPoolLeanParityTests {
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
        checkParity(pool)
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
        checkParity(pool)

        for (index, offset) in [(6, 1), (11, 1), (11, 3), (10, 1), (10, 3), (12, 1)] {
            var broken = slots
            broken[index - 1].replaceSubrange(offset...offset + 1, with: u2(target))
            let malformed = try parse(broken)
            if index != 12 {
                #expect(malformed.memberReference(11) == nil)
            }
            if index == 6 { #expect(malformed.className(6) == nil) }
            if index == 12 { #expect(malformed.string(12) == nil) }
            checkParity(malformed)
        }
    }

    @Test
    func emptyPoolAndWideEntries() throws {
        checkParity(JVMRawConstantPool())
        checkParity(try parse([]))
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
        checkParity(pool)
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

    private func checkParity(_ pool: JVMRawConstantPool) {
        func tagged(_ index: Int, _ tags: [UInt8]) -> Data? {
            guard pool.entries.indices.contains(index), let tag = pool.entries[index].first,
                  tags.contains(tag) else { return nil }
            return pool.entries[index]
        }

        func indexField(_ data: Data, _ offset: Int) -> Int {
            let start = data.startIndex + offset
            return Int(data[start]) << 8 | Int(data[start + 1])
        }

        func oldUTF8(_ index: Int) -> String? {
            tagged(index, [1]).map { String(decoding: $0.dropFirst(3), as: UTF8.self) }
        }

        func oldIndirect(_ index: Int, _ tag: UInt8) -> String? {
            tagged(index, [tag]).flatMap { oldUTF8(indexField($0, 1)) }
        }

        func oldMember(_ index: Int) -> [String]? {
            guard let member = tagged(index, [9, 10, 11]),
                  let owner = oldIndirect(indexField(member, 1), 7),
                  let pair = tagged(indexField(member, 3), [12]),
                  let name = oldUTF8(indexField(pair, 1)),
                  let descriptor = oldUTF8(indexField(pair, 3)) else { return nil }
            return [owner, name, descriptor]
        }

        for index in [-1] + Array(0...pool.count) + [Int.max] {
            #expect(pool.utf8(index) == oldUTF8(index))
            #expect(pool.className(index) == oldIndirect(index, 7))
            #expect(pool.string(index) == oldIndirect(index, 8))
            let member = pool.memberReference(index).map { [$0.owner, $0.name, $0.descriptor] }
            #expect(member == oldMember(index))
        }
    }
}
