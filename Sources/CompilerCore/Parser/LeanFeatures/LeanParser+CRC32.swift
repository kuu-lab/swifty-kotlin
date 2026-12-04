import Foundation

extension LeanParser {
    private typealias CRC32Plan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let crc32Entry = featureSymbol("kswiftk_lean_parser_crc32", as: CRC32Plan.self)

    private static let crc32ContinueEntry = featureSymbol("kswiftk_lean_parser_crc32_continue", as: CRC32Plan.self)

    /// Continues a running pre-complement CRC-32 state over one chunk.
    /// Input: `[state, count, byte0, ...]`; returns the updated state.
    static func crc32Continue(state: UInt32, bytes: [UInt8]) -> UInt32? {
        guard let call = crc32ContinueEntry else { return nil }
        var input: [UInt64] = [UInt64(state), UInt64(bytes.count)]
        input.reserveCapacity(2 + bytes.count)
        for byte in bytes { input.append(UInt64(byte)) }
        var output = Array(repeating: UInt64.max, count: 1)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1 else { return nil }
        return UInt32(truncatingIfNeeded: output[0])
    }

    /// Runs the Lean CRC-32 over the given byte words.
    /// Input: `[count, byte0, ...]`; returns the 32-bit checksum.
    static func crc32(_ input: [UInt64]) -> UInt32? {
        guard let call = crc32Entry, input.count >= 1 else { return nil }
        var output = Array(repeating: UInt64.max, count: 1)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1 else { return nil }
        return UInt32(truncatingIfNeeded: output[0])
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
