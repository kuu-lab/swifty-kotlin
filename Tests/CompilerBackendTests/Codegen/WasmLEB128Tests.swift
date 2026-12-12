@testable import CompilerBackend
@testable import CompilerCore
import Testing

struct WasmLEB128Tests {
    private func requireLeanEncoders() throws {
        try #require(LeanLEB128Encoder.unsigned(0) != nil, "Unsigned Wasm LEB128 requires Lean. Rebuild it with Scripts/build_lean.sh.")
        try #require(LeanLEB128Encoder.signed(0) != nil, "Signed Wasm LEB128 requires Lean. Rebuild it with Scripts/build_lean.sh.")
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
