@testable import CompilerCore
import Foundation
import Testing

extension ZipArchiveTests {
    @Test
    func directoryPreservesOrderAndUsesLastMatchingName() throws {
        var builder = ZipBuilder()
        builder.addStored("caf\u{E9}", "first")
        builder.addStored("dir/", "")
        builder.addStored("cafe\u{301}", "second")
        builder.addStored("caf\u{E9}", "last")
        let archive = try ZipArchive(bytes: builder.build())

        #expect(archive.entries.map { Array($0.name.utf8) } == [
            Array("caf\u{E9}".utf8), Array("dir/".utf8), Array("cafe\u{301}".utf8), Array("caf\u{E9}".utf8),
        ])
        #expect(archive.entries.map(\.dataRange) == [35 ..< 40, 74 ..< 74, 110 ..< 116, 151 ..< 155])
        #expect(archive.entries[1].isDirectory)
        let last = try #require(archive.entry(named: "cafe\u{301}"))
        #expect(try archive.contents(of: last) == Array("last".utf8))
        #expect(archive.entry(named: "missing") == nil)
    }

    @Test
    func emptyDirectoryWithMaximumLengthComment() throws {
        var bytes = ZipBuilder().build()
        bytes[20] = 0xFF
        bytes[21] = 0xFF
        bytes.append(contentsOf: repeatElement(0, count: 65_535))
        // A later signature inside the comment has the wrong comment length.
        let fakeEnd = bytes.count - 22
        bytes.replaceSubrange(fakeEnd ..< fakeEnd + 4, with: [0x50, 0x4B, 0x05, 0x06])
        bytes[fakeEnd + 4] = 1
        bytes[fakeEnd + 20] = 1

        #expect(try ZipArchive(bytes: ZipBuilder().build()).entries.isEmpty)
        #expect(try ZipArchive(bytes: bytes).entries.isEmpty)
    }

    @Test
    func directoryAndLocalHeaderPreserveFailureKinds() {
        var builder = ZipBuilder()
        builder.addStored("a", "data")
        let original = builder.build()
        let directory = 35
        let end = original.count - 22

        let mutations: [(Int, UInt8, KlibFormatError)] = [
            (end + 15, 0xFF, .truncatedArchive),
            (end + 4, 1, .unsupportedMultiDisk),
            (directory, 0, .truncatedArchive),
            (directory + 29, 0xFF, .truncatedArchive),
            (directory + 21, 0xFF, .truncatedArchive),
            (0, 0, .corruptLocalHeader("a")),
            (29, 0xFF, .truncatedArchive),
        ]
        for (offset, byte, error) in mutations {
            var bytes = original
            bytes[offset] = byte
            #expect(throws: error) { try ZipArchive(bytes: bytes) }
        }

        var zip64 = original
        zip64.replaceSubrange(directory + 20 ..< directory + 24, with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(throws: KlibFormatError.unsupportedZip64) { try ZipArchive(bytes: zip64) }
        #expect(throws: KlibFormatError.notAZipArchive) { try ZipArchive(bytes: []) }
        #expect(throws: KlibFormatError.notAZipArchive) { try ZipArchive(bytes: Array(original.dropLast())) }
    }

    @Test
    func compressionActionIsLeanDecided() throws {
        // 0 = stored, 1 = deflate, 2 = unsupported in the Lean plan encoding.
        #expect(LeanParser.zipCompressionAction(method: 0) == 0)
        #expect(LeanParser.zipCompressionAction(method: 8) == 1)
        #expect(LeanParser.zipCompressionAction(method: 1) == 2)
        #expect(LeanParser.zipCompressionAction(method: 99) == 2)
        #expect(LeanParser.zipCompressionAction(method: 65535) == 2)
    }

    @Test
    func extraFieldShiftsPayloadBounds() throws {
        var builder = ZipBuilder()
        builder.addStored("a.txt", "payload", extra: [0x55, 0x54, 0x05, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05])
        let archive = try ZipArchive(bytes: builder.build())
        let entry = try #require(archive.entry(named: "a.txt"))
        // 30 (fixed local header) + 5 (name) + 9 (extra) ..< +7 (payload)
        #expect(entry.dataRange == 44 ..< 51)
        #expect(try archive.contents(of: entry) == Array("payload".utf8))
    }

    @Test
    func centralValuesAuthoritativeOverLocalHeaderFields() throws {
        var builder = ZipBuilder()
        builder.addStored("a.txt", "payload")
        var bytes = builder.build()
        // Corrupt the local header's method, crc, and sizes: the central
        // directory values are authoritative for payload boundaries, matching
        // the pre-migration Swift implementation.
        bytes[8] = 99 // local method
        bytes[14] ^= 0xFF // local crc low byte
        bytes[18] = 0 // local compressed size low byte
        bytes[22] = 0 // local uncompressed size low byte
        let archive = try ZipArchive(bytes: bytes)
        let entry = try #require(archive.entry(named: "a.txt"))
        #expect(entry.compressionMethod == 0)
        #expect(entry.dataRange == 35 ..< 42)
        #expect(try archive.contents(of: entry) == Array("payload".utf8))
    }

    @Test
    func incompletePackedFixtureHasNoEndRecord() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/demo.klib")
        let bytes = try Data(contentsOf: fixture)
        #expect(throws: KlibFormatError.notAZipArchive) { try ZipArchive(data: bytes.dropLast()) }
    }
}
