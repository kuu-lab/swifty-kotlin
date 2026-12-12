@testable import CompilerCore
import Testing

struct KlibBinaryEncodingLeanParityTests {
    private static func bits(_ value: Int32) -> UInt32 { UInt32(bitPattern: value) }

    @Test
    func latticeMatchesKnownInterleavingVectors() {
        let vectors: [(Int64, UInt32, UInt32)] = [
            (0, 0, 0),
            (1, 1, 0),
            (2, 0, 1),
            (-1, UInt32.max, UInt32.max),
            (Int64(bitPattern: 0x838C_8FB0_B3BC_BF40), 0x1234_5678, 0x9ABC_DEF0),
            (Int64(bitPattern: 0x6AAA_AAAA_AAAA_AAAA), 0x8000_0000, 0x7FFF_FFFF),
            (Int64(bitPattern: 0x5555_5555_5555_555E), 0xFFFF_FFFE, 3),
        ]
        for (code, first, second) in vectors {
            let decoded = KlibBinaryEncoding.decodeLattice(code)
            #expect(Self.bits(decoded.first) == first)
            #expect(Self.bits(decoded.second) == second)
        }
    }

    @Test
    func coordinatesMatchKnownZigZagVectors() {
        let global = KlibBinaryEncoding.decodeCoordinates(Int64(bitPattern: 0x838C_8FB0_B3BC_BF40), usesZigZag: false)
        #expect(Self.bits(global.start) == 0x1234_5678)
        #expect(Self.bits(global.end) == 0xACF1_3568)

        let local = KlibBinaryEncoding.decodeCoordinates(Int64(bitPattern: 0x838C_8FB0_B3BC_BF40), usesZigZag: true)
        #expect(Self.bits(local.start) == 0x091A_2B3C)
        #expect(Self.bits(local.end) == 0xA3D7_0A2C)
    }

    @Test
    func typeProjectionMatchesKnownVectors() {
        #expect(KlibBinaryEncoding.decodeTypeProjection(0) == .star)
    }

    @Test
    func typeProjectionRoundtripsValidEncodings() {
        for typeIndex in [Int32(0), 1, 5, 0x3FFF_FFFF, Int32(bitPattern: 0x8000_0000), -1] {
            let indexBits = UInt64(UInt32(bitPattern: typeIndex))
            for ordinal in 0 ..< 3 {
                let code = Int64(bitPattern: (indexBits << 2) | UInt64(ordinal + 1))
                let expectedVariance = KlibVariance(rawValue: ordinal)!
                #expect(
                    KlibBinaryEncoding.decodeTypeProjection(code)
                        == .type(index: typeIndex, variance: expectedVariance)
                )
            }
        }
    }
}
