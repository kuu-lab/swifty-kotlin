@testable import CompilerBackend
@testable import CompilerCore
import Testing

struct WasmLEB128Tests {
    private func legacyUnsigned(_ value: UInt64) -> [UInt8] {
        var bytes: [UInt8] = []
        var v = value
        repeat {
            var byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { byte |= 0x80 }
            bytes.append(byte)
        } while v != 0
        return bytes
    }

    private func legacySigned(_ value: Int64) -> [UInt8] {
        var bytes: [UInt8] = []
        var v = value
        while true {
            let byte = UInt8(UInt64(bitPattern: v) & 0x7F)
            v >>= 7
            if (v == 0 && byte & 0x40 == 0) || (v == -1 && byte & 0x40 != 0) {
                bytes.append(byte)
                return bytes
            }
            bytes.append(byte | 0x80)
        }
    }

    @Test
    func leanEncoderMatchesSignedAndUnsignedBoundaryBytes() throws {
        let unsignedCases: [(UInt64, [UInt8])] = [
            (0, [0]),
            (127, [127]),
            (128, [128, 1]),
            (16_383, [255, 127]),
            (16_384, [128, 128, 1]),
            (UInt64.max, [255, 255, 255, 255, 255, 255, 255, 255, 255, 1]),
        ]
        for (value, expected) in unsignedCases {
            #expect(try #require(LeanLEB128Encoder.unsigned(value)) == expected)
        }

        let signedCases: [(Int64, [UInt8])] = [
            (0, [0]),
            (-1, [127]),
            (63, [63]),
            (64, [192, 0]),
            (-64, [64]),
            (-65, [191, 127]),
            (127, [255, 0]),
            (128, [128, 1]),
            (-128, [128, 127]),
            (-129, [255, 126]),
            (Int64.max, [255, 255, 255, 255, 255, 255, 255, 255, 255, 0]),
            (Int64.min, [128, 128, 128, 128, 128, 128, 128, 128, 128, 127]),
        ]
        for (value, expected) in signedCases {
            #expect(try #require(LeanLEB128Encoder.signed(value)) == expected)
        }
    }

    @Test
    func leanEncoderMatchesLegacyBytesAcrossSeededValues() throws {
        var state = UInt64(0x9E3779B97F4A7C15)
        func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        for index in 0..<512 {
            let unsignedValue = index % 2 == 0 ? next() : next() & 0x3FFF
            #expect(try #require(LeanLEB128Encoder.unsigned(unsignedValue)) == legacyUnsigned(unsignedValue))
            let signedValue = Int64(bitPattern: next())
            #expect(try #require(LeanLEB128Encoder.signed(signedValue)) == legacySigned(signedValue))
        }
    }

    @Test
    func wasmCodeUsesCommonEncoderForInstructionImmediates() throws {
        var unsigned = WasmCode()
        unsigned.u(16_384)
        #expect(unsigned.bytes == [128, 128, 1])

        var signed = WasmCode()
        signed.s(-129)
        #expect(signed.bytes == [255, 126])

        var constant = WasmCode()
        constant.i64Const(Int64.min)
        #expect(constant.bytes == [WasmOpcode.i64Const, 128, 128, 128, 128, 128, 128, 128, 128, 128, 127])
    }
}
