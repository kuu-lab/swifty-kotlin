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
