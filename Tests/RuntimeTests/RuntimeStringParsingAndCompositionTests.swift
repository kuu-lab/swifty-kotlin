#if canImport(Testing)
import Foundation
import Testing
@testable import Runtime

/// Regression tests for Kotlin/JVM edge cases in string parsing, splitting and
/// case conversion (Tests/SharedFixtures/Kotlin/string_numeric_parse_jvm_edges.kt and
/// string_unicode_case_split_edges.kt are the end-to-end counterparts).
@Suite
struct RuntimeStringJVMEdgeCaseTests {

    // MARK: integer parsing

    @Test func unsignedParsersRejectNegativeZero() {
        #expect(runtimeParseKotlinInteger("-0", radix: 10, as: UInt32.self) == nil)
        #expect(runtimeParseKotlinInteger("-00", radix: 10, as: UInt8.self) == nil)
        #expect(runtimeParseKotlinInteger("-0", radix: 16, as: UInt16.self) == nil)
        #expect(runtimeParseKotlinInteger("-0", radix: 10, as: UInt64.self) == nil)
        #expect(runtimeParseKotlinInteger("+7", radix: 10, as: UInt32.self) == 7)
        #expect(runtimeParseKotlinInteger("-0", radix: 10, as: Int32.self) == 0)
        #expect(runtimeParseKotlinInteger("+", radix: 10, as: Int32.self) == nil)
        #expect(runtimeParseKotlinInteger("", radix: 10, as: Int64.self) == nil)
    }

    @Test func integerParsersAcceptNonAsciiDecimalDigits() {
        #expect(runtimeParseKotlinInteger("\u{661}\u{662}\u{663}", radix: 10, as: Int32.self) == 123)
        #expect(runtimeParseKotlinInteger("\u{FF14}\u{FF12}", radix: 10, as: Int64.self) == 42)
        #expect(runtimeParseKotlinInteger("-\u{967}\u{966}", radix: 10, as: Int32.self) == -10)
        #expect(runtimeParseKotlinInteger("\u{FF21}\u{FF22}", radix: 16, as: Int32.self) == 0xAB)
        // Supplementary digits are not a Kotlin `Char`, so they are rejected.
        #expect(runtimeParseKotlinInteger("\u{1D7D9}", radix: 10, as: Int32.self) == nil)
        #expect(runtimeParseKotlinInteger("\u{E000}", radix: 10, as: Int32.self) == nil)
    }

    @Test func integerParsersDetectOverflowAtBounds() {
        #expect(runtimeParseKotlinInteger("-8000000000000000", radix: 16, as: Int64.self) == Int64.min)
        #expect(runtimeParseKotlinInteger("8000000000000000", radix: 16, as: Int64.self) == nil)
        #expect(runtimeParseKotlinInteger("7fffffffffffffff", radix: 16, as: Int64.self) == Int64.max)
        #expect(runtimeParseKotlinInteger("ffffffffffffffff", radix: 16, as: UInt64.self) == UInt64.max)
        #expect(runtimeParseKotlinInteger("10000000000000000", radix: 16, as: UInt64.self) == nil)
        #expect(runtimeParseKotlinInteger("-128", radix: 10, as: Int8.self) == -128)
        #expect(runtimeParseKotlinInteger("128", radix: 10, as: Int8.self) == nil)
    }

    @Test func toLongRadixBridges() {
        var thrown = 0
        #expect(__kk_string_toLong_radix(runtimeTestStringRawWithNonemptyBuffer("zz"), 36, &thrown) == 1295)
        #expect(thrown == 0)
        #expect(__kk_string_toLong_radix(runtimeTestStringRawWithNonemptyBuffer("-101"), 2, &thrown) == -5)
        #expect(kk_unbox_long(__kk_string_toLongOrNull_radix(runtimeTestStringRawWithNonemptyBuffer("ff"), 16, &thrown)) == 255)
        #expect(__kk_string_toLongOrNull_radix(runtimeTestStringRawWithNonemptyBuffer("12"), 2, &thrown) == runtimeNullSentinelInt)
        thrown = 0
        _ = __kk_string_toLong_radix(runtimeTestStringRawWithNonemptyBuffer("12"), 2, &thrown)
        #expect(thrown != 0)
        thrown = 0
        _ = __kk_string_toLong_radix(runtimeTestStringRawWithNonemptyBuffer("1"), 99, &thrown)
        #expect(thrown != 0)
    }

    @Test func throwingSignedIntegerBridgesPreserveBoundsAndDiagnostics() {
        let valid: [(String, Int, Int?, Int?)] = [
            ("-2147483648", 10, Int(Int32.min), Int(Int32.min)),
            ("2147483647", 10, Int(Int32.max), Int(Int32.max)),
            ("-9223372036854775808", 10, nil, Int.min),
            ("9223372036854775807", 10, nil, Int.max),
            ("+１２３", 10, 123, 123),
            ("-80000000", 16, Int(Int32.min), Int(Int32.min)),
            ("7fffffff", 16, Int(Int32.max), Int(Int32.max)),
            ("-8000000000000000", 16, nil, Int.min),
            ("7fffffffffffffff", 16, nil, Int.max),
            ("zz", 36, 1295, 1295),
            ("-101", 2, -5, -5),
            ("ＡＢ", 16, 171, 171),
        ]
        func check(_ actual: Int, _ thrown: Int, _ expected: Int?, _ message: String) {
            if let expected {
                #expect(actual == expected)
                #expect(thrown == 0)
            } else {
                #expect(actual == 0)
                #expect(thrown != 0)
                #expect(Runtime.runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.NumberFormatException")
                #expect(Runtime.runtimeThrowableBox(from: thrown)?.message == message)
            }
        }
        for (text, radix, expectedInt, expectedLong) in valid {
            let raw = runtimeTestStringRawWithNonemptyBuffer(text)
            let message = radix == 10 ? "For input string: \"\(text)\"" : "For input string: \"\(text)\" under radix \(radix)"
            var thrown = -1
            let intResult = __kk_string_toInt_radix(raw, radix, &thrown)
            check(intResult, thrown, expectedInt, message)
            thrown = -1
            let longResult = __kk_string_toLong_radix(raw, radix, &thrown)
            check(longResult, thrown, expectedLong, message)
            if radix == 10 {
                thrown = -1
                let decimalInt = __kk_string_toInt(raw, &thrown)
                check(decimalInt, thrown, expectedInt, message)
                thrown = -1
                let decimalLong = __kk_string_toLong(raw, &thrown)
                check(decimalLong, thrown, expectedLong, message)
            }
        }
        for (text, radix) in [("", 10), ("+", 10), (" 1", 10), ("12", 2), ("8000000000000000", 16)] {
            let raw = runtimeTestStringRawWithNonemptyBuffer(text)
            let message = radix == 10 ? "For input string: \"\(text)\"" : "For input string: \"\(text)\" under radix \(radix)"
            var thrown = -1
            let intResult = __kk_string_toInt_radix(raw, radix, &thrown)
            check(intResult, thrown, nil, message)
            thrown = -1
            let longResult = __kk_string_toLong_radix(raw, radix, &thrown)
            check(longResult, thrown, nil, message)
            if radix == 10 {
                thrown = -1
                let decimalInt = __kk_string_toInt(raw, &thrown)
                check(decimalInt, thrown, nil, message)
                thrown = -1
                let decimalLong = __kk_string_toLong(raw, &thrown)
                check(decimalLong, thrown, nil, message)
            }
        }
        for radix in [1, 37] {
            let raw = runtimeTestStringRawWithNonemptyBuffer("+")
            var thrown = -1
            #expect(__kk_string_toInt_radix(raw, radix, &thrown) == 0)
            #expect(Runtime.runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalArgumentException")
            #expect(Runtime.runtimeThrowableBox(from: thrown)?.message == "radix \(radix) was not in valid range 2..36")
            thrown = -1
            #expect(__kk_string_toLong_radix(raw, radix, &thrown) == 0)
            #expect(Runtime.runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalArgumentException")
            #expect(Runtime.runtimeThrowableBox(from: thrown)?.message == "radix \(radix) was not in valid range 2..36")
        }
    }

    @Test func radixGuardPreservesCheckedAndNullableFailures() {
        let valid = runtimeTestStringRawWithNonemptyBuffer("1")
        let malformed = runtimeTestStringRawWithNonemptyBuffer("+")
        for radix in [Int.min, 0, 1, 37, Int.max] {
            for raw in [valid, malformed] {
                var thrown = -1
                #expect(__kk_string_toByte_radix(raw, radix, &thrown) == 0)
                #expect(Runtime.runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalArgumentException")
                #expect(Runtime.runtimeThrowableBox(from: thrown)?.message == "radix \(radix) was not in valid range 2..36")
                thrown = -1
                #expect(__kk_string_toIntOrNull_radix(raw, radix, &thrown) == runtimeNullSentinelInt)
                #expect(Runtime.runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalArgumentException")
                #expect(Runtime.runtimeThrowableBox(from: thrown)?.message == "radix \(radix) was not in valid range 2..36")
            }
        }
        for radix in [2, 10, 36] {
            var thrown = -1
            #expect(__kk_string_toByte_radix(valid, radix, &thrown) == 1)
            #expect(thrown == 0)
            thrown = -1
            #expect(__kk_string_toIntOrNull_radix(malformed, radix, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
    }

    // MARK: floating parsing

    private func doubleOrNull(_ text: String) -> Double? {
        let raw = __kk_string_toDoubleOrNull(runtimeTestStringRawWithNonemptyBuffer(text))
        return raw == runtimeNullSentinelInt ? nil : Double(bitPattern: UInt64(UInt(bitPattern: kk_unbox_double(raw))))
    }

    @Test func nullableFloatingParsersDistinguishNegativeZeroFromInvalidInput() throws {
        let negativeZero = try #require(doubleOrNull("-0.0"))
        #expect(negativeZero.bitPattern == Double(-0.0).bitPattern)
        #expect(doubleOrNull("") == nil)
        #expect(doubleOrNull("not-a-number") == nil)

        let floatRaw = __kk_string_toFloatOrNull(runtimeTestStringRawWithNonemptyBuffer("-0.0"))
        #expect(floatRaw != runtimeNullSentinelInt)
        #expect(UInt32(truncatingIfNeeded: kk_unbox_float(floatRaw)) == Float(-0.0).bitPattern)
        #expect(__kk_string_toFloatOrNull(runtimeTestStringRawWithNonemptyBuffer("")) == runtimeNullSentinelInt)
        #expect(__kk_string_toFloatOrNull(runtimeTestStringRawWithNonemptyBuffer("not-a-number")) == runtimeNullSentinelInt)
    }

    @Test func floatingParsersAcceptSignedNaNAndTrimOnlyControlAndSpace() {
        #expect(doubleOrNull("-NaN")?.isNaN == true)
        #expect(doubleOrNull("+NaN")?.isNaN == true)
        #expect(doubleOrNull(" 1.5") == 1.5)
        #expect(doubleOrNull("1.5\u{1}") == 1.5)
        #expect(doubleOrNull("\u{A0}1.5") == nil)
        #expect(doubleOrNull("1.5\u{2003}") == nil)
    }

    @Test func floatingParsersPreserveDirectTypedBitPatternsAndErrors() {
        // Exact Float and Double raw bits from stock Kotlin/JVM 2.4.20.
        let cases: [(String, UInt32, UInt64)] = [
            ("-0.0", 0x80000000, 0x8000000000000000),
            ("+NaN", 0x7fc00000, 0x7ff8000000000000),
            ("-NaN", 0x7fc00000, 0x7ff8000000000000),
            ("-Infinity", 0xff800000, 0xfff0000000000000),
            ("+Infinity", 0x7f800000, 0x7ff0000000000000),
            ("0x1.8p1D", 0x40400000, 0x4008000000000000),
            (" 6.25F ", 0x40c80000, 0x4019000000000000),
            ("1e-5000", 0x0, 0x0),
            ("-1e-5000", 0x80000000, 0x8000000000000000),
            ("1e5000", 0x7f800000, 0x7ff0000000000000),
            ("0x1p-149", 0x1, 0x36a0000000000000),
            ("0x1p-1074", 0x0, 0x1),
            ("1.00000005960464477539062500001", 0x3f800001, 0x3ff0000010000000),
        ]
        for (source, expectedFloat, expectedDouble) in cases {
            let raw = runtimeTestStringRawWithNonemptyBuffer(source)
            var thrown = 99
            let floatBits = __kk_string_toFloat(raw, &thrown)
            #expect(thrown == 0)
            #expect(UInt32(truncatingIfNeeded: floatBits) == expectedFloat)
            thrown = 99
            let doubleBits = __kk_string_toDouble(raw, &thrown)
            #expect(thrown == 0)
            #expect(UInt64(UInt(bitPattern: doubleBits)) == expectedDouble)
            let nullableFloat = __kk_string_toFloatOrNull(raw)
            let nullableDouble = __kk_string_toDoubleOrNull(raw)
            #expect(nullableFloat != runtimeNullSentinelInt)
            #expect(nullableDouble != runtimeNullSentinelInt)
            #expect(UInt32(truncatingIfNeeded: kk_unbox_float(nullableFloat)) == expectedFloat)
            #expect(UInt64(UInt(bitPattern: kk_unbox_double(nullableDouble))) == expectedDouble)
        }

        for source in ["", " \t", "nan", "1.2.3", "0x1.8", "\u{A0}1"] {
            let raw = runtimeTestStringRawWithNonemptyBuffer(source)
            #expect(__kk_string_toFloatOrNull(raw) == runtimeNullSentinelInt)
            #expect(__kk_string_toDoubleOrNull(raw) == runtimeNullSentinelInt)
            let expectedMessage = source.isEmpty || source == " \t"
                ? "empty String" : "For input string: \"\(source)\""
            var thrown = 0
            _ = __kk_string_toFloat(raw, &thrown)
            #expect(throwableBox(from: thrown)?.message == expectedMessage)
            thrown = 0
            _ = __kk_string_toDouble(raw, &thrown)
            #expect(throwableBox(from: thrown)?.message == expectedMessage)
        }
    }

    // MARK: split / lowercase

    @Test func splitComparesUTF16CodeUnitsNotCanonicalEquivalents() {
        #expect(runtimeSplitString("caf\u{E9}", delimiter: "\u{E9}").count == 2)
        #expect(runtimeSplitString("cafe\u{301}", delimiter: "\u{E9}") == ["cafe\u{301}"])
        #expect(runtimeSplitString("cafe\u{301}", delimiter: "e\u{301}") == ["caf", ""])
        #expect(runtimeSplitStringLimit("stra\u{DF}e", delimiter: "SS", ignoreCase: true, limit: 0).count == 1)
        #expect(runtimeSplitStringLimit("aXbxc", delimiter: "x", ignoreCase: true, limit: 0) == ["a", "b", "c"])
        #expect(runtimeSplitString("a,b,,c", delimiter: ",", limit: 2) == ["a", "b,,c"])
    }

    @Test func lowercaseAppliesFinalSigmaRule() {
        #expect(runtimeKotlinLowercased("\u{39F}\u{394}\u{39F}\u{3A3}") == "\u{3BF}\u{3B4}\u{3BF}\u{3C2}")
        #expect(runtimeKotlinLowercased("\u{3A3}") == "\u{3C3}")
        #expect(runtimeKotlinLowercased("\u{3A3}\u{39F}") == "\u{3C3}\u{3BF}")
        #expect(runtimeKotlinLowercased("\u{39F}\u{3A3} \u{39F}") == "\u{3BF}\u{3C2} \u{3BF}")
        #expect(runtimeKotlinLowercased("ABC") == "abc")
    }

    @Test func charsEqualIgnoringCaseUsesSimpleMappings() {
        #expect(runtimeCharsEqualIgnoringCase(0x130, 0x69))
        #expect(runtimeCharsEqualIgnoringCase(0x3C2, 0x3C3))
        #expect(runtimeCharsEqualIgnoringCase(0x131, 0x49))
        #expect(runtimeCharsEqualIgnoringCase(0x131, 0x69))
        #expect(!runtimeCharsEqualIgnoringCase(0x131, 0x6A))
        #expect(!runtimeCharsEqualIgnoringCase(0xD83D, 0xD83E))
    }
}

/// Tests for string split, join, chunked, windowed, zip functions migrated to Kotlin stdlib
/// MIGRATION-TEXT-004
@Suite
struct RuntimeStringSplitJoinTests {

    private func runtimeStringFromRaw(_ raw: Int) -> String {
        extractString(from: UnsafeMutableRawPointer(bitPattern: raw)) ?? ""
    }

    private func stringListElements(from listRaw: Int) -> [String]? {
        runtimeListBox(from: listRaw)?.elements.map(runtimeStringFromRaw)
    }

    private func stringSequenceElements(from sequenceRaw: Int) -> [String]? {
        runtimeSequenceSourceElements(from: sequenceRaw)?.map(runtimeStringFromRaw)
    }

    private func withFlatStrings<T>(
        _ value: String,
        _ other: String,
        _ body: (UnsafePointer<UInt8>?, Int, Int, Int, UnsafePointer<UInt8>?, Int, Int, Int) -> T
    ) -> T {
        withRuntimeTestScopedFlatString(value) { data, length, byteCount, hash in
            withRuntimeTestScopedFlatString(other) { otherData, otherLength, otherByteCount, otherHash in
                body(data, length, byteCount, hash, otherData, otherLength, otherByteCount, otherHash)
            }
        }
    }

    private func split(_ value: String, delimiter: String) -> Int {
        withFlatStrings(value, delimiter) { data, length, byteCount, hash, delimiterData, delimiterLength, delimiterByteCount, delimiterHash in
            kk_string_split_flat(data, length, byteCount, hash, delimiterData, delimiterLength, delimiterByteCount, delimiterHash)
        }
    }

    private func splitToSequence(_ value: String, delimiter: String) -> Int {
        kk_string_splitToSequence(runtimeMakeStringRaw(value), runtimeMakeStringRaw(delimiter))
    }

    private func splitLimit(_ value: String, delimiter: String, ignoreCase: Int, limit: Int) -> Int {
        kk_string_split_limit(runtimeMakeStringRaw(value), runtimeMakeStringRaw(delimiter), ignoreCase, limit)
    }

    // MARK: - joinToString tests

    @Test
    func testSplitToSequenceBasic() {
        let result = splitToSequence("a,b,c", delimiter: ",")
        #expect(stringSequenceElements(from: result) == ["a", "b", "c"])
    }

    @Test
    func testSplitToSequenceEmptyDelimiter() {
        let result = splitToSequence("abc", delimiter: "")
        #expect(stringSequenceElements(from: result) == ["", "a", "b", "c", ""])
    }

    // MARK: - split tests (existing bridge functions)

    @Test
    func testSplitBasic() {
        let result = split("a,b,c", delimiter: ",")
        let list = runtimeListBox(from: result)
        #expect(list != nil)
        #expect(list?.elements.count == 3)
    }

    @Test
    func testSplitEmptyDelimiter() {
        let result = split("abc", delimiter: "")
        #expect(stringListElements(from: result) == ["", "a", "b", "c", ""])
    }

    @Test
    func testSplitWithLimit() {
        let result = splitLimit("a,b,c,d", delimiter: ",", ignoreCase: 0, limit: 2)
        let list = runtimeListBox(from: result)
        #expect(list != nil)
        #expect(list?.elements.count == 2)
    }

    @Test
    func testSplitEmptyDelimiterWithLimit() {
        let result = splitLimit("abc", delimiter: "", ignoreCase: 0, limit: 2)
        #expect(stringListElements(from: result) == ["", "abc"])
    }

    @Test
    func testSplitWithIgnoreCase() {
        let result = splitLimit("A,B,C", delimiter: ",", ignoreCase: 1, limit: 0)
        let list = runtimeListBox(from: result)
        #expect(list != nil)
        #expect(list?.elements.count == 3)
    }

    @Test
    func testSplitAndReplaceIgnoreCaseSupplementaryCodePointBoundaries() {
        let upper: [UInt16] = [0xD801, 0xDC00]
        let lower: [UInt16] = [0xD801, 0xDC28]
        typealias Case = (source: [UInt16], delimiter: [UInt16], ignoreCase: Int, limit: Int, expected: [[UInt16]])
        let cases: [Case] = [
            ([97] + upper + [98] + upper + [99], lower, 1, 0, [[97], [98], [99]]),
            ([97] + lower + [98] + lower + [99], upper, 1, 0, [[97], [98], [99]]),
            ([97] + upper + [98], lower, 1, 1, [[97] + upper + [98]]),
            ([97] + upper + [98] + upper + [99], lower, 1, 2, [[97], [98] + upper + [99]]),
            ([97] + upper + [98], lower, 0, 0, [[97] + upper + [98]]),
            ([97] + upper + [98], upper, 1, 0, [[97], [98]]),
            ([97] + upper + [65, 98], lower + [97], 1, 0, [[97], [98]]),
            ([97, 0x130, 98], [105], 1, 0, [[97], [98]]),
            ([97, 0xDF, 98], [83, 83], 1, 0, [[97, 0xDF, 98]]),
            ([97, 101, 0x301, 98], [0xE9], 1, 0, [[97, 101, 0x301, 98]]),
            ([97] + upper + [98], [0xD801], 1, 0, [[97], [0xDC00, 98]]),
            ([97] + upper + [98], [0xDC00], 1, 0, [[97, 0xD801], [98]]),
            ([97, 0xD801, 98], [0xD801], 1, 0, [[97], [98]]),
            ([97] + upper + [98], [0xD801, 0xDC29], 1, 0, [[97] + upper + [98]]),
            ([97] + upper + [98], [], 1, 0, [[], [97], [0xD801], [0xDC00], [98], []]),
        ]
        // For the same inputs, pinned Kotlin replace/replaceFirst results in
        // (case-sensitive all, first; ignore-case all, first) order.
        let replaceExpected: [[String]] = [
            ["61,d801,dc00,62,d801,dc00,63", "61,d801,dc00,62,d801,dc00,63", "61,23,62,23,63", "61,23,62,d801,dc00,63"],
            ["61,d801,dc28,62,d801,dc28,63", "61,d801,dc28,62,d801,dc28,63", "61,23,62,23,63", "61,23,62,d801,dc28,63"],
            ["61,d801,dc00,62", "61,d801,dc00,62", "61,23,62", "61,23,62"],
            ["61,d801,dc00,62,d801,dc00,63", "61,d801,dc00,62,d801,dc00,63", "61,23,62,23,63", "61,23,62,d801,dc00,63"],
            ["61,d801,dc00,62", "61,d801,dc00,62", "61,23,62", "61,23,62"],
            ["61,23,62", "61,23,62", "61,23,62", "61,23,62"],
            ["61,d801,dc00,41,62", "61,d801,dc00,41,62", "61,23,62", "61,23,62"],
            ["61,130,62", "61,130,62", "61,23,62", "61,23,62"],
            ["61,df,62", "61,df,62", "61,df,62", "61,df,62"],
            ["61,65,301,62", "61,65,301,62", "61,65,301,62", "61,65,301,62"],
            ["61,23,dc00,62", "61,23,dc00,62", "61,23,dc00,62", "61,23,dc00,62"],
            ["61,d801,23,62", "61,d801,23,62", "61,d801,23,62", "61,d801,23,62"],
            ["61,23,62", "61,23,62", "61,23,62", "61,23,62"],
            ["61,d801,dc00,62", "61,d801,dc00,62", "61,d801,dc00,62", "61,d801,dc00,62"],
            ["23,61,23,d801,23,dc00,23,62,23", "23,61,d801,dc00,62", "23,61,23,d801,23,dc00,23,62,23", "23,61,d801,dc00,62"],
        ]
        #expect(cases.count == replaceExpected.count)
        for (row, replacementResults) in zip(cases, replaceExpected) {
            let result = splitLimit(
                runtimeKotlinStringFromUTF16CodeUnits(row.source),
                delimiter: runtimeKotlinStringFromUTF16CodeUnits(row.delimiter),
                ignoreCase: row.ignoreCase, limit: row.limit
            )
            #expect(runtimeListBox(from: result)?.elements.map(runtimeStringUTF16CodeUnits) == row.expected)
            let source = runtimeKotlinStringFromUTF16CodeUnits(row.source)
            let delimiter = runtimeKotlinStringFromUTF16CodeUnits(row.delimiter)
            var replacementIndex = 0
            for ignoreCase in [false, true] {
                for firstOnly in [false, true] {
                    let replaced = runtimeReplacingStringCodeUnits(
                        source, old: delimiter, new: "#", ignoreCase: ignoreCase, firstOnly: firstOnly
                    )
                    let units = runtimeKotlinStringUTF16CodeUnits(replaced)
                    #expect(units.map { String($0, radix: 16) }.joined(separator: ",") == replacementResults[replacementIndex])
                    replacementIndex += 1
                }
            }
        }
    }

    @Test
    func testSplitEmptyDelimiterWithIgnoreCase() {
        let result = splitLimit("abc", delimiter: "", ignoreCase: 1, limit: 0)
        #expect(stringListElements(from: result) == ["", "a", "b", "c", ""])
    }
}
#endif
