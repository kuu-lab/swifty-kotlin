#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

struct KotlinMetadataD1DecodeLeanMigrationTests {
    @Test
    func markerEmptyNonASCIIAndFractionalBitCasesMatchReference() {
        let cases: [[UInt16]] = [
            [],
            [0],
            [0, 65, 0x20AC],
            [0xFFFF],
            [0xFFFF, 2],
            [0xFFFF, 0x20AD, 2],
            [0xFFFF, 0xD83D, 0xDE00, 2],
        ]
        for units in cases { assertMatchesReference(units) }
    }

    @Test
    func packedLegacyAndMissingMarkerCasesMatchReference() {
        let cases: [[UInt16]] = [
            [0xFFFF, 2, 2, 2, 2, 2, 2, 2, 2],
            [0xFFFF, 2, 3, 4, 5],
            [2, 2, 2, 2, 2, 2, 2, 2],
        ]
        for units in cases { assertMatchesReference(units) }
    }

    @Test
    func stringArrayBoundariesDoNotAffectPackedDecode() {
        let units: [UInt16] = [0xFFFF, 2, 3, 4, 5, 6, 7, 8, 9]
        let whole = String(decoding: units, as: UTF16.self)
        let first = String(decoding: Array(units.prefix(4)), as: UTF16.self)
        let second = String(decoding: Array(units.dropFirst(4)), as: UTF16.self)
        #expect(JVMKotlinClassMetadata.decode([whole]) == JVMKotlinClassMetadata.decode([first, second]))
        #expect(JVMKotlinClassMetadata.decode([whole]) == referenceDecode([whole]))
    }


    @Test
    func realKotlinMetadataFixtureMatchesReference() throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerBackendTests/Fixtures/ImportedComposeMultiDefaultMasks/PanelKt.class")
        var reader = JVMClassReader(bytes: Array(try Data(contentsOf: fixture)))
        let file = try reader.read()
        let annotation = try #require(file.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
        let value = try #require(annotation.values.first { $0.0 == "d1" }?.1)
        guard case .array(let chunks) = value else {
            Issue.record("missing JVM metadata d1 array")
            return
        }
        let strings = chunks.compactMap { chunk -> String? in
            guard case .constant(.string(let text)) = chunk else { return nil }
            return text
        }
        #expect(strings.count == chunks.count)
        let expected = referenceDecode(strings)
        #expect(!expected.isEmpty)
        #expect(JVMKotlinClassMetadata.decode(strings) == expected)
    }

    private func assertMatchesReference(_ units: [UInt16]) {
        let string = String(decoding: units, as: UTF16.self)
        let expected = referenceDecode([string])
        #expect(JVMKotlinClassMetadata.decode([string]) == expected)
        #expect(LeanParser.kotlinMetadataD1Decode(units: units) == expected)
    }

    private func referenceDecode(_ strings: [String]) -> [UInt8] {
        let units = strings.flatMap { $0.utf16 }
        guard let marker = units.first else { return [] }
        if marker == 0 { return units.dropFirst().map { UInt8(truncatingIfNeeded: $0) } }
        var buffer: UInt16 = 0
        var bits = 0
        var result: [UInt8] = []
        for unit in units.dropFirst(marker == 0xFFFF ? 1 : 0) {
            buffer |= ((unit &- 1) & 0x7F) << bits
            bits += 7
            if bits >= 8 {
                result.append(UInt8(truncatingIfNeeded: buffer))
                buffer >>= 8
                bits -= 8
            }
        }
        return result
    }
}
#endif
