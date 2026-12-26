#if canImport(Testing)
import Testing
@testable import Runtime

private let ifBlankWhitespaceFallback: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, thrown in
    thrown?.pointee = 0
    return raw
}

private let flatDefaultValueThrowing: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, thrown in
    thrown?.pointee = raw
    return 0
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeIfBlankWhitespaceTests {
    @Test
    func flatStringAndCharSequenceUseKotlinWhitespace() {
        let fallback = runtimeMakeStringRaw("fallback")
        let callback = unsafeBitCast(ifBlankWhitespaceFallback, to: Int.self)
        let cases: [([UInt16], Bool)] = [
            ([], true), ([0x09, 0x20, 0xA0, 0x2029], true),
            ([0x1C], true), ([0x1D], true), ([0x1E], true), ([0x1F], true),
            ([0x85], false), ([0x200B], false), ([0x20, 0x85], false),
            ([0x20, 0x61], false), ([0xD800], false), ([0xDC00], false),
        ]
        for (units, blank) in cases {
            let source = runtimeKotlinStringFromUTF16CodeUnits(units)
            let expected = blank ? Array("fallback".utf16) : units
            let raw = runtimeMakeStringRaw(source)
            var thrown = -1
            let sequenceResult = kk_charsequence_ifBlank(raw, callback, fallback, &thrown)
            #expect(thrown == 0)
            #expect(sequenceResult == (blank ? fallback : raw))

            var length = 0, byteCount = 0, hash = 0
            let data = runtimeRegisterFlatString(source, outLength: &length, outByteCount: &byteCount, outHash: &hash)
            var outLength = 0, outByteCount = 0, outHash = 0
            let flatResult = kk_string_ifBlank_flat(
                data.map { UnsafePointer($0) }, length, byteCount, hash, callback, fallback,
                &outLength, &outByteCount, &outHash, &thrown
            )
            #expect(thrown == 0)
            let text = runtimeStringFromFlatFields(
                data: flatResult.map { UnsafePointer($0) }, length: outLength, byteCount: outByteCount, hash: outHash
            )
            #expect(runtimeKotlinStringUTF16CodeUnits(text) == expected)
        }
    }

    @Test
    func flatDefaultValuePreservesCallbackAndOutputSlots() {
        typealias Entry = (
            UnsafePointer<UInt8>?, Int, Int, Int, Int, Int,
            UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int>?,
            UnsafeMutablePointer<Int>?
        ) -> UnsafeMutablePointer<UInt8>?
        let fallback = runtimeMakeStringRaw("fallback")
        let exception = runtimeAllocateThrowable(message: "defaultValue failed")
        let callback = unsafeBitCast(ifBlankWhitespaceFallback, to: Int.self)
        let throwing = unsafeBitCast(flatDefaultValueThrowing, to: Int.self)
        let cases: [(Entry, String, Bool)] = [
            (kk_string_ifBlank_flat, "", true),
            (kk_string_ifBlank_flat, " \u{00A0}", true),
            (kk_string_ifBlank_flat, "text", false),
            (kk_string_ifEmpty_flat, "", true),
            (kk_string_ifEmpty_flat, " \u{00A0}", false),
            (kk_string_ifEmpty_flat, "text", false),
        ]
        for (entry, source, usesDefault) in cases {
            var length = 0, byteCount = 0, hash = 0
            let data = runtimeRegisterFlatString(source, outLength: &length, outByteCount: &byteCount, outHash: &hash)
            let input = data.map { UnsafePointer($0) }
            let invocations: [(Int, Int, String?, Int)] = [
                (0, 0, usesDefault ? "" : source, 0),
                (callback, fallback, usesDefault ? "fallback" : source, 0),
                (callback, runtimeNullSentinelInt, usesDefault ? nil : source, 0),
                (throwing, exception, usesDefault ? "" : source, usesDefault ? exception : 0),
            ]
            for (fn, capture, expected, expectedThrown) in invocations {
                var outLength = -1, outByteCount = -2, outHash = -3
                var thrown = -4
                let result = entry(
                    input, length, byteCount, hash, fn, capture,
                    &outLength, &outByteCount, &outHash, &thrown
                )
                #expect(thrown == expectedThrown)
                if let expected {
                    let text = runtimeStringFromFlatFields(
                        data: result.map { UnsafePointer($0) }, length: outLength, byteCount: outByteCount, hash: outHash
                    )
                    #expect(text == expected)
                    #expect(outLength == expected.utf16.count)
                    #expect(outByteCount == expected.utf8.count)
                } else {
                    #expect(result == nil)
                    #expect(outLength == -1)
                    #expect(outByteCount == -2)
                    #expect(outHash == -3)
                }
            }
        }
    }
}
#endif
