#if canImport(Testing)
import Testing
@testable import Runtime

@Suite
struct RuntimeCPointerUTFDecodeTests {
    @Test
    func utf16AndUTF32DecodersPreserveSupplementaryScalars() {
        let utf16: [UInt16] = [0x0041, 0xD83D, 0xDE42, 0]
        let utf32: [Int32] = [0x0041, 0x1F642, 0]
        utf16.withUnsafeBufferPointer { buffer in
            let raw = kk_cpointer_new(Int(bitPattern: buffer.baseAddress))
            #expect(runtimeTestStringValue(kk_cpointer_toKStringFromUtf16(raw)) == "A🙂")
        }
        utf32.withUnsafeBufferPointer { buffer in
            let raw = kk_cpointer_new(Int(bitPattern: buffer.baseAddress))
            #expect(runtimeTestStringValue(kk_cpointer_toKStringFromUtf32(raw)) == "A🙂")
        }
    }

    @Test
    func zeroAndBoxedZeroAddressReturnZero() {
        let noAddress = kk_cpointer_new(0)
        for raw in [0, noAddress] {
            #expect(kk_cpointer_toKStringFromUtf16(raw) == 0)
            #expect(kk_cpointer_toKStringFromUtf32(raw) == 0)
        }
    }
}
#endif
