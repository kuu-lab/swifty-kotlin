#if canImport(Testing)
import Foundation
import Testing
@testable import Runtime

// Reader.readText has one internal representation even when a buffered reader
// delegates to a source-backed Reader producing UTF-16 code units.
@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeReaderTextEncodingTests {
    private final class EncodedReader: RuntimeReaderCharSource {
        let text: String

        init(_ units: [UInt16]) {
            text = runtimeKotlinStringFromUTF16CodeUnits(units)
        }

        func read() -> Int { -1 }
        func readLine() -> String? { nil }
        func readText() throws -> String { text }
        func ready() -> Bool { true }
        func close() {}
    }

    @Test
    func readerReadTextPreservesInternalAndExternalStringRepresentations() {
        let internalUnits: [UInt16] = [0xD800, 0x41, 0xDC00, 0xE800, 0xE000]
        let internalReader = registerRuntimeObject(RuntimeBufferedReaderBox(reader: EncodedReader(internalUnits)))
        var thrown = 0
        let internalText = __kk_reader_readText(internalReader, &thrown)
        #expect(thrown == 0)
        #expect(runtimeStringUTF16CodeUnits(internalText) == internalUnits)

        let external = "\u{E800}\u{E000}😀"
        let externalReader = registerRuntimeObject(RuntimeBufferedReaderBox(data: Data(external.utf8)))
        let externalText = __kk_reader_readText(externalReader, &thrown)
        #expect(thrown == 0)
        #expect(runtimeStringUTF16CodeUnits(externalText) == Array(external.utf16))
        let end = __kk_reader_readText(externalReader, &thrown)
        #expect(thrown == 0)
        #expect(runtimeStringUTF16CodeUnits(end).isEmpty)
    }
}

// `kotlin.text.StringBuilder` is a pure-Kotlin stdlib class; its behavior is
// covered by executed Kotlin tests (BundledStdlibExecutionTests+StringBuilder*).
// The remaining `__kk_string_builder_*` symbols are the compiler-internal
// concatenation buffer used by synthesized data-class / Lombok toString().
@Suite(.serialized)
struct RuntimeStringBuilderTests {
    @Test
    func testFlatConstructorAndFlatAppendUseFlattenedStringFields() {
        let builder = withFlatString("ab") { data, length, byteCount, hash in
            __kk_string_builder_new_from_string_flat(data, length, byteCount, hash)
        }

        let returned = withFlatString("cd") { data, length, byteCount, hash in
            __kk_string_builder_append_obj_flat(builder, data, length, byteCount, hash)
        }

        #expect(returned == builder)
        #expect(runtimeTestStringValue(__kk_string_builder_toString(builder)) == "abcd")
    }

    @Test
    func testAppendObjRendersValuesAndNull() {
        let buffer = makeBuffer("")

        let returned = __kk_string_builder_append_obj(buffer, makeRuntimeString("A"))
        _ = __kk_string_builder_append_obj(buffer, runtimeNullSentinelInt)
        _ = __kk_string_builder_append_obj_flat(buffer, nil, 0, 0, 0)
        _ = __kk_string_builder_append_obj(buffer, makeRuntimeString("B"))

        #expect(returned == buffer)
        #expect(runtimeTestStringValue(__kk_string_builder_toString(buffer)) == "AnullnullB")
    }

    @Test
    func testBufferPreservesSupplementaryAndLoneSurrogateUnits() {
        let buffer = makeBuffer("a😀")
        let lone = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits([0xD800]))
        _ = __kk_string_builder_append_obj(buffer, lone)

        #expect(runtimeStringUTF16CodeUnits(__kk_string_builder_toString(buffer)) == [0x61, 0xD83D, 0xDE00, 0xD800])
    }

    // KSP-817: runtime-backed String values must expose the same CharSequence
    // method and property slots as source-defined implementations.
    @Test
    func testCharSequenceItableRegistrationForRuntimeStrings() {
        let string = makeRuntimeString("hello")
        let interfaceTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.CharSequence"))
        let getRaw = kk_itable_lookup_dynamic(string, interfaceTypeID, 0)
        let subSequenceRaw = kk_itable_lookup_dynamic(string, interfaceTypeID, 1)
        let lengthRaw = kk_itable_lookup_dynamic(string, interfaceTypeID, 2)
        #expect(getRaw != 0)
        #expect(subSequenceRaw != 0)
        #expect(lengthRaw != 0)

        let get = unsafeBitCast(getRaw, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        let length = unsafeBitCast(lengthRaw, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        let subSequence = unsafeBitCast(
            subSequenceRaw,
            to: (@convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self
        )

        var thrown = 0
        #expect(get(string, 1, &thrown) == 101)
        #expect(length(string, &thrown) == 5)
        #expect(runtimeTestStringValue(subSequence(string, 1, 5, &thrown)) == "ello")
        #expect(thrown == 0)

        let empty = makeRuntimeString("")
        #expect(length(empty, &thrown) == 0)
        #expect(runtimeTestStringValue(subSequence(empty, 0, 0, &thrown)) == "")
        #expect(thrown == 0)

        var invalidRangeThrown = 0
        _ = subSequence(string, 2, 1, &invalidRangeThrown)
        #expect(invalidRangeThrown != 0)

        let emoji = makeRuntimeString("🥦")
        #expect(get(emoji, 0, &thrown) == 55358)
        #expect(get(emoji, 1, &thrown) == 56678)
        #expect(thrown == 0)
    }

    // KSP-817: temporary String boxes created through the low-level UTF-8
    // constructor must also participate in CharSequence.length dispatch.
    @Test
    func testUTF8StringConstructorRegistersCharSequenceItable() {
        let bytes = Array("window".utf8)
        let raw = bytes.withUnsafeBufferPointer { buffer in
            Int(bitPattern: kk_string_from_utf8(buffer.baseAddress!, Int32(buffer.count)))
        }
        let interfaceTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.CharSequence"))
        let getterRaw = kk_itable_lookup_dynamic(raw, interfaceTypeID, 2)

        #expect(getterRaw != 0)

        let getter = unsafeBitCast(
            getterRaw,
            to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self
        )
        var thrown = 0
        #expect(getter(raw, &thrown) == 6)
        #expect(thrown == 0)
    }

    private func makeRuntimeString(_ value: String) -> Int {
        registerRuntimeObject(RuntimeStringBox(value))
    }

    private func makeBuffer(_ value: String) -> Int {
        withFlatString(value) { data, length, byteCount, hash in
            __kk_string_builder_new_from_string_flat(data, length, byteCount, hash)
        }
    }

    private func withFlatString<T>(
        _ value: String,
        _ body: (UnsafePointer<UInt8>?, Int, Int, Int) -> T
    ) -> T {
        Array(value.utf8).withUnsafeBufferPointer { buffer in
            body(buffer.baseAddress, value.unicodeScalars.count, value.utf8.count, 0)
        }
    }
}
#endif

import RuntimeABI
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeStringWriterEncodingTests {
    @Test
    func stringWriterPreservesLogicalUtf16UnitsAcrossWrites() {
        let writer = __kk_string_writer_new_default()
        let pieces: [[UInt16]] = [
            [0xD800],
            [0x41, 0xDC00, 0xE800, 0xE000],
            [0xD83D],
            [0xDE00, 0xDFFF],
        ]
        var expected: [UInt16] = []
        var thrown = 0
        for units in pieces {
            let text = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits(units))
            _ = __kk_buffered_writer_write(writer, text, &thrown)
            #expect(thrown == 0)
            expected.append(contentsOf: units)
            let result = __kk_string_writer_to_string(writer)
            #expect(runtimeStringUTF16CodeUnits(result) == expected)
            #expect(kk_char_sequence_length(result) == expected.count)
        }
    }
}

@Suite(.serialized)
struct RuntimeStringSurrogateEncodingTests {
    @Test
    func consoleEncodingReplacesOnlyIsolatedSurrogates() {
        let units: [UInt16] = [0xD800, 0xD83C, 0xDF1F, 0xDC00, 0xD800, 0x0041, 0xDFFF, 0xFFFD, 0xE800, 0xE000]
        let value = runtimeKotlinStringFromUTF16CodeUnits(units)
        #expect(KotlinStringSurrogateEncoding.printableString(value) == "?🌟??A?\u{FFFD}\u{E800}\u{E000}")
        #expect(runtimeKotlinStringUTF16CodeUnits(value) == units)
    }

    @Test
    func readerLineResultsPreserveLogicalUTF16Units() {
        final class EncodedLineReader: RuntimeReaderCharSource {
            var lines: [String]
            init(_ lines: [[UInt16]]) {
                self.lines = lines.map(runtimeKotlinStringFromUTF16CodeUnits)
            }
            func read() -> Int { -1 }
            func readLine() -> String? { lines.isEmpty ? nil : lines.removeFirst() }
            func readText() throws -> String { "" }
            func ready() -> Bool { !lines.isEmpty }
            func close() { lines = [] }
        }
        let logical: [[UInt16]] = [[0xD800, 0x41, 0xDC00], [], [0xE800, 0xE000], [0xD83D, 0xDE00]]
        func reader() -> Int {
            registerRuntimeObject(RuntimeBufferedReaderBox(reader: EncodedLineReader(logical)))
        }
        let direct = reader()
        for units in logical {
            #expect(runtimeStringUTF16CodeUnits(__kk_buffered_reader_readLine(direct)) == units)
        }
        #expect(__kk_buffered_reader_readLine(direct) == runtimeNullSentinelInt)

        let list = __kk_buffered_reader_readLines(reader())
        #expect(runtimeListBox(from: list)?.elements.map(runtimeStringUTF16CodeUnits) == logical)
        let iterator = __kk_buffered_reader_iterator(reader())
        var thrown = 0
        for units in logical {
            #expect(runtimeBufferedLineIteratorHasNext(iterator) == 1)
            let raw = runtimeBufferedLineIteratorNext(iterator, outThrown: &thrown)
            #expect(thrown == 0)
            #expect(raw.map(runtimeStringUTF16CodeUnits) == units)
        }
        #expect(runtimeBufferedLineIteratorHasNext(iterator) == 0)
        _ = runtimeBufferedLineIteratorNext(iterator, outThrown: &thrown)
        #expect(thrown != 0)
    }

    @Test
    func allUTF16UnitsRoundTripWithoutPrivateUseCollisions() {
        let units = (0 ... 0xFFFF).map(UInt16.init)
        #expect(KotlinStringSurrogateEncoding.utf16CodeUnits(
            KotlinStringSurrogateEncoding.fromUTF16CodeUnits(units)
        ) == units)
        for unit in UInt16(0xD800) ... UInt16(0xE800) {
            let encoded = KotlinStringSurrogateEncoding.fromUTF16CodeUnits([unit])
            #expect(KotlinStringSurrogateEncoding.utf16CodeUnits(encoded) == [unit])
        }
    }

    @Test
    func escapePrefixAndMarkersRemainDistinctInEveryOrder() {
        let values: [UInt16] = [0xD800, 0xDFFF, 0xE000, 0xE7FF, 0xE800]
        for first in values {
            for second in values {
                let units = [first, second]
                let encoded = runtimeKotlinStringFromUTF16CodeUnits(units)
                #expect(runtimeKotlinStringUTF16CodeUnits(encoded) == units)
                #expect(runtimeKotlinStringUTF16Length(encoded) == 2)
                #expect(runtimeKotlinStringUTF16CodeUnit(encoded, at: 0) == first)
                #expect(runtimeKotlinStringUTF16CodeUnit(encoded, at: 1) == second)
            }
        }
    }

    @Test
    func utf8BoundaryPreservesLiteralPrivateUseCharacters() {
        let original = "\u{E800}\u{E000}\u{E7FF}\u{E800}"
        let bytes = Array(original.utf8)
        let raw = bytes.withUnsafeBufferPointer {
            Int(bitPattern: kk_string_from_utf8($0.baseAddress!, Int32($0.count)))
        }
        let value = runtimeStringFromRaw(raw)!
        #expect(runtimeStringUTF16CodeUnits(raw) == Array(original.utf16))
        #expect(KotlinStringSurrogateEncoding.unicodeString(value) == original)
    }

    @Test
    func flatAndStringBuilderRoundTripsPreserveLogicalUnits() {
        let units: [UInt16] = [0xE000, 0xE7FF, 0xE800, 0xD800, 0x0041, 0xDFFF]
        let raw = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits(units))
        var length = 0, byteCount = 0, hash = 0
        let data = kk_string_to_flat(raw, &length, &byteCount, &hash)
        #expect(length == units.count)
        let restored = kk_string_from_flat(data, length, byteCount, hash)
        #expect(runtimeStringUTF16CodeUnits(restored) == units)
        for (index, unit) in units.enumerated() {
            #expect(runtimeFlatStringCodeUnit(data: data, length: length, byteCount: byteCount, hash: hash, index: index).unit == unit)
        }
        // Synthesized data-class toString buffer round trip.
        var emptyLength = 0, emptyByteCount = 0, emptyHash = 0
        let emptyData = kk_string_to_flat(runtimeMakeStringRaw(""), &emptyLength, &emptyByteCount, &emptyHash)
        let builder = __kk_string_builder_new_from_string_flat(emptyData, emptyLength, emptyByteCount, emptyHash)
        _ = __kk_string_builder_append_obj(builder, restored)
        #expect(runtimeStringUTF16CodeUnits(__kk_string_builder_toString(builder)) == units)
    }

    @Test
    func comparisonAndReplacementDoNotSeeSurrogateMarkers() {
        let surrogate = runtimeKotlinStringFromUTF16CodeUnits([0xD800])
        #expect(runtimeCompareStrings(surrogate, "\u{E000}") == -2048)
        let source = runtimeKotlinStringFromUTF16CodeUnits([0xD800, 0xE000, 0xE800])
        let replaced = runtimeReplacingStringCodeUnits(source, old: "\u{E000}", new: "x")
        #expect(runtimeKotlinStringUTF16CodeUnits(replaced) == [0xD800, 0x0078, 0xE800])
        let escape = KotlinStringSurrogateEncoding.encode("\u{E800}")
        #expect(runtimeKotlinStringUTF16CodeUnits(runtimeReplacingStringCodeUnits(source, old: escape, new: "y")) == [0xD800, 0xE000, 0x0079])
        #expect(runtimeKotlinStringUTF16CodeUnits(runtimeReplacingStringCodeUnits(source, old: "", new: "-")) == [0x2D, 0xD800, 0x2D, 0xE000, 0x2D, 0xE800, 0x2D])
    }
}

// String.byteInputStream's flattened receiver uses the same JVM UTF-8
// replacement convention as String.toByteArray.
@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeStringByteInputStreamEncodingTests {
    @Test
    func defaultCharsetReplacesOnlyUnpairedSurrogates() {
        let cases: [([UInt16], [Int])] = [
            ([0xD800], [0x3F]),
            ([0xDC00], [0x3F]),
            ([0xD800, 0x41, 0xDC00], [0x3F, 0x41, 0x3F]),
            ([0xD83D, 0xDE00], [0xF0, 0x9F, 0x98, 0x80]),
            ([0xE800, 0xE000], [0xEE, 0xA0, 0x80, 0xEE, 0x80, 0x80]),
        ]
        for (units, expected) in cases {
            let raw = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits(units))
            var length = 0, byteCount = 0, hash = 0
            let data = kk_string_to_flat(raw, &length, &byteCount, &hash)
            let stream = __kk_string_byteInputStream_flat(data, length, byteCount, hash)
            var thrown = 0
            for byte in expected {
                #expect(__kk_input_stream_read(stream, &thrown) == byte)
                #expect(thrown == 0)
            }
            #expect(__kk_input_stream_read(stream, &thrown) == -1)
            #expect(thrown == 0)
        }
    }
}
