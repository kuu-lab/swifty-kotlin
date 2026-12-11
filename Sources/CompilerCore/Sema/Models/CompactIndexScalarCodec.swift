import Foundation

enum CompactIndexScalarCodec {
    static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        let bitPattern = T.Magnitude(truncatingIfNeeded: value)
        let byteCount = MemoryLayout<T>.size
        for start in stride(from: 0, to: byteCount, by: 8) {
            let bits = UInt64(truncatingIfNeeded: bitPattern >> (start * 8))
            guard let encoded = try? LeanParser.wordTransport?.call(CompactIndexScalarEncodeInput(bits: bits)) else {
                preconditionFailure("Lean compact index scalar encoder is unavailable")
            }
            let bytes = SIMD8(encoded.b0, encoded.b1, encoded.b2, encoded.b3, encoded.b4, encoded.b5, encoded.b6, encoded.b7)
            withUnsafeBytes(of: bytes) { data.append(contentsOf: $0.prefix(byteCount - start)) }
        }
    }

    static func integer<T: FixedWidthInteger>(
        _ type: T.Type,
        from raw: UnsafeRawBufferPointer,
        at offset: Int
    ) -> T {
        let byteCount = MemoryLayout<T>.size
        var value: T = 0
        for start in stride(from: 0, to: byteCount, by: 8) {
            func byte(_ index: Int) -> UInt8 {
                start + index < byteCount ? raw[offset + start + index] : 0
            }
            let input = CompactIndexScalarDecodeInput(
                b0: byte(0), b1: byte(1), b2: byte(2), b3: byte(3),
                b4: byte(4), b5: byte(5), b6: byte(6), b7: byte(7)
            )
            guard let decoded = try? LeanParser.wordTransport?.call(input) else {
                preconditionFailure("Lean compact index scalar decoder is unavailable")
            }
            value |= T(truncatingIfNeeded: decoded.bits) << (start * 8)
        }
        return value
    }
}
