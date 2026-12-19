import Foundation

// MARK: - ArtifactCodecSupport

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
    static func zipCompressionAction(method: UInt16) -> LeanBindings.ZipCompressionPlan.Action? {
        bindings?.scalars.zipCompressionPlan.call(ZipCompressionPlanInput(method: method))?.action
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

// MARK: - ArtifactGenerationPruning

extension LeanParser {
    static func artifactGenerationDeletionIndices(
        modificationTimes: [Date],
        currentIndex: Int?,
        maxGenerations: Int,
        minimumAge: TimeInterval,
        now: Date
    ) -> [Int]? {
        let input = ArtifactGenerationPruningInput(
            modificationTimeBits: modificationTimes.map { $0.timeIntervalSinceReferenceDate.bitPattern },
            currentIndex: UInt64(currentIndex ?? modificationTimes.count),
            maxGenerations: UInt64(maxGenerations),
            nowBits: now.timeIntervalSinceReferenceDate.bitPattern,
            minimumAgeBits: minimumAge.bitPattern
        )
        guard let result = runScan(input),
              result.indices.allSatisfy({ $0 < UInt64(modificationTimes.count) })
        else {
            return nil
        }
        return result.indices.map(Int.init)
    }
}

// MARK: - CompactMetadataStrings

extension LeanParser {
    struct CompactMetadataStrings {
        let entryCount: UInt32
        let table: Data
        let indices: [UInt32]
    }

    static func compactMetadataStrings(_ fields: some Sequence<String?>) -> CompactMetadataStrings {
        var bytes: [UInt8] = []
        var fieldCount = 0
        func appendString(_ utf8: String.UTF8View) {
            var length = UInt32(utf8.count).littleEndian
            withUnsafeBytes(of: &length) { bytes.append(contentsOf: $0) }
            bytes.append(contentsOf: utf8)
        }

        for field in fields {
            fieldCount += 1
            guard let field else {
                bytes.append(0)
                continue
            }

            let utf8 = field.utf8
            if utf8.allSatisfy({ $0 < 128 }) {
                bytes.append(1)
                appendString(utf8)
                continue
            }

            // Swift String keys compare canonically equivalent spellings as equal.
            // The first spelling's original UTF-8 still belongs in the v3 table.
            let canonical = field.precomposedStringWithCanonicalMapping.utf8
            let hasCanonicalSpelling = utf8.elementsEqual(canonical)
            bytes.append(hasCanonicalSpelling ? 1 : 2)
            appendString(utf8)
            if !hasCanonicalSpelling {
                appendString(canonical)
            }
        }

        let input = CompactMetadataStringsInput(bytes: bytes, fieldCount: UInt64(fieldCount))
        let packedStart = fieldCount + 2
        guard let result = runScan(input, capacityBoost: fieldCount),
              result.words.count >= packedStart,
              let entryCount = UInt32(exactly: result.words[0]), entryCount > 0,
              let byteCount = UInt32(exactly: result.words[1]), byteCount >= 4,
              result.words.count - packedStart == (Int(byteCount) + 7) / 8
        else {
            preconditionFailure("Lean compact metadata string table encoding failed")
        }

        let table = result.words[packedStart...].map(\.littleEndian).withUnsafeBytes {
            Data($0.prefix(Int(byteCount)))
        }
        return CompactMetadataStrings(
            entryCount: entryCount,
            table: table,
            indices: result.words[2 ..< packedStart].map(UInt32.init)
        )
    }
}

// MARK: - DeflateBitReader

extension LeanParser {
    enum DeflateBitOperation: UInt8 {
        case peek = 0
        case read = 1
        case consume = 2
        case seek = 3
    }

    struct DeflateBitState: Equatable {
        var index = 0
        var count = 0
        var buffer: UInt64 = 0
    }

    // Output words are the slice-relative index, buffered bit count, and LSB-first buffer.
    private typealias DeflateBitScan = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt64>, Int, Int, UInt64, UInt8, Int
    ) -> UInt64

    private static let deflateBitReaderEntry = featureSymbol(
        "kswiftk_lean_parser_deflate_bit_reader", as: DeflateBitScan.self
    )

    static func scanDeflateBits(
        _ operation: DeflateBitOperation, _ argument: Int,
        bytes: ArraySlice<UInt8>, state: inout DeflateBitState
    ) throws -> Int? {
        guard let entry = deflateBitReaderEntry else {
            throw KlibFormatError.unavailableDeflateBitReader
        }
        return try withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 3) { output in
            let value = bytes.withUnsafeBufferPointer { input in
                entry(input.baseAddress, input.count, output.baseAddress!, state.index, state.count,
                      state.buffer, operation.rawValue, argument)
            }
            // EOF still writes the partially refilled state. A bridge failure writes no usable state.
            guard value != UInt64.max - 1 else {
                throw KlibFormatError.unavailableDeflateBitReader
            }
            state = DeflateBitState(index: Int(output[0]), count: Int(output[1]), buffer: output[2])
            return value == UInt64.max ? nil : Int(value)
        }
    }
}

// MARK: - KlibSupport

extension LeanParser {
    static func klibBinaryEncoding(code: Int64, usesZigZag: Bool) -> KlibBinaryEncodingResult? {
        runWordBatch([KlibBinaryEncodingInput(
            code: UInt64(bitPattern: code),
            usesZigZag: usesZigZag ? 1 : 0
        )])?.first
    }
}

extension LeanParser {
    private typealias KlibCallableWriteText = @convention(c) (
        UnsafeMutableRawPointer?, UnsafePointer<UInt8>?, Int
    ) -> Void

    private typealias KlibCallableResolveType = @convention(c) (
        UnsafeMutableRawPointer?, UInt64, UnsafeMutableRawPointer?, KlibCallableWriteText
    ) -> Void

    private typealias KlibCallableSignatureFn = @convention(c) (
        UnsafePointer<UInt64>?, Int, UInt8, Int, UnsafeMutableRawPointer?,
        KlibCallableResolveType, KlibCallableWriteText
    ) -> Int32

    private struct KlibCallableSignatureState {
        let resolve: (UInt64) -> String?
        var signature: String?
    }

    private static let klibCallableSignatureEntry = featureSymbol(
        "kswiftk_lean_klib_callable_signature", as: KlibCallableSignatureFn.self
    )

    static func klibCallableSignature(
        _ base: KlibFunctionBase,
        isConstructor: Bool,
        ownerSelfType: String?,
        encodeType: (Int32) -> String?
    ) -> String? {
        guard let entry = klibCallableSignatureEntry else {
            preconditionFailure("Lean KLIB callable signature materialization is unavailable")
        }

        func typeWord(_ index: Int32?) -> UInt64 {
            index.map { UInt64(UInt32(bitPattern: $0)) } ?? UInt64.max
        }

        var input = [typeWord(base.extensionReceiver?.nameType.typeIndex), typeWord(base.nameType.typeIndex)]
        input.reserveCapacity(2 + base.contextParameters.count + 2 * base.regularParameters.count)
        for parameter in base.contextParameters {
            input.append(typeWord(parameter.nameType.typeIndex))
        }
        for parameter in base.regularParameters {
            input.append(typeWord(parameter.nameType.typeIndex))
            input.append(typeWord(parameter.varargElementType))
        }
        let flags: UInt8 = (isConstructor ? 1 : 0)
            | (base.dispatchReceiver != nil ? 2 : 0)
            | (base.base.flags.isSuspend ? 4 : 0)

        return withoutActuallyEscaping(encodeType) { encode in
            var state = KlibCallableSignatureState(resolve: { word in
                if word == UInt64.max - 1 { return ownerSelfType }
                return encode(Int32(bitPattern: UInt32(word)))
            })
            let status = input.withUnsafeBufferPointer { words in
                withUnsafeMutablePointer(to: &state) { pointer in
                    entry(words.baseAddress, words.count, flags, base.contextParameters.count, pointer, {
                        state, index, slot, setText in
                        let state = state!.assumingMemoryBound(to: KlibCallableSignatureState.self)
                        guard var signature = state.pointee.resolve(index) else { return }
                        signature.withUTF8 { setText(slot, $0.baseAddress, $0.count) }
                    }, { state, bytes, count in
                        let state = state!.assumingMemoryBound(to: KlibCallableSignatureState.self)
                        state.pointee.signature = String(
                            decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self
                        )
                    })
                }
            }
            switch (status, state.signature) {
            case (0, nil): return nil
            case (1, .some(let signature)): return signature
            default: preconditionFailure("Lean returned an invalid KLIB callable signature result")
            }
        }
    }
}


extension LeanParser {
    private static let klibManifestVersionEntry = featureSymbol(
        "kswiftk_lean_parser_klib_manifest_version", as: WordPlan.self
    )

    static func klibManifestVersion(
        _ string: String,
        allowsSuffix: Bool
    ) -> (major: Int, minor: Int, patch: Int)? {
        guard let plan = klibManifestVersionEntry else {
            preconditionFailure("Lean Klib manifest version parsing is unavailable")
        }

        // Digits, separators and signs only count as standalone extended grapheme clusters.
        var input: [UInt64] = [allowsSuffix ? 1 : 0]
        for character in string {
            input.append(UInt64(character.asciiValue ?? 0))
        }
        var output = [UInt64](repeating: 0, count: 3)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        if written == 0 { return nil }
        guard written == 3,
              let major = Int(exactly: output[0]),
              let minor = Int(exactly: output[1]),
              let patch = Int(exactly: output[2])
        else {
            preconditionFailure("Lean Klib manifest version parsing returned an invalid result")
        }
        return (major, minor, patch)
    }

    enum KlibCompatibilityDecision {
        case supported
        case missingAbi
        case invalidAbi
        case unsupportedAbi
        case unsupportedSignatures
    }

    static func klibCompatibility(abiVersion: String?, irSignatureVersions: String?) -> KlibCompatibilityDecision {
        var input: [UInt64] = []
        appendManifestString(abiVersion, to: &input)
        appendManifestString(irSignatureVersions, to: &input)
        guard let result = runScan(KlibCompatibilityInput(words: input)) else {
            preconditionFailure("Lean Klib compatibility evaluation is unavailable")
        }
        switch (result.status, result.reason) {
        case (0, _): return .supported
        case (1, 1): return .missingAbi
        case (1, 2): return .invalidAbi
        case (1, 3): return .unsupportedAbi
        case (1, 4): return .unsupportedSignatures
        default:
            preconditionFailure("Lean Klib compatibility evaluation returned an invalid decision")
        }
    }

    private static func appendManifestString(_ string: String?, to input: inout [UInt64]) {
        guard let string else {
            input.append(0)
            input.append(0)
            return
        }
        let units = string.utf16.map(UInt64.init)
        input.append(1)
        input.append(UInt64(units.count))
        input.append(contentsOf: units)
    }
}

extension LeanParser {
    struct KlibDefaultNode {
        let arity: Int?
        let flagCount: Int
        let hasDefault: Bool
        let knownOwner: Int?
        let bases: [Int]
    }

    private static let klibDefaultInheritance = featureSymbol(
        "kswiftk_lean_batch_klib_default_inheritance", as: LeanBatchCall.EntryPoint.self
    )

    static func klibDefaultOwners(nodes: [KlibDefaultNode], roots: [Int]) -> [Int?] {
        var input: [UInt64] = [UInt64(nodes.count), UInt64(roots.count)]
        input.append(contentsOf: roots.map(UInt64.init))
        for node in nodes {
            input.append(node.arity.map(UInt64.init) ?? .max)
            input.append(UInt64(node.flagCount))
            input.append(node.hasDefault ? 1 : 0)
            input.append(node.knownOwner.map(UInt64.init) ?? .max)
            input.append(UInt64(node.bases.count))
            input.append(contentsOf: node.bases.map(UInt64.init))
        }
        let output = requireLeanResult(try? LeanBatchCall.invoke(
            klibDefaultInheritance, input: input, outputCapacity: roots.count
        ).get())
        precondition(output.count == roots.count)
        return output.map { word in
            guard word != .max else { return nil }
            precondition(word < UInt64(nodes.count))
            return Int(word)
        }
    }
}

extension LeanParser {
    private typealias ComputeKlibDependencyOrder = @convention(c) (
        UnsafePointer<UInt>, Int, UInt, UInt, UInt8, UnsafeMutablePointer<UInt>, Int
    ) -> Int

    private static let klibDependencyOrderEntry = featureSymbol(
        "kswiftk_lean_parser_klib_dependency_order", as: ComputeKlibDependencyOrder.self
    )

    static func klibDependencyOrder(
        _ modules: [DataFlowSemaPhase.KlibModule],
        stdlibPresent: Bool,
        reportMissing: (String, String) -> Void
    ) -> [DataFlowSemaPhase.KlibModule]? {
        guard !modules.isEmpty else { return [] }
        guard let compute = klibDependencyOrderEntry else { return nil }

        var nameIDs: [String: UInt] = [:]
        func nameID(_ name: String) -> UInt {
            if let id = nameIDs[name] { return id }
            let id = UInt(nameIDs.count)
            nameIDs[name] = id
            return id
        }

        let empty = nameID("")
        let stdlib = nameID("stdlib")
        var words: [UInt] = []
        var edges: [(module: Int, name: String)] = []
        for (index, module) in modules.enumerated() {
            words.append(nameID(module.uniqueName))
            words.append(UInt(module.manifest.depends.count))
            for dependency in module.manifest.depends {
                words.append(nameID(dependency))
                edges.append((index, dependency))
            }
        }

        var result = [UInt](repeating: 0, count: modules.count + edges.count)
        let written = words.withUnsafeBufferPointer { input in
            result.withUnsafeMutableBufferPointer { output in
                compute(input.baseAddress!, input.count, empty, stdlib, stdlibPresent ? 1 : 0,
                        output.baseAddress!, output.count)
            }
        }
        guard written > 0, written <= result.count else { return nil }

        var ordered: [DataFlowSemaPhase.KlibModule] = []
        let moduleCount = UInt(modules.count)
        for node in result.prefix(written) {
            if node < moduleCount {
                ordered.append(modules[Int(node)])
            } else {
                let index = node - moduleCount
                guard index < UInt(edges.count) else { return nil }
                let edge = edges[Int(index)]
                reportMissing(modules[edge.module].uniqueName, edge.name)
            }
        }
        return ordered
    }
}


extension LeanParser {
    enum KlibDynamicCodeLengthExpansion: Equatable {
        case success([Int])
        case repeatWithNoPreviousLength
        case repeatOverflow
        case zeroOverflow
        case invalidSymbol(Int)
    }

    static func klibDynamicCodeLengthExpansion(
        targetCount: Int,
        position: Int,
        previousLength: Int,
        symbol: Int,
        extraBits: Int
    ) -> KlibDynamicCodeLengthExpansion? {
        guard let result = runScan(KlibDynamicCodeLengthsInput(
            target: UInt64(bitPattern: Int64(targetCount)),
            position: UInt64(bitPattern: Int64(position)),
            previous: UInt64(bitPattern: Int64(previousLength)),
            symbol: UInt64(bitPattern: Int64(symbol)),
            extra: UInt64(bitPattern: Int64(extraBits))
        ), capacityBoost: 140) else { return nil }
        let output = result.output
        guard !output.isEmpty else { return nil }
        func integer(at index: Int) -> Int? {
            guard output[index] <= UInt64(Int.max) else { return nil }
            return Int(output[index])
        }
        switch output[0] {
        case 0:
            guard output.count >= 2, let count = integer(at: 1), count + 2 == output.count else { return nil }
            var appended: [Int] = []
            appended.reserveCapacity(count)
            for index in 2 ..< output.count {
                guard let value = integer(at: index) else { return nil }
                appended.append(value)
            }
            return .success(appended)
        case 1 where output.count == 1:
            return .repeatWithNoPreviousLength
        case 2 where output.count == 1:
            return .repeatOverflow
        case 3 where output.count == 1:
            return .zeroOverflow
        case 4 where output.count == 2:
            guard let symbol = integer(at: 1) else { return nil }
            return .invalidSymbol(symbol)
        default:
            return nil
        }
    }
}

extension LeanParser {
    enum KlibConstructorArgumentStorage: UInt8 {
        case current = 0
        case pre240 = 1
        case regular = 2
    }

    enum KlibConstructorCompatibility: UInt8 {
        case unknown = 0
        case subtype = 1
        case mismatch = 2
    }

    private struct KlibConstructorFacts {
        let arity: (Int) -> Int?
        let compatibility: (Int, Int) -> KlibConstructorCompatibility
    }

    private typealias KlibConstructorStorageEntry = @convention(c) (UInt8, UInt8) -> UInt8
    private typealias KlibConstructorArity = @convention(c) (UnsafeRawPointer, UInt64) -> UInt64
    private typealias KlibConstructorMatch = @convention(c) (UnsafeRawPointer, UInt64, UInt64) -> UInt8
    private typealias KlibConstructorSelectionEntry = @convention(c) (
        UInt64, UInt64, UnsafeRawPointer, KlibConstructorArity, KlibConstructorMatch
    ) -> UInt64

    private static let klibConstructorStorageEntry = featureSymbol(
        "kswiftk_lean_parser_klib_external_constructor_argument_storage", as: KlibConstructorStorageEntry.self
    )
    private static let klibConstructorSelectionEntry = featureSymbol(
        "kswiftk_lean_parser_klib_external_constructor_select", as: KlibConstructorSelectionEntry.self
    )

    static func klibConstructorArgumentStorage(
        hasCurrent: Bool, hasPre240: Bool
    ) -> KlibConstructorArgumentStorage {
        guard let entry = klibConstructorStorageEntry,
              let storage = KlibConstructorArgumentStorage(rawValue: entry(hasCurrent ? 1 : 0, hasPre240 ? 1 : 0))
        else { preconditionFailure("Lean KLIB constructor argument selection is unavailable") }
        return storage
    }

    static func klibExternalConstructorOverload(
        argumentCount: Int,
        candidateCount: Int,
        arity: (Int) -> Int?,
        compatibility: (Int, Int) -> KlibConstructorCompatibility
    ) -> Int? {
        guard let entry = klibConstructorSelectionEntry else {
            preconditionFailure("Lean KLIB constructor overload selection is unavailable")
        }
        return withoutActuallyEscaping(arity) { arity in
            withoutActuallyEscaping(compatibility) { compatibility in
                let facts = KlibConstructorFacts(arity: arity, compatibility: compatibility)
                let result = withUnsafePointer(to: facts) { pointer in
                    entry(UInt64(argumentCount), UInt64(candidateCount), pointer, { raw, candidate in
                        let facts = raw.assumingMemoryBound(to: KlibConstructorFacts.self).pointee
                        return facts.arity(Int(candidate)).map(UInt64.init) ?? .max
                    }, { raw, candidate, argument in
                        let facts = raw.assumingMemoryBound(to: KlibConstructorFacts.self).pointee
                        return facts.compatibility(Int(candidate), Int(argument)).rawValue
                    })
                }
                precondition(result <= UInt64(candidateCount), "Invalid Lean KLIB constructor selection")
                return result == 0 ? nil : Int(result - 1)
            }
        }
    }
}


extension LeanParser {
    static func klibFunctionTypeShape(_ classifierName: String) -> (arity: Int, isSuspend: Bool)? {
        let input = classifierName.utf16.map(UInt64.init)
        guard let result = runScan(KlibFunctionTypeShapeInput(units: input)) else {
            preconditionFailure("Lean Klib function type shape parsing is unavailable")
        }
        switch (result.status, result.isSuspend) {
        case (0, _):
            return nil
        case (1, 0):
            return (Int(result.arity), false)
        case (1, 1):
            return (Int(result.arity), true)
        default:
            preconditionFailure("Lean Klib function type shape parsing returned an invalid shape")
        }
    }
}

extension LeanParser {
    static func klibIrFlags(raw: UInt64) -> KlibIrFlagsResult? {
        runWordBatch([KlibIrFlagsInput(raw: raw)])?.first
    }
}


extension LeanParser {
    enum KlibIrIndexResult {
        case offsets([Int])
        case invalidSize(Int)
        case incompleteSizeHeader
        case truncatedPayload
    }

    static func klibIrIndexOffsets(sizes: [Int], chunkSize: Int, headerSize: Int?) -> KlibIrIndexResult? {
        var words = [UInt64(chunkSize), headerSize.map(UInt64.init) ?? .max]
        words.reserveCapacity(sizes.count + 2)
        for size in sizes { words.append(UInt64(bitPattern: Int64(size))) }
        guard let result = runScan(KlibIrIndexInput(words: words)),
              let status = result.output.first else { return nil }
        switch (status, result.output.count) {
        case (0, _): return .offsets(result.output.dropFirst().map(Int.init))
        case (1, 2): return .invalidSize(Int(Int64(bitPattern: result.output[1])))
        case (2, 1): return .incompleteSizeHeader
        case (3, 1): return .truncatedPayload
        default: return nil
        }
    }
}


extension LeanParser {
    static func klibLambdaCaptures(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard input.count >= 6, outputCapacity >= 0 else { return nil }
        guard let scanResult = runScan(
            KlibLambdaCapturesInput(words: input),
            capacityBoost: outputCapacity + 4
        ), scanResult.valid != 0, scanResult.captures.count <= outputCapacity else { return nil }
        var result: [Int] = []
        result.reserveCapacity(scanResult.captures.count)
        for word in scanResult.captures {
            guard let value = Int(exactly: word) else { return nil }
            result.append(value)
        }
        return result
    }
}


extension LeanParser {
    enum KlibOverlapCopyResult: Equatable, Error {
        case success([UInt8])
        case distanceExceedsOutput
        case outputLimitExceeded
    }

    /// Plans one DEFLATE backward-reference copy through the bundled Lean implementation.
    static func klibOverlapCopy(
        length: Int,
        distance: Int,
        outputLimit: Int,
        output: [UInt8]
    ) -> KlibOverlapCopyResult {
        guard let result = runScan(
            KlibOverlapCopyInput(
                words: output.map(UInt64.init),
                length: UInt64(length),
                distance: UInt64(distance),
                outputLimit: UInt64(outputLimit)
            ),
            capacityBoost: length + 4
        ) else {
            preconditionFailure("Lean Klib overlap copy planning is unavailable")
        }
        let outputWords = result.output
        guard !outputWords.isEmpty else {
            preconditionFailure("Lean Klib overlap copy planning did not return a valid result")
        }
        switch outputWords[0] {
        case 0:
            guard outputWords.count >= 2, Int(outputWords[1]) + 2 == outputWords.count else {
                preconditionFailure("Lean Klib overlap copy planning returned a malformed success")
            }
            return .success((2 ..< outputWords.count).map { UInt8(outputWords[$0]) })
        case 1 where outputWords.count == 1:
            return .distanceExceedsOutput
        case 2 where outputWords.count == 1:
            return .outputLimitExceeded
        default:
            preconditionFailure("Lean Klib overlap copy planning returned an invalid result")
        }
    }
}

enum KlibPropertyOwnerKind: UInt8 {
    case unknown = 0
    case package = 1
    case member = 2
}

extension LeanParser {
    static func klibPropertyLink(
        ownerKind: KlibPropertyOwnerKind,
        hasOwner: Bool,
        hasBackingField: Bool,
        hasGetter: Bool,
        hasSetter: Bool,
        isExtension: Bool
    ) -> KlibPropertyLinkResult {
        guard let plan = bindings?.scalars.klibPropertyLink.call(KlibPropertyLinkInput(
            ownerKind: ownerKind.rawValue,
            hasOwner: hasOwner ? 1 : 0,
            hasBackingField: hasBackingField ? 1 : 0,
            hasGetter: hasGetter ? 1 : 0,
            hasSetter: hasSetter ? 1 : 0,
            isExtension: isExtension ? 1 : 0
        )) else {
            preconditionFailure("Lean KLIB property link planning is unavailable")
        }
        return plan
    }
}


extension LeanParser {
    static func klibStoredBlock(_ input: [UInt64], outputCapacity: Int = 6) -> [UInt64]? {
        guard input.count == 8, outputCapacity >= 0 else { return nil }
        guard let result = runWordBatch([KlibStoredBlockInput(
            bitCount: input[0],
            index: input[1],
            inputCount: input[2],
            outputRemaining: input[3],
            lenLo: input[4],
            lenHi: input[5],
            nlenLo: input[6],
            nlenHi: input[7]
        )])?.first else { return nil }
        if result.status == 0 {
            let values = [result.status, result.alignedPosition, result.length, result.copyStart, result.copyEnd, result.nextPosition]
            guard values.count <= outputCapacity else { return nil }
            return values
        }
        guard result.status <= 3, 1 <= outputCapacity else { return nil }
        return [result.status]
    }
}


extension LeanParser {
    enum KlibWobblyTF8DecodeResult {
        case success([UInt16])
        case invalidLeadingByte
        case truncated
        case invalidContinuationByte
        case invalidCodePoint
    }

    static func klibWobblyTF8Decode(_ bytes: ArraySlice<UInt8>) -> KlibWobblyTF8DecodeResult {
        let input = bytes.map(UInt64.init)
        guard let result = runScan(
            KlibWobblyTF8Input(bytes: input),
            capacityBoost: input.count + 2
        ) else {
            preconditionFailure("Lean Klib WobblyTF8 decoding is unavailable")
        }
        switch result.status {
        case 0:
            return .success(result.units.map { UInt16($0) })
        case 1:
            return .invalidLeadingByte
        case 2:
            return .truncated
        case 3:
            return .invalidContinuationByte
        case 4:
            return .invalidCodePoint
        default:
            preconditionFailure("Lean Klib WobblyTF8 decoding returned an invalid result")
        }
    }
}


extension LeanParser {
    static func kotlinMetadataD1Decode(units: [UInt16]) -> [UInt8]? {
        var input: [UInt8] = []
        func appendUInt64LE(_ value: UInt64) {
            for shift in stride(from: 0, through: 56, by: 8) {
                input.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
            }
        }
        appendUInt64LE(UInt64(units.count))
        for unit in units { appendUInt64LE(UInt64(unit)) }

        guard let result = runScan(KotlinMetadataD1DecodeInput(bytes: input), capacityBoost: 16),
              let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0..<byteCount {
            output.append(UInt8(truncatingIfNeeded: result.words[1 + index / 8] >> UInt64((index % 8) * 8)))
        }
        return output
    }
}

// MARK: - ProtoFixed64

extension LeanParser {
    static func decodeProtoFixed64(
        _ bytes: ArraySlice<UInt8>, at position: Int
    ) throws -> (value: UInt64, consumed: Int) {
        let start = min(max(position, bytes.startIndex), bytes.endIndex)
        let window = Array(bytes[start...].prefix(8))
        // Rebase the offset into the copied window. A position before the slice
        // is encoded outside the window since the scan input is unsigned.
        let offset = position < start ? UInt64.max : UInt64(position - start)
        guard let result = runScan(ProtoFixed64Input(bytes: window, offset: offset)),
              let consumed = Int(exactly: result.consumed), consumed <= window.count else {
            throw KlibFormatError.corruptProto("Lean fixed64 decoder unavailable")
        }
        switch result.outcome {
        case 0: return (result.value, consumed)
        case 1: throw KlibFormatError.corruptProto("truncated fixed64")
        case 2: throw KlibFormatError.corruptProto("fixed64 offset out of range")
        default: throw KlibFormatError.corruptProto("Lean fixed64 decoder returned an invalid outcome")
        }
    }
}
