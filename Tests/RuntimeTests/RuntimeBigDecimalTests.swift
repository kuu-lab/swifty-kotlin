#if canImport(Testing)
@testable import Runtime
import Testing

@Suite
struct RuntimeBigDecimalTests {

    private func runtimeString(_ text: String) -> Int {
        Array(text.utf8).withUnsafeBufferPointer { buffer in
            Int(bitPattern: kk_string_from_utf8(buffer.baseAddress!, Int32(buffer.count)))
        }
    }

    private func withFlatString<T>(
        _ text: String,
        _ body: (UnsafePointer<UInt8>?, Int, Int, Int) -> T
    ) -> T {
        Array(text.utf8).withUnsafeBufferPointer { buffer in
            body(buffer.baseAddress, text.unicodeScalars.count, text.utf8.count, 0)
        }
    }

    @Test
    func testBigDecimalAcceptsBMPDecimalDigitsAcrossStringRepresentations() throws {
        let cases: [(String, String?)] = [
            ("١٢.٣٤", "12.34"), ("１２.３４", "12.34"),
            ("१.२e-३", "0.0012"), ("-٠.٠", "0.0"),
            ("1e１２", "1E+12"), ("١٢e+٠٣", "1.2E+4"),
            ("𝟙", nil), ("²", nil), ("1́", nil),
            ("1٫2", nil), ("１．２", nil), (" ١", nil), ("١e+", nil),
            ("not-a-number", nil), ("1e999999999999999999999999", nil),
        ]
        for (input, expected) in cases {
            var thrown = -1
            let raw = __kk_string_toBigDecimal(runtimeString(input), &thrown)
            var flatThrown = -1
            let flat = withFlatString(input) { data, length, byteCount, hash in
                __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &flatThrown)
            }
            let nullable = __kk_string_toBigDecimalOrNull(runtimeString(input))
            let flatNullable = withFlatString(input) { data, length, byteCount, hash in
                __kk_string_toBigDecimalOrNull_flat(data, length, byteCount, hash)
            }
            if let expected {
                #expect(thrown == 0 && flatThrown == 0)
                for result in [raw, flat, nullable, flatNullable] {
                    #expect(result != runtimeNullSentinelInt)
                    #expect(stringValue(__kk_bignum_toString(result)) == expected)
                }
            } else {
                #expect(raw == 0 && flat == 0)
                let rawError = try requireThrownBox(thrown)
                let flatError = try requireThrownBox(flatThrown)
                #expect(rawError.exceptionFQName == "kotlin.NumberFormatException")
                #expect(flatError.exceptionFQName == rawError.exceptionFQName)
                #expect(flatError.message == rawError.message)
                if input == "not-a-number" {
                    #expect(rawError.message == "For input string: \"not-a-number\"")
                } else if input == "1e999999999999999999999999" {
                    #expect(rawError.message == "Exponent overflow.")
                }
                #expect(nullable == runtimeNullSentinelInt && flatNullable == runtimeNullSentinelInt)
            }
        }
    }

    @Test
    func testStringToBigDecimalAcceptsScientificNotation() {
        var thrown = 0
        let raw = withFlatString("1.25e3") { data, length, byteCount, hash in
            __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
        }
        #expect(thrown == 0)
        // The JDK constructor canonicalizes eagerly: new BigDecimal("1.25e3") prints "1.25E+3".
        #expect(stringValue(__kk_bignum_toString(raw)) == "1.25E+3")
    }

    @Test
    func testStringToBigDecimalAcceptsDecimalPointEdgeForms() {
        // Input -> JDK-canonical toString form.
        let cases: [(String, String)] = [
            (".5", "0.5"),
            ("1.", "1"),
            ("-.25", "-0.25"),
            ("+12.0E-3", "0.0120"),
        ]
        for (value, expected) in cases {
            var thrown = 0
            let raw = withFlatString(value) { data, length, byteCount, hash in
                __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
            }
            #expect(thrown == 0, "Expected \(value) to parse as BigDecimal")
            #expect(stringValue(__kk_bignum_toString(raw)) == expected)
        }
    }

    @Test
    func testStringToBigDecimalRejectsWhitespaceWrappedInput() {
        var thrown = 0
        _ = withFlatString(" 12.5 ") { data, length, byteCount, hash in
            __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
        }
        #expect(thrown != 0)
    }

    @Test
    func testStringToBigDecimalRejectsMalformedInputs() {
        for value in ["", ".", "+", "-", "1e", "1e+", "e10", "NaN"] {
            var thrown = 0
            _ = withFlatString(value) { data, length, byteCount, hash in
                __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
            }
            #expect(thrown != 0, "Expected \(value) to throw NumberFormatException")
        }
    }

    @Test
    func testDoubleToBigDecimalPreservesExactJvmValue() {
        let cases: [(Double, String)] = [
            (1.5, "1.5"),
            (0.1, "0.1000000000000000055511151231257827021181583404541015625"),
            (1.0, "1"),
            (-0.0, "0"),
            (1e20, "100000000000000000000"),
        ]

        for (value, expected) in cases {
            var thrown = 0
            let raw = __kk_double_toBigDecimal(Int(bitPattern: UInt(value.bitPattern)), &thrown)
            #expect(thrown == 0)
            #expect(stringValue(__kk_bignum_toString(raw)) == expected)
        }
    }

    @Test
    func testDoubleToBigDecimalRejectsNonFiniteValues() {
        for value in [Double.nan, Double.infinity, -Double.infinity] {
            var thrown = 0
            _ = __kk_double_toBigDecimal(Int(bitPattern: UInt(value.bitPattern)), &thrown)
            #expect(thrown != 0)
        }
    }

    /// KUU-3997: numeric constructors go through dedicated integer bridges so
    /// `BigDecimal(2)` / `BigDecimal(2L)` produce canonical integer decimals.
    @Test
    func testIntToBigDecimalProducesCanonicalIntegers() {
        let cases: [(Int, String)] = [
            (0, "0"),
            (42, "42"),
            (-7, "-7"),
            (Int(Int32.max), "2147483647"),
            (Int(Int32.min), "-2147483648"),
        ]
        for (value, expected) in cases {
            var thrown = 0
            let raw = __kk_int_toBigDecimal(value, &thrown)
            #expect(thrown == 0)
            #expect(stringValue(__kk_bignum_toString(raw)) == expected)
        }
    }

    @Test
    func testLongToBigDecimalProducesCanonicalIntegers() {
        let cases: [(Int, String)] = [
            (0, "0"),
            (123, "123"),
            (-5, "-5"),
            (Int(Int64.max), "9223372036854775807"),
            (Int(Int64.min), "-9223372036854775808"),
        ]
        for (value, expected) in cases {
            var thrown = 0
            let raw = __kk_long_toBigDecimal(value, &thrown)
            #expect(thrown == 0)
            #expect(stringValue(__kk_bignum_toString(raw)) == expected)
        }
    }

    @Test
    func testStringToBigDecimalOrNullAcceptsScientificNotation() {
        let raw = __kk_string_toBigDecimalOrNull(runtimeString("+.5E-2"))
        #expect(raw != runtimeNullSentinelInt)
        // JDK canonical form of "+.5E-2" is "0.005".
        #expect(stringValue(__kk_bignum_toString(raw)) == "0.005")
    }

    @Test
    func testStringToBigDecimalOrNullReturnsNullForInvalidInput() {
        #expect(__kk_string_toBigDecimalOrNull(runtimeString("not-a-number")) == runtimeNullSentinelInt)
        #expect(__kk_string_toBigDecimalOrNull(runtimeString(" 12.5 ")) == runtimeNullSentinelInt)
    }

    @Test
    func testStringToBigDecimalOrNullFlatAcceptsScientificNotation() {
        let raw = withFlatString("+.5E-2") { data, length, byteCount, hash in
            __kk_string_toBigDecimalOrNull_flat(data, length, byteCount, hash)
        }
        #expect(raw != runtimeNullSentinelInt)
        #expect(stringValue(__kk_bignum_toString(raw)) == "0.005")
    }

    @Test
    func testStringToBigDecimalOrNullFlatReturnsNullForInvalidInput() {
        for value in ["not-a-number", " 12.5 "] {
            let raw = withFlatString(value) { data, length, byteCount, hash in
                __kk_string_toBigDecimalOrNull_flat(data, length, byteCount, hash)
            }
            #expect(raw == runtimeNullSentinelInt, "Expected \(value) to yield null")
        }
    }

    @Test
    func testBigDecimalComparisonAndNarrowingIgnoreInsignificantZeros() {
        let zero = makeBigDecimal("-0.0")
        let tinyZero = makeBigDecimal("0E-2147483647")
        #expect(__kk_bignum_compareTo(zero, tinyZero) == 0)
        #expect(__kk_bignum_toDouble(tinyZero) == 0)
        #expect(__kk_bignum_toFloat(tinyZero) == 0)

        let first = makeBigDecimal("123000.00")
        let second = makeBigDecimal("1.23000E+5")
        #expect(__kk_bignum_compareTo(first, second) == 0)
        #expect(__kk_bignum_toLong(first) == 123_000)
        #expect(__kk_bignum_toLong(second) == 123_000)

        let huge = makeBigDecimal("1E+2147483647")
        let tiny = makeBigDecimal("-1E-2147483647")
        #expect(__kk_bignum_compareTo(huge, first) > 0)
        #expect(__kk_bignum_compareTo(tiny, zero) < 0)
        #expect(__kk_bignum_toLong(huge) == 0)
        #expect(__kk_bignum_toLong(tiny) == 0)
        #expect(__kk_bignum_toDouble(tiny) == Int(bitPattern: UInt(Double(-0.0).bitPattern)))
    }

    @Test
    func testBigDecimalCompareToComparesNumerically() {
        func box(_ text: String) -> Int {
            var thrown = 0
            let raw = withFlatString(text) { data, length, byteCount, hash in
                __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
            }
            #expect(thrown == 0, "Expected \(text) to parse as BigDecimal")
            return raw
        }
        #expect(__kk_bignum_compareTo(box("1.5"), box("1.4")) > 0)
        #expect(__kk_bignum_compareTo(box("1.4"), box("1.5")) < 0)
        #expect(__kk_bignum_compareTo(box("1.40"), box("1.4")) == 0)
        #expect(__kk_bignum_compareTo(box("1e3"), box("999")) > 0)
        #expect(__kk_bignum_compareTo(box("0.05"), box("5e-2")) == 0)
        #expect(__kk_bignum_compareTo(box("-0.0"), box("0")) == 0)
        #expect(__kk_bignum_compareTo(box("-2"), box("1")) < 0)
        #expect(__kk_bignum_compareTo(box("-1.5"), box("-1.4")) < 0)
    }

    @Test
    func testZeroBigDecimalMultiplyClampsOnlyReceiverScaleOverflow() {
        let cases: [(lhs: String, rhs: String, expected: String?, scale: Int)] = [
            ("0E+2147483647", "1E+12", "0E+2147483648", Int(Int32.min)),
            ("0E-2147483647", "1E-12", "0E-2147483647", Int(Int32.max)),
            ("0E+2147483647", "0E+12", "0E+2147483648", Int(Int32.min)),
            ("1E+2147483647", "0E+12", nil, 0),
            ("1E-2147483647", "0E-12", nil, 0),
            ("1E+2147483647", "1E+12", nil, 0),
            ("0.00", "-1.0", "0.000", 3),
        ]
        for row in cases {
            var thrown = 0
            let result = __kk_bignum_multiply(makeBigDecimal(row.lhs), makeBigDecimal(row.rhs), &thrown)
            if let expected = row.expected {
                #expect(thrown == 0)
                #expect(stringValue(__kk_bignum_toString(result)) == expected)
                #expect(__kk_bignum_scale(result) == row.scale)
            } else {
                #expect(thrown != 0)
            }
        }
    }

    @Test
    func testBigDecimalArithmeticPreservesPrecisionAndScale() {
        func box(_ text: String) -> Int {
            var thrown = 0
            let raw = withFlatString(text) { data, length, byteCount, hash in
                __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
            }
            #expect(thrown == 0)
            return raw
        }

        var thrown = 0
        let sum = __kk_bignum_add(box("12345678901234567890.10"), box("0.20"), &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(sum)) == "12345678901234567890.30")

        let difference = __kk_bignum_subtract(box("5.00"), box("7"), &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(difference)) == "-2.00")

        let product = __kk_bignum_multiply(box("-1.20"), box("3.00"), &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(product)) == "-3.6000")
        #expect(__kk_bignum_scale(box("1.230")) == 3)
    }

    @Test
    func testZeroBigDecimalAdditionAndSubtractionPreservePreferredScale() {
        let cases: [(lhs: String, rhs: String, sum: String, difference: String, scale: Int)] = [
            ("0", "-1E-100000", "-1E-100000", "1E-100000", 100_000),
            ("-1E-100000", "0", "-1E-100000", "-1E-100000", 100_000),
            ("0E+12", "0E-100000", "0E-100000", "0E-100000", 100_000),
            ("0.00", "1.2", "1.20", "-1.20", 2),
            ("1.2", "0.00", "1.20", "1.20", 2),
        ]
        for row in cases {
            let lhs = makeBigDecimal(row.lhs)
            let rhs = makeBigDecimal(row.rhs)
            var thrown = 0
            let sum = __kk_bignum_add(lhs, rhs, &thrown)
            #expect(thrown == 0)
            #expect(stringValue(__kk_bignum_toString(sum)) == row.sum)
            #expect(__kk_bignum_scale(sum) == row.scale)
            let difference = __kk_bignum_subtract(lhs, rhs, &thrown)
            #expect(thrown == 0)
            #expect(stringValue(__kk_bignum_toString(difference)) == row.difference)
            #expect(__kk_bignum_scale(difference) == row.scale)
        }
    }

    @Test
    func testBigDecimalExactAndRoundedDivision() {
        func box(_ text: String) -> Int {
            var thrown = 0
            let raw = withFlatString(text) { data, length, byteCount, hash in
                __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
            }
            #expect(thrown == 0)
            return raw
        }

        var thrown = 0
        let exact = __kk_bignum_divide(box("1.00"), box("2"), &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(exact)) == "0.50")

        let rounded = __kk_bignum_divideAtScale(box("1"), box("8"), 2, 4, &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(rounded)) == "0.13")

        let floored = __kk_bignum_divideAtScale(box("-1"), box("8"), 2, 3, &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(floored)) == "-0.13")

        _ = __kk_bignum_divide(box("1"), box("3"), &thrown)
        #expect(thrown != 0)
    }

    @Test
    func testZeroBigDecimalExactAndMathContextDivisionClampPreferredScale() {
        let cases: [(lhs: String, rhs: String, expected: String?, scale: Int)] = [
            ("0E+2147483647", "1E-12", "0E+2147483648", Int(Int32.min)),
            ("0E-2147483647", "1E+12", "0E-2147483647", Int(Int32.max)),
            ("0.00", "-1.0", "0.0", 1),
            ("0E-2147483647", "0", nil, 0),
            ("0", "0E+2147483647", nil, 0),
        ]
        for row in cases {
            let lhs = makeBigDecimal(row.lhs)
            let rhs = makeBigDecimal(row.rhs)
            for precision in [-1, 0, 1, 16] {
                var thrown = 0
                let result = precision < 0
                    ? __kk_bignum_divide(lhs, rhs, &thrown)
                    : __kk_bignum_divideMathContext(lhs, rhs, precision, 7, &thrown)
                if let expected = row.expected {
                    #expect(thrown == 0)
                    #expect(stringValue(__kk_bignum_toString(result)) == expected)
                    #expect(__kk_bignum_scale(result) == row.scale)
                } else {
                    #expect(thrown != 0)
                }
            }
        }
    }

    @Test
    func testBigDecimalNominalTypeChecks() {
        var thrown = 0
        let value = withFlatString("10.5") { data, length, byteCount, hash in
            __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
        }
        #expect(thrown == 0)

        let bigDecimalToken = nominalTypeToken(for: "java.math.BigDecimal")
        #expect(kk_op_is(value, bigDecimalToken) == 1)
        #expect(kk_op_is(value, nominalTypeToken(for: "kotlin.Number")) == 1)
        #expect(kk_op_is(value, nominalTypeToken(for: "kotlin.Comparable")) == 1)
        #expect(kk_op_is(value, nominalTypeToken(for: "java.math.BigInteger")) == 0)

        var castThrown = 0
        #expect(kk_op_cast(value, bigDecimalToken, &castThrown) == value)
        #expect(castThrown == 0)
    }

    @Test
    func testBigDecimalMathContextDivision() {
        func box(_ text: String) -> Int {
            var thrown = 0
            let raw = withFlatString(text) { data, length, byteCount, hash in
                __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
            }
            #expect(thrown == 0)
            return raw
        }

        var thrown = 0
        let rounded = __kk_bignum_divideMathContext(box("1"), box("3"), 2, 4, &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(rounded)) == "0.33")

        let exact = __kk_bignum_divideMathContext(box("1"), box("2"), 2, 4, &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(exact)) == "0.5")

        let carried = __kk_bignum_divideMathContext(box("999"), box("10"), 2, 4, &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(carried)) == "1.0E+2")

        let largeScale = __kk_bignum_divideMathContext(box("1E-1000"), box("3"), 2, 4, &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(largeScale)) == "3.3E-1001")

        _ = __kk_bignum_divideMathContext(box("1"), box("3"), 0, 4, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func testBigDecimalSetScaleRoundingAndUnnecessaryMode() {
        func box(_ text: String) -> Int {
            var thrown = 0
            let raw = withFlatString(text) { data, length, byteCount, hash in
                __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
            }
            #expect(thrown == 0)
            return raw
        }

        var thrown = 0
        let halfUp = __kk_bignum_setScale(box("1.245"), 2, 4, &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(halfUp)) == "1.25")

        let halfEven = __kk_bignum_setScale(box("1.245"), 2, 6, &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(halfEven)) == "1.24")

        let exactScaleChange = __kk_bignum_setScale(box("1000"), -1, 7, &thrown)
        #expect(thrown == 0)
        #expect(stringValue(__kk_bignum_toString(exactScaleChange)) == "1.00E+3")

        _ = __kk_bignum_setScale(box("1.234"), 2, 7, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func testZeroBigDecimalScaleChangesDoNotNeedSignificantDigits() {
        let cases: [(source: String, scale: Int, expected: String)] = [
            ("0.00", 4, "0.0000"),
            ("0E+12", 100_000, "0E-100000"),
            ("-0.0", -3, "0E+3"),
            ("0", Int(Int32.min), "0E+2147483648"),
            ("0E-2147483647", Int(Int32.max), "0E-2147483647"),
        ]
        for row in cases {
            for mode in 0...7 {
                var thrown = 0
                let value = __kk_bignum_setScale(makeBigDecimal(row.source), row.scale, mode, &thrown)
                #expect(thrown == 0)
                #expect(__kk_bignum_scale(value) == row.scale)
                #expect(stringValue(__kk_bignum_toString(value)) == row.expected)
            }
        }
    }

    @Test
    func testBigDecimalNumberConversionsMatchJvmNarrowing() {
        func box(_ text: String) -> Int {
            var thrown = 0
            let raw = withFlatString(text) { data, length, byteCount, hash in
                __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
            }
            #expect(thrown == 0, "Expected \(text) to parse as BigDecimal")
            return raw
        }

        #expect(__kk_bignum_toDouble(box("0.1")) == 4_591_870_180_066_957_722)
        #expect(__kk_bignum_toFloat(box("0.1")) == 1_036_831_949)
        #expect(__kk_bignum_toDouble(box("-0.0")) == 0)
        #expect(__kk_bignum_toDouble(box("-1e-400")) == Int(bitPattern: UInt(Double(-0.0).bitPattern)))
        #expect(__kk_bignum_toFloat(box("-1e-100")) == Int(bitPattern: UInt(Float(-0.0).bitPattern)))
        #expect(__kk_bignum_toDouble(box("1e400")) == Int(bitPattern: UInt(0x7FF0_0000_0000_0000)))
        #expect(__kk_bignum_toFloat(box("1e400")) == Int(bitPattern: UInt(0x7F80_0000)))

        #expect(__kk_bignum_toLong(box("-129.9")) == -129)
        #expect(__kk_bignum_toInt(box("9223372036854775808.9")) == 0)
        #expect(__kk_bignum_toLong(box("9223372036854775808.9")) == Int.min)
        #expect(__kk_bignum_toLong(box("18446744073709551617.9")) == 1)
        #expect(__kk_bignum_toShort(box("32768.9")) == -32768)
        #expect(__kk_bignum_toByte(box("-129.9")) == 127)

        // Exact narrowing results from stock Kotlin/JVM 2.4.20.
        let narrowing: [(String, Int, Int, Int, Int)] = [
            ("0", 0, 0, 0, 0),
            ("-0.000", 0, 0, 0, 0),
            (".999999999999", 0, 0, 0, 0),
            ("-.999999999999", 0, 0, 0, 0),
            ("127.999", 127, 127, 127, 127),
            ("-129.9", -129, -129, -129, 127),
            ("32768.9", 32768, 32768, -32768, 0),
            ("2147483648.9", 2147483648, -2147483648, 0, 0),
            ("9223372036854775808.9", -9223372036854775808, 0, 0, 0),
            ("18446744073709551617.9", 1, 1, 1, 1),
            ("-18446744073709551617.9", -1, -1, -1, -1),
            ("1E+63", -9223372036854775808, 0, 0, 0),
            ("-1E+63", -9223372036854775808, 0, 0, 0),
            ("1E+64", 0, 0, 0, 0),
            ("1E+65", 0, 0, 0, 0),
            ("123E+100", 0, 0, 0, 0),
            ("1E-10000", 0, 0, 0, 0),
            ("12345678901234567890123456789012345678901234567890.99999999999999999999999999999", -520181601930376494, -834729262, 2770, -46),
            ("42.00000000000000000000000000000000000000000000000000000000000000001", 42, 42, 42, 42),
        ]
        for (text, long, int, short, byte) in narrowing {
            let raw = box(text)
            #expect(__kk_bignum_toLong(raw) == long)
            #expect(__kk_bignum_toInt(raw) == int)
            #expect(__kk_bignum_toShort(raw) == short)
            #expect(__kk_bignum_toByte(raw) == byte)
        }
    }

    @Test
    func testBigDecimalNumberConversionDispatch() {
        var thrown = 0
        let value = withFlatString("123.987") { data, length, byteCount, hash in
            __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
        }
        #expect(thrown == 0)

        #expect(kk_number_to_primitive(value, 0, 0) == __kk_bignum_toDouble(value))
        #expect(kk_number_to_primitive(value, 0, 1) == __kk_bignum_toFloat(value))
        #expect(kk_number_to_primitive(value, 0, 2) == __kk_bignum_toLong(value))
        #expect(kk_number_to_primitive(value, 0, 3) == __kk_bignum_toInt(value))
        #expect(kk_number_to_primitive(value, 0, 4) == __kk_bignum_toShort(value))
        #expect(kk_number_to_primitive(value, 0, 5) == __kk_bignum_toByte(value))
        #expect(kk_number_to_primitive(value, 0, 6) == kk_int_to_char(__kk_bignum_toInt(value)))
    }

    private func makeBigDecimal(_ text: String) -> Int {
        var thrown = 0
        let raw = withFlatString(text) { data, length, byteCount, hash in
            __kk_string_toBigDecimal_flat(data, length, byteCount, hash, &thrown)
        }
        #expect(thrown == 0)
        return raw
    }

    /// KUU-4630: erased equality/hash must follow `BigDecimal.equals`
    /// (value and scale), not reference identity.
    @Test
    func testBigDecimalErasedEqualityAndHashUseValueAndScale() {
        let a = makeBigDecimal("1.10")
        let b = makeBigDecimal("1.10")
        let c = makeBigDecimal("1.1")
        #expect(a != b)
        #expect(runtimeValuesEqual(a, b))
        #expect(runtimeLookupValuesEqual(a, b))
        #expect(!runtimeValuesEqual(a, c))
        #expect(!runtimeValuesEqual(a, runtimeString("1.10")))
        #expect(!runtimeValuesEqual(runtimeString("1.10"), a))
        #expect(RuntimeElementKey(value: a) == RuntimeElementKey(value: b))
        #expect(RuntimeElementKey(value: a) != RuntimeElementKey(value: c))
        #expect(RuntimeElementKey(value: a).hashValue == RuntimeElementKey(value: b).hashValue)

        var thrown = 0
        let array = kk_array_new(2)
        _ = kk_array_set(array, 0, a, &thrown)
        _ = kk_array_set(array, 1, b, &thrown)
        #expect(thrown == 0)
        let set = kk_hash_set_of(array, 2)
        #expect(kk_set_size(set) == 1)
        #expect(kk_set_contains(set, makeBigDecimal("1.10")) != 0)
    }

    @Test
    func testBigDecimalAnyHashCodeMatchesJvm() {
        // JVM: BigDecimal("1.10").hashCode() == 31 * 110 + 2 == 3412
        let a = makeBigDecimal("1.10")
        let b = makeBigDecimal("1.10")
        #expect(a != b)
        #expect(kk_any_hashCode(a, 0) == 3412)
        #expect(kk_any_hashCode(a, 0) == kk_any_hashCode(b, 0))
        #expect(kk_any_hashCode(makeBigDecimal("1.1"), 0) == 31 * 11 + 1)
        #expect(kk_any_hashCode(makeBigDecimal("0"), 0) == 0)
        #expect(kk_any_hashCode(makeBigDecimal("0.00"), 0) == 2)
        #expect(kk_any_hashCode(makeBigDecimal("-1.10"), 0) == Int(Int32(truncatingIfNeeded: 31 * -110 + 2)))
        // Beyond 32 bits: unscaled 2^32 + 5 -> words [1, 5] -> 31 * 1 + 5 = 36 -> 31 * 36 + 0.
        #expect(kk_any_hashCode(makeBigDecimal("4294967301"), 0) == 31 * 36)
        // Beyond 64 bits: unscaled 2^64 -> words [1, 0, 0] -> 31 * 31 * 1 = 961 -> 31 * 961 + 0.
        #expect(kk_any_hashCode(makeBigDecimal("18446744073709551616"), 0) == 31 * 961)
    }

    @Test
    func testResultWrappingEqualBigDecimalsDeduplicatesInHashSet() {
        var thrown = 0
        let r1 = runtimeResultSuccess(makeBigDecimal("1.10"))
        let r2 = runtimeResultSuccess(makeBigDecimal("1.10"))
        #expect(runtimeValuesEqual(r1, r2))
        #expect(RuntimeElementKey(value: r1).hashValue == RuntimeElementKey(value: r2).hashValue)
        let array = kk_array_new(2)
        _ = kk_array_set(array, 0, r1, &thrown)
        _ = kk_array_set(array, 1, r2, &thrown)
        #expect(thrown == 0)
        let set = kk_hash_set_of(array, 2)
        #expect(kk_set_size(set) == 1)
        #expect(kk_set_contains(set, runtimeResultSuccess(makeBigDecimal("1.10"))) != 0)
    }
}
#endif
