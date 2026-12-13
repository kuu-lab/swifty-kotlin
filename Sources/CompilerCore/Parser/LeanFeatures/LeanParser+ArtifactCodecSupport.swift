import Foundation

extension LeanParser {
    static func crc32(checksum: UInt32, bytes: [UInt8]) -> UInt32? {
        guard let result = runScan(CRC32Input(bytes: bytes, checksum: checksum)) else { return nil }
        return UInt32(exactly: result.checksum)
    }
}

public enum LeanCRC32 {
    private static let chunkSize = 1 << 20

    public static func checksum(of bytes: [UInt8]) -> UInt32? {
        bytes.withUnsafeBytes(checksum)
    }

    public static func checksum(of data: Data) -> UInt32? {
        data.withUnsafeBytes(checksum)
    }

    private static func checksum(_ bytes: UnsafeRawBufferPointer) -> UInt32? {
        var checksum: UInt32 = 0
        var offset = 0
        repeat {
            let count = min(bytes.count - offset, chunkSize)
            let chunk = Array(bytes[offset ..< offset + count])
            guard let next = LeanParser.crc32(checksum: checksum, bytes: chunk) else { return nil }
            checksum = next
            offset += count
        } while offset < bytes.count
        return checksum
    }
}

extension LeanParser {
    struct DeflateBackReferenceCode {
        let base: Int
        let extraBitCount: Int
    }

    private typealias ReadDeflateBackReferenceTables =
        @convention(c) (UnsafeMutablePointer<UInt64>, Int) -> UInt64

    static let deflateBackReferenceTables: (lengths: [DeflateBackReferenceCode?], distances: [DeflateBackReferenceCode?])? = {
        guard let readTables = featureSymbol(
            "kswiftk_lean_parser_deflate_back_reference_tables", as: ReadDeflateBackReferenceTables.self
        ) else { return nil }

        let lengthSymbolCount = 288
        let distanceSymbolCount = 32
        var words = [UInt64](repeating: 0, count: 2 * (lengthSymbolCount + distanceSymbolCount))
        let count = words.withUnsafeMutableBufferPointer { readTables($0.baseAddress!, $0.count) }
        guard count == UInt64(words.count) else { return nil }

        let entries: [DeflateBackReferenceCode?] = stride(from: 0, to: words.count, by: 2).map { index in
            guard words[index] > 0 else { return nil }
            return DeflateBackReferenceCode(base: Int(words[index]), extraBitCount: Int(words[index + 1]))
        }
        return (Array(entries.prefix(lengthSymbolCount)), Array(entries.suffix(distanceSymbolCount)))
    }()
}

extension LeanParser {
    enum DeflateHuffmanDecode {
        case symbol(index: Int, width: Int)
        case empty
        case noMatch(width: Int)
        case truncated(width: Int)
    }

    private typealias ScanDeflateHuffman = @convention(c) (UnsafePointer<Int>, UInt64, UInt8, UInt8) -> UInt64

    private static let scanDeflateHuffman = featureSymbol(
        "kswiftk_lean_parser_deflate_huffman_decode", as: ScanDeflateHuffman.self
    )

    static func decodeDeflateHuffman(
        counts: [Int], word: UInt64, available: Int, maxLength: Int
    ) -> DeflateHuffmanDecode? {
        guard let scanDeflateHuffman else { return nil }
        let result = counts.withUnsafeBufferPointer {
            scanDeflateHuffman($0.baseAddress!, word, UInt8(available), UInt8(maxLength))
        }
        guard result != UInt64.max else { return nil }
        let width = Int((result >> 2) & 15)
        let index = Int(result >> 6)
        switch result & 3 {
        case 0 where width > 0 && width <= available:
            return .symbol(index: index, width: width)
        case 1 where result == 1 && maxLength == 0:
            return .empty
        case 2 where index == 0 && width == maxLength && width <= available:
            return .noMatch(width: width)
        case 3 where index == 0 && width == available && width < maxLength:
            return .truncated(width: width)
        default:
            return nil
        }
    }
}

extension LeanParser {
    static func fnv1a64(state: UInt64, bytes: [UInt8]) -> UInt64? {
        runScan(FNV1a64Input(
            words: littleEndianWords(bytes),
            byteCount: UInt64(bytes.count),
            state: state
        ))?.state
    }

    private static func littleEndianWords(_ bytes: [UInt8]) -> [UInt64] {
        var words: [UInt64] = []
        words.reserveCapacity((bytes.count + 7) / 8)
        bytes.withUnsafeBytes { raw in
            var offset = 0
            while offset + 8 <= raw.count {
                words.append(UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)))
                offset += 8
            }
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while offset < raw.count {
                word |= UInt64(raw[offset]) << shift
                offset += 1
                shift += 8
            }
            if shift != 0 {
                words.append(word)
            }
        }
        return words
    }
}

extension LeanParser {
    private typealias FileSHA256 = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>
    ) -> Int32

    private static let fileSHA256Entry = featureSymbol("kswiftk_lean_file_sha256", as: FileSHA256.self)

    static func fileSHA256(_ data: Data) -> [UInt8] {
        guard let fileSHA256 = fileSHA256Entry else {
            preconditionFailure("Lean file SHA-256 is unavailable")
        }
        var digest = [UInt8](repeating: 0, count: 32)
        let success = data.withUnsafeBytes { input in
            fileSHA256(input.bindMemory(to: UInt8.self).baseAddress, input.count, &digest)
        }
        precondition(success == 1, "Lean could not compute the file SHA-256 digest")
        return digest
    }
}

struct FingerprintExprNormalization: Equatable {
    let isInvalid: Bool
    let number: Int
    let isFirst: Bool
}

struct FingerprintLabelNormalization: Equatable {
    let number: Int
    let isFirst: Bool
}

struct FingerprintIDNormalizationPlan: Equatable {
    let exprs: [FingerprintExprNormalization]
    let labels: [FingerprintLabelNormalization]
}

extension LeanParser {
    static func fingerprintIDNormalization(
        exprIDs: [UInt32],
        labelIDs: [UInt32]
    ) -> FingerprintIDNormalizationPlan? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity((exprIDs.count + labelIDs.count) * 4)
        func append(_ value: UInt32) {
            bytes.append(UInt8(value & 0xff))
            bytes.append(UInt8((value >> 8) & 0xff))
            bytes.append(UInt8((value >> 16) & 0xff))
            bytes.append(UInt8((value >> 24) & 0xff))
        }
        exprIDs.forEach(append)
        labelIDs.forEach(append)
        let expectedCount = 2 + exprIDs.count * 3 + labelIDs.count * 2
        guard let result = runScan(
            FingerprintIDNormalizationInput(
                bytes: bytes,
                exprCount: UInt64(exprIDs.count),
                labelCount: UInt64(labelIDs.count)
            ),
            capacityBoost: expectedCount
        ), result.words.count == expectedCount,
              result.words[0] == UInt64(exprIDs.count),
              result.words[1] == UInt64(labelIDs.count)
        else { return nil }

        var exprs: [FingerprintExprNormalization] = []
        var labels: [FingerprintLabelNormalization] = []
        var offset = 2
        for index in exprIDs.indices {
            let invalid = result.words[offset]
            let number = result.words[offset + 1]
            let first = result.words[offset + 2]
            offset += 3
            guard invalid <= 1, first <= 1, number <= UInt64(Int.max) else { return nil }
            let isInvalid = invalid == 1
            if isInvalid != (exprIDs[index] == UInt32(bitPattern: KIRExprID.invalid.rawValue)) { return nil }
            exprs.append(FingerprintExprNormalization(isInvalid: isInvalid, number: Int(number), isFirst: first == 1))
        }
        for _ in labelIDs.indices {
            let number = result.words[offset]
            let first = result.words[offset + 1]
            offset += 2
            guard first <= 1, number <= UInt64(Int.max) else { return nil }
            labels.append(FingerprintLabelNormalization(number: Int(number), isFirst: first == 1))
        }
        return FingerprintIDNormalizationPlan(exprs: exprs, labels: labels)
    }
}

extension LeanParser {
    struct ProtoFieldScanEntry: Equatable {
        let field: UInt64
        let wire: UInt64
        let value: UInt64
        let payloadStart: Int
        let payloadLength: Int
    }

    static func scanProtoFields(
        _ bytes: ArraySlice<UInt8>
    ) -> Result<[ProtoFieldScanEntry], KlibFormatError>? {
        let maximumEntries = max(1, (bytes.count + 1) / 2)
        guard let result = runScan(
            ProtoFieldsInput(bytes: Array(bytes)),
            capacityBoost: max(3, 2 + maximumEntries * 5)
        ) else { return nil }
        let words = result.words
        guard let status = words.first else { return nil }
        if status == 0 {
            guard words.count >= 2 else { return nil }
            let entryCount = Int(words[1])
            guard entryCount <= maximumEntries, words.count == 2 + entryCount * 5 else { return nil }
            var entries: [ProtoFieldScanEntry] = []
            entries.reserveCapacity(entryCount)
            for index in 0 ..< entryCount {
                let offset = 2 + index * 5
                guard words[offset + 3] <= UInt64(Int.max), words[offset + 4] <= UInt64(Int.max) else {
                    return nil
                }
                entries.append(ProtoFieldScanEntry(
                    field: words[offset],
                    wire: words[offset + 1],
                    value: words[offset + 2],
                    payloadStart: Int(words[offset + 3]),
                    payloadLength: Int(words[offset + 4])
                ))
            }
            return .success(entries)
        }
        guard words.count == 3 else { return nil }
        let first = words[1]
        let second = words[2]
        let error: KlibFormatError
        switch status {
        case 1:
            error = .corruptProto("invalid field tag \(first)")
        case 2:
            error = .corruptProto("unsupported wire type \(first) on field \(second)")
        case 3:
            error = .corruptProto("truncated varint")
        case 4:
            error = .corruptProto("varint exceeds 64 bits")
        case 5:
            error = .corruptProto("length-delimited field is too large")
        case 6:
            error = .corruptProto("truncated length-delimited field")
        case 7:
            error = .corruptProto("truncated fixed32")
        case 8:
            error = .corruptProto("truncated fixed64")
        case 9:
            error = .corruptProto("internal protobuf scan limit")
        default:
            return nil
        }
        return .failure(error)
    }
}

extension LeanParser {
    static func decodeProtoFixed32(_ bytes: ArraySlice<UInt8>) throws -> (value: UInt32, consumed: Int) {
        let window = Array(bytes.prefix(4))
        guard let result = runScan(ProtoFixed32Input(bytes: window)) else {
            throw KlibFormatError.corruptProto("Lean fixed32 decoder unavailable")
        }
        guard result.success else {
            throw KlibFormatError.corruptProto("truncated fixed32")
        }
        return (result.value, Int(result.consumed))
    }
}

extension LeanParser {
    static func decodeProtoVarint(
        _ bytes: ArraySlice<UInt8>, at position: Int
    ) -> (result: Result<UInt64, KlibFormatError>, consumed: Int)? {
        let remaining = bytes.endIndex - position
        // Varints never exceed ten bytes; capping the slice preserves the
        // truncated/overflow verdicts while avoiding a copy of the tail.
        let slice = [UInt8](bytes[position ..< min(bytes.endIndex, position + min(remaining, 10))])
        guard let result = runScan(ProtoVarintInput(bytes: slice)) else { return nil }
        let consumed = Int(result.consumed)
        guard consumed <= min(10, remaining) else { return nil }
        switch result.outcome {
        case 0: return (.success(result.value), consumed)
        case 1: return (.failure(.corruptProto("truncated varint")), consumed)
        case 2: return (.failure(.corruptProto("varint exceeds 64 bits")), consumed)
        default: return nil
        }
    }

    static func decodeProtoLengthDelimited(
        _ bytes: ArraySlice<UInt8>, at position: Int
    ) -> Result<Range<Int>, KlibFormatError>? {
        let remaining = bytes[position...]
        let prefix = Array(remaining.prefix(10))
        guard let result = runScan(ProtoLengthDelimitedInput(bytes: prefix, available: UInt64(remaining.count))) else {
            return nil
        }
        switch result.outcome {
        case 0:
            guard result.payloadStart > 0, result.payloadStart <= UInt64(prefix.count),
                  result.payloadLength <= UInt64(remaining.count) - result.payloadStart else { return nil }
            let start = position + Int(result.payloadStart)
            return .success(start ..< start + Int(result.payloadLength))
        case 1: return .failure(.corruptProto("truncated varint"))
        case 2: return .failure(.corruptProto("varint exceeds 64 bits"))
        case 3: return .failure(.corruptProto("length-delimited field is too large"))
        case 4: return .failure(.corruptProto("truncated length-delimited field"))
        default: return nil
        }
    }
}

extension LeanParser {
    /// Lean-decided compression action for a ZIP entry method.
    /// 0 = stored, 1 = deflate, 2 = unsupported.
    static func zipCompressionAction(method: UInt16) -> UInt8? {
        guard let result = bindings?.scalars.zipCompressionPlan.call(ZipCompressionPlanInput(method: method))
        else { return nil }
        return result.action
    }
}

extension LeanParser {
    private static let decodeZipDirectoryEntry = featureSymbol("kswiftk_lean_parser_decode_zip_directory", as: DecodeZipDirectory.self)

    private typealias EmitZipEntry = @convention(c) (
        UnsafeMutableRawPointer, UInt64, UInt64, UInt64, UInt64, UInt16, UInt32, UInt32
    ) -> Void
    private typealias DecodeZipDirectory = @convention(c) (
        UnsafePointer<UInt8>?, Int, UInt64, UInt64, UnsafeMutableRawPointer, EmitZipEntry, UnsafeMutablePointer<UInt64>
    ) -> UInt64

    private struct ZipDecodeOutput {
        let bytes: UnsafeBufferPointer<UInt8>
        var entries: [ZipArchive.Entry] = []

        func name(from start: UInt64, to end: UInt64) -> String {
            String(decoding: bytes[Int(start) ..< Int(end)], as: UTF8.self)
        }
    }

    private static let emitZipEntry: EmitZipEntry = { context, nameStart, nameEnd, dataStart, dataEnd,
        method, crc, uncompressedSize in
        let output = context.assumingMemoryBound(to: ZipDecodeOutput.self)
        let name = output.pointee.name(from: nameStart, to: nameEnd)
        output.pointee.entries.append(ZipArchive.Entry(
            name: name, compressionMethod: method, uncompressedSize: Int(uncompressedSize),
            crc32: crc, dataRange: Int(dataStart) ..< Int(dataEnd)
        ))
    }

    static func decodeZipDirectory(
        _ bytes: [UInt8], maximumEntryBytes: Int, maximumTotalBytes: Int
    ) throws -> [ZipArchive.Entry] {
        guard let decodeZipDirectoryCall = decodeZipDirectoryEntry else { throw zipDecoderUnavailable }
        return try bytes.withUnsafeBufferPointer { input in
            var output = ZipDecodeOutput(bytes: input)
            return try withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 2) { errorName in
                let status = withUnsafeMutablePointer(to: &output) { state in
                    decodeZipDirectoryCall(
                        input.baseAddress, input.count, UInt64(bitPattern: Int64(maximumEntryBytes)),
                        UInt64(bitPattern: Int64(maximumTotalBytes)), state, emitZipEntry, errorName.baseAddress!
                    )
                }
                switch status {
                case 0: return output.entries
                case 1: throw KlibFormatError.notAZipArchive
                case 2: throw KlibFormatError.truncatedArchive
                case 3: throw KlibFormatError.unsupportedMultiDisk
                case 4: throw KlibFormatError.unsupportedZip64
                case 5: throw KlibFormatError.corruptLocalHeader(output.name(from: errorName[0], to: errorName[1]))
                case 6:
                    let name = output.name(from: errorName[0], to: errorName[1])
                    throw KlibFormatError.archiveExpansionLimit("entry '\(name)' exceeds \(maximumEntryBytes) bytes")
                case 7: throw KlibFormatError.archiveExpansionLimit("archive exceeds \(maximumTotalBytes) bytes")
                default: throw zipDecoderUnavailable
                }
            }
        }
    }

    private static var zipDecoderUnavailable: KlibFormatError {
        .unreadableContainer("Unable to run the bundled Lean ZIP decoder. Build it with Scripts/build_lean.sh.")
    }
}
