#if canImport(Testing)
@testable import Runtime
import Testing

/// Regression coverage for KSP-466: kk_op_div/kk_op_mod perform plain signed
/// Int division/modulo, which is correct for Int/Long/UInt (UInt is always
/// zero-extended into the shared 64-bit container) but wrong for ULong once a
/// value's high bit is set (any ULong >= 2^63) — the same root-cause family as
/// the kk_op_lt/le/gt/ge sign-misinterpretation bug fixed for comparisons.
/// kk_op_udiv/kk_op_urem reinterpret both operands via UInt(bitPattern:) and
/// still throw ArithmeticException("/ by zero") via outThrown on zero divisor.
@Suite(.serialized)
struct RuntimeUnsignedDivisionAndModuloTests {
    // 17663719463477156090 as UInt64 == -783024610232395526 as Int64.
    private let highBitSet = Int(bitPattern: 17_663_719_463_477_156_090 as UInt)
    @Test func testUnsignedDivisionAgreesWithSignedForSmallValues() {
        var outThrownUnsigned = 0
        var outThrownSigned = 0
        #expect(
            kk_op_udiv(17, 5, &outThrownUnsigned) == kk_op_div(17, 5, &outThrownSigned)
        )
        #expect(outThrownUnsigned == 0)
        #expect(outThrownSigned == 0)
    }

    @Test func testUnsignedDivisionAtMaxValue() {
        var outThrown = 0
        let maxULong = Int(bitPattern: UInt.max)
        let quotient = kk_op_udiv(maxULong, highBitSet, &outThrown)
        #expect(outThrown == 0)
        #expect(UInt(bitPattern: quotient) == 1)
    }

    @Test func testUnsignedDivisionByZeroThrowsArithmeticException() {
        var outThrown = 0
        let result = kk_op_udiv(highBitSet, 0, &outThrown)
        #expect(result == 0)
        #expect(outThrown != 0)
    }

    // MARK: - kk_op_urem

    @Test func testUnsignedRemainderUsesFullBitWidth() {
        var outThrown = 0
        let remainder = kk_op_urem(highBitSet, 1000, &outThrown)
        #expect(outThrown == 0)
        #expect(UInt(bitPattern: remainder) == 90)
    }

    @Test func testUnsignedRemainderMatchesBugReportRepro() {
        // Bug report repro: big % 7uL must be in [0, 6]; the pre-fix signed path
        // produced 18446744073709551614 (UInt64.max - 1), clearly out of range.
        var outThrown = 0
        let remainder = kk_op_urem(highBitSet, 7, &outThrown)
        #expect(outThrown == 0)
        #expect(UInt(bitPattern: remainder) == 0)
    }

    @Test func testUnsignedRemainderAgreesWithSignedForSmallValues() {
        var outThrownUnsigned = 0
        var outThrownSigned = 0
        #expect(
            kk_op_urem(17, 5, &outThrownUnsigned) == kk_op_mod(17, 5, &outThrownSigned)
        )
        #expect(outThrownUnsigned == 0)
        #expect(outThrownSigned == 0)
    }

    @Test func testUnsignedRemainderByZeroThrowsArithmeticException() {
        var outThrown = 0
        let result = kk_op_urem(highBitSet, 0, &outThrown)
        #expect(result == 0)
        #expect(outThrown != 0)
    }

    // MARK: - No INT_MIN/-1 special case for unsigned (unlike kk_op_div/kk_op_mod)

    @Test func testUnsignedDivisionAndModuloAtIntMinBitPattern() {
        // Int.min's bit pattern is 2^63 as ULong -- signed division of Int.min / -1
        // overflows and must special-case, but unsigned division has no such case:
        // 2^63 / (2^64 - 1) is simply 0, and 2^63 % (2^64 - 1) is simply 2^63.
        var outThrownDiv = 0
        var outThrownRem = 0
        let quotient = kk_op_udiv(Int.min, -1, &outThrownDiv)
        let remainder = kk_op_urem(Int.min, -1, &outThrownRem)
        #expect(outThrownDiv == 0)
        #expect(outThrownRem == 0)
        #expect(quotient == 0)
        #expect(UInt(bitPattern: remainder) == UInt(bitPattern: Int.min))
    }

    @Test(arguments: Array(0..<8))
    func testIntegerDivisionBridgeGuardAndArithmetic(operation: Int) throws {
        let operations: [(Int, Int, UnsafeMutablePointer<Int>?) -> Int] = [
            kk_op_div, kk_op_mod, kk_op_udiv, kk_op_urem,
            kk_op_floor_div, kk_op_lfloor_div, kk_op_floor_mod, kk_op_lfloor_mod,
        ]
        let apply = operations[operation]
        let positive = [3, 2, 3, 2, 3, 3, 2, 2]
        let negative = [-2, -1, 6148914691236517203, 0, -3, -3, 2, 2]
        let overflow = [Int.min, 0, 0, Int.min, Int.min, Int.min, 0, 0]
        var thrown = 123
        #expect(apply(17, 5, &thrown) == positive[operation])
        #expect(thrown == 0)
        #expect(apply(-7, 3, &thrown) == negative[operation])
        #expect(thrown == 0)
        #expect(apply(Int.min, -1, &thrown) == overflow[operation])
        #expect(thrown == 0)

        thrown = 123
        #expect(apply(Int.min, 0, &thrown) == 0)
        let exception = try #require(runtimeThrowableBox(from: thrown))
        #expect(exception is RuntimeArithmeticExceptionBox)
        #expect(exception.exceptionFQName == "kotlin.ArithmeticException")
        #expect(exception.message == "/ by zero")
        #expect(apply(17, 5, &thrown) == positive[operation])
        #expect(thrown == 0)
        let objects = runtimeStorage.withGCLock { $0.objectPointers.count }
        #expect(apply(17, 0, nil) == 0)
        #expect(runtimeStorage.withGCLock { $0.objectPointers.count } == objects)
        #expect(apply(17, 5, nil) == positive[operation])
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

@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.metadataOnly))
struct RuntimeBuiltinMixedComparisonTests {
    @Test func integralReceiversCompareToFloatingSpecialValues() throws {
        for receiverType in [RuntimeTypeTokenEncoding.intBase, RuntimeTypeTokenEncoding.longBase] {
            let receiverClass = __kk_kclass_create(Int(receiverType), 0)
            let receiver = receiverType == RuntimeTypeTokenEncoding.intBase ? kk_box_int(0) : kk_box_long(0)
            let functions = try #require(runtimeListBox(from: __kk_kclass_member_functions(receiverClass))?.elements)
            for operandType in [RuntimeTypeTokenEncoding.floatBase, RuntimeTypeTokenEncoding.doubleBase] {
                let operandClass = __kk_kclass_create(Int(operandType), 0)
                let compare = try #require(functions.first { function in
                    guard runtimeStringFromRaw(__kk_kcallable_get_name(function)) == "compareTo",
                          let parameters = runtimeListBox(from: __kk_kcallable_get_metadata(function, 0))?.elements,
                          parameters.count == 2 else { return false }
                    return __kk_ktype_classifier(__kk_kparameter_get_type(parameters[1])) == operandClass
                })
                for (value, expected) in [(Double.nan, -1), (-0.0, 1), (0.0, 0), (-1.0, 1), (1.0, -1)] {
                    let operand = operandType == RuntimeTypeTokenEncoding.floatBase
                        ? kk_box_float(kk_float_to_bits(Float(value)))
                        : kk_box_double_nonnull(kk_double_to_bits(value))
                    let arguments = registerRuntimeObject(RuntimeListBox(elements: [receiver, operand]))
                    var thrown = 0
                    let result = __kk_kcallable_call(compare, arguments, &thrown)
                    #expect(thrown == 0)
                    #expect(kk_unbox_int(result) == expected)
                }
            }
        }
    }
}
