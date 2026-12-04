import Foundation
#if canImport(zlib)
import zlib
#endif

package struct ZipArchive: Sendable {
    package struct Entry: Sendable {
        package let name: String
        /// 0 = stored, 8 = deflate.
        package let compressionMethod: UInt16
        package let uncompressedSize: Int
        package let crc32: UInt32
        package var isDirectory: Bool { name.hasSuffix("/") }

        let dataRange: Range<Int>
    }

    private let bytes: [UInt8]
    private let entryOffsetsByName: [String: Int]

    package let entries: [Entry]

    package init(data: Data) throws {
        try self.init(bytes: Array(data))
    }

    package init(bytes: [UInt8]) throws {
        try self.init(bytes: bytes, maximumEntryBytes: 256 * 1024 * 1024, maximumTotalBytes: 1024 * 1024 * 1024)
    }

    init(bytes: [UInt8], maximumEntryBytes: Int, maximumTotalBytes: Int) throws {
        self.bytes = bytes

        entries = try LeanParser.decodeZipDirectory(
            bytes, maximumEntryBytes: maximumEntryBytes, maximumTotalBytes: maximumTotalBytes
        )
        // Overwrite in central-directory order using Swift String equality.
        var offsetsByName: [String: Int] = [:]
        for (offset, entry) in entries.enumerated() {
            offsetsByName[entry.name] = offset
        }
        entryOffsetsByName = offsetsByName
    }

    package func entry(named path: String) -> Entry? {
        entryOffsetsByName[path].map { entries[$0] }
    }

    package func contents(of entry: Entry) throws -> [UInt8] {
        guard let action = LeanParser.zipCompressionAction(method: entry.compressionMethod) else {
            throw KlibFormatError.unreadableContainer(
                "Unable to run the bundled Lean ZIP compression planner. Build it with Scripts/build_lean.sh."
            )
        }
        let compressed = bytes[entry.dataRange]
        let contents: [UInt8]
        switch action {
        case 0:
            guard compressed.count == entry.uncompressedSize else {
                throw KlibFormatError.sizeMismatch(
                    "\(entry.name): \(compressed.count) != \(entry.uncompressedSize)"
                )
            }
            contents = Array(compressed)
        case 1:
            #if canImport(zlib)
            contents = try Self.systemInflate(compressed, size: entry.uncompressedSize)
                ?? Inflater.inflate(compressed, uncompressedSize: entry.uncompressedSize)
            #else
            contents = try Inflater.inflate(compressed, uncompressedSize: entry.uncompressedSize)
            #endif
        default:
            throw KlibFormatError.unsupportedCompressionMethod(entry.compressionMethod)
        }
        guard contents.count == entry.uncompressedSize else {
            throw KlibFormatError.sizeMismatch(
                "\(entry.name): \(contents.count) != \(entry.uncompressedSize)"
            )
        }
        guard ZipArchive.crc32(contents) == entry.crc32 else {
            throw KlibFormatError.crcMismatch(entry.name)
        }
        return contents
    }

    #if canImport(zlib)
    private static func systemInflate(_ compressed: ArraySlice<UInt8>, size: Int) -> [UInt8]? {
        guard !compressed.isEmpty, compressed.count <= UInt32.max,
              size >= 0, size <= 16 * 1024 * 1024 else { return nil }
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            return nil
        }
        defer { inflateEnd(&stream) }

        var decoded = false
        let output = [UInt8](unsafeUninitializedCapacity: size + 1) { buffer, initializedCount in
            let status = compressed.withUnsafeBufferPointer { input in
                stream.next_in = UnsafeMutablePointer(mutating: input.baseAddress)
                stream.avail_in = UInt32(input.count)
                stream.next_out = buffer.baseAddress
                stream.avail_out = UInt32(buffer.count)
                return zlib.inflate(&stream, Z_FINISH)
            }
            decoded = status == Z_STREAM_END && stream.total_out == size
            initializedCount = decoded ? size : 0
        }
        return decoded ? output : nil
    }
    #endif

    private static let crcTables: [[UInt32]] = {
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

    package static func crc32(_ bytes: [UInt8]) -> UInt32 {
        if bytes.count <= 1 << 20,
           let leanCRC = leanCRC32(bytes)
        {
            return leanCRC
        }
        return tableCRC32(bytes)
    }

    /// Bit-reference CRC-32 computed by the verified Lean implementation.
    private static func leanCRC32(_ bytes: [UInt8]) -> UInt32? {
        var input: [UInt64] = [UInt64(bytes.count)]
        input.reserveCapacity(1 + bytes.count)
        for byte in bytes {
            input.append(UInt64(byte))
        }
        return LeanParser.crc32(input)
    }

    private static func tableCRC32(_ bytes: [UInt8]) -> UInt32 {
        bytes.withUnsafeBytes { buffer in
            let tables = crcTables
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
}
