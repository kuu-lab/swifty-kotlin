#if canImport(Testing)
import Testing
@testable import Runtime

// STDLIB-573/574: Tests for String.encodeToByteArray() and ByteArray.decodeToString()

@Suite
struct RuntimeEncodeDecodeTests {
    @Test(arguments: [
        (3, [0xff, 0xfe, 0x41, 0], "A"),
        (3, [0xfe, 0xff, 0, 0x41], "A"),
        (4, [0, 0x41, 0xd8, 0x3d, 0xde, 0], "A😀"),
        (5, [0x41, 0, 0x3d, 0xd8, 0, 0xde], "A😀"),
        (5, [0, 0xd8, 0x41, 0], "\u{FFFD}"),
        (4, [0xd8, 0, 0xff], "\u{FFFD}"),
        (5, [0x41], "\u{FFFD}"),
        (6, [0xff, 0xfe, 0, 0, 0x41, 0, 0, 0], "A"),
        (7, [0, 0, 0xfe, 0xff, 0, 0, 0, 0x41], "A"),
        (8, [0, 0xf6, 1, 0], "😀"),
        (7, [0, 0x11, 0, 0], "\u{FFFD}"),
        (8, [0x41, 0], "\u{FFFD}"),
    ])
    func testDecodeToStringUnicodeCharsets(sample: (Int, [Int], String)) {
        let result = __kk_bytearray_decodeToString_charset(makeListRaw(sample.1), sample.0)
        #expect(extractSwiftString(result) == sample.2)
    }

    @Test(arguments: [
        (6, [0, 0, 0xd8, 0], [0xd800]),
        (7, [0, 0, 0xd8, 0], [0xd800]),
        (8, [0, 0xd8, 0, 0], [0xd800]),
        (7, [0, 0, 0xdc, 0], [0xdc00]),
        (7, [0, 0, 0xd8, 0, 0, 0, 0xdc, 0], [0xd800, 0xdc00]),
        (8, [0, 0xd8, 0, 0, 0, 0xdc, 0, 0], [0xd800, 0xdc00]),
        (7, [0, 0, 0xd8, 0, 0, 0, 0, 65], [0xd800, 65]),
    ])
    func utf32CharsetPreservesJDKSurrogateCodeUnits(sample: (Int, [Int], [Int])) {
        let listResult = __kk_bytearray_decodeToString_charset(makeListRaw(sample.1), sample.0)
        let arrayResult = __kk_bytearray_decodeToString_charset(makeArrayRaw(sample.1), sample.0)
        #expect(runtimeStringUTF16CodeUnits(listResult).map(Int.init) == sample.2)
        #expect(runtimeStringUTF16CodeUnits(arrayResult).map(Int.init) == sample.2)
    }

    // MARK: - Helpers



    private func extractSwiftString(_ raw: Int) -> String? {
        guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
        return extractString(from: ptr)
    }

    private func extractListElements(_ raw: Int) -> [Int]? {
        // Decode-side APIs still accept legacy ListBox inputs, while String byte-array
        // producers now return RuntimeArrayBox handles.
        if let list = runtimeListBox(from: raw) { return list.elements }
        if let array = runtimeArrayBox(from: raw) { return array.elements }
        return nil
    }

    private func makeListRaw(_ elements: [Int]) -> Int {
        let box = RuntimeListBox(elements: elements)
        return registerRuntimeObject(box)
    }

    private func makeArrayRaw(_ elements: [Int]) -> Int {
        let box = RuntimeArrayBox(length: elements.count)
        box.elements = elements
        return registerRuntimeObject(box)
    }

    private func expectMalformedInputException(
        _ thrown: Int,
        expectedMessage: String = runtimeMalformedInputExceptionDefaultMessage
    ) throws {
        let box = try #require(runtimeThrowableBox(from: thrown))
        #expect(box.exceptionFQName == "java.nio.charset.MalformedInputException")
        #expect(box.message == expectedMessage)
        #expect(runtimeThrowableBoxHasExactType(box, RuntimeMalformedInputExceptionBox.self))
        #expect(box.exceptionHierarchyFQNames.contains("kotlin.text.CharacterCodingException"))
        #expect(box.exceptionHierarchyFQNames.contains("kotlin.Exception"))
    }

    @Test
    func testCharsetCanonicalNames() {
        let charsets: [(Int, String)] = [
            (__kk_charset_utf_8(), "UTF-8"),
            (__kk_charset_iso_8859_1(), "ISO-8859-1"),
            (__kk_charset_us_ascii(), "US-ASCII"),
            (__kk_charset_utf_16(), "UTF-16"),
            (__kk_charset_utf_16be(), "UTF-16BE"),
            (__kk_charset_utf_16le(), "UTF-16LE"),
            (__kk_charset_utf_32(), "UTF-32"),
            (__kk_charset_utf_32be(), "UTF-32BE"),
            (__kk_charset_utf_32le(), "UTF-32LE"),
        ]
        for (tag, name) in charsets {
            #expect(extractSwiftString(__kk_charset_name(tag)) == name)
        }
    }

    // MARK: - encodeToByteArray: basic ASCII round-trip

    @Test func encodedArraysRetainByteArrayIdentity() {
        for text in ["Aé", ""] {
            withRuntimeTestRegisteredFlatString(text) { data, length, byteCount, hash in
                let arrays = [
                    __kk_string_toByteArray_flat(data, length, byteCount, hash),
                    __kk_string_encodeToByteArray_flat(data, length, byteCount, hash),
                    __kk_string_toByteArray_charset_flat(data, length, byteCount, hash, __kk_charset_utf_16be()),
                    __kk_string_toByteArray_charset_flat(data, length, byteCount, hash, 999),
                    __kk_string_encodeToByteArray_range_flat(data, length, byteCount, hash, 0, length),
                    __kk_string_encodeToByteArray_charset_flat(data, length, byteCount, hash, __kk_charset_utf_16le()),
                    __kk_string_encodeToByteArray_charset_flat(data, length, byteCount, hash, 999),
                ]
                for raw in arrays {
                    #expect(runtimeArrayHasType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.ByteArray")))
                    #expect(!runtimeArrayHasType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.IntArray")))
                    _ = runtimeReleaseObject(raw)
                }
            }
        }
    }

    @Test(arguments: [0, 1, 2, 3, 4, 5, 6, 7, 8, -1, 999])
    func rawAndFlatCharsetEncodingPreserveBytesAndRepresentations(tag: Int) {
        let source = runtimeKotlinStringFromUTF16CodeUnits([0xD800, 0, 65, 0xD83D, 0xDE00, 0xDC00])
        let sourceRaw = runtimeMakeStringRaw(source)
        withRuntimeTestRegisteredFlatString(source) { data, length, byteCount, hash in
            let list = __kk_string_toByteArray_charset(sourceRaw, tag)
            let array = __kk_string_toByteArray_charset_flat(data, length, byteCount, hash, tag)
            #expect(runtimeListBox(from: list) != nil)
            #expect(runtimeArrayBox(from: list) == nil)
            #expect(runtimeListBox(from: array) == nil)
            #expect(runtimeArrayHasType(rawValue: array, typeID: runtimeStableNominalTypeID(fqName: "kotlin.ByteArray")))
            #expect(extractListElements(list) == extractListElements(array))
            if tag == 0 {
                #expect(extractListElements(array) == [63, 0, 65, -16, -97, -104, -128, 63])
            } else if tag == -1 || tag == 999 {
                // Unknown tags keep Unicode replacement, not JDK '?' replacement.
                #expect(extractListElements(array) == [-17, -65, -67, 0, 65, -16, -97, -104, -128, -17, -65, -67])
            }
        }
    }

    @Test(arguments: [
        ([Int](), ""),
        ([0xEF, -69, -65, 65], "\u{FEFF}A"),
        ([0xED, -96, -128], "\u{FFFD}"),
        ([-61, 0x28], "\u{FFFD}("),
        ([0x100, 0x1C3, 0x1A9], "\0é"),
        ([-16, -97, -104, -128], "😀"),
    ])
    func wholeJavaUTF8DecodeMatchesCheckedRangeAndCharset(sample: ([Int], String)) {
        for raw in [makeListRaw(sample.0), makeArrayRaw(sample.0)] {
            var thrown = 123
            #expect(extractSwiftString(__kk_bytearray_decodeToString(raw)) == sample.1)
            #expect(extractSwiftString(__kk_bytearray_decodeToString_range(raw, 0, sample.0.count, &thrown)) == sample.1)
            #expect(thrown == 0)
            #expect(extractSwiftString(__kk_bytearray_decodeToString_charset(raw, __kk_charset_utf_8())) == sample.1)
        }
    }

    @Test
    func testEncodeToByteArrayASCII() {
        withRuntimeTestRegisteredFlatString("Hello") { data, length, byteCount, hash in
            let result = __kk_string_encodeToByteArray_flat(data, length, byteCount, hash)
            let elements = extractListElements(result)
            // "Hello" -> [72, 101, 108, 108, 111]
            #expect(elements == [72, 101, 108, 108, 111])
        }
    }

    // MARK: - encodeToByteArray: non-ASCII (multi-byte UTF-8)

    @Test
    func testEncodeToByteArrayNonASCII() {
        withRuntimeTestRegisteredFlatString("\u{00E9}") { data, length, byteCount, hash in
            let result = __kk_string_encodeToByteArray_flat(data, length, byteCount, hash)
            let elements = extractListElements(result)
            #expect(elements == [-61, -87])
        }
    }

    // MARK: - encodeToByteArray matches toByteArray

    @Test
    func testEncodeToByteArrayMatchesToByteArray() {
        withRuntimeTestRegisteredFlatString("test123") { data, length, byteCount, hash in
            let encode = __kk_string_encodeToByteArray_flat(data, length, byteCount, hash)
            let toByte = __kk_string_toByteArray_flat(data, length, byteCount, hash)
            #expect(runtimeListBox(from: toByte) == nil)
            #expect(runtimeArrayBox(from: toByte) != nil)
            let encodeElems = extractListElements(encode)
            let toByteElems = extractListElements(toByte)
            #expect(encodeElems == toByteElems,
                    "encodeToByteArray and toByteArray should produce identical results")
        }
    }

    @Test
    func defaultUTF8EncodingUsesJDKReplacementForIsolatedSurrogates() {
        let source = runtimeKotlinStringFromUTF16CodeUnits([0xD800, 65, 0xD83D, 0xDE00, 0xDC00])
        let expected = [63, 65, -16, -97, -104, -128, 63]
        withRuntimeTestRegisteredFlatString(source) { data, length, byteCount, hash in
            // Default whole and source-backed range APIs must agree with
            // explicit UTF-8 charset handling, not insert three-byte U+FFFD.
            #expect(extractListElements(__kk_string_toByteArray_flat(data, length, byteCount, hash)) == expected)
            #expect(extractListElements(__kk_string_encodeToByteArray_flat(data, length, byteCount, hash)) == expected)
            #expect(extractListElements(__kk_string_encodeToByteArray_charset_flat(
                data, length, byteCount, hash, __kk_charset_utf_8()
            )) == expected)
            let cases: [(Int, Int, [Int])] = [
                (0, length, expected), (2, 3, [63]), (3, 4, [63]),
                (2, 4, [-16, -97, -104, -128]), (1, 2, [65]), (3, 3, []),
            ]
            for (start, end, bytes) in cases {
                let result = __kk_string_encodeToByteArray_range_flat(data, length, byteCount, hash, start, end)
                #expect(runtimeArrayBox(from: result) != nil)
                #expect(extractListElements(result) == bytes)
            }
        }
    }

    @Test
    func testFlatStringEncodeToByteArrayRuntimeAPIsUseFlattenedStringFields() {
        withRuntimeTestRegisteredFlatString("H\u{00E9}") { data, length, byteCount, hash in
            let expected = [72, -61, -87]
            #expect(
                extractListElements(__kk_string_toByteArray_flat(data, length, byteCount, hash)) == expected
            )
            #expect(
                extractListElements(__kk_string_encodeToByteArray_flat(data, length, byteCount, hash)) == expected
            )
        }

        withRuntimeTestRegisteredFlatString("Hello") { data, length, byteCount, hash in
            #expect(
                extractListElements(__kk_string_encodeToByteArray_range_flat(data, length, byteCount, hash, 1, 4)) == [101, 108, 108]
            )
        }

        withRuntimeTestRegisteredFlatString("A\u{00E9}") { data, length, byteCount, hash in
            let charsetBytes = __kk_string_toByteArray_charset_flat(data, length, byteCount, hash, __kk_charset_us_ascii())
            #expect(runtimeListBox(from: charsetBytes) == nil)
            #expect(runtimeArrayBox(from: charsetBytes) != nil)
            #expect(extractListElements(charsetBytes) == [65, 63])
        }

        withRuntimeTestRegisteredFlatString("AB") { data, length, byteCount, hash in
            #expect(
                extractListElements(
                    __kk_string_encodeToByteArray_charset_flat(data, length, byteCount, hash, __kk_charset_utf_16be())
                ) == [0, 65, 0, 66]
            )
        }
    }

    // MARK: - decodeToString: basic ASCII round-trip

    @Test
    func testDecodeToStringASCII() {
        let byteArray = makeListRaw([72, 101, 108, 108, 111]) // "Hello"
        let result = __kk_bytearray_decodeToString(byteArray)
        #expect(extractSwiftString(result) == "Hello")
    }

    // MARK: - decodeToString: non-ASCII (multi-byte UTF-8)

    @Test
    func testDecodeToStringNonASCII() {
        // U+00E9 (e-acute) -> UTF-8: [0xC3, 0xA9]
        let byteArray = makeListRaw([0xC3, 0xA9])
        let result = __kk_bytearray_decodeToString(byteArray)
        #expect(extractSwiftString(result) == "\u{00E9}")
    }

    // MARK: - Full round-trip: encode then decode

    @Test
    func testRoundTripUTF8() {
        let original = "Hello, World! \u{1F600}" // includes emoji (4-byte UTF-8)
        withRuntimeTestRegisteredFlatString(original) { data, length, byteCount, hash in
            let encoded = __kk_string_encodeToByteArray_flat(data, length, byteCount, hash)
            let decoded = __kk_bytearray_decodeToString(encoded)
            #expect(extractSwiftString(decoded) == original)
        }
    }

    // MARK: - decodeToString: negative byte values (truncating semantics)

    @Test
    func testDecodeToStringNegativeBytes() {
        // In Kotlin, ByteArray stores signed bytes. -1 should become 0xFF (255).
        // [0xC3, 0xA9] encodes U+00E9 — test using negative representations.
        // -61 truncated to UInt8 = 195 = 0xC3; -87 truncated to UInt8 = 169 = 0xA9
        let byteArray = makeListRaw([-61, -87])
        let result = __kk_bytearray_decodeToString(byteArray)
        #expect(extractSwiftString(result) == "\u{00E9}")
    }

    // MARK: - decodeToString: malformed UTF-8 uses replacement character

    @Test
    func testDecodeToStringMalformedUTF8() {
        // 0xFF is not valid in UTF-8 — should produce replacement character U+FFFD
        let byteArray = makeListRaw([0xFF])
        let result = __kk_bytearray_decodeToString(byteArray)
        let decoded = extractSwiftString(result)
        #expect(decoded != nil)
        #expect(decoded?.contains("\u{FFFD}") == true,
                "Malformed UTF-8 should produce replacement character, got: \(decoded ?? "nil")")
    }

    // MARK: - decodeToString: empty array

    @Test
    func testDecodeToStringEmptyArray() {
        let byteArray = makeListRaw([])
        let result = __kk_bytearray_decodeToString(byteArray)
        #expect(extractSwiftString(result) == "")
    }

    // MARK: - encodeToByteArray: empty string

    @Test
    func testEncodeToByteArrayEmptyString() {
        withRuntimeTestRegisteredFlatString("") { data, length, byteCount, hash in
            let result = __kk_string_encodeToByteArray_flat(data, length, byteCount, hash)
            #expect(extractListElements(result) == [])
        }
    }

    // MARK: - decodeToString(charset): UTF-8 (charset ID 0)

    @Test
    func testDecodeToStringCharsetUTF8() {
        let byteArray = makeListRaw([72, 101, 108, 108, 111]) // "Hello"
        let result = __kk_bytearray_decodeToString_charset(byteArray, 0)
        #expect(extractSwiftString(result) == "Hello")
    }

    // MARK: - decodeToString(charset): US-ASCII (charset ID 2)

    @Test
    func testDecodeToStringCharsetASCII() {
        let byteArray = makeListRaw([65, 66, 67]) // "ABC"
        let result = __kk_bytearray_decodeToString_charset(byteArray, 2)
        #expect(extractSwiftString(result) == "ABC")
    }

    @Test
    func testDecodeToStringCharsetASCIINonASCIIByte() {
        // Bytes > 127 should produce replacement character in US-ASCII
        let byteArray = makeListRaw([0xC3, 0xA9]) // UTF-8 for e-acute, but invalid ASCII
        let result = __kk_bytearray_decodeToString_charset(byteArray, 2)
        let decoded = extractSwiftString(result)
        #expect(decoded != nil)
        #expect(decoded == "\u{FFFD}\u{FFFD}",
                "Non-ASCII bytes should produce replacement characters in US-ASCII mode")
    }

    // MARK: - decodeToString(charset): ISO-8859-1 (charset ID 1)

    @Test
    func testDecodeToStringCharsetLatin1() {
        // In ISO-8859-1, byte 0xE9 = U+00E9 (e-acute), direct 1:1 mapping
        let byteArray = makeListRaw([0x48, 0x65, 0x6C, 0x6C, 0x6F, 0xE9]) // "Hello" + e-acute
        let result = __kk_bytearray_decodeToString_charset(byteArray, 1)
        #expect(extractSwiftString(result) == "Hello\u{00E9}")
    }

    @Test
    func testDecodeToStringCharsetLatin1HighBytes() {
        // ISO-8859-1: every byte 0x00..0xFF maps to same Unicode code point
        let byteArray = makeListRaw([0xFF, 0xFE, 0xA0])
        let result = __kk_bytearray_decodeToString_charset(byteArray, 1)
        #expect(extractSwiftString(result) == "\u{FF}\u{FE}\u{A0}")
    }

    // MARK: - decodeToString(charset): empty array with charset

    @Test
    func testDecodeToStringCharsetEmpty() {
        let byteArray = makeListRaw([])
        let result = __kk_bytearray_decodeToString_charset(byteArray, 0)
        #expect(extractSwiftString(result) == "")
    }

    @Test
    func testDecodeToStringCharsetAcceptsArrayBox() {
        let byteArray = makeArrayRaw([72, 101, 108, 108, 111])
        let result = __kk_bytearray_decodeToString_charset(byteArray, 0)
        #expect(extractSwiftString(result) == "Hello")
    }

    // MARK: - decodeToString(startIndex, endIndex, throwOnInvalidSequence)

    @Test
    func testDecodeToStringRange() {
        var thrown = 0
        let byteArray = makeListRaw([65, 66, 67, 68, 69]) // "ABCDE"
        let result = __kk_bytearray_decodeToString_range(byteArray, 1, 4, &thrown)
        #expect(thrown == 0)
        #expect(extractSwiftString(result) == "BCD")
    }

    @Test
    func testDecodeToStringRangeAcceptsArrayBox() {
        var thrown = 0
        let byteArray = makeArrayRaw([65, 66, 67, 68, 69]) // "ABCDE"
        let result = __kk_bytearray_decodeToString_range(byteArray, 0, 5, &thrown)
        #expect(thrown == 0)
        #expect(extractSwiftString(result) == "ABCDE")
    }

    @Test
    func testDecodeToStringRangeInvalidBoundsThrows() {
        var thrown = 0
        let byteArray = makeListRaw([65, 66, 67])
        _ = __kk_bytearray_decodeToString_range(byteArray, 2, 4, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func testStrictUtf8DecodePreservesBomCodeUnits() throws {
        let valid: [([Int], Int, Int, [UInt16])] = [
            ([], 0, 0, []),
            ([0xef, 0xbb, 0xbf], 0, 3, [0xfeff]),
            ([65, 0, 66], 0, 3, [65, 0, 66]),
            ([0xef, 0xbb, 0xbf, 65], 0, 4, [0xfeff, 65]),
            ([65, 0xef, 0xbb, 0xbf, 66], 0, 5, [65, 0xfeff, 66]),
            ([65, 0xef, 0xbb, 0xbf, 66], 1, 5, [0xfeff, 66]),
            ([0xef, 0xbb, 0xbf, 0xef, 0xbb, 0xbf], 0, 6, [0xfeff, 0xfeff]),
            ([0xee, 0xa0, 0x80, 0xee, 0x80, 0x80, 0xf0, 0x9f, 0x98, 0x80],
             0, 10, [0xe800, 0xe000, 0xd83d, 0xde00]),
        ]
        for (bytes, start, end, expected) in valid {
            for raw in [makeListRaw(bytes), makeArrayRaw(bytes)] {
                for strict in [0, 1] {
                    var thrown = 0
                    let range = __kk_bytearray_decodeToString_range_throw(raw, start, end, strict, &thrown)
                    #expect(thrown == 0)
                    #expect(runtimeStringUTF16CodeUnits(range) == expected, "bytes=\(bytes), strict=\(strict)")
                    let cString = __kk_byteArray_toKString(raw, start, end, strict, &thrown)
                    #expect(thrown == 0)
                    #expect(runtimeStringUTF16CodeUnits(cString) == expected, "bytes=\(bytes), strict=\(strict)")
                }
            }
        }

        // JVM strict decoding reports the complete malformed subsequence length;
        // Native CInterop retains its independent default diagnostic.
        let malformed: [([Int], Int)] = [([0xef, 0xbb], 2), ([0xed, 0xa0, 0x80], 3), ([0xc3, 0x28], 1), ([0xf0, 0x9f, 0x92], 3)]
        for (bytes, malformedLength) in malformed {
            let raw = makeArrayRaw(bytes)
            var thrown = 0
            _ = __kk_bytearray_decodeToString_range_throw(raw, 0, bytes.count, 1, &thrown)
            try expectMalformedInputException(thrown, expectedMessage: "Input length = \(malformedLength)")
            _ = __kk_byteArray_toKString(raw, 0, bytes.count, 1, &thrown)
            try expectMalformedInputException(thrown)
        }
        var thrown = 0
        _ = __kk_bytearray_decodeToString_range_throw(makeArrayRaw([65]), 0, 2, 1, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func testDecodeToStringRangeStrictMalformedUTF8Throws() throws {
        var thrown = 0
        let byteArray = makeListRaw([0xC3, 0x28])
        _ = __kk_bytearray_decodeToString_range_throw(byteArray, 0, 2, 1, &thrown)
        try expectMalformedInputException(thrown)
    }

    @Test
    func testToKStringStrictMalformedUTF8ThrowsMalformedInputException() throws {
        var thrown = 0
        let byteArray = makeArrayRaw([0x61, Int(Int8(bitPattern: 0xE9)), 0x62])
        _ = __kk_byteArray_toKString(byteArray, 0, 3, 1, &thrown)
        try expectMalformedInputException(thrown)
    }

    @Test
    func defaultDecoderMatchesJDKMalformedSurrogatePrefixesAndKeepsCInteropPolicy() throws {
        let array = makeArrayRaw([0xED, Int(Int8(bitPattern: 0xA0)), Int(Int8(bitPattern: 0x80))])
        var thrown = 0
        let result = __kk_bytearray_decodeToString_range_throw(array, 0, 3, 0, &thrown)
        #expect(thrown == 0)
        #expect(extractSwiftString(result) == "\u{FFFD}")
        #expect(extractSwiftString(__kk_bytearray_decodeToString(array)) == "\u{FFFD}")
        for length in [1, 2, 3] {
            thrown = 0
            let strict = __kk_bytearray_decodeToString_range_throw(array, 0, length, 1, &thrown)
            let error = try #require(runtimeThrowableBox(from: thrown))
            #expect(runtimeThrowableBoxHasExactType(error, RuntimeMalformedInputExceptionBox.self))
            #expect(error.message == "Input length = \(length)")
            #expect(extractSwiftString(strict) == "")
        }
        // Kotlin/Native CInterop keeps Swift maximal-subpart replacement,
        // including its existing strict malformed-input diagnostic.
        thrown = 0
        let cinterop = __kk_byteArray_toKString(array, 0, 3, 0, &thrown)
        #expect(thrown == 0)
        #expect(extractSwiftString(cinterop) == "\u{FFFD}\u{FFFD}\u{FFFD}")
        _ = __kk_byteArray_toKString(array, 0, 3, 1, &thrown)
        try expectMalformedInputException(thrown)
    }

    @Test
    func testDecodeToStringRangeNonStrictMalformedUTF8UsesReplacement() {
        var thrown = 0
        let byteArray = makeListRaw([0xC3, 0x28])
        let result = __kk_bytearray_decodeToString_range(byteArray, 0, 2, &thrown)
        #expect(thrown == 0)
        #expect(extractSwiftString(result) == "\u{FFFD}(")
    }
}
#endif
