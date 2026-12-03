import Foundation

extension LeanParser {
    static func crc32(_ input: [UInt64]) -> UInt32? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(CRC32Input(
            bytes: input.dropFirst().map { UInt8(truncatingIfNeeded: $0) }
        )) else { return nil }
        return UInt32(truncatingIfNeeded: result.checksum)
    }
}

/// Public facade: `LeanParser` is internal to CompilerCore.
public enum LeanCRC32 {
    public static func checksum(of bytes: [UInt8]) -> UInt32? {
        var input: [UInt64] = [UInt64(bytes.count)]
        input.reserveCapacity(1 + bytes.count)
        for byte in bytes {
            input.append(UInt64(byte))
        }
        return LeanParser.crc32(input)
    }

    public static func checksum(of data: Data) -> UInt32? {
        var input: [UInt64] = [UInt64(data.count)]
        input.reserveCapacity(1 + data.count)
        for byte in data {
            input.append(UInt64(byte))
        }
        return LeanParser.crc32(input)
    }
}
