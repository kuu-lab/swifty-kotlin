import Foundation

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
