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
        let compressed = bytes[entry.dataRange]
        let contents: [UInt8]
        switch entry.compressionMethod {
        case 0:
            guard compressed.count == entry.uncompressedSize else {
                throw KlibFormatError.sizeMismatch(
                    "\(entry.name): \(compressed.count) != \(entry.uncompressedSize)"
                )
            }
            contents = Array(compressed)
        case 8:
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

    package static func crc32(_ bytes: [UInt8]) -> UInt32 {
        if bytes.count <= 1 << 20,
           let leanCRC = leanCRC32(bytes)
        {
            return leanCRC
        }
        guard let chunked = leanChunkedCRC32(bytes) else {
            preconditionFailure("Lean CRC-32 chunk scanner is unavailable")
        }
        return chunked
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

    /// Large-input path: stream 64 KiB chunks through the Lean continuation
    /// entry point, carrying the pre-complement state across boundaries.
    private static func leanChunkedCRC32(_ bytes: [UInt8]) -> UInt32? {
        let chunkSize = 64 * 1024
        var state: UInt32 = 0xFFFF_FFFF
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + chunkSize, bytes.count)
            guard let next = LeanParser.crc32Continue(state: state, bytes: Array(bytes[offset ..< end]))
            else { return nil }
            state = next
            offset = end
        }
        return ~state
    }
}
