#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension RuntimeReflectionMetadataEmitterTests {
    @Test
    func testExactBytesPreserveFirstOccurrenceStringOrder() {
        let records = [
            MetadataRecord(kind: .class, mangledName: "m1", fqName: "test.Same", superFQName: "test.Base"),
            MetadataRecord(kind: .interface, mangledName: "m2", fqName: "test.Same", superFQName: "test.Base"),
        ]
        let data = RuntimeReflectionMetadataEmitter.serialize(records)

        func u32(_ offset: Int) -> UInt32 {
            data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
        }
        func string(at offset: inout Int) -> String {
            let length = Int(u32(offset)); offset += 4
            let value = String(decoding: data[offset ..< offset + length], as: UTF8.self)
            offset += length
            return value
        }

        #expect(u32(12) == UInt32(16 + 24 * 2))
        let tableOffset = Int(u32(12))
        #expect(u32(tableOffset) == 3)
        var offset = tableOffset + 4
        #expect(string(at: &offset) == "test.Same")
        #expect(string(at: &offset) == "Same")
        #expect(string(at: &offset) == "test.Base")
        #expect(offset == data.count)

        // fqName, simpleName, and superName indices of both records reuse the
        // first occurrences in the shared table.
        #expect(u32(20) == 0)
        #expect(u32(24) == 1)
        #expect(u32(28) == 2)
        #expect(u32(44) == 0)
        #expect(u32(48) == 1)
        #expect(u32(52) == 2)
    }

    @Test
    func testStringIndicesSurviveTableGrowthAndCrossFieldReuse() throws {
        let names = (0..<256).map { "Type\($0)" }
        let qualifiedNames = names.map { "test.\($0)" }
        var records = qualifiedNames.enumerated().map { index, name in
            MetadataRecord(
                kind: .class,
                mangledName: name,
                fqName: name,
                superFQName: index == 0 ? nil : qualifiedNames[index - 1]
            )
        }
        records.append(MetadataRecord(
            kind: .class,
            mangledName: names[0],
            fqName: names[0],
            superFQName: qualifiedNames[names.count - 1]
        ))

        let data = RuntimeReflectionMetadataEmitter.serialize(records)
        let tableOffset = 16 + 24 * records.count
        try #require(data.count >= tableOffset + 4)

        func u32(_ offset: Int) -> UInt32 {
            data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
        }

        #expect(u32(12) == UInt32(tableOffset))
        for index in names.indices {
            let offset = 16 + 24 * index
            #expect(u32(offset + 4) == UInt32(2 * index))
            #expect(u32(offset + 8) == UInt32(2 * index + 1))
            #expect(u32(offset + 12) == (index == 0 ? 0xFFFFFFFF : UInt32(2 * (index - 1))))
        }
        let lastRecordOffset = 16 + 24 * names.count
        #expect(u32(lastRecordOffset + 4) == 1)
        #expect(u32(lastRecordOffset + 8) == 1)
        #expect(u32(lastRecordOffset + 12) == UInt32(2 * (names.count - 1)))

        #expect(u32(tableOffset) == UInt32(2 * names.count))
        var offset = tableOffset + 4
        for name in zip(qualifiedNames, names).flatMap({ [$0.0, $0.1] }) {
            try #require(offset + 4 + name.utf8.count <= data.count)
            #expect(u32(offset) == UInt32(name.utf8.count))
            offset += 4
            #expect(data[offset ..< offset + name.utf8.count].elementsEqual(name.utf8))
            offset += name.utf8.count
        }
        #expect(offset == data.count)
    }

    @Test
    func stringTablePreservesByteIdentityAndOptionalSuperNames() throws {
        let records = [
            MetadataRecord(kind: .class, mangledName: "first", fqName: "p.é"),
            MetadataRecord(kind: .class, mangledName: "second", fqName: "p.e\u{301}", superFQName: ""),
            MetadataRecord(kind: .class, mangledName: "third", fqName: "", superFQName: "p.é"),
            MetadataRecord(kind: .class, mangledName: "fourth", fqName: "p.e\u{301}...", superFQName: "é"),
        ]
        let data = try #require(serializeReflectionMetadataWithLean(records: records))
        func u32(_ offset: Int) -> UInt32 {
            data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
        }
        let expectedIndices: [[UInt32]] = [
            [0, 1, 0xFFFFFFFF], [2, 3, 4], [4, 4, 0], [5, 3, 1],
        ]
        let expectedStrings = ["p.é", "é", "p.e\u{301}", "e\u{301}", "", "p.e\u{301}..."]
        let tableOffset = 16 + 24 * records.count
        try #require(data.count >= tableOffset + 4)
        #expect(u32(12) == UInt32(tableOffset))
        for (index, indices) in expectedIndices.enumerated() {
            let offset = 16 + 24 * index
            #expect([u32(offset + 4), u32(offset + 8), u32(offset + 12)] == indices)
        }
        #expect(u32(tableOffset) == UInt32(expectedStrings.count))
        var offset = tableOffset + 4
        for string in expectedStrings {
            try #require(offset + 4 + string.utf8.count <= data.count)
            #expect(u32(offset) == UInt32(string.utf8.count))
            offset += 4
            #expect(data[offset ..< offset + string.utf8.count].elementsEqual(string.utf8))
            offset += string.utf8.count
        }
        #expect(offset == data.count)
    }
}

extension RuntimeReflectionMetadataEmitterTests {
    @Test
    func packageReflectionSerializationRetainsExactEmptyAndMixedBytes() throws {
        let empty: [UInt8] = [0x4B, 0x4B, 0x52, 0x4D, 1, 0, 0, 0, 0, 0, 0, 0, 16, 0, 0, 0, 0, 0, 0, 0]
        #expect(serializeReflectionMetadataWithLean(records: []) == Data(empty))
        let record = MetadataRecord(kind: .class, mangledName: "type", fqName: "p.é",
                                    arity: Int.min, declaredInstanceSizeWords: 2,
                                    superFQName: "p.é", isDataClass: true, isSealedClass: true)
        let expected: [UInt8] = [
            0x4B, 0x4B, 0x52, 0x4D, 1, 0, 0, 0, 1, 0, 0, 0, 40, 0, 0, 0,
            SymbolKind.class.transportOrdinal, 3, 0, 0,
            0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0,
            0xFF, 0xFF, 0xFF, 0xFF, 2, 0, 0, 0,
            2, 0, 0, 0, 4, 0, 0, 0, 0x70, 0x2E, 0xC3, 0xA9, 2, 0, 0, 0, 0xC3, 0xA9,
        ]
        #expect(serializeReflectionMetadataWithLean(records: [record]) == Data(expected))
    }

    @Test(arguments: 0 ..< 8)
    func reflectionSerializationPreservesEveryFinalWordLength(remainder: Int) {
        let name = String(repeating: "x", count: 7 + remainder) + "Z"
        let record = MetadataRecord(kind: .class, mangledName: "type", fqName: name)
        let data = RuntimeReflectionMetadataEmitter.serialize([record])

        #expect(data.count == 48 + name.utf8.count)
        #expect(data.suffix(name.utf8.count).elementsEqual(name.utf8))
    }
}

extension RuntimeReflectionMetadataEmitterTests {
    @Test(arguments: 0 ... 15)
    func fallbackWordsPreserveLittleEndianOrderAndPadTail(byteCount: Int) {
        let data = Data((0 ..< byteCount).map { UInt8(truncatingIfNeeded: $0 * 61 + 0x80) })
        var indices: [Int] = []
        var words: [UInt64] = []
        RuntimeReflectionMetadataEmitter.forEachMetadataWord(data) { index, word in
            indices.append(index)
            words.append(word)
        }
        #expect(indices == Array(0 ..< (byteCount + 7) / 8))
        let encoded = words.flatMap { word in
            (0 ..< 8).map { UInt8(truncatingIfNeeded: word >> ($0 * 8)) }
        }
        #expect(Array(encoded.prefix(byteCount)) == Array(data))
        #expect(encoded.dropFirst(byteCount).allSatisfy { $0 == 0 })
        #expect(encoded.count == ((byteCount + 7) / 8) * 8)
    }
}
#endif
