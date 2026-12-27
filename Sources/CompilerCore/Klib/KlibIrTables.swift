import Foundation

/// Kotlin writes each chunked `ir/*.kn*` table of a `.klib` as a big-endian
/// `Int32` element count followed by `count` element sizes, then the
/// concatenated element payloads.
/// Since Kotlin 2.4 a *negative* count selects unsigned-LEB128 sizes
/// (`-|count|` elements) instead of fixed `Int32` sizes.
///
/// Three layouts exist:
/// - ``KlibIrTable``: `count` + sizes → `element(i)` (e.g. `files.knf`).
/// - ``KlibIrMultiTable``: an outer table whose rows each embed another
///   table → `element(row, column)` (`bodies.knb`, `types.knt`, `signatures.knt`,
///   `strings.knt`, `fileEntries.knf`, `debugInfo.knd`).
/// - ``KlibIrDeclarationTable`` / ``KlibIrDeclarationMultiTable``: rows keyed
///   by declaration id — `count` followed by `(declId, offset, size)`
///   triples (`irDeclarations.knd`).

package enum KlibChunkIO {
    package static func readInt32(_ bytes: [UInt8], at offset: Int) throws -> Int32 {
        let start = min(max(offset, 0), bytes.count)
        var source = bytes[start...].makeIterator()
        let input = KlibChunkInt32Input(
            byteCount: UInt64(bytes.count),
            offsetBits: UInt64(bitPattern: Int64(offset)),
            first: source.next() ?? 0,
            second: source.next() ?? 0,
            third: source.next() ?? 0,
            fourth: source.next() ?? 0
        )
        guard let result = try? LeanParser.wordTransport?.call(input) else {
            throw KlibFormatError.corruptChunk("Lean IR table Int32 decoding unavailable")
        }
        guard result.valid else {
            throw KlibFormatError.corruptChunk("truncated Int32 at offset \(offset)")
        }
        return Int32(bitPattern: result.bits)
    }

    package static func readUVarint(_ bytes: [UInt8], at offset: Int, end: Int? = nil) throws -> (value: UInt32, next: Int) {
        let limit = end ?? bytes.count
        guard offset >= 0, offset <= limit, limit <= bytes.count else {
            throw KlibFormatError.corruptChunk("invalid uvarint bounds at offset \(offset)")
        }
        let windowEnd = offset + min(5, limit - offset)
        let window = Array(bytes[offset ..< windowEnd])
        switch LeanParser.runScan(KlibUVarintInput(bytes: window)) {
        case let .some(result) where result.outcome == 0 && result.consumed > 0 && result.consumed <= UInt64(window.count):
            return (result.value, offset + Int(result.consumed))
        case let .some(result) where result.outcome == 1:
            throw KlibFormatError.corruptChunk("truncated uvarint at offset \(offset)")
        case let .some(result) where result.outcome == 2:
            throw KlibFormatError.corruptChunk("uvarint exceeds 32 bits at offset \(offset)")
        default:
            throw KlibFormatError.corruptChunk("Lean uvarint decoding unavailable at offset \(offset)")
        }
    }

    /// Returns element offsets relative to `start` (`count + 1` entries;
    /// element 0 begins right after the header).
    package static func parseIndexToOffsets(in bytes: [UInt8], at start: Int, end: Int? = nil) throws -> [Int] {
        let limit = end ?? bytes.count
        guard start >= 0, limit <= bytes.count, limit >= 4, start <= limit - 4 else {
            throw KlibFormatError.corruptChunk("truncated table header at offset \(start)")
        }
        var count = try Int(readInt32(bytes, at: start))
        var position = start + 4
        var usesVarint = false
        if count < 0 {
            // Negative count: sizes use unsigned varints (Kotlin 2.4+).
            count = -count
            usesVarint = true
        }
        // Validate the header before allocating an array from untrusted data.
        guard count <= (limit - position) / (usesVarint ? 1 : 4) else {
            throw KlibFormatError.corruptChunk("element count exceeds table header size")
        }
        var sizes: [Int] = []
        sizes.reserveCapacity(count)
        var sizeReadError: (any Error)?
        do {
            for _ in 0 ..< count {
                if usesVarint {
                    let (value, next) = try readUVarint(bytes, at: position, end: limit)
                    sizes.append(Int(value))
                    position = next
                } else {
                    sizes.append(try Int(readInt32(bytes, at: position)))
                    position += 4
                }
            }
        } catch {
            // The decoded prefix can contain an invalid size that precedes this read error.
            sizeReadError = error
        }
        switch LeanParser.klibIrIndexOffsets(
            sizes: sizes, chunkSize: limit - start, headerSize: sizeReadError == nil ? position - start : nil
        ) {
        case let .offsets(offsets):
            return offsets
        case let .invalidSize(size):
            throw KlibFormatError.corruptChunk("invalid element size \(size)")
        case .incompleteSizeHeader:
            throw sizeReadError ?? KlibFormatError.corruptChunk("incomplete size header")
        case .truncatedPayload:
            throw KlibFormatError.corruptChunk("element data exceeds chunk size")
        case nil:
            throw KlibFormatError.corruptChunk("Lean IR table offset calculation unavailable")
        }
    }
}

package struct KlibIrTable {
    package let bytes: [UInt8]
    package let elementOffsets: [Int]
    private let start: Int

    package init(bytes: [UInt8], at start: Int = 0) throws {
        self.bytes = bytes
        self.start = start
        self.elementOffsets = try KlibChunkIO.parseIndexToOffsets(in: bytes, at: start)
    }

    package var count: Int { elementOffsets.count - 1 }

    package func element(_ index: Int) throws -> ArraySlice<UInt8> {
        guard index >= 0, index < count else {
            throw KlibFormatError.corruptChunk("element index \(index) out of bounds (count \(count))")
        }
        return bytes[(start + elementOffsets[index]) ..< (start + elementOffsets[index + 1])]
    }
}

package struct KlibIrMultiTable {
    package let bytes: [UInt8]
    private let rowOffsets: [Int]

    package init(bytes: [UInt8]) throws {
        self.bytes = bytes
        self.rowOffsets = try KlibChunkIO.parseIndexToOffsets(in: bytes, at: 0)
    }

    package var rowCount: Int { rowOffsets.count - 1 }

    package func columnCount(row: Int) throws -> Int {
        try innerOffsets(row: row).count - 1
    }

    package func element(row: Int, column: Int) throws -> ArraySlice<UInt8> {
        try resolvedRow(row).element(column)
    }

    struct ResolvedRow {
        let bytes: [UInt8]
        let row: Int
        let rowOffset: Int
        let inner: [Int]

        func element(_ column: Int) throws -> ArraySlice<UInt8> {
            guard column >= 0, column < inner.count - 1 else {
                throw KlibFormatError.corruptChunk("column index \(column) out of bounds (row \(row) has \(inner.count - 1))")
            }
            return bytes[(rowOffset + inner[column]) ..< (rowOffset + inner[column + 1])]
        }
    }

    func resolvedRow(_ row: Int) throws -> ResolvedRow {
        let rowOffset = try checkedRowOffset(row)
        let inner = try innerOffsets(row: row)
        return ResolvedRow(bytes: bytes, row: row, rowOffset: rowOffset, inner: inner)
    }

    private func checkedRowOffset(_ row: Int) throws -> Int {
        guard row >= 0, row < rowCount else {
            throw KlibFormatError.corruptChunk("row index \(row) out of bounds (rows \(rowCount))")
        }
        return rowOffsets[row]
    }

    private func innerOffsets(row: Int) throws -> [Int] {
        try KlibChunkIO.parseIndexToOffsets(in: bytes, at: checkedRowOffset(row), end: rowOffsets[row + 1])
    }
}

/// Declaration-id keyed coordinate table (`DeclarationIdTableReader`):
/// `count` followed by `count` `(declId, offset, size)` Int32 triples;
/// offsets are relative to the table start.
package struct KlibIrDeclarationTable {
    package struct Coordinates {
        package let offset: Int
        package let size: Int
    }

    package let bytes: [UInt8]
    package let start: Int
    package let coordinates: [Int32: Coordinates]

    package init(bytes: [UInt8], at start: Int = 0, end: Int? = nil) throws {
        self.bytes = bytes
        self.start = start
        let limit = end ?? bytes.count
        guard start >= 0, start <= limit, limit <= bytes.count else {
            throw KlibFormatError.corruptChunk("truncated declaration header")
        }
        let row = start == 0 && limit == bytes.count ? bytes : Array(bytes[start ..< limit])
        let input = KlibDeclarationIndexInput(bytes: row)
        // Each 12-byte triple expands to three output words, twice its packed input width.
        guard let result = LeanParser.runScan(input, capacityBoost: row.count / 8) else {
            throw KlibFormatError.corruptChunk("Lean IR table Int32 decoding unavailable")
        }
        let detail = Int32(bitPattern: result.detail)
        switch result.status {
        case .truncated:
            throw KlibFormatError.corruptChunk("truncated declaration header")
        case .invalidCount:
            throw KlibFormatError.corruptChunk("invalid declaration count \(detail)")
        case .invalidCoordinates:
            throw KlibFormatError.corruptChunk("declaration \(detail) coordinates out of bounds")
        case .duplicate:
            throw KlibFormatError.corruptChunk("duplicate declaration id \(detail)")
        case .success:
            break
        }
        let triples = result.triples
        guard triples.count.isMultiple(of: 3) else {
            throw KlibFormatError.corruptChunk("Lean IR table Int32 decoding unavailable")
        }
        var coordinates: [Int32: Coordinates] = [:]
        coordinates.reserveCapacity(triples.count / 3)
        for i in stride(from: 0, to: triples.count, by: 3) {
            let id = Int32(bitPattern: UInt32(triples[i]))
            coordinates[id] = Coordinates(offset: Int(triples[i + 1]), size: Int(triples[i + 2]))
        }
        self.coordinates = coordinates
    }

    package var count: Int { coordinates.count }

    package func element(_ declarationId: Int32) throws -> ArraySlice<UInt8> {
        guard let coordinate = coordinates[declarationId] else {
            throw KlibFormatError.corruptChunk("no coordinates for declaration id \(declarationId)")
        }
        return bytes[(start + coordinate.offset) ..< (start + coordinate.offset + coordinate.size)]
    }
}

package struct KlibIrDeclarationMultiTable {
    package let bytes: [UInt8]
    private let rowOffsets: [Int]

    package init(bytes: [UInt8]) throws {
        self.bytes = bytes
        self.rowOffsets = try KlibChunkIO.parseIndexToOffsets(in: bytes, at: 0)
    }

    package var fileCount: Int { rowOffsets.count - 1 }

    package func declarationIds(fileIndex: Int) throws -> [Int32] {
        try declarationTable(fileIndex: fileIndex).coordinates.keys.sorted()
    }

    package func element(fileIndex: Int, declarationId: Int32) throws -> ArraySlice<UInt8> {
        try declarationTable(fileIndex: fileIndex).element(declarationId)
    }

    private func declarationTable(fileIndex: Int) throws -> KlibIrDeclarationTable {
        guard fileIndex >= 0, fileIndex < fileCount else {
            throw KlibFormatError.corruptChunk("file index \(fileIndex) out of bounds (files \(fileCount))")
        }
        return try KlibIrDeclarationTable(bytes: bytes, at: rowOffsets[fileIndex], end: rowOffsets[fileIndex + 1])
    }
}
