import Foundation

public enum LeanCRC32 {
    private typealias Resume = @convention(c) (UnsafeRawPointer?, Int, UInt32) -> UInt64

    private static let resume = LeanParser.featureSymbol("kswiftk_lean_parser_crc32_resume", as: Resume.self)
    private static let chunkSize = 1 << 20

    public static func checksum(of bytes: [UInt8]) -> UInt32? {
        bytes.withUnsafeBytes(checksum)
    }

    public static func checksum(of data: Data) -> UInt32? {
        data.withUnsafeBytes(checksum)
    }

    private static func checksum(_ bytes: UnsafeRawBufferPointer) -> UInt32? {
        guard let resume else { return nil }
        var checksum: UInt32 = 0
        var offset = 0
        repeat {
            let count = min(bytes.count - offset, chunkSize)
            let result = resume(bytes.baseAddress?.advanced(by: offset), count, checksum)
            guard let next = UInt32(exactly: result) else { return nil }
            checksum = next
            offset += count
        } while offset < bytes.count
        return checksum
    }
}
