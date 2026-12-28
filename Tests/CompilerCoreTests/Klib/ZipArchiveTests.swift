@testable import CompilerCore
import Foundation
import Testing
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite
struct ZipArchiveTests {
    // MARK: - Raw DEFLATE vectors (precomputed with zlib level 9, wrapper stripped)

    private static func deflate(_ hex: [UInt8], expected: String) {
        do {
            let output = try Inflater.inflate(hex[...])
            #expect(String(decoding: output, as: UTF8.self) == expected)
        } catch {
            Issue.record("inflate failed: \(error)")
        }
    }

    @Test
    func inflateFixedHuffmanBlock() {
        // "Hello Hello Hello Hello World!"
        Self.deflate(
            [0xF3, 0x48, 0xCD, 0xC9, 0xC9, 0x57, 0xF0, 0xC0, 0x20, 0xC3, 0xF3, 0x8B, 0x72, 0x52, 0x14, 0x01],
            expected: "Hello Hello Hello Hello World!"
        )
    }

    @Test
    func inflateEmptyStream() {
        Self.deflate([0x03, 0x00], expected: "")
    }

    @Test
    func inflateFixedBlockBeforeStoredBlock() throws {
        // The fixed block includes a 9-bit literal before the stored block.
        let input: [UInt8] = [0xFA, 0xEF, 0x08, 0x08, 0x04, 0x00, 0xFB, 0xFF, 0x42, 0x43, 0x00, 0xFF]
        let output = try Inflater.inflate(input[...], uncompressedSize: 6)
        #expect(output == [0xFF, 0x41, 0x42, 0x43, 0x00, 0xFF])
    }

    @Test
    func inflateLongRunsAndLiterals() {
        // b"aaa...a" + bytes(0..<32) + b"xyz" * 20
        var expected = String(repeating: "a", count: 30)
        expected += String(decoding: (0 ..< 32).map { UInt8($0) }, as: UTF8.self)
        expected += String(repeating: "xyz", count: 20)
        Self.deflate(
            [
                0x4B, 0x4C, 0xC4, 0x07, 0x18, 0x18, 0x99, 0x98, 0x59, 0x58, 0xD9, 0xD8, 0x39, 0x38,
                0xB9, 0xB8, 0x79, 0x78, 0xF9, 0xF8, 0x05, 0x04, 0x85, 0x84, 0x45, 0x44, 0xC5, 0xC4,
                0x25, 0x24, 0xA5, 0xA4, 0x65, 0x64, 0xE5, 0xE4, 0x2B, 0x2A, 0xAB, 0xC8, 0x46, 0x00,
            ],
            expected: expected
        )
    }

    @Test
    func inflateDynamicHuffmanBlock() {
        let expected = String(repeating: "a", count: 100) + String(repeating: "b", count: 50)
            + String(repeating: "c", count: 25) + "dddd"
        let compressed: [UInt8] = [
            0x05, 0xC1, 0x01, 0x01, 0x00, 0x00, 0x08, 0xC3, 0xA0, 0xAC, 0xEC, 0xF6, 0xCF, 0x20,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x55,
            0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x6D, 0xDB, 0xB6,
            0x6D, 0xDB, 0xB6, 0x6D, 0xDB, 0xB6, 0xED, 0xEE, 0xEE, 0x01,
        ]
        #expect(compressed[0] >> 1 & 3 == 2)
        Self.deflate(compressed, expected: expected)
    }

    @Test
    func inflateRejectsTruncatedStream() {
        #expect(throws: KlibFormatError.self) {
            _ = try Inflater.inflate([0xF3, 0x48][...])
        }
    }

    @Test
    func inflateRejectsSizeMismatch() {
        #expect(throws: KlibFormatError.self) {
            _ = try Inflater.inflate([0x03, 0x00][...], uncompressedSize: 5)
        }
    }

    @Test
    func inflateStopsAtDeclaredSizeInsideHuffmanBlock() {
        // The declared size is enforced during decode, not only afterwards.
        // This stream is truncated after two literals ("He" + a partial
        // third): unbounded decoding dies at end-of-input
        // (corruptDeflateStream), while the bounded decoder hits the declared
        // size first and reports sizeMismatch.
        do {
            _ = try Inflater.inflate([0xF3, 0x48, 0xCD][...], uncompressedSize: 1)
            Issue.record("expected inflate to throw")
        } catch KlibFormatError.sizeMismatch {
        } catch {
            Issue.record("expected sizeMismatch, got \(error)")
        }
    }

    @Test
    func inflateStopsAtDeclaredSizeInsideStoredBlock() {
        // Stored block claiming LEN=255 with only 3 payload bytes present;
        // a declared size of 10 must reject it before the read starves.
        do {
            _ = try Inflater.inflate(
                [0x01, 0xFF, 0x00, 0x00, 0xFF, 0x41, 0x41, 0x41][...],
                uncompressedSize: 10
            )
            Issue.record("expected inflate to throw")
        } catch KlibFormatError.sizeMismatch {
        } catch {
            Issue.record("expected sizeMismatch, got \(error)")
        }
    }

    // MARK: - Zip container

    /// Assembles a minimal zip archive (local headers + data + central
    /// directory + EOCD) entirely in memory.
    struct ZipBuilder {
        struct File {
            var name: String
            var method: UInt16
            var compressed: [UInt8]
            var uncompressed: [UInt8]
            var extra: [UInt8] = []
        }

        private var files: [File] = []

        mutating func addStored(_ name: String, _ contents: String, extra: [UInt8] = []) {
            addStored(name, Array(contents.utf8), extra: extra)
        }

        mutating func addStored(_ name: String, _ bytes: [UInt8], extra: [UInt8] = []) {
            files.append(File(name: name, method: 0, compressed: bytes, uncompressed: bytes, extra: extra))
        }

        mutating func addDeflated(_ name: String, compressed: [UInt8], uncompressed: [UInt8]) {
            files.append(File(name: name, method: 8, compressed: compressed, uncompressed: uncompressed))
        }

        func build() -> [UInt8] {
            var bytes: [UInt8] = []
            var centralRecords: [[UInt8]] = []

            func appendU16(_ v: UInt16, to a: inout [UInt8]) {
                a.append(UInt8(v & 0xFF)); a.append(UInt8(v >> 8))
            }
            func appendU32(_ v: UInt32, to a: inout [UInt8]) {
                a.append(UInt8(v & 0xFF)); a.append(UInt8(v >> 8 & 0xFF))
                a.append(UInt8(v >> 16 & 0xFF)); a.append(UInt8(v >> 24 & 0xFF))
            }

            for file in files {
                let nameBytes = Array(file.name.utf8)
                let localOffset = bytes.count
                let crc = ZipArchive.crc32(file.uncompressed)

                // local file header
                appendU32(0x0403_4B50, to: &bytes)
                appendU16(20, to: &bytes) // version needed
                appendU16(0, to: &bytes) // flags
                appendU16(file.method, to: &bytes)
                appendU16(0, to: &bytes); appendU16(0, to: &bytes) // time/date
                appendU32(crc, to: &bytes)
                appendU32(UInt32(file.compressed.count), to: &bytes)
                appendU32(UInt32(file.uncompressed.count), to: &bytes)
                appendU16(UInt16(nameBytes.count), to: &bytes)
                appendU16(UInt16(file.extra.count), to: &bytes) // extra len
                bytes.append(contentsOf: nameBytes)
                bytes.append(contentsOf: file.extra)
                bytes.append(contentsOf: file.compressed)

                // central directory record
                var record: [UInt8] = []
                appendU32(0x0201_4B50, to: &record)
                appendU16(20, to: &record) // version made by
                appendU16(20, to: &record) // version needed
                appendU16(0, to: &record) // flags
                appendU16(file.method, to: &record)
                appendU16(0, to: &record); appendU16(0, to: &record)
                appendU32(crc, to: &record)
                appendU32(UInt32(file.compressed.count), to: &record)
                appendU32(UInt32(file.uncompressed.count), to: &record)
                appendU16(UInt16(nameBytes.count), to: &record)
                appendU16(UInt16(file.extra.count), to: &record) // extra
                appendU16(0, to: &record) // comment
                appendU16(0, to: &record) // disk
                appendU16(0, to: &record) // internal attrs
                appendU32(0, to: &record) // external attrs
                appendU32(UInt32(localOffset), to: &record)
                record.append(contentsOf: nameBytes)
                record.append(contentsOf: file.extra)
                centralRecords.append(record)
            }

            let cdOffset = bytes.count
            for record in centralRecords {
                bytes.append(contentsOf: record)
            }
            let cdSize = bytes.count - cdOffset

            // EOCD
            appendU32(0x0605_4B50, to: &bytes)
            appendU16(0, to: &bytes); appendU16(0, to: &bytes)
            appendU16(UInt16(files.count), to: &bytes)
            appendU16(UInt16(files.count), to: &bytes)
            appendU32(UInt32(cdSize), to: &bytes)
            appendU32(UInt32(cdOffset), to: &bytes)
            appendU16(0, to: &bytes) // comment len
            return bytes
        }
    }

    @Test
    func storedEntriesRoundTrip() throws {
        var builder = ZipBuilder()
        builder.addStored("default/manifest", "unique_name=demo\n")
        builder.addStored("default/ir/files.knf", "\u{00}\u{01}")
        let archive = try ZipArchive(bytes: builder.build())

        #expect(archive.entries.count == 2)
        let manifest = try #require(archive.entry(named: "default/manifest"))
        #expect(manifest.compressionMethod == 0)
        #expect(try String(decoding: archive.contents(of: manifest), as: UTF8.self) == "unique_name=demo\n")
    }

    @Test
    func deflatedEntryRoundTrips() throws {
        let compressed: [UInt8] = [
            0xF3, 0x48, 0xCD, 0xC9, 0xC9, 0x57, 0xF0, 0xC0, 0x20, 0xC3, 0xF3, 0x8B, 0x72, 0x52, 0x14, 0x01,
        ]
        var builder = ZipBuilder()
        builder.addDeflated(
            "default/manifest",
            compressed: compressed,
            uncompressed: Array("Hello Hello Hello Hello World!".utf8)
        )
        let archive = try ZipArchive(bytes: builder.build())
        let entry = try #require(archive.entry(named: "default/manifest"))
        #expect(try String(decoding: archive.contents(of: entry), as: UTF8.self)
            == "Hello Hello Hello Hello World!")
    }

    @Test
    func deflatedEntriesCheckSizeAndCRC() throws {
        let compressedA: [UInt8] = [0x01, 0x01, 0x00, 0xFE, 0xFF, 0x41]
        var builder = ZipBuilder()
        builder.addDeflated("empty", compressed: [0x03, 0x00], uncompressed: [])
        builder.addDeflated("size", compressed: compressedA, uncompressed: [0x41, 0x42])
        builder.addDeflated("crc", compressed: compressedA, uncompressed: [0x42])
        let archive = try ZipArchive(bytes: builder.build())

        let empty = try #require(archive.entry(named: "empty"))
        #expect(try archive.contents(of: empty).isEmpty)
        let wrongSize = try #require(archive.entry(named: "size"))
        #expect(throws: KlibFormatError.sizeMismatch("deflate produced 1 bytes, expected 2")) {
            _ = try archive.contents(of: wrongSize)
        }
        let wrongCRC = try #require(archive.entry(named: "crc"))
        #expect(throws: KlibFormatError.crcMismatch("crc")) {
            _ = try archive.contents(of: wrongCRC)
        }
    }

    @Test
    func rejectsNonZipData() {
        #expect(throws: KlibFormatError.notAZipArchive) {
            _ = try ZipArchive(bytes: Array("not a zip".utf8))
        }
    }

    @Test
    func rejectsCorruptCRC() throws {
        var builder = ZipBuilder()
        builder.addStored("a.txt", "payload")
        var bytes = builder.build()
        // Corrupt one payload byte (inside the first local entry's data).
        let dataOffset = 30 + 5 // local header + "a.txt"
        bytes[dataOffset] ^= 0xFF
        let archive = try ZipArchive(bytes: bytes)
        let entry = try #require(archive.entry(named: "a.txt"))
        #expect(throws: KlibFormatError.crcMismatch("a.txt")) {
            _ = try archive.contents(of: entry)
        }
    }

    @Test
    func rejectsUnsupportedMethod() throws {
        var builder = ZipBuilder()
        builder.addStored("a.txt", "payload")
        var bytes = builder.build()
        // Overwrite compression method in the central directory record.
        // Locate the central dir sig 0x02014B50 and patch method field (+10).
        var centralIndex: Int?
        for i in 0 ... bytes.count - 4
            where bytes[i] == 0x50 && bytes[i + 1] == 0x4B
            && bytes[i + 2] == 0x01 && bytes[i + 3] == 0x02
        {
            centralIndex = i
            break
        }
        let index = try #require(centralIndex)
        bytes[index + 10] = 99
        let archive = try ZipArchive(bytes: bytes)
        let entry = try #require(archive.entry(named: "a.txt"))
        #expect(throws: KlibFormatError.unsupportedCompressionMethod(99)) {
            _ = try archive.contents(of: entry)
        }
    }

    // MARK: - Real .klib fixture (kotlinc-js 2.4.20, hello.kt compiled to klib)

    @Test
    func readsRealKlibFixture() throws {
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/demo.klib")
        guard FileManager.default.fileExists(atPath: fixtureURL.path) else {
            return // fixture not present in this checkout
        }
        let bytes = Array(try Data(contentsOf: fixtureURL))
        let archive = try ZipArchive(bytes: bytes)
        let names = Set(archive.entries.map(\.name))
        #expect(names.contains("default/manifest"))
        #expect(names.contains("default/ir/irDeclarations.knd"))
        #expect(names.contains("default/ir/bodies.knb"))
        #expect(names.contains("default/ir/signatures.knt"))

        let manifest = try #require(archive.entry(named: "default/manifest"))
        let manifestText = String(decoding: try archive.contents(of: manifest), as: UTF8.self)
        #expect(manifestText.contains("unique_name=demo2"))

        let deflatedEntries = archive.entries.filter { $0.compressionMethod == 8 }
        #expect(!deflatedEntries.isEmpty)
        for entry in deflatedEntries {
            let contents = try Inflater.inflate(bytes[entry.dataRange], uncompressedSize: entry.uncompressedSize)
            #expect(contents == (try archive.contents(of: entry)))
        }
    }

    private struct BitWriter {
        private(set) var bytes: [UInt8] = []
        private var current: UInt8 = 0
        private var used = 0

        mutating func write(_ value: Int, count: Int) {
            for shift in 0 ..< count {
                if value & (1 << shift) != 0 {
                    current |= 1 << used
                }
                used += 1
                if used == 8 {
                    bytes.append(current)
                    current = 0
                    used = 0
                }
            }
        }

        mutating func finish() -> [UInt8] {
            if used != 0 {
                bytes.append(current)
                current = 0
                used = 0
            }
            return bytes
        }
    }

    @Test
    func dynamicBlockBeginningWithRepeatIsRejected() {
        var writer = BitWriter()
        writer.write(1, count: 1) // final block
        writer.write(2, count: 2) // dynamic Huffman block
        writer.write(0, count: 5) // 257 literal lengths
        writer.write(0, count: 5) // one distance length
        writer.write(0, count: 4) // four code-length-code lengths
        writer.write(1, count: 3) // symbol 16 has a one-bit code
        writer.write(0, count: 3) // symbol 17
        writer.write(0, count: 3) // symbol 18
        writer.write(1, count: 3) // symbol 0 has a one-bit code
        writer.write(1, count: 1) // canonical code 1: symbol 16
        let bytes = writer.finish()
        #expect(throws: KlibFormatError.corruptDeflateStream("repeat with no previous length")) {
            try Inflater.inflate(bytes[...])
        }
    }

    @Test
    func inflateStoredEmptyAndExactOutputLimit() throws {
        let empty: [UInt8] = [0x01, 0x00, 0x00, 0xFF, 0xFF]
        #expect(try Inflater.inflate(empty[...], uncompressedSize: 0).isEmpty)

        let exact: [UInt8] = [0x01, 0x02, 0x00, 0xFD, 0xFF, 0x41, 0x42]
        #expect(try Inflater.inflate(exact[...], uncompressedSize: 2) == [0x41, 0x42])
    }

    @Test
    func inflateStoredRejectsLengthMismatchAndTruncation() {
        let mismatch: [UInt8] = [0x01, 0x01, 0x00, 0x00, 0x00, 0x41]
        #expect(throws: KlibFormatError.corruptDeflateStream("stored block LEN/NLEN mismatch")) {
            _ = try Inflater.inflate(mismatch[...])
        }

        let shortPayload: [UInt8] = [0x01, 0x02, 0x00, 0xFD, 0xFF, 0x41]
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input in stored block")) {
            _ = try Inflater.inflate(shortPayload[...])
        }

        let shortHeader: [UInt8] = [0x01, 0x02]
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input in stored block")) {
            _ = try Inflater.inflate(shortHeader[...])
        }
    }
}

extension ZipArchiveTests {
    @Test
    func checksEntryAndTotalExpansionBeforeReadingContents() throws {
        var builder = ZipBuilder()
        builder.addStored("a", "ab")
        builder.addDeflated("b", compressed: [0x01, 0x01, 0x00, 0xFE, 0xFF, 0x41], uncompressed: [0x41])
        let bytes = builder.build()

        #expect(throws: KlibFormatError.archiveExpansionLimit("entry 'a' exceeds 1 bytes")) {
            try ZipArchive(bytes: bytes, maximumEntryBytes: 1, maximumTotalBytes: 3)
        }
        #expect(throws: KlibFormatError.archiveExpansionLimit("archive exceeds 2 bytes")) {
            try ZipArchive(bytes: bytes, maximumEntryBytes: 2, maximumTotalBytes: 2)
        }
        let archive = try ZipArchive(bytes: bytes, maximumEntryBytes: 2, maximumTotalBytes: 3)
        let entry = try #require(archive.entry(named: "b"))
        #expect(try archive.contents(of: entry) == [0x41])
    }
}

extension ZipArchiveTests {
    @Test
    func packedKlibChecksByteLimitAndPreservesRegularSymlinks() throws {
        var builder = ZipBuilder()
        builder.addStored("default/manifest", "unique_name=bounded\n")
        let bytes = builder.build()
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let path = dir.appendingPathComponent("bounded.klib")
        try Data(bytes).write(to: path)
        let link = dir.appendingPathComponent("linked.klib")
        try fm.createSymbolicLink(at: link, withDestinationURL: path)
        for url in [path, link] {
            let container = try KlibContainer(path: url.path, maximumArchiveBytes: bytes.count)
            #expect(try container.read("manifest") == Array("unique_name=bounded\n".utf8))
            let limit = bytes.count - 1
            #expect(throws: KlibFormatError.archiveExpansionLimit("packed archive exceeds \(limit) bytes")) {
                _ = try KlibContainer(path: url.path, maximumArchiveBytes: limit)
            }
        }

        let fifo = dir.appendingPathComponent("fifo.klib").path
        let created = fifo.withCString { mkfifo($0, mode_t(S_IRUSR | S_IWUSR)) }
        try #require(created == 0)
        #expect(throws: KlibFormatError.unreadableContainer(fifo)) {
            _ = try KlibContainer(path: fifo)
        }
    }

    @Test(arguments: [false, true])
    func packedKlibStreamLimitChecksEOFAndGrowth(grows: Bool) throws {
        var chunks = [Data([1, 2, 3]), Data([4, 5]), grows ? Data([6]) : Data()]
        var requests: [Int] = []
        func next(_ count: Int) -> Data? {
            requests.append(count)
            return chunks.isEmpty ? nil : chunks.removeFirst()
        }
        if grows {
            #expect(throws: KlibFormatError.archiveExpansionLimit("packed archive exceeds 5 bytes")) {
                _ = try KlibContainer.readPackedArchiveChunks(maximumBytes: 5, readChunk: next)
            }
        } else {
            let bytes = try KlibContainer.readPackedArchiveChunks(maximumBytes: 5, readChunk: next)
            #expect(bytes == [1, 2, 3, 4, 5])
        }
        #expect(requests == [5, 2, 1])
        #expect(chunks.isEmpty)
    }
}
