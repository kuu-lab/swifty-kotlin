package enum LeanJVMClassfileScalar {
    package static func u2(_ value: UInt16) -> (UInt8, UInt8) {
        let bytes = requireLeanResult(checkedEncoding(width: 2, value: UInt64(value)))
        return (UInt8(bytes.b0), UInt8(bytes.b1))
    }

    package static func u4(_ value: UInt32) -> (UInt8, UInt8, UInt8, UInt8) {
        let bytes = requireLeanResult(checkedEncoding(width: 4, value: UInt64(value)))
        return (UInt8(bytes.b0), UInt8(bytes.b1), UInt8(bytes.b2), UInt8(bytes.b3))
    }

    static func checkedEncoding(width: UInt64, value: UInt64) -> JVMClassfileScalarResult? {
        guard let result = try? LeanParser.wordTransport?.call(JVMClassfileScalarInput(width: width, value: value)),
              result.count != 0, result.count == width else {
            return nil
        }
        return result
    }
}
