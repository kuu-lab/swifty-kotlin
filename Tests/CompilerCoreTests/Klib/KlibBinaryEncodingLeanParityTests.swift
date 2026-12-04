@testable import CompilerCore
import Testing

struct KlibBinaryEncodingLeanParityTests {
    private static func legacyDecodeHalf(_ code: Int64) -> UInt32 {
        var x = UInt64(bitPattern: code)
        x = x & 0x5555_5555_5555_5555
        x = (x ^ (x >> 1)) & 0x3333_3333_3333_3333
        x = (x ^ (x >> 2)) & 0x0F0F_0F0F_0F0F_0F0F
        x = (x ^ (x >> 4)) & 0x00FF_00FF_00FF_00FF
        x = (x ^ (x >> 8)) & 0x0000_FFFF_0000_FFFF
        x = (x ^ (x >> 16)) & 0x0000_0000_FFFF_FFFF
        return UInt32(truncatingIfNeeded: x)
    }

    private static func legacyLattice(_ code: Int64) -> (UInt32, UInt32) {
        (legacyDecodeHalf(code), legacyDecodeHalf(code >> 1))
    }

    private static func legacyCoordinates(_ code: Int64, usesZigZag: Bool) -> (UInt32, UInt32) {
        let decoded = legacyLattice(code)
        var start = decoded.0
        if usesZigZag {
            start = (start >> 1) ^ (0 &- (start & 1))
        }
        return (start, start &+ decoded.1)
    }


    private static func legacyTypeProjection(_ code: Int64) -> KlibTypeArgument {
        guard code != 0 else { return .star }
        let varianceId = Int(code & 0x3) - 1
        let variance = KlibVariance(rawValue: varianceId) ?? .invariant
        return .type(index: Int32(truncatingIfNeeded: code >> 2), variance: variance)
    }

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
    func leanDecodingMatchesLegacyBitInterleavingAcrossSeededValues() {
        var state = UInt64(0x9E37_79B9_7F4A_7C15)
        func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        for _ in 0 ..< 256 {
            let code = Int64(bitPattern: next())
            let lattice = KlibBinaryEncoding.decodeLattice(code)
            let expectedLattice = Self.legacyLattice(code)
            #expect(Self.bits(lattice.first) == expectedLattice.0)
            #expect(Self.bits(lattice.second) == expectedLattice.1)
            for usesZigZag in [false, true] {
                let coordinates = KlibBinaryEncoding.decodeCoordinates(code, usesZigZag: usesZigZag)
                let expected = Self.legacyCoordinates(code, usesZigZag: usesZigZag)
                #expect(Self.bits(coordinates.start) == expected.0)
                #expect(Self.bits(coordinates.end) == expected.1)
            }
        }
    }

    @Test
    func typeProjectionMatchesKnownVectors() {
        let vectors: [(Int64, KlibTypeArgument)] = [
            (0, .star),
            (1, .type(index: 0, variance: .in)),
            (2, .type(index: 0, variance: .out)),
            (3, .type(index: 0, variance: .invariant)),
            (4, .type(index: 1, variance: .invariant)),
            (8, .type(index: 2, variance: .invariant)),
            (21, .type(index: 5, variance: .in)),
            (22, .type(index: 5, variance: .out)),
            (23, .type(index: 5, variance: .invariant)),
            (-1, .type(index: -1, variance: .invariant)),
            (Int64.min, .type(index: 0, variance: .invariant)),
        ]
        for (code, expected) in vectors {
            #expect(KlibBinaryEncoding.decodeTypeProjection(code) == expected)
        }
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

    @Test
    func typeProjectionMatchesLegacyAcrossSeededValues() {
        var state = UInt64(0x9E37_79B9_7F4A_7C15)
        func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        for _ in 0 ..< 256 {
            let code = Int64(bitPattern: next())
            #expect(KlibBinaryEncoding.decodeTypeProjection(code) == Self.legacyTypeProjection(code))
        }
    }
}
