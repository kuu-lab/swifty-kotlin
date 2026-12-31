#if canImport(Testing)
import Foundation
import Testing
@testable import Runtime

/// Documentation-derived conformance tests for Double/Float `toString()`.
///
/// Expected values are taken from Kotlin's documented behaviour (matching
/// java.lang.Double.toString / java.lang.Float.toString), where decimal
/// notation is used for magnitudes in `[1e-3, 1e7)` and scientific notation
/// (`d.dddEexp`) otherwise. These assertions are independent of kotlinc, so
/// they guard the runtime formatter in CI even without the diff harness.
@Suite
struct RuntimeFloatingPointToStringTests {
    @Test
    func testDoubleDecimalRange() {
        #expect(runtimeFormatFloatingPoint(0.0) == "0.0")
        #expect(runtimeFormatFloatingPoint(-0.0) == "-0.0")
        #expect(runtimeFormatFloatingPoint(1.0) == "1.0")
        #expect(runtimeFormatFloatingPoint(-1.0) == "-1.0")
        #expect(runtimeFormatFloatingPoint(100.0) == "100.0")
        #expect(runtimeFormatFloatingPoint(0.5) == "0.5")
        #expect(runtimeFormatFloatingPoint(0.1) == "0.1")
        #expect(runtimeFormatFloatingPoint(0.001) == "0.001")
        #expect(runtimeFormatFloatingPoint(9_999_999.0) == "9999999.0")
        #expect(runtimeFormatFloatingPoint(0.1 + 0.2) == "0.30000000000000004")
    }

    @Test
    func testDoubleShortestRoundTrip() {
        let cases: [(Double, String)] = [
            (2.718281828459045, "2.718281828459045"),
            (2.7182818284590455, "2.7182818284590455"),
            (-0.49999999999999983, "-0.49999999999999983"),
            (0.10000000000000002, "0.10000000000000002"),
            (1.2345678901234567, "1.2345678901234567"),
            (1.2345678901234567e20, "1.2345678901234567E20"),
            (1.2345678901234567e-20, "1.2345678901234567E-20"),
            (Double.leastNormalMagnitude, "2.2250738585072014E-308"),
        ]
        for (value, expected) in cases {
            let rendered = runtimeFormatFloatingPoint(value)
            #expect(rendered == expected)
            #expect(Double(rendered)?.bitPattern == value.bitPattern)
        }
        #expect(Double("2.718281828459045")?.bitPattern == 0x4005_BF0A_8B14_5769)
        #expect(Double("2.7182818284590455")?.bitPattern == 0x4005_BF0A_8B14_576A)
    }

    @Test
    func testDoubleScientificRange() {
        // |x| < 1e-3 or >= 1e7 switches to scientific notation.
        #expect(runtimeFormatFloatingPoint(0.0001) == "1.0E-4")
        #expect(runtimeFormatFloatingPoint(1.0e7) == "1.0E7")
        #expect(runtimeFormatFloatingPoint(10_000_000.0) == "1.0E7")
        #expect(runtimeFormatFloatingPoint(123_456_789.0) == "1.23456789E8")
        #expect(runtimeFormatFloatingPoint(1.0e20) == "1.0E20")
        #expect(runtimeFormatFloatingPoint(1.0e-20) == "1.0E-20")
        #expect(runtimeFormatFloatingPoint(Double.greatestFiniteMagnitude) == "1.7976931348623157E308")
    }

    // Actual pinned Kotlin/JVM 2.4.20 java.util.Formatter(Locale.ROOT) oracle.
    @Test(arguments: [
        (1234.5, "%.0e", "1e+03"), (1234.5, "%#.0e", "1.e+03"), (1234.5, "%.2E", "1.23E+03"),
        (-0.00001234, "%.1g", "-1e-05"), (0.00001234, "%+.1G", "+1E-05"),
        (999999.5, "%.6g", "1.00000e+06"), (0.0001, "%.6g", "0.000100000"), (0.00001, "%.6g", "1.00000e-05"),
        (9.995, "%.2e", "1.00e+01"), (-1234.5, "%.3g", "-1.23e+03"), (-0.0, "%.0e", "-0e+00"),
        (0.0, "%#.0E", "0.E+00"), (0.0, "%.1g", "0"), (9.9, "%.1g", "1e+01"),
        (1e-100, "%.1e", "1.0e-100"), (-1e100, "%.1G", "-1E+100"),
    ])
    func scientificFormatterPreservesMantissaAndMarker(value: Double, template: String, expected: String) {
        let raw = kk_box_double_nonnull(kk_double_to_bits(value))
        let valueRoot = RuntimeGCRootedValue(raw)
        let args = runtimeMakeArrayRaw([raw])
        let argsRoot = RuntimeGCRootedValue(args)
        let locale = RuntimeTests.makeLocale(language: "en", country: "US")
        let localeRoot = RuntimeGCRootedValue(locale)
        defer { withExtendedLifetime([valueRoot, argsRoot, localeRoot]) {} }
        withRuntimeTestRegisteredFlatString(template) { data, length, byteCount, hash in
            var outLength = 0, outByteCount = 0, outHash = 0, thrown = 999
            let result = __kk_string_format_locale_flat(locale, data, length, byteCount, hash, args,
                &outLength, &outByteCount, &outHash, &thrown)
            #expect(thrown == 0 && result != nil)
            #expect(runtimeStringFromFlatFields(data: result.map { UnsafePointer($0) },
                length: outLength, byteCount: outByteCount, hash: outHash) == expected)
        }
    }

    @Test
    func finiteScientificExponentsUseCanonicalSignedDecimalSpelling() throws {
        for exponent in [-300, -100, -99, -10, -9, -8, 20, 100, 300] {
            let value = try #require(Double("1e\(exponent)"))
            #expect(runtimeFormatFloatingPoint(value) == "1.0E\(exponent)")
            #expect(runtimeFormatFloatingPoint(-value) == "-1.0E\(exponent)")
        }
        for exponent in [-38, -30, -10, -9, -8, 20, 30, 38] {
            let value = try #require(Float("1e\(exponent)"))
            #expect(runtimeFormatFloatingPoint(value) == "1.0E\(exponent)")
            #expect(runtimeFormatFloatingPoint(-value) == "-1.0E\(exponent)")
        }
    }

    @Test
    func testScientificMantissaReusesSignAndFractionRules() {
        let doubles: [(Double, String)] = [
            (-12_300_000.0, "-1.23E7"), (-10_000_000.0, "-1.0E7"),
            (12_300_000.0, "1.23E7"), (-0.000125, "-1.25E-4"),
            (0.000125, "1.25E-4"), (-0.001, "-0.001"),
            (9_999_999.0, "9999999.0"), (-0.0, "-0.0"),
            (Double.leastNonzeroMagnitude, "4.9E-324"),
        ]
        for (value, expected) in doubles { #expect(runtimeFormatFloatingPoint(value) == expected) }
        let floats: [(Float, String)] = [
            (-12_300_000.0, "-1.23E7"), (-10_000_000.0, "-1.0E7"),
            (12_300_000.0, "1.23E7"), (-0.000125, "-1.25E-4"),
            (0.000125, "1.25E-4"), (-0.001, "-0.001"),
            (9_999_999.0, "9999999.0"), (-0.0, "-0.0"),
            (Float.leastNonzeroMagnitude, "1.4E-45"),
        ]
        for (value, expected) in floats { #expect(runtimeFormatFloatingPoint(value) == expected) }
    }

    @Test
    func testDoubleSpecialValues() {
        #expect(runtimeFormatFloatingPoint(Double.nan) == "NaN")
        #expect(runtimeFormatFloatingPoint(Double.infinity) == "Infinity")
        #expect(runtimeFormatFloatingPoint(-Double.infinity) == "-Infinity")
    }

    @Test
    func testDoubleMinValue() {
        // SPEC-NUM-0006: Java's FloatingDecimal emits "4.9E-324", not Swift/Ryu's "5.0E-324".
        #expect(runtimeFormatFloatingPoint(Double.leastNonzeroMagnitude) == "4.9E-324")
        #expect(runtimeFormatFloatingPoint(-Double.leastNonzeroMagnitude) == "-4.9E-324")
    }

    @Test
    func testSmallSubnormalsUseClosestTwoDigitDecimal() {
        // JDK 19+ widens a one-digit shortest decimal to the closest one- or
        // two-digit decimal; Ryu alone prints 1e-323 / 3e-45 for these.
        let doubles: [(Double, String)] = [
            (8 * Double.leastNonzeroMagnitude, "4.0E-323"),
            (10 * Double.leastNonzeroMagnitude, "4.9E-323"),
            (20 * Double.leastNonzeroMagnitude, "9.9E-323"),
            (21 * Double.leastNonzeroMagnitude, "1.04E-322"),
        ]
        for (value, expected) in doubles {
            #expect(runtimeFormatFloatingPoint(value) == expected)
        }
        let floats: [(Float, String)] = [
            (5 * Float.leastNonzeroMagnitude, "7.0E-45"),
            (7 * Float.leastNonzeroMagnitude, "9.8E-45"),
            (8 * Float.leastNonzeroMagnitude, "1.1E-44"),
            (21 * Float.leastNonzeroMagnitude, "2.9E-44"),
            (71 * Float.leastNonzeroMagnitude, "9.9E-44"),
            (-3 * Float.leastNonzeroMagnitude, "-4.2E-45"),
        ]
        for (value, expected) in floats {
            #expect(runtimeFormatFloatingPoint(value) == expected)
        }
    }

    @Test
    func testFloatDecimalRange() {
        #expect(runtimeFormatFloatingPoint(Float(0.0)) == "0.0")
        #expect(runtimeFormatFloatingPoint(Float(-0.0)) == "-0.0")
        #expect(runtimeFormatFloatingPoint(Float(1.0)) == "1.0")
        #expect(runtimeFormatFloatingPoint(Float(100.0)) == "100.0")
        #expect(runtimeFormatFloatingPoint(Float(0.1)) == "0.1")
        #expect(runtimeFormatFloatingPoint(Float(0.001)) == "0.001")
        #expect(runtimeFormatFloatingPoint(Float(9_999_999.0)) == "9999999.0")
    }

    @Test
    func testFloatScientificRange() {
        // Float must use the same 1e-3 / 1e7 thresholds as Double; Swift's
        // String(describing:) keeps these in fixed notation, so the formatter
        // is responsible for switching to scientific form.
        #expect(runtimeFormatFloatingPoint(Float(0.0001)) == "1.0E-4")
        #expect(runtimeFormatFloatingPoint(Float(1.0e7)) == "1.0E7")
        #expect(runtimeFormatFloatingPoint(Float(10_000_000.0)) == "1.0E7")
        #expect(runtimeFormatFloatingPoint(Float.greatestFiniteMagnitude) == "3.4028235E38")
    }

    /// BUG-157: values whose Float shortest round-trip form is one digit
    /// shorter than the legacy (pre-JDK 19) FloatingDecimal rendering.
    /// JDK 19+ (JDK-4511638) prints the shortest form, which is what the
    /// runtime must emit: 1.2345679E8, not 1.23456792E8.
    @Test
    func testFloatShortestRoundTrip() {
        #expect(runtimeFormatFloatingPoint(Float(123_456_790.0)) == "1.2345679E8")
        #expect(runtimeFormatFloatingPoint(Float(Int32.max)) == "2.1474836E9")
        #expect(runtimeFormatFloatingPoint(Float(1234.5677)) == "1234.5677")
        // Each rendering must parse back to the same bit pattern.
        #expect(Float("1.2345679E8") == Float(123_456_790.0))
        #expect(Float("2.1474836E9") == Float(Int32.max))
    }

    @Test
    func testFloatSpecialValues() {
        #expect(runtimeFormatFloatingPoint(Float.nan) == "NaN")
        #expect(runtimeFormatFloatingPoint(Float.infinity) == "Infinity")
        #expect(runtimeFormatFloatingPoint(-Float.infinity) == "-Infinity")
    }

    @Test
    func testFloatMinValue() {
        // SPEC-NUM-0006: Java's FloatingDecimal emits "1.4E-45", not Swift/Ryu's "1.0E-45".
        #expect(runtimeFormatFloatingPoint(Float.leastNonzeroMagnitude) == "1.4E-45")
        #expect(runtimeFormatFloatingPoint(-Float.leastNonzeroMagnitude) == "-1.4E-45")
    }

    /// JDK-19+ selection rule: when a length-1 decimal round-trips, Java
    /// still emits the closest decimal among all length-1-or-2 candidates,
    /// not the globally shortest one Ryu picks (e.g. `3e-45` -> `2.8E-45`).
    @Test
    func testDenormalTwoDigitSelection() {
        #expect(runtimeFormatFloatingPoint(Double(bitPattern: 2)) == "9.9E-324")
        #expect(runtimeFormatFloatingPoint(Double(bitPattern: 3)) == "1.5E-323")
        #expect(runtimeFormatFloatingPoint(Double(bitPattern: 4)) == "2.0E-323")
        #expect(runtimeFormatFloatingPoint(Double(bitPattern: 6)) == "3.0E-323")
        #expect(runtimeFormatFloatingPoint(-Double(bitPattern: 2)) == "-9.9E-324")
        #expect(runtimeFormatFloatingPoint(Float(bitPattern: 2)) == "2.8E-45")
        #expect(runtimeFormatFloatingPoint(Float(bitPattern: 3)) == "4.2E-45")
        #expect(runtimeFormatFloatingPoint(Float(bitPattern: 4)) == "5.6E-45")
        #expect(runtimeFormatFloatingPoint(Float(bitPattern: 6)) == "8.4E-45")
        #expect(runtimeFormatFloatingPoint(-Float(bitPattern: 2)) == "-2.8E-45")
    }
}
#endif

#if canImport(Testing)
@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeFloatingPointArrayToStringTests {
    // KUU-4436: DoubleArray/FloatArray do not override Any.toString() on the
    // JVM, so every Any-context render spells the `[D@hash`/`[F@hash`
    // identity. Element-list rendering belongs to contentToString /
    // contentDeepToString, which keep their own paths.

    @Test
    func doubleArrayRendersIdentityAcrossAnyContexts() {
        let values: [Double] = [1.0, 2.5, -0.5, 0.0, -0.0, .nan, .infinity, -.infinity, .leastNonzeroMagnitude]
        let array = makeArray(values.map { Int(bitPattern: UInt($0.bitPattern)) }, type: "kotlin.DoubleArray")
        expectRendering(array, runtimeArrayIdentityToString(array))
        let copy = __kk_array_copyOf(array)
        expectRendering(copy, runtimeArrayIdentityToString(copy))
        #expect(extractString(from: __kk_array_contentDeepToString(array)) == "[1.0, 2.5, -0.5, 0.0, -0.0, NaN, Infinity, -Infinity, 4.9E-324]")
    }

    @Test
    func floatArrayRendersIdentityAcrossAnyContexts() {
        let values: [Float] = [1.0, 2.5, -0.5, 0.0, -0.0, .nan, .infinity, -.infinity, .leastNonzeroMagnitude]
        let array = makeArray(values.map { Int($0.bitPattern) }, type: "kotlin.FloatArray")
        expectRendering(array, runtimeArrayIdentityToString(array))
        let copy = __kk_array_copyOf(array)
        expectRendering(copy, runtimeArrayIdentityToString(copy))
        #expect(extractString(from: __kk_array_contentDeepToString(array)) == "[1.0, 2.5, -0.5, 0.0, -0.0, NaN, Infinity, -Infinity, 1.4E-45]")
    }

    @Test(arguments: ["kotlin.DoubleArray", "kotlin.FloatArray"])
    func emptyAndZeroInitializedArraysRenderIdentity(type: String) {
        let empty = makeArray([], type: type)
        expectRendering(empty, runtimeArrayIdentityToString(empty))
        #expect(extractString(from: __kk_array_contentDeepToString(empty)) == "[]")
        let zeros = makeArray([0, 0], type: type)
        expectRendering(zeros, runtimeArrayIdentityToString(zeros))
        #expect(extractString(from: __kk_array_contentDeepToString(zeros)) == "[0.0, 0.0]")
    }

    @Test
    func nestedArraysAndCollectionsRenderFloatingPointElementsByIdentity() {
        let doubles = makeArray([Int(bitPattern: UInt(Double(1.0).bitPattern))], type: "kotlin.DoubleArray")
        let floats = makeArray([Int(Float(2.5).bitPattern)], type: "kotlin.FloatArray")
        let nested = makeArray([doubles, floats], type: "kotlin.Array")
        expectRendering(nested, runtimeArrayIdentityToString(nested))
        #expect(extractString(from: __kk_array_contentDeepToString(nested)) == "[[1.0], [2.5]]")

        let list = registerRuntimeObject(RuntimeListBox(elements: [doubles, floats]))
        expectRendering(
            list,
            "[\(runtimeArrayIdentityToString(doubles)), \(runtimeArrayIdentityToString(floats))]"
        )
    }

    @Test
    func integerArraysAreNotReinterpretedAsFloatingPoint() {
        for type in ["kotlin.IntArray", "kotlin.LongArray", "kotlin.Array"] {
            let array = makeArray([1065353216, -1], type: type)
            expectRendering(array, runtimeArrayIdentityToString(array))
        }
    }

    private func makeArray(_ elements: [Int], type: String) -> Int {
        let box = RuntimeArrayBox(length: elements.count)
        box.elements = elements
        let raw = registerRuntimeObject(box)
        runtimeRegisterArrayType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: type))
        return raw
    }

    private func expectRendering(_ raw: Int, _ expected: String) {
        #expect(runtimeElementToString(raw) == expected)
        #expect(runtimeRenderAnyForPrint(raw) == expected)
        #expect(extractString(from: kk_any_to_string(raw, 0)) == expected)
        #expect(extractString(from: kk_any_to_string_nullable(raw, 0)) == expected)
    }
}
@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeNullableNumericRenderingTests {
    @Test
    func nullableTagsPreserveSentinelAndBoxedPayloads() {
        func expectRendering(_ raw: Int, _ tag: Int, _ expected: String) {
            #expect(extractString(from: kk_any_to_string_nullable(raw, tag)) == expected)
        }
        func expectBoxed(_ raw: Int, _ tag: Int, _ expected: String) {
            let root = RuntimeGCRootedValue(raw)
            defer { withExtendedLifetime(root) {} }
            #expect(raw != runtimeNullSentinelInt)
            #expect(runtimeStorage.withGCLock { $0.objectPointers.contains(UInt(bitPattern: raw)) })
            expectRendering(raw, tag, expected)
        }
        for tag in [5, 6, 7, (1 << 32) | 5, (1 << 32) | 6, (1 << 32) | 7] {
            expectRendering(runtimeNullSentinelInt, tag, "null")
        }
        #expect(extractString(from: kk_any_to_string(runtimeNullSentinelInt, 6)) == "-0.0")
        #expect(extractString(from: kk_any_to_string(runtimeNullSentinelInt, 7)) == "9223372036854775808")
        expectRendering(kk_float_to_bits(-0.0), 5, "-0.0")
        expectRendering(kk_float_to_bits(Float(bitPattern: 0x7FC0_0001)), 5, "NaN")
        expectRendering(kk_double_to_bits(3.5), 6, "3.5")
        expectRendering(kk_double_to_bits(Double(bitPattern: 0x7FF8_0000_0000_0001)), 6, "NaN")
        expectRendering(-1, 7, "18446744073709551615")
        expectBoxed(kk_box_float(kk_float_to_bits(-0.0)), 5, "-0.0")
        expectBoxed(kk_box_float(kk_float_to_bits(.nan)), 5, "NaN")
        expectBoxed(kk_box_double_nonnull(runtimeNullSentinelInt), 6, "-0.0")
        expectBoxed(kk_box_double_nonnull(kk_double_to_bits(.nan)), 6, "NaN")
        expectBoxed(kk_box_ulong_nonnull(runtimeNullSentinelInt), 7, "9223372036854775808")
        expectBoxed(registerRuntimeObject(RuntimeDoubleBox(-0.0)), 6, "-0.0")
        expectBoxed(registerRuntimeObject(RuntimeLongBox(runtimeNullSentinelInt)), 7, "9223372036854775808")
        #expect(!runtimeStorage.withGCLock { $0.objectPointers.contains(UInt(bitPattern: runtimeNullSentinelInt)) })
        expectRendering(runtimeNullSentinelInt, 0, "null")
        expectRendering(42, 14, "42")
    }

    @Test
    func checkedOverridePreservesPointerNullFallbackAndFailure() throws {
        let raw = kk_object_new(3, 0)
        let text = runtimeMakeStringRaw("source override")
        let failure = runtimeAllocateIllegalStateException(message: "source override failure")
        let roots = [raw, text, failure].map(RuntimeGCRootedValue.init)
        defer { withExtendedLifetime(roots) {} }
        let box = try #require(resolveRuntimeHandle(raw, as: RuntimeObjectBox.self))
        let override: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, thrown in
            guard let box = resolveRuntimeHandle(receiver, as: RuntimeObjectBox.self) else { return 0 }
            box.elements[2] += 1
            thrown?.pointee = box.elements[1]
            return box.elements[0]
        }
        _ = kk_object_register_any_to_string(raw, unsafeBitCast(override, to: Int.self))
        box.elements[0] = text
        var thrown = 123
        #expect(Int(bitPattern: __kk_any_to_string_throwing(raw, 1, &thrown)) == text)
        #expect(thrown == 0 && box.elements[2] == 1)
        #expect(Int(bitPattern: __kk_any_to_string_throwing(raw, 1, nil)) == text)
        #expect(box.elements[2] == 2)

        box.elements[0] = runtimeNullSentinelInt
        thrown = 123
        #expect(extractString(from: __kk_any_to_string_throwing(raw, 1, &thrown)) == "null")
        #expect(thrown == 0 && box.elements[2] == 3)
        box.elements[0] = 0
        box.elements[2] = 0
        let fallback = extractString(from: kk_any_to_string(raw, 1))
        let fallbackCalls = box.elements[2]
        box.elements[2] = 0
        thrown = 123
        #expect(extractString(from: __kk_any_to_string_throwing(raw, 1, &thrown)) == fallback)
        #expect(thrown == 0 && box.elements[2] == fallbackCalls + 1)

        box.elements[0] = text
        box.elements[1] = failure
        box.elements[2] = 0
        thrown = 123
        #expect(extractString(from: __kk_any_to_string_throwing(raw, 1, &thrown)) == "")
        #expect(thrown == failure && box.elements[2] == 1)
    }
}

#endif
