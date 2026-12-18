#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

@Suite
struct RuntimeMathTests {
    @Test func testExpm1Double() {
        #expect(abs(doubleFromBits(__kk_math_expm1(doubleToBits(0.0))) - 0.0) <= 1e-12)
        #expect(abs(doubleFromBits(__kk_math_expm1(doubleToBits(1.0))) - expm1(1.0)) <= 1e-12)
    }

    @Test func testLn1pDouble() {
        #expect(abs(doubleFromBits(__kk_math_ln1p(doubleToBits(0.0))) - 0.0) <= 1e-12)
        #expect(abs(doubleFromBits(__kk_math_ln1p(doubleToBits(1.0))) - log1p(1.0)) <= 1e-12)
    }

    @Test func testExpm1Float() {
        #expect(abs(floatFromBits(__kk_math_expm1_float(floatToBits(0.0))) - 0.0) <= 1e-6)
        #expect(abs(floatFromBits(__kk_math_expm1_float(floatToBits(1.0))) - expm1f(1.0)) <= 1e-5)
    }

    @Test func testLn1pFloat() {
        #expect(abs(floatFromBits(__kk_math_ln1p_float(floatToBits(0.0))) - 0.0) <= 1e-6)
        #expect(abs(floatFromBits(__kk_math_ln1p_float(floatToBits(1.0))) - log1pf(1.0)) <= 1e-6)
    }

    @Test func testRoundDouble() {
        // kotlin.math.round uses half-to-even (banker's rounding)
        #expect(doubleFromBits(__kk_math_round(doubleToBits(2.3))) == 2.0)
        #expect(doubleFromBits(__kk_math_round(doubleToBits(2.5))) == 2.0)
        #expect(doubleFromBits(__kk_math_round(doubleToBits(3.5))) == 4.0)
        #expect(doubleFromBits(__kk_math_round(doubleToBits(-0.5))) == 0.0)
        #expect(doubleFromBits(__kk_math_round(doubleToBits(Double.nan))).isNaN)
    }

    @Test func testRoundFloat() {
        // kotlin.math.round(Float) also uses half-to-even
        #expect(floatFromBits(__kk_math_round_float(floatToBits(2.3))) == Float(2.0))
        #expect(floatFromBits(__kk_math_round_float(floatToBits(2.5))) == Float(2.0))
        #expect(floatFromBits(__kk_math_round_float(floatToBits(3.5))) == Float(4.0))
        #expect(floatFromBits(__kk_math_round_float(floatToBits(-0.5))) == Float(0.0))
        #expect(floatFromBits(__kk_math_round_float(floatToBits(Float.nan))).isNaN)
    }

    @Test func testFloatRoundToIntEdgeCases() {
        var thrown = 0
        // NaN -> throws IllegalArgumentException (Kotlin contract)
        _ = __kk_float_roundToInt(floatToBits(Float.nan), &thrown)
        #expect(thrown != 0, "roundToInt(NaN) must throw IllegalArgumentException")
        thrown = 0
        #expect(__kk_float_roundToInt(floatToBits(Float.infinity), &thrown) == Int(Int32.max))
        #expect(thrown == 0, "roundToInt(+Inf) must saturate, not throw")
        #expect(__kk_float_roundToInt(floatToBits(-Float.infinity), nil) == Int(Int32.min))
        #expect(__kk_float_roundToInt(floatToBits(-1.5), nil) == -1)
        #expect(__kk_float_roundToInt(floatToBits(-2.5), nil) == -2)
        #expect(__kk_float_roundToInt(floatToBits(-0.5), nil) == 0)
        #expect(__kk_float_roundToInt(floatToBits(0.5), nil) == 1)
        #expect(__kk_float_roundToInt(floatToBits(1.5), nil) == 2)
        #expect(__kk_float_roundToInt(floatToBits(2.5), nil) == 3)
        #expect(__kk_float_roundToInt(floatToBits(3.5), nil) == 4)
        #expect(__kk_float_roundToInt(floatToBits(2.3), nil) == 2)
        #expect(__kk_float_roundToInt(floatToBits(-2.3), nil) == -2)
        #expect(__kk_float_roundToInt(floatToBits(Float(3e9)), nil) == Int(Int32.max))
        #expect(__kk_float_roundToInt(floatToBits(Float(-3e9)), nil) == Int(Int32.min))
    }

    @Test func testDoubleRoundToIntEdgeCases() {
        var thrown = 0
        _ = __kk_double_roundToInt(doubleToBits(Double.nan), &thrown)
        #expect(thrown != 0, "roundToInt(NaN) must throw IllegalArgumentException")
        thrown = 0
        #expect(__kk_double_roundToInt(doubleToBits(Double.infinity), &thrown) == Int(Int32.max))
        #expect(thrown == 0, "roundToInt(+Inf) must saturate, not throw")
        #expect(__kk_double_roundToInt(doubleToBits(-Double.infinity), nil) == Int(Int32.min))
        #expect(__kk_double_roundToInt(doubleToBits(-1.5), nil) == -1)
        #expect(__kk_double_roundToInt(doubleToBits(-2.5), nil) == -2)
        #expect(__kk_double_roundToInt(doubleToBits(-0.5), nil) == 0)
        #expect(__kk_double_roundToInt(doubleToBits(0.5), nil) == 1)
        #expect(__kk_double_roundToInt(doubleToBits(1.5), nil) == 2)
        #expect(__kk_double_roundToInt(doubleToBits(2.5), nil) == 3)
        #expect(__kk_double_roundToInt(doubleToBits(3.5), nil) == 4)
        #expect(__kk_double_roundToInt(doubleToBits(0.49999999999999994), nil) == 0)
        #expect(__kk_double_roundToInt(doubleToBits(3e9), nil) == Int(Int32.max))
        #expect(__kk_double_roundToInt(doubleToBits(-3e9), nil) == Int(Int32.min))
    }

    @Test func testFloatRoundToLongEdgeCases() {
        var thrown = 0
        _ = __kk_float_roundToLong(floatToBits(Float.nan), &thrown)
        #expect(thrown != 0, "roundToLong(NaN) must throw IllegalArgumentException")
        #expect(__kk_float_roundToLong(floatToBits(Float.infinity), nil) == Int(Int64.max))
        #expect(__kk_float_roundToLong(floatToBits(-Float.infinity), nil) == Int(Int64.min))
        let rawMin = __kk_float_roundToLong(floatToBits(-Float.infinity), nil)
        #expect(kk_unbox_long(rawMin) == Int(Int64.min), "-Inf.roundToLong() must unbox to Long.MIN_VALUE")
        #expect(__kk_float_roundToLong(floatToBits(-1.5), nil) == -1)
        #expect(__kk_float_roundToLong(floatToBits(-2.5), nil) == -2)
        #expect(__kk_float_roundToLong(floatToBits(-0.5), nil) == 0)
        #expect(__kk_float_roundToLong(floatToBits(0.5), nil) == 1)
        #expect(__kk_float_roundToLong(floatToBits(2.5), nil) == 3)
        #expect(__kk_float_roundToLong(floatToBits(Float(1e19)), nil) == Int(Int64.max))
        #expect(__kk_float_roundToLong(floatToBits(Float(-1e19)), nil) == Int(Int64.min))
    }

    @Test func testDoubleRoundToLongEdgeCases() {
        var thrown = 0
        _ = __kk_double_roundToLong(doubleToBits(Double.nan), &thrown)
        #expect(thrown != 0, "roundToLong(NaN) must throw IllegalArgumentException")
        #expect(__kk_double_roundToLong(doubleToBits(Double.infinity), nil) == Int(Int64.max))
        #expect(__kk_double_roundToLong(doubleToBits(-Double.infinity), nil) == Int(Int64.min))
        // Int.min == runtimeNullSentinelInt: verify the raw return passes through
        // kk_unbox_long without being misread as null (regression for Long.MIN_VALUE bug).
        let rawMin = __kk_double_roundToLong(doubleToBits(-Double.infinity), nil)
        #expect(kk_unbox_long(rawMin) == Int(Int64.min), "-Inf.roundToLong() must unbox to Long.MIN_VALUE")
        #expect(__kk_double_roundToLong(doubleToBits(-1.5), nil) == -1)
        #expect(__kk_double_roundToLong(doubleToBits(-2.5), nil) == -2)
        #expect(__kk_double_roundToLong(doubleToBits(-0.5), nil) == 0)
        #expect(__kk_double_roundToLong(doubleToBits(0.5), nil) == 1)
        #expect(__kk_double_roundToLong(doubleToBits(2.5), nil) == 3)
        #expect(__kk_double_roundToLong(doubleToBits(0.49999999999999994), nil) == 0)
        #expect(__kk_double_roundToLong(doubleToBits(1e19), nil) == Int(Int64.max))
        #expect(__kk_double_roundToLong(doubleToBits(-1e19), nil) == Int(Int64.min))
    }

    @Test func testLogRejectsInvalidDomain() {
        #expect(doubleFromBits(__kk_math_log(doubleToBits(-1.0), doubleToBits(2.0))).isNaN)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(4.0), doubleToBits(-2.0))).isNaN)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(4.0), doubleToBits(0.0))).isNaN)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(1.0), doubleToBits(1.0))).isNaN)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(2.0), doubleToBits(1.0))).isNaN)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(.nan), doubleToBits(2.0))).isNaN)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(4.0), doubleToBits(.nan))).isNaN)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(.infinity), doubleToBits(.infinity))).isNaN)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(0.0), doubleToBits(2.0))) == -.infinity)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(0.0), doubleToBits(0.5))) == .infinity)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(.infinity), doubleToBits(2.0))) == .infinity)
        #expect(doubleFromBits(__kk_math_log(doubleToBits(.infinity), doubleToBits(0.5))) == -.infinity)
        #expect(abs(doubleFromBits(__kk_math_log(doubleToBits(8.0), doubleToBits(2.0))) - 3.0) <= 1e-12)

        #expect(floatFromBits(__kk_math_log_float(floatToBits(-1.0), floatToBits(2.0))).isNaN)
        #expect(floatFromBits(__kk_math_log_float(floatToBits(4.0), floatToBits(-2.0))).isNaN)
        #expect(floatFromBits(__kk_math_log_float(floatToBits(4.0), floatToBits(0.0))).isNaN)
        #expect(floatFromBits(__kk_math_log_float(floatToBits(1.0), floatToBits(1.0))).isNaN)
        #expect(floatFromBits(__kk_math_log_float(floatToBits(.nan), floatToBits(2.0))).isNaN)
        #expect(floatFromBits(__kk_math_log_float(floatToBits(4.0), floatToBits(.nan))).isNaN)
        #expect(floatFromBits(__kk_math_log_float(floatToBits(.infinity), floatToBits(.infinity))).isNaN)
        #expect(floatFromBits(__kk_math_log_float(floatToBits(0.0), floatToBits(2.0))) == -.infinity)
        #expect(floatFromBits(__kk_math_log_float(floatToBits(0.0), floatToBits(0.5))) == .infinity)
        #expect(floatFromBits(__kk_math_log_float(floatToBits(.infinity), floatToBits(2.0))) == .infinity)
        #expect(floatFromBits(__kk_math_log_float(floatToBits(.infinity), floatToBits(0.5))) == -.infinity)
        #expect(abs(floatFromBits(__kk_math_log_float(floatToBits(8.0), floatToBits(2.0))) - 3.0) <= 1e-5)
    }

    @Test func testIntToByteConversion() {
        #expect(kk_int_to_byte(42) == 42)
        #expect(kk_int_to_byte(127) == 127)
        #expect(kk_int_to_byte(300) == 44)
        #expect(kk_int_to_byte(-129) == 127)
    }

    @Test func testIntToShortConversion() {
        #expect(kk_int_to_short(42) == 42)
        #expect(kk_int_to_short(32767) == 32767)
        #expect(kk_int_to_short(32768) == -32768)
        #expect(kk_int_to_short(70000) == 4464)
    }

    @Test func testIntegerAndFloatingConversionEdgeCases() {
        #expect(kk_int_to_long(Int(Int32.min)) == Int(Int32.min))
        #expect(kk_long_to_int(Int(Int32.max) + 1) == Int(Int32.min))
        #expect(kk_long_to_byte(127) == 127)
        #expect(kk_long_to_byte(128) == -128)
        #expect(kk_long_to_byte(-129) == 127)
        #expect(kk_long_to_short(32767) == 32767)
        #expect(kk_long_to_short(32768) == -32768)

        let longAsFloat = floatFromBits(kk_long_to_float(Int(Int64.max)))
        #expect(!longAsFloat.isNaN && longAsFloat > 0)
        let longAsDouble = doubleFromBits(kk_long_to_double(Int(Int64.max)))
        #expect(!longAsDouble.isNaN && longAsDouble > 0)

        #expect(__kk_double_to_int(doubleToBits(Double(Int32.max))) == Int(Int32.max))
        #expect(__kk_double_to_int(doubleToBits(.nan)) == 0)
        #expect(__kk_double_to_int(doubleToBits(.infinity)) == Int(Int32.max))
        #expect(__kk_double_to_int(doubleToBits(-.infinity)) == Int(Int32.min))

        #expect(__kk_float_to_int(floatToBits(.nan)) == 0)
        #expect(__kk_float_to_int(floatToBits(.infinity)) == Int(Int32.max))
        #expect(__kk_float_to_int(floatToBits(-.infinity)) == Int(Int32.min))

        #expect(__kk_double_to_long(doubleToBits(.nan)) == 0)
        #expect(__kk_double_to_long(doubleToBits(.infinity)) == Int(Int64.max))
        #expect(__kk_double_to_long(doubleToBits(-.infinity)) == Int(Int64.min))
    }

    private func doubleToBits(_ value: Double) -> Int {
        Int(truncatingIfNeeded: value.bitPattern)
    }

    private func doubleFromBits(_ raw: Int) -> Double {
        Double(bitPattern: UInt64(bitPattern: Int64(raw)))
    }

    private func floatToBits(_ value: Float) -> Int {
        Int(value.bitPattern)
    }

    private func floatFromBits(_ raw: Int) -> Float {
        Float(bitPattern: UInt32(truncatingIfNeeded: raw))
    }
}
#endif
