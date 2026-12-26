#if canImport(Testing)
import Testing
@testable import Runtime

// MARK: - Floating-point bits, boxing, and ordering

/// Tests for the floating-point bit-pattern bridges.
///
/// Float values cross the C ABI as a zero-extended 32-bit pattern, while Kotlin
/// `Int` is transported sign-extended. The bridges must therefore sign-extend on
/// the way out and re-widen on the way in, otherwise `(-1.0f).toRawBits()` is
/// observed as a positive value and sign-bit checks such as `toRawBits() < 0`
/// silently break.
@Suite
struct RuntimeFloatBitsTests {

    private static func abiBits(_ value: Float) -> Int {
        Int(UInt32(value.bitPattern))
    }

    @Test
    func testToRawBitsSignExtendsNegativeFloats() {
        #expect(__kk_float_toRawBits(Self.abiBits(-1.0)) == Int(Int32(bitPattern: 0xBF80_0000)))
        #expect(__kk_float_toRawBits(Self.abiBits(-0.0)) == Int(Int32(bitPattern: 0x8000_0000)))
        #expect(__kk_float_toRawBits(Self.abiBits(-1.0)) < 0)
        #expect(__kk_float_toRawBits(Self.abiBits(-0.0)) < 0)
    }

    @Test
    func testToRawBitsKeepsPositiveFloatsUnchanged() {
        #expect(__kk_float_toRawBits(Self.abiBits(1.0)) == 1_065_353_216)
        #expect(__kk_float_toRawBits(Self.abiBits(0.0)) == 0)
    }

    @Test
    func testToBitsSignExtendsAndCanonicalizesNaN() {
        #expect(__kk_float_toBits(Self.abiBits(-1.0)) == Int(Int32(bitPattern: 0xBF80_0000)))
        #expect(__kk_float_toBits(Self.abiBits(1.0)) == 1_065_353_216)
        #expect(__kk_float_toBits(Self.abiBits(Float.nan)) == 0x7FC0_0000)
    }

    @Test
    func testFromBitsRoundTripsNegativeFloats() {
        for value in [-1.0 as Float, -0.0, 0.0, 1.0, Float.infinity, -Float.infinity] {
            let raw = __kk_float_toRawBits(Self.abiBits(value))
            #expect(__kk_float_fromBits(raw) == Self.abiBits(value))
        }
    }

    @Test
    func testFromBitsPreservesFloatBoxEqualityForNegativeBits() {
        let raw = __kk_float_fromBits(Int(Int32(bitPattern: 0xBF80_0000)))
        let boxed = kk_box_float(raw)
        #expect(runtimeValuesEqual(boxed, raw))
    }

    @Test
    func testFloatNaNPayloadRawAndCanonicalBitsDiffer() {
        let payload = Int(Int32(bitPattern: 0x7F80_0123))
        #expect(__kk_float_toRawBits(payload) == payload)
        #expect(__kk_float_toBits(payload) == Int(Int32(bitPattern: 0x7FC0_0000)))
        #expect(__kk_float_fromBits(payload) == Int(UInt32(bitPattern: 0x7F80_0123)))
    }

    @Test
    func testDoublePreservesSignedZeroInfinityAndNaNPayload() {
        let negativeZero = Int(bitPattern: UInt(0x8000_0000_0000_0000 as UInt64))
        let positiveInfinity = Int(bitPattern: UInt(0x7FF0_0000_0000_0000 as UInt64))
        let payload = Int(bitPattern: UInt(0x7FF0_0000_0000_0123 as UInt64))

        #expect(__kk_double_toRawBits(negativeZero) == negativeZero)
        #expect(__kk_double_toRawBits(positiveInfinity) == positiveInfinity)
        #expect(__kk_double_toRawBits(payload) == payload)
        #expect(__kk_double_toBits(payload) == Int(bitPattern: UInt(0x7FF8_0000_0000_0000 as UInt64)))
    }

    @Test
    func testDoubleFromBitsIsIdentity() {
        let negativeZero = Int(bitPattern: UInt(0x8000_0000_0000_0000 as UInt64))
        let payload = Int(bitPattern: UInt(0x7FF0_0000_0000_0123 as UInt64))

        #expect(__kk_double_fromBits(negativeZero) == negativeZero)
        #expect(__kk_double_fromBits(payload) == payload)
    }
}

/// BUG-203: a boxed `Double` holding `-0.0` must stay distinguishable from
/// `null`. `-0.0`'s IEEE754 bit pattern is `runtimeNullSentinelInt`
/// (`Int64.min`), so the null-checking `kk_box_double` reports it as null;
/// statically non-null sources route to `kk_box_double_nonnull` instead.
@Suite
struct RuntimeBoxedDoubleSignedZeroTests {
    private func bits(_ value: Double) -> Int {
        Int(bitPattern: UInt(truncatingIfNeeded: value.bitPattern))
    }

    @Test
    func testNonNullDoubleUnboxingPreservesRawAndBoxedBits() {
        for value in [-0.0, 0.0, 1.5, -3.25, Double.infinity, -Double.infinity, Double.nan] {
            let raw = bits(value)
            #expect(kk_unbox_double(raw) == raw)
            #expect(kk_unbox_double_nonnull(raw) == raw)
            #expect(kk_unbox_double_nonnull_static(raw) == raw)
            for boxed in [kk_box_double_nonnull(raw), kk_box_double_nonnull_static(raw)] {
                #expect(kk_unbox_double(boxed) == raw)
                #expect(kk_unbox_double_nonnull(boxed) == raw)
                #expect(kk_unbox_double_nonnull_static(boxed) == raw)
            }
        }
        // Legacy unboxing must also preserve a raw -0.0 word; its bits
        // cannot be distinguished from the nullable sentinel at this boundary.
        #expect(kk_unbox_double(runtimeNullSentinelInt) == runtimeNullSentinelInt)
        #expect(kk_unbox_double_static(runtimeNullSentinelInt) == runtimeNullSentinelInt)
    }

    @Test
    func testBoxDoubleNonNullPreservesNegativeZero() {
        let boxed = kk_box_double_nonnull(bits(-0.0))
        #expect(boxed != runtimeNullSentinelInt)
        let unboxed = kk_unbox_double(boxed)
        #expect(unboxed == bits(-0.0))
        #expect(Double(bitPattern: UInt64(bitPattern: Int64(unboxed))).sign == .minus)
    }

    @Test
    func testBoxDoubleNonNullRoundTripsOrdinaryValues() {
        for value in [0.0, 1.5, -3.25, Double.infinity] {
            let boxed = kk_box_double_nonnull(bits(value))
            #expect(kk_unbox_double(boxed) == bits(value))
        }
    }

    @Test
    func testBoxDoubleKeepsNullSentinelForNullableSources() {
        #expect(kk_box_double(runtimeNullSentinelInt) == runtimeNullSentinelInt)
    }

    @Test
    func testBoxDoublePassesThroughAlreadyBoxedValue() {
        let boxed = kk_box_double_nonnull(bits(2.5))
        #expect(kk_box_double(boxed) == boxed)
    }

    @Test
    func testBoxedDoubleEqualsRawDoubleWord() {
        let boxed = kk_box_double_nonnull(bits(1.5))
        #expect(runtimeValuesEqual(boxed, bits(1.5)))
        #expect(!runtimeValuesEqual(boxed, bits(2.5)))
        #expect(!runtimeValuesEqual(kk_box_double_nonnull(bits(0.0)), bits(-0.0)))
    }

    @Test
    func testBoxedDoubleEqualityCanonicalizesNaNAndPreservesSignedZero() {
        let negativeZero = kk_box_double_nonnull(bits(-0.0))
        let positiveZero = kk_box_double_nonnull(bits(0.0))
        let canonicalNaN = kk_box_double_nonnull(bits(Double.nan))
        let positivePayloadNaN = kk_box_double_nonnull(Int(bitPattern: UInt(0x7ff8_0000_0000_0001)))
        let negativePayloadNaN = kk_box_double_nonnull(Int(bitPattern: UInt(0xfff8_0000_0000_0042)))

        #expect(!runtimeValuesEqual(negativeZero, positiveZero))
        #expect(runtimeValuesEqual(canonicalNaN, positivePayloadNaN))
        #expect(runtimeValuesEqual(canonicalNaN, negativePayloadNaN))
        #expect(runtimeValuesEqual(positivePayloadNaN, bits(Double(bitPattern: 0xfff8_0000_0000_0042))))
        #expect(runtimeValuesEqual(negativeZero, kk_box_double_nonnull(bits(-0.0))))
    }

    @Test
    func testBoxedFloatEqualityCanonicalizesNaNPayloads() {
        let firstNaN = kk_box_float(0x7fc0_0001)
        let secondNaN = kk_box_float(Int(Int32(bitPattern: 0xffc0_0042)))
        let rawNegativeNaN = Int(Int32(bitPattern: 0xffc0_0042))

        #expect(runtimeValuesEqual(firstNaN, secondNaN))
        #expect(runtimeValuesEqual(firstNaN, rawNegativeNaN))
        #expect(!runtimeValuesEqual(kk_box_float(Int(Int32.min)), kk_box_float(0)))
    }

    /// A bare `Int64.min` word reaching equality is treated as null, not as a
    /// raw `-0.0`: the ambiguity is resolved in the compiler instead, by
    /// boxing floating-point arguments at erased `T` parameters.
    @Test
    func testBoxedNegativeZeroIsNotEqualToNullSentinel() {
        let boxed = kk_box_double_nonnull(bits(-0.0))
        #expect(!runtimeValuesEqual(boxed, runtimeNullSentinelInt))
    }

    @Test
    func testDoubleArrayToListBoxesNegativeZeroElements() {
        let array = RuntimeArrayBox(length: 2)
        array.elements[0] = bits(-0.0)
        array.elements[1] = bits(1.0)
        let list = kk_doubleArray_toList(registerRuntimeObject(array))
        let elements = try? #require(runtimeListBox(from: list)).elements
        #expect(elements?.first != runtimeNullSentinelInt)
        #expect(elements.map { $0.map { kk_unbox_double($0) } } == [bits(-0.0), bits(1.0)])
    }

    @Test
    func testCharBooleanAndFloatArrayToListBoxElements() {
        let charArray = RuntimeArrayBox(length: 2)
        charArray.elements[0] = 97
        charArray.elements[1] = 90
        let charList = kk_charArray_toList(registerRuntimeObject(charArray))
        let charElements = runtimeListBox(from: charList)?.elements ?? []
        #expect(charElements.map(kk_unbox_char) == [97, 90])

        let booleanArray = RuntimeArrayBox(length: 2)
        booleanArray.elements[0] = 1
        booleanArray.elements[1] = 0
        let booleanList = kk_booleanArray_toList(registerRuntimeObject(booleanArray))
        let booleanElements = runtimeListBox(from: booleanList)?.elements ?? []
        #expect(booleanElements.map(kk_unbox_bool) == [1, 0])

        let floatArray = RuntimeArrayBox(length: 2)
        floatArray.elements[0] = Int(Float(3.5).bitPattern)
        floatArray.elements[1] = Int(Float(-4.5).bitPattern)
        let floatList = kk_floatArray_toList(registerRuntimeObject(floatArray))
        let floatElements = runtimeListBox(from: floatList)?.elements ?? []
        #expect(floatElements.map(kk_unbox_float) == [Int(Float(3.5).bitPattern), Int(Float(-4.5).bitPattern)])
    }
}

/// BUG-160: `Double`/`Float`.`compareTo` must follow the `Double.compare` /
/// `Float.compare` total order, where `-0.0` sorts before `0.0` (IEEE equality
/// treats them as equal).
@Suite
struct RuntimePrimitiveCompareToSignedZeroTests {
    private static let doubleKind: Int32 = 7
    private static let floatKind: Int32 = 6

    private func compareDoubles(_ lhs: Double, _ rhs: Double) -> Int {
        kk_primitive_compareTo(kk_double_to_bits(lhs), kk_double_to_bits(rhs), Self.doubleKind)
    }

    private func compareFloats(_ lhs: Float, _ rhs: Float) -> Int {
        kk_primitive_compareTo(kk_float_to_bits(lhs), kk_float_to_bits(rhs), Self.floatKind)
    }

    @Test
    func testDoubleSignedZeroTotalOrder() {
        #expect(compareDoubles(-0.0, 0.0) == -1)
        #expect(compareDoubles(0.0, -0.0) == 1)
        #expect(compareDoubles(0.0, 0.0) == 0)
        #expect(compareDoubles(-0.0, -0.0) == 0)
    }

    @Test
    func testFloatSignedZeroTotalOrder() {
        #expect(compareFloats(-0.0, 0.0) == -1)
        #expect(compareFloats(0.0, -0.0) == 1)
        #expect(compareFloats(0.0, 0.0) == 0)
        #expect(compareFloats(-0.0, -0.0) == 0)
    }

    @Test
    func testNonZeroAndNaNOrderingUnchanged() {
        #expect(compareDoubles(-1.0, 0.0) == -1)
        #expect(compareDoubles(1.0, -0.0) == 1)
        #expect(compareDoubles(1.0, 1.0) == 0)
        #expect(compareDoubles(.nan, 0.0) == 1)
        #expect(compareDoubles(0.0, .nan) == -1)
        #expect(compareDoubles(.nan, .nan) == 0)
        #expect(compareDoubles(-.infinity, .infinity) == -1)
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeIntegralComparisonTests {
    @Test
    func primitiveCompareToPreservesSignedAndUnsignedExtrema() {
        let inputs: [(Int32, [Int])] = [
            (0, [Int(Int32.min), -1, 0, Int(Int32.max)]),
            (1, [Int.min, -1, 0, Int.max]),
            (2, [0, 1, Int(UInt32.max)]),
            (3, [0, Int.min, Int(bitPattern: UInt.max)]),
        ]
        for (kind, values) in inputs {
            for (i, lhs) in values.enumerated() {
                for (j, rhs) in values.enumerated() {
                    #expect(kk_primitive_compareTo(lhs, rhs, kind) == (i == j ? 0 : i < j ? -1 : 1))
                }
            }
        }
    }
    @Test
    func boxedScalarComparisonPreservesSignedAndUnsignedExtrema() {
        let signed = [Int.min, -1, 0, Int.max].map { kk_box_long_nonnull($0) }
        let unsigned = [0, Int.min, Int(bitPattern: UInt.max)].map { kk_box_ulong_nonnull($0) }
        for values in [signed, unsigned] {
            for (i, lhs) in values.enumerated() {
                for (j, rhs) in values.enumerated() {
                    #expect(runtimeCompareScalarValues(lhs, rhs) == (i == j ? 0 : i < j ? -1 : 1))
                }
            }
        }
        #expect(runtimeCompareScalarValues(signed[1], unsigned[1]) == -1)
        #expect(runtimeCompareScalarValues(unsigned[1], signed[1]) == 1)
    }
}

// MARK: - Unsigned ordering and rendering

/// Regression coverage for the ULong sign-misinterpretation bug found while
/// working on KSP-466 (kotlin.random.Random.nextULong()): values with the
/// high bit set (>= 2^63) were compared and stringified as if they were
/// signed Int64, because kk_op_lt/le/gt/ge and kk_any_to_string's default tag
/// both reinterpret the raw 64-bit container as signed. UInt/UByte/UShort are
/// always zero-extended into this container and so never exhibit the bug;
/// ULong is the one unsigned type that spans the full 64 bits.
@Suite
struct RuntimeUnsignedComparisonAndToStringTests {
    // A ULong whose bit pattern is negative when read as a signed Int64:
    // 17663719463477156090 as UInt64 == -783024610232395526 as Int64.
    private let highBitSet = Int(bitPattern: 17_663_719_463_477_156_090 as UInt)
    private let small = 5

    // MARK: - kk_op_u{lt,le,gt,ge}

    @Test
    func testUnsignedLessThanUsesFullBitWidth() {
        #expect(kk_op_ult(small, highBitSet) == 1)
        #expect(kk_op_ult(highBitSet, small) == 0)
        #expect(kk_op_ult(highBitSet, highBitSet) == 0)
    }

    @Test
    func testUnsignedLessOrEqualUsesFullBitWidth() {
        #expect(kk_op_ule(small, highBitSet) == 1)
        #expect(kk_op_ule(highBitSet, small) == 0)
        #expect(kk_op_ule(highBitSet, highBitSet) == 1)
    }

    @Test
    func testUnsignedGreaterThanUsesFullBitWidth() {
        #expect(kk_op_ugt(highBitSet, small) == 1)
        #expect(kk_op_ugt(small, highBitSet) == 0)
        #expect(kk_op_ugt(highBitSet, highBitSet) == 0)
    }

    @Test
    func testUnsignedGreaterOrEqualUsesFullBitWidth() {
        #expect(kk_op_uge(highBitSet, small) == 1)
        #expect(kk_op_uge(small, highBitSet) == 0)
        #expect(kk_op_uge(highBitSet, highBitSet) == 1)
        // Any ULong is always >= 0uL by definition.
        #expect(kk_op_uge(highBitSet, 0) == 1)
    }

    @Test
    func testUnsignedComparisonAgreesWithSignedForSmallValues() {
        // For values that fit the signed range, unsigned and signed ordering
        // must agree — the fix must not change behaviour for the common case.
        #expect(kk_op_ult(3, 5) == kk_op_lt(3, 5))
        #expect(kk_op_ule(3, 5) == kk_op_le(3, 5))
        #expect(kk_op_ugt(5, 3) == kk_op_gt(5, 3))
        #expect(kk_op_uge(5, 3) == kk_op_ge(5, 3))
    }

    @Test
    func testUnsignedComparisonAtMaxValue() {
        let maxULong = Int(bitPattern: UInt.max)
        #expect(kk_op_uge(maxULong, 0) == 1)
        #expect(kk_op_ugt(maxULong, highBitSet) == 1)
        #expect(kk_op_ult(maxULong, highBitSet) == 0)
    }

    // MARK: - kk_any_to_string tag 7 (ULong)

    @Test
    func testAnyToStringTag7RendersUnsignedDecimal() {
        let rendered = extractString(from: kk_any_to_string(highBitSet, 7))
        #expect(rendered == "17663719463477156090")
    }

    @Test
    func testAnyToStringTag7MatchesTag1ForSmallValues() {
        // Small values (that fit the signed range) must render identically
        // under both the generic (tag 1) and ULong-aware (tag 7) paths.
        let taggedAsInt = extractString(from: kk_any_to_string(small, 1))
        let taggedAsULong = extractString(from: kk_any_to_string(small, 7))
        #expect(taggedAsInt == taggedAsULong)
    }

    @Test
    func testAnyToStringTag7DoesNotCollideWithNullSentinel() {
        // 2^63 has the exact same 64-bit pattern as Int.min, which
        // kk_any_to_string uses as its "null" sentinel. Tag 7 must be decoded
        // before that check fires, or a perfectly valid ULong would print as
        // the string "null" instead of "9223372036854775808".
        let boundary = Int.min
        let rendered = extractString(from: kk_any_to_string(boundary, 7))
        #expect(rendered == "9223372036854775808")
    }

    @Test
    func testAnyToStringTag7RendersMaxValue() {
        let maxULong = Int(bitPattern: UInt.max)
        let rendered = extractString(from: kk_any_to_string(maxULong, 7))
        #expect(rendered == "18446744073709551615")
    }

    @Test
    func testAnyToStringTag1StillReportsNullForGenuineNullSentinel() {
        // Sanity check that the tag-7 fix did not disturb the existing
        // null-sentinel behaviour for the untagged/default (tag 1) path.
        let rendered = extractString(from: kk_any_to_string(runtimeNullSentinelInt, 1))
        #expect(rendered == "null")
    }
}

// MARK: - Floor division and remainder

@Suite
struct RuntimeNumericFloorDivTests {
    @Test
    func testSignedFloorDivMatchesKotlinSemantics() {
        #expect(kk_op_floor_div(7, 3, nil) == 2)
        #expect(kk_op_floor_div(-7, 3, nil) == -3)
        #expect(kk_op_floor_div(7, -3, nil) == -3)
        #expect(kk_op_floor_div(-7, -3, nil) == 2)
    }

    // PEC-NUM-0002: `5.floorDiv(0)` throws ArithmeticException("/ by zero").
    @Test
    func testFloorDivByZeroThrowsArithmeticException() {
        for floorDiv in [kk_op_floor_div, kk_op_lfloor_div] {
            var outThrown = 0
            let result = floorDiv(1, 0, &outThrown)
            #expect(result == 0)
            #expect(outThrown != 0)
        }
    }

    @Test
    func testLongFloorDivUsesSameRuntimeSemantics() {
        #expect(kk_op_lfloor_div(7, 3, nil) == 2)
        #expect(kk_op_lfloor_div(-7, 3, nil) == -3)
        #expect(kk_op_lfloor_div(7, -3, nil) == -3)
        #expect(kk_op_lfloor_div(-7, -3, nil) == 2)
        #expect(kk_op_lfloor_div(Int.min, -1, nil) == Int.min)
    }
}

@Suite
struct RuntimeNumericModTests {
    @Test
    func testSignedFloorModUsesKotlinRemainderSemantics() {
        #expect(kk_op_floor_mod(-7, 3, nil) == 2)
        #expect(kk_op_floor_mod(7, -3, nil) == -2)
        #expect(kk_op_floor_mod(-7, -3, nil) == -1)
        #expect(kk_op_floor_mod(Int.min, -1, nil) == 0)
    }

    @Test
    func testLongFloorModUsesKotlinRemainderSemantics() {
        #expect(kk_op_lfloor_mod(-7, 3, nil) == 2)
        #expect(kk_op_lfloor_mod(7, -3, nil) == -2)
        #expect(kk_op_lfloor_mod(-7, -3, nil) == -1)
        #expect(kk_op_lfloor_mod(Int.min, -1, nil) == 0)
    }

    // PEC-NUM-0002: `5.mod(0)` throws ArithmeticException("/ by zero").
    @Test
    func testFloorModByZeroThrowsArithmeticException() {
        for floorMod in [kk_op_floor_mod, kk_op_lfloor_mod] {
            var outThrown = 0
            let result = floorMod(5, 0, &outThrown)
            #expect(result == 0)
            #expect(outThrown != 0)
        }
    }

    @Test
    func testFloatingFloorModUsesDivisorSign() {
        #expect(doubleFromBits(kk_op_dfloor_mod(doubleToBits(-7.0), doubleToBits(3.0))) == 2.0)
        #expect(doubleFromBits(kk_op_dfloor_mod(doubleToBits(7.0), doubleToBits(-3.0))) == -2.0)
        #expect(doubleFromBits(kk_op_dfloor_mod(doubleToBits(-7.0), doubleToBits(-3.0))) == -1.0)

        #expect(floatFromBits(kk_op_ffloor_mod(floatToBits(-7.0), floatToBits(3.0))) == 2.0)
        #expect(floatFromBits(kk_op_ffloor_mod(floatToBits(7.0), floatToBits(-3.0))) == -2.0)
        #expect(floatFromBits(kk_op_ffloor_mod(floatToBits(-7.0), floatToBits(-3.0))) == -1.0)
    }

    private func doubleToBits(_ value: Double) -> Int {
        kk_double_to_bits(value)
    }

    private func doubleFromBits(_ raw: Int) -> Double {
        kk_bits_to_double(raw)
    }

    private func floatToBits(_ value: Float) -> Int {
        kk_float_to_bits(value)
    }

    private func floatFromBits(_ raw: Int) -> Float {
        kk_bits_to_float(raw)
    }
}
#endif
