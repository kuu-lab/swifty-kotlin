@testable import CompilerBackend
@testable import CompilerCore
import Testing

struct WasmLEB128Tests {
    private func requireLeanEncoders() throws {
        try #require(LeanLEB128Encoder.unsigned(0) != nil, "Unsigned Wasm LEB128 requires Lean. Rebuild it with Scripts/build_lean.sh.")
        try #require(LeanLEB128Encoder.signed(0) != nil, "Signed Wasm LEB128 requires Lean. Rebuild it with Scripts/build_lean.sh.")
    }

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
    func wasmEncoderMatchesSignedAndUnsignedBoundaryBytes() throws {
        try requireLeanEncoders()

        let unsignedCases: [(UInt64, [UInt8])] = [
            (0, [0]),
            (127, [127]),
            (128, [128, 1]),
            (16_383, [255, 127]),
            (16_384, [128, 128, 1]),
            (UInt64.max, [255, 255, 255, 255, 255, 255, 255, 255, 255, 1]),
        ]
        for (value, expected) in unsignedCases {
            var code = WasmCode()
            code.u(value)
            #expect(code.bytes == expected, "Unsigned value: \(value)")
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
            var code = WasmCode()
            code.s(value)
            #expect(code.bytes == expected, "Signed value: \(value)")
        }
    }

    @Test
    func wasmEncoderMatchesLegacyBytesAcrossSeededValues() throws {
        try requireLeanEncoders()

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
            var unsigned = WasmCode()
            unsigned.u(unsignedValue)
            #expect(unsigned.bytes == legacyUnsigned(unsignedValue), "Unsigned value: \(unsignedValue)")

            let signedValue = Int64(bitPattern: next())
            var signed = WasmCode()
            signed.s(signedValue)
            #expect(signed.bytes == legacySigned(signedValue), "Signed value: \(signedValue)")
        }
    }

    @Test
    func wasmCodeUsesCommonEncoderForInstructionImmediates() throws {
        try requireLeanEncoders()

        var call = WasmCode()
        call.call(16_384)
        #expect(call.bytes == [WasmOpcode.call, 128, 128, 1])

        var constant = WasmCode()
        constant.i64Const(Int64.min)
        #expect(constant.bytes == [WasmOpcode.i64Const, 128, 128, 128, 128, 128, 128, 128, 128, 128, 127])
    }
}
