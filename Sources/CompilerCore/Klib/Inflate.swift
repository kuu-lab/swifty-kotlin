import Foundation

package enum KlibFormatError: Error, Equatable {
    case notAZipArchive
    case unsupportedCompressionMethod(UInt16)
    case unsupportedZip64
    case unsupportedMultiDisk
    case truncatedArchive
    case corruptLocalHeader(String)
    case entryNotFound(String)
    case corruptDeflateStream(String)
    case unavailableDeflateTable
    case archiveExpansionLimit(String)
    case crcMismatch(String)
    case sizeMismatch(String)
    case missingManifest
    case missingManifestKey(String)
    case invalidManifest(String)
    case invalidKlibLayout(String)
    case unsafeEntryPath(String)
    case unreadableContainer(String)
    case corruptChunk(String)
    case corruptProto(String)
}

extension KlibFormatError: CustomStringConvertible {
    package var description: String {
        switch self {
        case .notAZipArchive: return "not a zip archive"
        case .unsupportedCompressionMethod(let m): return "unsupported compression method \(m)"
        case .unsupportedZip64: return "ZIP64 archives are not supported"
        case .unsupportedMultiDisk: return "multi-disk archives are not supported"
        case .truncatedArchive: return "truncated archive"
        case .corruptLocalHeader(let n): return "corrupt local header for '\(n)'"
        case .entryNotFound(let n): return "entry '\(n)' not found"
        case .corruptDeflateStream(let m): return "corrupt deflate stream: \(m)"
        case .unavailableDeflateTable: return "Lean DEFLATE table builder unavailable"
        case .archiveExpansionLimit(let m): return "ZIP expansion limit exceeded: \(m)"
        case .crcMismatch(let n): return "CRC mismatch for '\(n)'"
        case .sizeMismatch(let m): return "size mismatch: \(m)"
        case .missingManifest: return "component has no manifest"
        case .missingManifestKey(let k): return "manifest is missing required key '\(k)'"
        case .invalidManifest(let reason): return "invalid manifest: \(reason)"
        case .invalidKlibLayout(let m): return "invalid klib layout: \(m)"
        case .unsafeEntryPath(let p): return "unsafe entry path '\(p)'"
        case .unreadableContainer(let p): return "unreadable container '\(p)'"
        case .corruptChunk(let m): return "corrupt IR chunk: \(m)"
        case .corruptProto(let m): return "corrupt protobuf stream: \(m)"
        }
    }
}

package enum Inflater {
    package static func inflate(_ bytes: ArraySlice<UInt8>, uncompressedSize: Int? = nil) throws -> [UInt8] {
        var reader = BitReader(bytes: bytes)
        var output: [UInt8] = []
        output.reserveCapacity(min(bytes.count, 64 * 1024))
        // The declared size is enforced while decoding, not only afterwards:
        // a deflate stream expands up to ~1032x its compressed size, so a
        // crafted archive entry could otherwise allocate unboundedly before
        // the post-decode equality check ever runs.
        let outputLimit = uncompressedSize ?? Int.max

        while true {
            let isFinal = try reader.bits(1) != 0
            let type = try reader.bits(2)
            switch type {
            case 0:
                try inflateStored(reader: &reader, into: &output, outputLimit: outputLimit)
            case 1:
                try inflateHuffman(reader: &reader, into: &output,
                                   literalTable: fixedLiteralTable.get(),
                                   distanceTable: fixedDistanceTable.get(),
                                   outputLimit: outputLimit)
            case 2:
                let tables = try readDynamicTables(reader: &reader)
                try inflateHuffman(reader: &reader, into: &output,
                                   literalTable: tables.literal,
                                   distanceTable: tables.distance,
                                   outputLimit: outputLimit)
            default:
                throw KlibFormatError.corruptDeflateStream("reserved block type")
            }
            if isFinal { break }
        }
        if let expected = uncompressedSize, output.count != expected {
            throw KlibFormatError.sizeMismatch(
                "deflate produced \(output.count) bytes, expected \(expected)"
            )
        }
        return output
    }

    struct BitReader {
        let bytes: ArraySlice<UInt8>
        var index: ArraySlice<UInt8>.Index
        var bitBuffer: UInt64 = 0
        var bitCount = 0

        init(bytes: ArraySlice<UInt8>) {
            self.bytes = bytes
            self.index = bytes.startIndex
        }

        mutating func peek(_ count: Int) -> Int? {
            precondition(count <= 32)
            while bitCount < count {
                guard index < bytes.endIndex else { return nil }
                bitBuffer |= UInt64(bytes[index]) << bitCount
                index = bytes.index(after: index)
                bitCount += 8
            }
            return Int(bitBuffer & ((1 << UInt64(count)) - 1))
        }

        mutating func consume(_ count: Int) {
            bitBuffer >>= count
            bitCount -= count
        }

        mutating func bits(_ count: Int) throws -> Int {
            guard let value = peek(count) else {
                throw KlibFormatError.corruptDeflateStream("unexpected end of input")
            }
            consume(count)
            return value
        }

        mutating func setBytePosition(_ offset: Int) {
            precondition((0 ... bytes.count).contains(offset))
            index = bytes.index(bytes.startIndex, offsetBy: offset)
            bitBuffer = 0
            bitCount = 0
        }
    }

    private static func inflateStored(reader: inout BitReader, into output: inout [UInt8], outputLimit: Int) throws {
        let inputCount = reader.bytes.count
        let indexOffset = reader.bytes.distance(from: reader.bytes.startIndex, to: reader.index)
        let bufferedBytes = reader.bitCount / 8
        guard indexOffset >= bufferedBytes else {
            throw KlibFormatError.corruptDeflateStream("Lean stored block planner unavailable")
        }
        let alignedOffset = indexOffset - bufferedBytes
        var header = [UInt64](repeating: 0, count: 4)
        if alignedOffset < inputCount {
            let base = reader.bytes.index(reader.bytes.startIndex, offsetBy: alignedOffset)
            for offset in 0 ..< min(4, inputCount - alignedOffset) {
                header[offset] = UInt64(reader.bytes[reader.bytes.index(base, offsetBy: offset)])
            }
        }
        guard
            let bitCountWord = UInt64(exactly: reader.bitCount),
            let indexWord = UInt64(exactly: indexOffset),
            let inputCountWord = UInt64(exactly: inputCount),
            let outputRemainingWord = UInt64(exactly: outputLimit - output.count)
        else {
            throw KlibFormatError.corruptDeflateStream("Lean stored block planner unavailable")
        }
        let input = [
            bitCountWord,
            indexWord,
            inputCountWord,
            outputRemainingWord,
            header[0],
            header[1],
            header[2],
            header[3],
        ]
        guard let cells = LeanParser.klibStoredBlock(input), let status = cells.first else {
            throw KlibFormatError.corruptDeflateStream("Lean stored block planner unavailable")
        }
        switch status {
        case 0:
            guard cells.count == 6,
                  let alignedPosition = Int(exactly: cells[1]),
                  let length = Int(exactly: cells[2]),
                  let copyStart = Int(exactly: cells[3]),
                  let copyEnd = Int(exactly: cells[4]),
                  let nextPosition = Int(exactly: cells[5]),
                  alignedPosition == alignedOffset,
                  copyStart == alignedPosition + 4,
                  copyEnd == copyStart + length,
                  nextPosition == copyEnd,
                  copyEnd <= inputCount
            else {
                throw KlibFormatError.corruptDeflateStream("Lean stored block planner unavailable")
            }
            let start = reader.bytes.index(reader.bytes.startIndex, offsetBy: copyStart)
            let end = reader.bytes.index(reader.bytes.startIndex, offsetBy: copyEnd)
            output.reserveCapacity(output.count + length)
            output.append(contentsOf: reader.bytes[start ..< end])
            reader.setBytePosition(nextPosition)
        case 1:
            throw KlibFormatError.corruptDeflateStream("unexpected end of input in stored block")
        case 2:
            throw KlibFormatError.corruptDeflateStream("stored block LEN/NLEN mismatch")
        case 3:
            throw KlibFormatError.sizeMismatch(
                "deflate output exceeds declared size \(outputLimit)"
            )
        default:
            throw KlibFormatError.corruptDeflateStream("Lean stored block planner unavailable")
        }
    }

    struct HuffmanTable {
        let counts: [Int]
        let symbols: [Int]
        let maxLength: Int
        let prefixLength: Int
        let prefixes: [Int]

        init(codeLengths: [Int]) throws {
            // The bridge emits a single signed invalid length or a header, counts, symbols, and packed prefixes.
            let symbolStart = 2 + 16
            let prefixStart = symbolStart + codeLengths.count
            guard let cells = LeanParser.deflateHuffman(codeLengths, outputCapacity: prefixStart + 256) else {
                throw KlibFormatError.unavailableDeflateTable
            }
            if cells.count == 1 {
                throw KlibFormatError.corruptDeflateStream("invalid code length \(Int(truncatingIfNeeded: cells[0]))")
            }
            guard cells.count >= prefixStart, cells[0] <= 15, cells[1] <= 8 else {
                throw KlibFormatError.unavailableDeflateTable
            }
            maxLength = Int(cells[0])
            prefixLength = Int(cells[1])
            counts = cells[2 ..< symbolStart].map(Int.init)
            symbols = cells[symbolStart ..< prefixStart].map(Int.init)
            prefixes = cells[prefixStart...].map(Int.init)
            guard prefixes.isEmpty || prefixes.count == 1 << prefixLength else {
                throw KlibFormatError.unavailableDeflateTable
            }
        }

        func decode(reader: inout BitReader) throws -> Int {
            if !prefixes.isEmpty, let bits = reader.peek(prefixLength) {
                let entry = prefixes[bits]
                let width = entry & 15
                if width > 0 {
                    reader.consume(width)
                    return entry >> 4
                }
            }
            // The probe may prefetch past the decoded code. Commit only the bits the scan used.
            var lookahead = reader
            _ = lookahead.peek(maxLength)
            guard let scan = LeanParser.decodeDeflateHuffman(
                counts: counts,
                word: lookahead.bitBuffer,
                available: min(maxLength, lookahead.bitCount),
                maxLength: maxLength
            ) else {
                throw KlibFormatError.unavailableDeflateTable
            }
            switch scan {
            case let .symbol(index, width):
                guard symbols.indices.contains(index) else {
                    throw KlibFormatError.unavailableDeflateTable
                }
                _ = try reader.bits(width)
                return symbols[index]
            case .empty:
                throw KlibFormatError.corruptDeflateStream("empty Huffman table")
            case let .noMatch(width):
                _ = try reader.bits(width)
                throw KlibFormatError.corruptDeflateStream("no matching Huffman code")
            case let .truncated(width):
                _ = try reader.bits(width)
                throw KlibFormatError.corruptDeflateStream("unexpected end of input")
            }
        }
    }

    private static let fixedLiteralTable = Result {
        var lengths = [Int](repeating: 0, count: 288)
        for i in 0 ... 143 { lengths[i] = 8 }
        for i in 144 ... 255 { lengths[i] = 9 }
        for i in 256 ... 279 { lengths[i] = 7 }
        for i in 280 ... 287 { lengths[i] = 8 }
        return try HuffmanTable(codeLengths: lengths)
    }

    private static let fixedDistanceTable = Result {
        let lengths = [Int](repeating: 5, count: 30)
        return try HuffmanTable(codeLengths: lengths)
    }

    private static func readDynamicTables(
        reader: inout BitReader
    ) throws -> (literal: HuffmanTable, distance: HuffmanTable) {
        let literalCount = try reader.bits(5) + 257
        let distanceCount = try reader.bits(5) + 1
        let codeLengthCount = try reader.bits(4) + 4
        guard literalCount <= 286, distanceCount <= 30 else {
            throw KlibFormatError.corruptDeflateStream("too many Huffman codes")
        }

        // Order in which code-length code lengths are stored (RFC 1951 §3.2.7).
        let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
        var codeLengthLengths = [Int](repeating: 0, count: 19)
        for i in 0 ..< codeLengthCount {
            codeLengthLengths[order[i]] = try reader.bits(3)
        }
        let codeLengthTable = try HuffmanTable(codeLengths: codeLengthLengths)

        let totalCount = literalCount + distanceCount
        var lengths: [Int] = []
        lengths.reserveCapacity(totalCount)
        while lengths.count < totalCount {
            let symbol = try codeLengthTable.decode(reader: &reader)
            let extraBits: Int
            switch symbol {
            case 16:
                extraBits = try reader.bits(2)
            case 17:
                extraBits = try reader.bits(3)
            case 18:
                extraBits = try reader.bits(7)
            default:
                extraBits = 0
            }
            guard let expansion = LeanParser.klibDynamicCodeLengthExpansion(
                targetCount: totalCount,
                position: lengths.count,
                previousLength: lengths.last ?? 0,
                symbol: symbol,
                extraBits: extraBits
            ) else {
                throw KlibFormatError.unavailableDeflateTable
            }
            switch expansion {
            case .success(let appended):
                guard !appended.isEmpty, lengths.count + appended.count <= totalCount else {
                    throw KlibFormatError.unavailableDeflateTable
                }
                lengths.append(contentsOf: appended)
            case .repeatWithNoPreviousLength:
                throw KlibFormatError.corruptDeflateStream("repeat with no previous length")
            case .repeatOverflow:
                throw KlibFormatError.corruptDeflateStream("code length repeat overflows table")
            case .zeroOverflow:
                throw KlibFormatError.corruptDeflateStream("zero repeat overflows table")
            case .invalidSymbol(let invalidSymbol):
                throw KlibFormatError.corruptDeflateStream("invalid code-length symbol \(invalidSymbol)")
            }
        }

        let literalTable = try HuffmanTable(codeLengths: Array(lengths.prefix(literalCount)))
        let distanceTable = try HuffmanTable(codeLengths: Array(lengths.suffix(distanceCount)))
        return (literalTable, distanceTable)
    }

    private static let lengthBase: [Int] = [
        3, 4, 5, 6, 7, 8, 9, 10,
        11, 13, 15, 17, 19, 23, 27, 31,
        35, 43, 51, 59, 67, 83, 99, 115,
        131, 163, 195, 227, 258,
    ]

    private static let lengthExtra: [Int] = [
        0, 0, 0, 0, 0, 0, 0, 0,
        1, 1, 1, 1, 2, 2, 2, 2,
        3, 3, 3, 3, 4, 4, 4, 4,
        5, 5, 5, 5, 0,
    ]

    private static let distanceBase: [Int] = [
        1, 2, 3, 4, 5, 7, 9, 13,
        17, 25, 33, 49, 65, 97, 129, 193,
        257, 385, 513, 769, 1025, 1537, 2049, 3073,
        4097, 6145, 8193, 12289, 16385, 24577,
    ]

    private static let distanceExtra: [Int] = [
        0, 0, 0, 0, 1, 1, 2, 2,
        3, 3, 4, 4, 5, 5, 6, 6,
        7, 7, 8, 8, 9, 9, 10, 10,
        11, 11, 12, 12, 13, 13,
    ]

    private static func inflateHuffman(
        reader: inout BitReader,
        into output: inout [UInt8],
        literalTable: HuffmanTable,
        distanceTable: HuffmanTable,
        outputLimit: Int
    ) throws {
        while true {
            let symbol = try literalTable.decode(reader: &reader)
            if symbol < 256 {
                guard output.count < outputLimit else {
                    throw KlibFormatError.sizeMismatch(
                        "deflate output exceeds declared size \(outputLimit)"
                    )
                }
                output.append(UInt8(symbol))
                continue
            }
            if symbol == 256 { break }
            let lengthIndex = symbol - 257
            guard lengthIndex < lengthBase.count else {
                throw KlibFormatError.corruptDeflateStream("invalid length symbol \(symbol)")
            }
            let lengthExtraBits = try reader.bits(lengthExtra[lengthIndex])
            let length = lengthBase[lengthIndex] + lengthExtraBits
            let distanceSymbol = try distanceTable.decode(reader: &reader)
            guard distanceSymbol < distanceBase.count else {
                throw KlibFormatError.corruptDeflateStream("invalid distance symbol \(distanceSymbol)")
            }
            let distanceExtraBits = try reader.bits(distanceExtra[distanceSymbol])
            let distance = distanceBase[distanceSymbol] + distanceExtraBits
            switch LeanParser.klibOverlapCopy(
                length: length,
                distance: distance,
                outputLimit: outputLimit,
                output: output
            ) {
            case .success(let appended):
                output.reserveCapacity(output.count + appended.count)
                output.append(contentsOf: appended)
            case .distanceExceedsOutput:
                throw KlibFormatError.corruptDeflateStream("distance \(distance) exceeds output")
            case .outputLimitExceeded:
                throw KlibFormatError.sizeMismatch(
                    "deflate output exceeds declared size \(outputLimit)"
                )
            }
        }
    }
}
