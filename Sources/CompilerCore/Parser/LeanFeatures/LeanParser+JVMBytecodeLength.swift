import Foundation

extension LeanParser {
    static func jvmBytecodeLength(bytes: [UInt8], pc: Int) -> (valid: Bool, length: Int)? {
        guard pc >= 0 else { return (false, 0) }
        guard let result = runScan(
            JVMBytecodeLengthInput(bytes: bytes, pc: UInt64(pc)),
            capacityBoost: 8
        ), let status = result.words.first else { return nil }
        if status == 0 { return (false, 0) }
        guard status == 1, result.words.count == 2, result.words[1] <= UInt64(Int.max) else { return nil }
        return (true, Int(result.words[1]))
    }
}
