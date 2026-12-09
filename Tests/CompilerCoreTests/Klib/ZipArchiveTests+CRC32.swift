@testable import CompilerCore
import Foundation
import Testing

extension ZipArchiveTests {
    /// Reference slicing-by-8 table implementation, copied from the
    /// pre-migration Swift product path for byte-exact comparison.
    private static let referenceCRCTables: [[UInt32]] = {
        let byteTable: [UInt32] = (0 ..< 256).map { value in
            var crc = UInt32(value)
            for _ in 0 ..< 8 {
                crc = (crc & 1 == 1) ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
            return crc
        }
        var tables = [byteTable]
        for index in 0 ..< 7 {
            tables.append(tables[index].map { byteTable[Int($0 & 0xFF)] ^ ($0 >> 8) })
        }
        return tables
    }()

    private static func referenceCRC32(_ bytes: [UInt8]) -> UInt32 {
        bytes.withUnsafeBytes { buffer in
            let tables = referenceCRCTables
            var crc: UInt32 = 0xFFFF_FFFF
            var offset = 0
            while offset <= buffer.count - 8 {
                let word = UInt64(littleEndian: buffer.loadUnaligned(fromByteOffset: offset, as: UInt64.self)) ^ UInt64(crc)
                crc = tables[7][Int(word & 0xFF)]
                    ^ tables[6][Int((word >> 8) & 0xFF)]
                    ^ tables[5][Int((word >> 16) & 0xFF)]
                    ^ tables[4][Int((word >> 24) & 0xFF)]
                    ^ tables[3][Int((word >> 32) & 0xFF)]
                    ^ tables[2][Int((word >> 40) & 0xFF)]
                    ^ tables[1][Int((word >> 48) & 0xFF)]
                    ^ tables[0][Int(word >> 56)]
                offset += 8
            }
            for byte in buffer[offset...] {
                crc = tables[0][Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
            return crc ^ 0xFFFF_FFFF
        }
    }

    @Test
    func leanCRCMatchesTableAroundOneMegabyteBoundary() {
        for count in [(1 << 20) - 1, 1 << 20, (1 << 20) + 1] {
            let bytes = (0 ..< count).map { UInt8(truncatingIfNeeded: $0 * 31 &+ $0 >> 3) }
            #expect(ZipArchive.crc32(bytes) == Self.referenceCRC32(bytes))
        }
    }

    @Test
    func leanCRCMatchesTableAcrossChunkAndByteMisalignment() {
        // Sizes crossing the 64 KiB Lean chunk boundary at every 8-byte phase.
        for misalignment in 0 ..< 8 {
            let count = 64 * 1024 + misalignment + 1
            let bytes = (0 ..< count).map { UInt8(truncatingIfNeeded: $0 ^ ($0 >> 5)) }
            #expect(ZipArchive.crc32(bytes) == Self.referenceCRC32(bytes))
        }
    }

    @Test
    func leanCRCMatchesTableForEveryByteValue() {
        var bytes: [UInt8] = []
        for round in 0 ..< 4 {
            for value in 0 ..< 256 {
                bytes.append(UInt8(value))
            }
            // Shift the phase so values land on different 8-byte alignments.
            bytes.append(UInt8(round))
        }
        #expect(ZipArchive.crc32(bytes) == Self.referenceCRC32(bytes))
        for value in 0 ..< 256 {
            #expect(ZipArchive.crc32([UInt8(value)]) == Self.referenceCRC32([UInt8(value)]))
        }
    }

    @Test
    func leanCRCMatchesTableOnRealKlibFixture() throws {
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/demo.klib")
        guard FileManager.default.fileExists(atPath: fixtureURL.path) else {
            return
        }
        let bytes = Array(try Data(contentsOf: fixtureURL))
        #expect(ZipArchive.crc32(bytes) == Self.referenceCRC32(bytes))
        let archive = try ZipArchive(bytes: bytes)
        // CRC validation inside contents(of:) exercises the production path.
        for entry in archive.entries where !entry.isDirectory {
            _ = try archive.contents(of: entry)
        }
    }
}
