// TEST-CHAR-019: Execution tests for isISOControl, Char arithmetic, String.get, and CharRange.forEach
#if canImport(Testing)
import Testing
import RuntimeABI
@testable import Runtime

@Suite
struct RuntimeCharArithmeticTests {

    private func boolValue(_ raw: Int) -> Bool {
        kk_unbox_bool(raw) != 0
    }

    // MARK: - isISOControl

    @Test
    func testIsISOControl_nulIsControl() {
        #expect(boolValue(kk_char_isISOControl(0x00)))
    }

    @Test
    func testIsISOControl_c0UpperBoundIsControl() {
        // U+001F is the last code point of the C0 control block
        #expect(boolValue(kk_char_isISOControl(0x1F)))
    }

    @Test
    func testIsISOControl_spaceBoundaryIsNotControl() {
        // U+0020 SPACE is the first non-control ASCII character
        #expect(!boolValue(kk_char_isISOControl(0x20)))
    }

    @Test
    func testIsISOControl_delIsControl() {
        // U+007F DEL begins the C1 boundary region
        #expect(boolValue(kk_char_isISOControl(0x7F)))
    }

    @Test
    func testIsISOControl_c1UpperBoundIsControl() {
        // U+009F is the last code point of the C1 control block
        #expect(boolValue(kk_char_isISOControl(0x9F)))
    }

    @Test
    func testIsISOControl_nbspIsNotControl() {
        // U+00A0 NO-BREAK SPACE is the first code point after the C1 block
        #expect(!boolValue(kk_char_isISOControl(0xA0)))
    }

    // MARK: - Char minus Char

    @Test
    func testCharMinusChar_positiveResult() {
        let result = kk_char_minus(kk_box_char(Int(Unicode.Scalar("b").value)),
                                   kk_box_char(Int(Unicode.Scalar("a").value)))
        #expect(result == 1)
    }

    @Test
    func testCharMinusChar_sameChar() {
        let result = kk_char_minus(kk_box_char(Int(Unicode.Scalar("a").value)),
                                   kk_box_char(Int(Unicode.Scalar("a").value)))
        #expect(result == 0)
    }

    @Test
    func testCharMinusChar_negativeResult() {
        let result = kk_char_minus(kk_box_char(Int(Unicode.Scalar("a").value)),
                                   kk_box_char(Int(Unicode.Scalar("b").value)))
        #expect(result == -1)
    }

    @Test
    func testCharMinusChar_largeSpan() {
        // 'z' (122) - 'a' (97) = 25
        let result = kk_char_minus(kk_box_char(Int(Unicode.Scalar("z").value)),
                                   kk_box_char(Int(Unicode.Scalar("a").value)))
        #expect(result == 25)
    }

    // MARK: - Char compareTo

    @Test(arguments: [
        (0, 0, 0),
        (97, 97, 0),
        (0xFFFF, 0xFFFF, 0),
        (0, 1, -1),
        (1, 0, 1),
        (97, 122, -1),
        (122, 97, 1),
        (0x7FFF, 0x8000, -1),
        (0x8000, 0x7FFF, 1),
        (0xD7FF, 0xD800, -1),
        (0xD800, 0xD7FF, 1),
        (0xDBFF, 0xDC00, -1),
        (0xDC00, 0xDBFF, 1),
        (0xDFFF, 0xE000, -1),
        (0xE000, 0xDFFF, 1),
        (0, 0xFFFF, -1),
        (0xFFFF, 0, 1),
    ])
    func testCharCompareTo_normalizesRawAndBoxedValues(lhs: Int, rhs: Int, expected: Int) {
        let boxedLhs = kk_box_char(lhs)
        let boxedRhs = kk_box_char(rhs)
        #expect(kk_char_compareTo(lhs, rhs) == expected)
        #expect(kk_char_compareTo(boxedLhs, boxedRhs) == expected)
        #expect(kk_char_compareTo(lhs, boxedRhs) == expected)
        #expect(kk_char_compareTo(boxedLhs, rhs) == expected)
    }

    @Test
    func testCharMinusChar_preservesFullCodeDifference() {
        #expect(kk_char_minus(122, 97) == 25)
        #expect(kk_char_minus(97, 122) == -25)
        #expect(kk_char_minus(0xFFFF, 0) == 65535)
        #expect(kk_char_minus(kk_box_char(0), kk_box_char(0xFFFF)) == -65535)
    }

    @Test
    func testCharCode_unboxesUTF16CodeUnits() {
        for value in [0, 97, 122, 0x7FFF, 0x8000, 0xD800, 0xDC00, 0xFFFF] {
            #expect(kk_char_code(value) == value)
            #expect(kk_char_code(kk_box_char(value)) == value)
        }
    }

    // MARK: - String.get

    @Test
    func testStringGet_normalAccess() {
        withRuntimeTestRegisteredFlatString("hello") { data, length, byteCount, hash in
            var outThrown: Int = 0
            let ch = __kk_string_get_flat(data, length, byteCount, hash, 1, &outThrown)
            #expect(outThrown == 0)
            #expect(ch == Int(Unicode.Scalar("e").value))
        }
    }

    @Test
    func testStringGet_firstChar() {
        withRuntimeTestRegisteredFlatString("world") { data, length, byteCount, hash in
            var outThrown: Int = 0
            let ch = __kk_string_get_flat(data, length, byteCount, hash, 0, &outThrown)
            #expect(outThrown == 0)
            #expect(ch == Int(Unicode.Scalar("w").value))
        }
    }

    @Test
    func testStringGet_outOfBounds_throws() {
        withRuntimeTestRegisteredFlatString("hi") { data, length, byteCount, hash in
            var outThrown: Int = 0
            _ = __kk_string_get_flat(data, length, byteCount, hash, 5, &outThrown)
            #expect(outThrown != 0, "index 5 on length-2 string must throw")
        }
    }

    // MARK: - CharRange.forEach
    //
    // @convention(c) lambdas cannot capture variables from the enclosing scope.
    // The closureRaw parameter is used to pass a pointer to the result array,
    // mirroring the pattern that compiled Kotlin lambdas use.

    private func makeCollector() -> (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int) {
        return { closureRaw, value, _ in
            let buf = UnsafeMutablePointer<[Int]>(bitPattern: closureRaw)!
            buf.pointee.append(value)
            return 0
        }
    }

    @Test
    func testCharRangeForEach_ascending() {
        let collect = makeCollector()
        var result: [Int] = []
        withUnsafeMutablePointer(to: &result) { buf in
            let range = kk_op_rangeTo(kk_box_char(Int(Unicode.Scalar("a").value)),
                                      kk_box_char(Int(Unicode.Scalar("e").value)))
            _ = kk_char_range_forEach(range, unsafeBitCast(collect, to: Int.self),
                                  Int(bitPattern: buf), nil)
        }
        #expect(result == [97, 98, 99, 100, 101])
    }

    @Test
    func testCharRangeForEach_emptyRange() {
        // first ('e'=101) > last ('a'=97) with step=1 → while 101 <= 97 is false immediately
        let collect = makeCollector()
        var result: [Int] = []
        withUnsafeMutablePointer(to: &result) { buf in
            let range = kk_op_rangeTo(kk_box_char(Int(Unicode.Scalar("e").value)),
                                      kk_box_char(Int(Unicode.Scalar("a").value)))
            _ = kk_char_range_forEach(range, unsafeBitCast(collect, to: Int.self),
                                  Int(bitPattern: buf), nil)
        }
        #expect(result == [], "empty CharRange (first > last, step=1) must produce zero iterations")
    }

    @Test(arguments: [false, true])
    func charRangeSharedTraversalKeepsStepAndThrownPrefix(descending: Bool) {
        let start = kk_box_char(descending ? 101 : 97)
        let end = kk_box_char(descending ? 97 : 101)
        let base = descending ? __kk_op_downTo(start, end) : kk_op_rangeTo(start, end)
        var thrown = 123
        let range = __kk_char_range_step(base, 2, &thrown)
        #expect(thrown == 0)
        let expected = descending ? [101, 99, 97] : [97, 99, 101]
        func chars(_ raw: Int) -> [Int] { runtimeTestListElements(raw).map(kk_unbox_char) }
        #expect(chars(kk_char_range_toList(range)) == expected)
        #expect(chars(kk_char_range_take(range, 2, &thrown)) == Array(expected.prefix(2)))
        #expect(thrown == 0)
        #expect(chars(kk_char_range_take(range, 0, nil)).isEmpty)
        #expect(chars(kk_char_range_take(range, 9, nil)) == expected)
        #expect(chars(kk_char_range_drop(range, 1, nil)) == Array(expected.dropFirst()))
        #expect(chars(kk_char_range_sorted(range)) == [97, 99, 101])

        let failure = kk_illegal_state_exception_new()
        let trace = runtimeTestMakeList([])
        let context = runtimeTestMakeArray([trace, failure])
        let callback: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { ctx, current, slot in
            _ = kk_mutable_list_add(kk_array_get(ctx, 0, nil), current, nil)
            slot?.pointee = current == 99 ? kk_array_get(ctx, 1, nil) : 0
            return 0
        }
        #expect(kk_char_range_forEach(range, unsafeBitCast(callback, to: Int.self), context, &thrown) == 0)
        #expect(thrown == failure)
        #expect(runtimeTestListElements(trace) == Array(expected.prefix(2)))
        let nilTrace = runtimeTestMakeList([])
        let nilContext = runtimeTestMakeArray([nilTrace, failure])
        #expect(kk_char_range_forEach(range, unsafeBitCast(callback, to: Int.self), nilContext, nil) == 0)
        #expect(runtimeTestListElements(nilTrace) == Array(expected.prefix(2)))
    }

    @Test
    func testCharRangeForEach_descending() {
        // 'e' downTo 'a' has step=-1; forEach uses the negative-step branch
        let collect = makeCollector()
        var result: [Int] = []
        withUnsafeMutablePointer(to: &result) { buf in
            let range = __kk_op_downTo(kk_box_char(Int(Unicode.Scalar("e").value)),
                                     kk_box_char(Int(Unicode.Scalar("a").value)))
            _ = kk_char_range_forEach(range, unsafeBitCast(collect, to: Int.self),
                                  Int(bitPattern: buf), nil)
        }
        #expect(result == [101, 100, 99, 98, 97])
    }
}

@Suite
struct RuntimeCharTests {
    // KSP-662: kotlin.text.CharConversions owns conversion logic; the runtime
    // retains only Unicode case-mapping and digitOf table lookup.

    @Test(arguments: ["__kk_char_uppercase_code", "__kk_char_lowercase_code", "__kk_char_titlecase_code"])
    func scalarCaseCodeABIIsNonthrowing(name: String) throws {
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(!spec.isThrowing)
        #expect(spec.parameters == [RuntimeABIParameter(name: "code", type: .intptr)])
        #expect(spec.returnType == .intptr)
        #expect(!spec.returnsRawBoolean)
    }

    @Test func charCaseConversionPreservesUnicodeMappings() {
        #expect(runtimeTestStringValue(__kk_char_uppercase_string(scalarValue(of: "ß"))) == "SS")
        #expect(runtimeTestStringValue(__kk_char_titlecase_string(scalarValue(of: "ǆ"))) == "ǅ")
        #expect(runtimeTestStringValue(__kk_char_lowercase_string(scalarValue(of: "İ"))) == "i\u{0307}")
    }

    @Test func lowercaseCodeUsesOnlySingleScalarLowercaseMappings() {
        // U+0130 fully lowercases to "i" + U+0307, but its simple mapping is "i".
        #expect(__kk_char_lowercase_code(scalarValue(of: "İ")) == scalarValue(of: "i"))
        #expect(__kk_char_lowercase_code(scalarValue(of: "A")) == scalarValue(of: "a"))
        #expect(__kk_char_lowercase_code(scalarValue(of: "5")) == scalarValue(of: "5"))
    }

    @Test func uppercaseCodeUsesOneToOneUppercaseMapping() {
        #expect(__kk_char_uppercase_code(scalarValue(of: "a")) == scalarValue(of: "A"))
        #expect(__kk_char_uppercase_code(scalarValue(of: "ω")) == scalarValue(of: "Ω"))
        // 'ß' maps to the multi-scalar "SS"; the caller keeps the original Char.
        #expect(__kk_char_uppercase_code(scalarValue(of: "ß")) == -1)
        #expect(__kk_char_uppercase_code(scalarValue(of: "1")) == scalarValue(of: "1"))
    }

    @Test func titlecaseCodeUsesOneToOneTitlecaseMapping() {
        #expect(__kk_char_titlecase_code(scalarValue(of: "a")) == scalarValue(of: "A"))
        #expect(__kk_char_titlecase_code(scalarValue(of: "ǆ")) == scalarValue(of: "ǅ"))
        #expect(__kk_char_titlecase_code(scalarValue(of: "+")) == scalarValue(of: "+"))
    }

    @Test func uppercaseCodeUsesSimpleMappingForIotaSubscriptLetters() {
        // Full mapping is "ἈΙ"; the simple mapping is the titlecase letter U+1F88.
        #expect(__kk_char_uppercase_code(0x1F80) == 0x1F88)
    }

    @Test func caseStringBridgesKeepLoneSurrogates() {
        #expect(runtimeKotlinStringUTF16CodeUnits(runtimeTestStringValue(__kk_char_uppercase_string(0xD83D))) == [0xD83D])
        #expect(runtimeKotlinStringUTF16CodeUnits(runtimeTestStringValue(__kk_char_lowercase_string(0xDE00))) == [0xDE00])
        #expect(runtimeKotlinStringUTF16CodeUnits(runtimeTestStringValue(__kk_char_titlecase_string(0xD83D))) == [0xD83D])
    }

    @Test func caseMappingBridgesRejectUnpairedSurrogates() {
        #expect(__kk_char_uppercase_code(0xD800) == -1)
        #expect(__kk_char_lowercase_code(0xD800) == -1)
        #expect(__kk_char_titlecase_code(0xD800) == -1)
    }

    @Test func categoryReadersAgreeForEveryUTF16CodeUnit() {
        let mismatches = (0 ... 0xFFFF).filter {
            kk_char_category($0) != __kk_char_unicode_category($0)
        }
        #expect(mismatches.count == 0)
        #expect((0xD800 ... 0xDFFF).allSatisfy { kk_char_category($0) == 18 })
    }

    @Test func categoryReadersKeepTheirInvalidRawFallbacks() {
        for code in [-1, 0x110000] {
            #expect(kk_char_category(code) == -1)
            #expect(__kk_char_unicode_category(code) == 0)
        }
        #expect(kk_char_category(0x10000) == __kk_char_unicode_category(0x10000))
    }

    @Test func nullableDoubleDigitConversionReturnsValueOrNullSentinel() throws {
        for (code, expected) in [(0x30, 0.0), (0x39, 9.0), (0x0665, 5.0), (0xFF14, 4.0)] {
            let raw = kk_char_toDoubleOrNull(code)
            try #require(raw != runtimeNullSentinelInt)
            #expect(kk_unbox_double_nonnull(raw) == kk_double_to_bits(expected))
        }
        for code in [0x2B, 0x41, 0x00BD, 0xD800] {
            #expect(kk_char_toDoubleOrNull(code) == runtimeNullSentinelInt)
        }
    }

    // MARK: - KSP-662: __kk_char_digit_value (equivalent to kotlin.text.digitOf)

    @Test func digitValue_asciiDigitsAndLatinLetters() {
        #expect(__kk_char_digit_value(scalarValue(of: "5")) == 5)
        #expect(__kk_char_digit_value(scalarValue(of: "0")) == 0)
        #expect(__kk_char_digit_value(scalarValue(of: "a")) == 10)
        #expect(__kk_char_digit_value(scalarValue(of: "F")) == 15)
        #expect(__kk_char_digit_value(scalarValue(of: "z")) == 35)
    }

    @Test func digitValue_rejectsNonDigitAscii() {
        #expect(__kk_char_digit_value(scalarValue(of: "+")) == -1)
        #expect(__kk_char_digit_value(scalarValue(of: " ")) == -1)
    }

    /// Kotlin accepts Unicode decimal digits (category Nd).
    /// e.g. Arabic-Indic '٥' (U+0665) and fullwidth '５' (U+FF15) both equal 5.
    @Test func digitValue_acceptsUnicodeDecimalDigits() {
        #expect(__kk_char_digit_value(0x0665) == 5) // Arabic-Indic five
        #expect(__kk_char_digit_value(0x0669) == 9) // Arabic-Indic nine
        #expect(__kk_char_digit_value(0xFF15) == 5) // fullwidth digit five
        #expect(__kk_char_digit_value(0x0969) == 3) // Devanagari digit three
        #expect(__kk_char_digit_value(0x0967) == 1) // Devanagari digit one
    }

    /// Kotlin accepts fullwidth Latin letters as digits >= 10.
    @Test func digitValue_acceptsFullwidthLatinLetters() {
        #expect(__kk_char_digit_value(0xFF21) == 10) // fullwidth 'A'
        #expect(__kk_char_digit_value(0xFF41) == 10) // fullwidth 'a'
        #expect(__kk_char_digit_value(0xFF3A) == 35) // fullwidth 'Z'
    }

    /// Non-Latin letters are never valid digits > 9 (doc note: only Latin letters).
    @Test func digitValue_rejectsNonLatinLetter() {
        #expect(__kk_char_digit_value(0x03B2) == -1) // Greek small beta 'β'
    }

    private func scalarValue(of character: Character) -> Int {
        Int(character.unicodeScalars.first?.value ?? 0)
    }
}
#endif
