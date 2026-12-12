#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension CompactMetadataIndexTests {
    private func checkScalar<T: FixedWidthInteger>(
        _ value: T,
        bytes: [UInt8],
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) {
        let prefix: [UInt8] = [0x5A, 0xA5, 0x5A]
        var encoded = Data(prefix)
        CompactMetadataIndex.append(value, to: &encoded)
        #expect(encoded == Data(prefix + bytes), sourceLocation: sourceLocation)

        var legacy = value.littleEndian
        let legacyBytes = withUnsafeBytes(of: &legacy) { Data($0) }
        #expect(Data(bytes) == legacyBytes, sourceLocation: sourceLocation)
        encoded.withUnsafeBytes { raw in
            let decoded = CompactIndexScalarCodec.integer(T.self, from: raw, at: 3)
            let legacyDecoded = T(littleEndian: raw.loadUnaligned(fromByteOffset: 3, as: T.self))
            #expect(decoded == value, sourceLocation: sourceLocation)
            #expect(decoded == legacyDecoded, sourceLocation: sourceLocation)
        }
    }

    private func checkScalarBoundaries<Unsigned: FixedWidthInteger & UnsignedInteger, Signed: FixedWidthInteger & SignedInteger>(
        _ unsigned: Unsigned.Type, _ signed: Signed.Type, width: Int
    ) {
        let zeros = [UInt8](repeating: 0, count: width)
        let ones = [UInt8](repeating: 0xFF, count: width)
        checkScalar(Unsigned.min, bytes: zeros)
        checkScalar(Unsigned.max, bytes: ones)
        checkScalar(Signed.min, bytes: Array(zeros.dropLast()) + [0x80])
        checkScalar(Signed.max, bytes: Array(ones.dropLast()) + [0x7F])
        checkScalar(Signed(-1), bytes: ones)
        checkScalar(Signed(-2), bytes: [0xFE] + ones.dropFirst())
    }

    @Test func scalarCodecKnownBytes() {
        checkScalarBoundaries(UInt8.self, Int8.self, width: 1)
        checkScalarBoundaries(UInt16.self, Int16.self, width: 2)
        checkScalarBoundaries(UInt32.self, Int32.self, width: 4)
        checkScalarBoundaries(UInt64.self, Int64.self, width: 8)
        checkScalarBoundaries(UInt.self, Int.self, width: MemoryLayout<UInt>.size)
        checkScalar(UInt16(0x0123), bytes: [0x23, 0x01])
        checkScalar(UInt32(0x01234567), bytes: [0x67, 0x45, 0x23, 0x01])
        checkScalar(
            Int64(bitPattern: 0x89ABCDEF01234567),
            bytes: [0x67, 0x45, 0x23, 0x01, 0xEF, 0xCD, 0xAB, 0x89]
        )
    }

    @available(macOS 15.0, *)
    @Test func scalarCodecWideIntegerKnownBytes() {
        checkScalarBoundaries(UInt128.self, Int128.self, width: 16)
        checkScalar(
            UInt128(0x0123456789ABCDEFFEDCBA9876543210),
            bytes: [0x10, 0x32, 0x54, 0x76, 0x98, 0xBA, 0xDC, 0xFE, 0xEF, 0xCD, 0xAB, 0x89, 0x67, 0x45, 0x23, 0x01]
        )
    }
}
#endif
