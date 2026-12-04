import Foundation

package enum LeanLinkerArgumentTokenizeResult {
    case success([String])
    case failure
}

package func tokenizeMacOSLinkerArgumentsWithLean(_ line: String) -> LeanLinkerArgumentTokenizeResult? {
    LeanParser.linkerArgumentTokenize(line)
}

extension LeanParser {
    /// Decodes the status byte and length-prefixed token blob returned by the
    /// generated Lean word binding. Tokenization state transitions are in Lean;
    /// this adapter only performs word/byte transport.
    static func linkerArgumentTokenize(_ line: String) -> LeanLinkerArgumentTokenizeResult? {
        let inputBytes = Array(line.utf8)
        let byteUpperBound = 8 + inputBytes.count * 3
        guard let result = runScan(
            LinkerArgumentTokenizeInput(bytes: inputBytes),
            capacityBoost: byteUpperBound / 8 + 64
        ), let byteCountWord = result.words.first,
              byteCountWord > 0,
              byteCountWord <= UInt64(Int.max)
        else { return nil }

        let byteCount = Int(byteCountWord)
        let packed = Array(result.words.dropFirst())
        guard packed.count >= (byteCount + 7) / 8 else { return nil }
        var blob: [UInt8] = []
        blob.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = packed[index / 8]
            let shift = UInt64((index % 8) * 8)
            blob.append(UInt8((word >> shift) & 0xff))
        }
        guard blob.first == 1 else { return .failure }

        func u32(at offset: Int) -> Int? {
            guard offset + 4 <= blob.count else { return nil }
            return Int(blob[offset]) + Int(blob[offset + 1]) * 256
                + Int(blob[offset + 2]) * 65536 + Int(blob[offset + 3]) * 16777216
        }

        guard let tokenCount = u32(at: 1) else { return nil }
        var offset = 5
        var tokens: [String] = []
        tokens.reserveCapacity(tokenCount)
        for _ in 0 ..< tokenCount {
            guard let length = u32(at: offset), offset + 4 + length <= blob.count else { return nil }
            offset += 4
            tokens.append(String(decoding: blob[offset ..< offset + length], as: UTF8.self))
            offset += length
        }
        guard offset == blob.count else { return nil }
        return .success(tokens)
    }
}
