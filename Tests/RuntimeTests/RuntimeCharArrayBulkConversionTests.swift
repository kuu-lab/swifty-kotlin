#if canImport(Testing)
import Testing
@testable import Runtime

// Bulk CharArray <-> String primitives backing the pure-Kotlin StringBuilder.
@Suite(.serialized)
struct RuntimeCharArrayBulkTests {
    private func makeCharArray(_ units: [UInt16]) -> Int {
        let raw = kk_array_new(units.count)
        for (index, unit) in units.enumerated() {
            _ = kk_array_set(raw, index, Int(unit), nil)
        }
        return raw
    }

    private func units(of arrayRaw: Int) -> [Int] {
        (0 ..< runtimeArrayBox(from: arrayRaw)!.count).map { kk_unbox_char(kk_array_get(arrayRaw, $0, nil)) }
    }

    @Test
    func rangeToStringPreservesSurrogatesAndDecodesBoxedChars() {
        let chars = makeCharArray([0x61, 0xD83D, 0xDE00, 0xD800, 0x62])
        _ = kk_array_set(chars, 4, kk_box_char(0x00E9), nil)

        #expect(runtimeStringUTF16CodeUnits(__kk_chararray_range_to_string(chars, 0, 5)) == [0x61, 0xD83D, 0xDE00, 0xD800, 0xE9])
        #expect(runtimeStringUTF16CodeUnits(__kk_chararray_range_to_string(chars, 1, 4)) == [0xD83D, 0xDE00, 0xD800])
        #expect(runtimeTestStringValue(__kk_chararray_range_to_string(chars, 2, 2)) == "")
    }

    @Test
    func stringCopyIntoCharArrayWritesOnlyTheRequestedWindow() {
        let destination = makeCharArray(Array(repeating: 0x2E, count: 6))
        let source = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits([0x77, 0xD800, 0x79, 0x7A]))

        _ = __kk_string_copy_into_chararray(source, 1, 3, destination, 2)

        #expect(units(of: destination) == [0x2E, 0x2E, 0xD800, 0x79, 0x2E, 0x2E])
    }

    @Test
    func copyRangeIsOverlapSafeInBothDirections() {
        let right = makeCharArray([0x30, 0x31, 0x32, 0x33, 0x00, 0x00])
        _ = __kk_chararray_copy_range(right, 1, right, 2, 3)
        #expect(units(of: right) == [0x30, 0x31, 0x31, 0x32, 0x33, 0x00])

        let left = makeCharArray([0x30, 0x31, 0x32, 0x33, 0x34])
        _ = __kk_chararray_copy_range(left, 2, left, 0, 3)
        #expect(units(of: left) == [0x32, 0x33, 0x34, 0x33, 0x34])

        let destination = makeCharArray([0, 0, 0])
        _ = __kk_chararray_copy_range(left, 0, destination, 1, 2)
        #expect(units(of: destination) == [0, 0x32, 0x33])
    }
}
#endif

#if canImport(Testing)
@testable import Runtime
import Testing

// KUU-634: CharArray.concatToString() must treat elements as UTF-16 code
// units — surrogate pairs recombine into supplementary scalars and isolated
// surrogates survive via the marker representation. The old scalar loop
// silently dropped every surrogate unit.
@Suite(.serialized)
struct RuntimeCharArrayConcatToStringTests {
    @Test
    func testSurrogatePairCombinesIntoSupplementaryScalar() {
        let value = concat([0xD800, 0xDC00])

        #expect(value.unicodeScalars.count == 1)
        #expect(value.unicodeScalars.first?.value == 0x10000)
        #expect(runtimeKotlinStringUTF16CodeUnits(value) == [0xD800, 0xDC00])
    }

    @Test
    func testIsolatedSurrogateSurvivesRoundTrip() {
        let value = concat([0x0041, 0xDC00, 0x0042])

        #expect(runtimeKotlinStringUTF16CodeUnits(value) == [0x0041, 0xDC00, 0x0042])
    }

    @Test
    func testBmpContentConcatenatesVerbatim() {
        #expect(concat([0x0048, 0x0065, 0x006C, 0x006C, 0x006F]) == "Hello")
        #expect(concat([]).isEmpty)
    }

    private func concat(_ units: [Int]) -> String {
        let array = kk_array_new(units.count)
        var thrown = 0
        for (index, unit) in units.enumerated() {
            _ = kk_array_set(array, index, kk_box_char(unit), &thrown)
            #expect(thrown == 0)
        }
        let raw = __kk_chararray_concatToString(array)
        return extractString(from: UnsafeMutableRawPointer(bitPattern: raw)) ?? "<invalid>"
    }
}
#endif
