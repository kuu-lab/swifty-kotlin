@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

struct WasmLEB128Tests {
    private func requireLeanEncoders() throws {
        try #require(LeanLEB128Encoder.unsigned(0) != nil, "Unsigned Wasm LEB128 requires Lean. Rebuild it with Scripts/build_lean.sh.")
        try #require(LeanLEB128Encoder.signed(0) != nil, "Signed Wasm LEB128 requires Lean. Rebuild it with Scripts/build_lean.sh.")
    }

    @Test
    func cachedSingleByteImmediatesMatchLeanAndLeaveLargerInputsUnchanged() throws {
        try requireLeanEncoders()
        for value in UInt64(0) ... 127 {
            #expect(LeanLEB128Encoder.unsigned(value) == LeanParser.unsignedLEB128(value))
        }
        for value in Int64(-64) ... 63 {
            #expect(LeanLEB128Encoder.signed(value) == LeanParser.signedLEB128(value))
        }
        for value in [UInt64(128), 16_384, .max] {
            #expect(LeanLEB128Encoder.unsigned(value) == LeanParser.unsignedLEB128(value))
        }
        for value in [Int64(-65), 64, -8_193, 8_192, .min, .max] {
            #expect(LeanLEB128Encoder.signed(value) == LeanParser.signedLEB128(value))
        }
        var copy = try #require(LeanLEB128Encoder.unsigned(1))
        copy[0] = 0xff
        #expect(LeanLEB128Encoder.unsigned(1) == [1])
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
