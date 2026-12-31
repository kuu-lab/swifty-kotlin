#if canImport(Testing)
@testable import Runtime
import Testing

@Suite
struct RuntimeStringNormalizationTests {
    private func withFlatString<T>(
        _ value: String,
        _ body: (UnsafePointer<UInt8>?, Int, Int, Int) throws -> T
    ) rethrows -> T {
        let bytes = Array(value.utf8)
        return try bytes.withUnsafeBufferPointer { buffer in
            let pointer = buffer.baseAddress
            let count = bytes.count
            return try body(pointer, value.count, count, value.hashValue)
        }
    }

    private func flatStringValue(data: UnsafeMutablePointer<UInt8>?, byteCount: Int) -> String {
        guard let data else { return "" }
        let buffer = UnsafeBufferPointer(start: UnsafePointer(data), count: byteCount)
        return String(decoding: buffer, as: UTF8.self)
    }

    private func normalizedFlatValue(_ value: String, form: Int) -> String {
        withFlatString(value) { data, length, byteCount, hash in
            var outLength = 0
            var outByteCount = 0
            var outHash = 0
            let resultData = __kk_string_normalize_flat(
                data,
                length,
                byteCount,
                hash,
                form,
                &outLength,
                &outByteCount,
                &outHash
            )
            return flatStringValue(data: resultData, byteCount: outByteCount)
        }
    }

    // KSP-717: form tags are the NormalizationForm.tag values assigned in
    // Stdlib/kotlin/text/StringNormalize.kt (NFC=0, NFD=1, NFKC=2, NFKD=3);
    // the __kk_normalization_form_nf* Swift wrappers that used to name them
    // are gone now that NormalizationForms is a plain Kotlin object.
    private static let nfcTag = 0
    private static let nfdTag = 1
    private static let nfkcTag = 2

    @Test
    func testNormalizeNFCComposesDecomposedAccent() {
        let decomposed = "e\u{0301}"
        #expect(normalizedFlatValue(decomposed, form: Self.nfcTag) == "\u{00E9}")
    }

    @Test
    func testNormalizeNFDDecomposesPrecomposedAccent() {
        let precomposed = "\u{00E9}"
        #expect(normalizedFlatValue(precomposed, form: Self.nfdTag) == "e\u{0301}")
    }

    @Test
    func testNormalizeNFKCRewritesCompatibilityGlyph() {
        let source = "\u{FB01}"
        #expect(normalizedFlatValue(source, form: Self.nfkcTag) == "fi")
    }

    @Test
    func testFlatIsNormalizedDetectsCanonicalForm() {
        withFlatString("e\u{0301}") { data, length, byteCount, hash in
            #expect(
                __kk_string_isNormalized_flat(data, length, byteCount, hash, Self.nfcTag) == 0
            )
        }
        withFlatString("\u{00E9}") { data, length, byteCount, hash in
            #expect(
                __kk_string_isNormalized_flat(data, length, byteCount, hash, Self.nfcTag) == 1
            )
        }
    }
}
#endif

// STDLIB-TEXT-FN-016: String.equals(other: String?)
#if canImport(Testing)
@Suite
struct RuntimeStringEqualsTests {

    private func boolValue(_ raw: Int) -> Bool {
        // kk_string_equals returns raw 0/1 (not a boxed Bool); kk_unbox_bool
        // correctly handles both raw integers and RuntimeBoolBox pointers.
        kk_unbox_bool(raw) != 0
    }

    private func withFlatStrings<T>(
        _ lhs: String,
        _ rhs: String,
        _ body: (
            UnsafePointer<UInt8>?, Int, Int, Int,
            UnsafePointer<UInt8>?, Int, Int, Int
        ) -> T
    ) -> T {
        let lhsBytes = Array(lhs.utf8)
        let rhsBytes = Array(rhs.utf8)
        return lhsBytes.withUnsafeBufferPointer { lhsBuffer in
            rhsBytes.withUnsafeBufferPointer { rhsBuffer in
                body(
                    lhsBuffer.baseAddress,
                    lhs.unicodeScalars.count,
                    lhsBytes.count,
                    0,
                    rhsBuffer.baseAddress,
                    rhs.unicodeScalars.count,
                    rhsBytes.count,
                    0
                )
            }
        }
    }

    @Test
    func testEqualsSameContent() {
        #expect(boolValue(kk_string_equals(runtimeString("hello"), runtimeString("hello"))))
    }

    @Test
    func testFlatRoundTripPreservesStringHandleIdentity() {
        let original = runtimeString("atomic-reference")
        var length = 0
        var byteCount = 0
        var hash = 0
        let flatData = kk_string_to_flat(original, &length, &byteCount, &hash)
        let roundTrip = kk_string_from_flat(flatData, length, byteCount, hash)

        #expect(roundTrip == original)
        #expect(roundTrip != runtimeString("atomic-reference"))
    }

    @Test
    func testEqualsDifferentContent() {
        #expect(!boolValue(kk_string_equals(runtimeString("hello"), runtimeString("world"))))
    }

    @Test
    func testEqualsEmptyStrings() {
        #expect(boolValue(kk_string_equals(runtimeString(""), runtimeString(""))))
    }

    @Test
    func testEqualsOtherNull() {
        #expect(!boolValue(kk_string_equals(runtimeString("hello"), runtimeNullSentinelInt)))
    }

    @Test
    func testEqualsCaseSensitive() {
        #expect(!boolValue(kk_string_equals(runtimeString("abc"), runtimeString("ABC"))))
    }

    @Test
    func testEqualsUnicode() {
        #expect(boolValue(kk_string_equals(runtimeString("こんにちは"), runtimeString("こんにちは"))))
        #expect(!boolValue(kk_string_equals(runtimeString("こんにちは"), runtimeString("さようなら"))))
    }

    @Test
    func testEqualsUsesUTF16CodeUnitsInsteadOfCanonicalEquivalence() {
        let composed = runtimeString("é")
        let decomposed = runtimeString("e\u{301}")
        #expect(!boolValue(kk_string_equals(composed, decomposed)))

        withFlatStrings("Å", "Å") { lhsData, lhsLength, lhsByteCount, lhsHash,
                                     rhsData, rhsLength, rhsByteCount, rhsHash in
            #expect(__kk_string_equals_flat(
                lhsData,
                lhsLength,
                lhsByteCount,
                lhsHash,
                rhsData,
                rhsLength,
                rhsByteCount,
                rhsHash
            ) == 0)
        }
    }
}
#endif

#if canImport(Testing)
/// STDLIB-TEXT-FN-026: Tests for the __kk_string_intern runtime ABI.
@Suite
struct RuntimeStringInternTests {

    private func makeRaw(_ value: String) -> Int {
        value.withCString { cstr in
            cstr.withMemoryRebound(to: UInt8.self, capacity: max(1, value.utf8.count)) { ptr in
                Int(bitPattern: kk_string_from_utf8(ptr, Int32(value.utf8.count)))
            }
        }
    }

    private func stringFromRaw(_ raw: Int) -> String {
        guard let ptr = UnsafeMutableRawPointer(bitPattern: raw),
              let box = tryCast(ptr, to: RuntimeStringBox.self) else { return "" }
        return box.value
    }

    @Test
    func testInternReturnsEquivalentString() {
        let raw = makeRaw("hello")
        let interned = __kk_string_intern(raw)
        #expect(stringFromRaw(interned) == "hello")
    }

    @Test
    func testInternOfEmptyString() {
        let raw = makeRaw("")
        let interned = __kk_string_intern(raw)
        #expect(stringFromRaw(interned) == "")
    }

    @Test
    func testLiteralPoolUsesExactByteKeys() {
        let pool = RuntimeStringLiteralPool()
        let inputs: [[UInt8]] = [
            [],
            Array("ascii".utf8),
            Array("é".utf8),
            Array("e\u{301}".utf8),
            Array("Å".utf8),
            Array("Å".utf8),
            Array("😀".utf8),
            [0x00],
            [0x80],
            [0x81],
        ]
        var handles: Set<Int> = []
        for bytes in inputs {
            let first = pool.intern(bytes: bytes)
            let duplicate = pool.intern(bytes: bytes.map { $0 })
            #expect(first == duplicate)
            let inserted = handles.insert(first).inserted
            #expect(inserted)
            #expect(Array(stringFromRaw(first).utf8) == Array(String(decoding: bytes, as: UTF8.self).utf8))
        }
    }

    @Test
    func testInternIsIdempotent() {
        let raw = makeRaw("idempotent")
        let interned1 = __kk_string_intern(raw)
        let interned2 = __kk_string_intern(interned1)
        #expect(interned1 == interned2)
    }
}
#endif
