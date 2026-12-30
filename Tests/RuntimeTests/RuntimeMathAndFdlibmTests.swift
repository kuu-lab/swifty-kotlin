#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

@Suite
struct RuntimeMathTests {
    @Test(arguments: [0.0, 1.0])
    func testExpm1AndLn1pDouble(value: Double) {
        #expect(abs(doubleFromBits(__kk_math_expm1(doubleToBits(value))) - expm1(value)) <= 1e-12)
        #expect(abs(doubleFromBits(__kk_math_ln1p(doubleToBits(value))) - log1p(value)) <= 1e-12)
    }

    @Test(arguments: [0.0, 1.0])
    func testExpm1AndLn1pFloat(value: Float) {
        let expTolerance: Float = value == 0 ? 1e-6 : 1e-5
        #expect(abs(floatFromBits(__kk_math_expm1_float(floatToBits(value))) - expm1f(value)) <= expTolerance)
        #expect(abs(floatFromBits(__kk_math_ln1p_float(floatToBits(value))) - log1pf(value)) <= 1e-6)
    }

    @Test(arguments: [(-7.0, 3.0, 2.0), (7.0, -3.0, -2.0), (-7.0, -3.0, -1.0),
                      (7.0, 3.0, 1.0), (-6.0, 3.0, -0.0), (6.0, -3.0, 0.0),
                      (-0.0, -3.0, -0.0), (0.0, -3.0, 0.0),
                      (-7.0, Double.infinity, Double.infinity), (7.0, -Double.infinity, -Double.infinity),
                      (7.0, Double.infinity, 7.0), (-7.0, -Double.infinity, -7.0)])
    func floatingFloorModPreservesExactSignedBits(_ row: (Double, Double, Double)) {
        let (lhs, rhs, expected) = row
        #expect(doubleFromBits(kk_op_dfloor_mod(doubleToBits(lhs), doubleToBits(rhs))).bitPattern == expected.bitPattern)
        #expect(floatFromBits(kk_op_ffloor_mod(floatToBits(Float(lhs)), floatToBits(Float(rhs)))).bitPattern == Float(expected).bitPattern)
    }

    @Test(arguments: [(1.0, 0.0), (Double.infinity, 3.0),
                      (Double(bitPattern: 0x7ff8000000001234), 3.0),
                      (3.0, Double(bitPattern: 0xfff8000000005678))])
    func floatingFloorModPreservesNaNRemainder(_ row: (Double, Double)) {
        let (lhs, rhs) = row
        let d = kk_op_dfloor_mod(doubleToBits(lhs), doubleToBits(rhs))
        let f = kk_op_ffloor_mod(floatToBits(Float(lhs)), floatToBits(Float(rhs)))
        #expect(doubleFromBits(d).isNaN && floatFromBits(f).isNaN)
        #expect(d == kk_op_dmod(doubleToBits(lhs), doubleToBits(rhs)))
        #expect(f == kk_op_fmod(floatToBits(Float(lhs)), floatToBits(Float(rhs))))
    }

    @Test func testPowSpecialValuesMatchKotlinJvm() {
        // Kotlin/JVM oracle: NaN classification, otherwise exact signed IEEE bits.
        let cases: [(Double, Double, UInt64?, UInt32?)] = [
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0xfff0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0xc008000000000000), 0x8000000000000000, 0x80000000),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0xc000000000000000), 0x0, 0x0),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x8000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x0), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x3fe0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x4000000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x4008000000000000), 0xfff0000000000000, 0xff800000),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x7ff0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0xfff0000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0xc000000000000000), Double(bitPattern: 0xfff0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0xc000000000000000), Double(bitPattern: 0xc008000000000000), 0xbfc0000000000000, 0xbe000000),
            (Double(bitPattern: 0xc000000000000000), Double(bitPattern: 0xc000000000000000), 0x3fd0000000000000, 0x3e800000),
            (Double(bitPattern: 0xc000000000000000), Double(bitPattern: 0x8000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0xc000000000000000), Double(bitPattern: 0x0), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0xc000000000000000), Double(bitPattern: 0x3fe0000000000000), nil, nil),
            (Double(bitPattern: 0xc000000000000000), Double(bitPattern: 0x4000000000000000), 0x4010000000000000, 0x40800000),
            (Double(bitPattern: 0xc000000000000000), Double(bitPattern: 0x4008000000000000), 0xc020000000000000, 0xc1000000),
            (Double(bitPattern: 0xc000000000000000), Double(bitPattern: 0x7ff0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0xc000000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0xbff0000000000000), Double(bitPattern: 0xfff0000000000000), nil, nil),
            (Double(bitPattern: 0xbff0000000000000), Double(bitPattern: 0xc008000000000000), 0xbff0000000000000, 0xbf800000),
            (Double(bitPattern: 0xbff0000000000000), Double(bitPattern: 0xc000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0xbff0000000000000), Double(bitPattern: 0x8000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0xbff0000000000000), Double(bitPattern: 0x0), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0xbff0000000000000), Double(bitPattern: 0x3fe0000000000000), nil, nil),
            (Double(bitPattern: 0xbff0000000000000), Double(bitPattern: 0x4000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0xbff0000000000000), Double(bitPattern: 0x4008000000000000), 0xbff0000000000000, 0xbf800000),
            (Double(bitPattern: 0xbff0000000000000), Double(bitPattern: 0x7ff0000000000000), nil, nil),
            (Double(bitPattern: 0xbff0000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0xfff0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0xc008000000000000), 0xfff0000000000000, 0xff800000),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0xc000000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x8000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x0), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x3fe0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x4000000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x4008000000000000), 0x8000000000000000, 0x80000000),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x7ff0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x8000000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0x0), Double(bitPattern: 0xfff0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x0), Double(bitPattern: 0xc008000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x0), Double(bitPattern: 0xc000000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x8000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x0), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x3fe0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x4000000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x4008000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x7ff0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x0), Double.nan, nil, nil),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0xfff0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0xc008000000000000), 0x4020000000000000, 0x41000000),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0xc000000000000000), 0x4010000000000000, 0x40800000),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x8000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x0), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x3fe0000000000000), 0x3fe6a09e667f3bcd, 0x3f3504f3),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x4000000000000000), 0x3fd0000000000000, 0x3e800000),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x4008000000000000), 0x3fc0000000000000, 0x3e000000),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x7ff0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x3fe0000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0xfff0000000000000), nil, nil),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0xc008000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0xc000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x8000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x0), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x3fe0000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x4000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x4008000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x7ff0000000000000), nil, nil),
            (Double(bitPattern: 0x3ff0000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0xfff0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0xc008000000000000), 0x3fc0000000000000, 0x3e000000),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0xc000000000000000), 0x3fd0000000000000, 0x3e800000),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x8000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x0), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x3fe0000000000000), 0x3ff6a09e667f3bcd, 0x3fb504f3),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x4000000000000000), 0x4010000000000000, 0x40800000),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x4008000000000000), 0x4020000000000000, 0x41000000),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x7ff0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x4000000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0xfff0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0xc008000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0xc000000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x8000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x0), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x3fe0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x4000000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x4008000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x7ff0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x7ff0000000000000), Double.nan, nil, nil),
            (Double.nan, Double(bitPattern: 0xfff0000000000000), nil, nil),
            (Double.nan, Double(bitPattern: 0xc008000000000000), nil, nil),
            (Double.nan, Double(bitPattern: 0xc000000000000000), nil, nil),
            (Double.nan, Double(bitPattern: 0x8000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double.nan, Double(bitPattern: 0x0), 0x3ff0000000000000, 0x3f800000),
            (Double.nan, Double(bitPattern: 0x3fe0000000000000), nil, nil),
            (Double.nan, Double(bitPattern: 0x4000000000000000), nil, nil),
            (Double.nan, Double(bitPattern: 0x4008000000000000), nil, nil),
            (Double.nan, Double(bitPattern: 0x7ff0000000000000), nil, nil),
            (Double.nan, Double.nan, nil, nil),
        ]
        for (base, exponent, expectedDouble, expectedFloat) in cases {
            let d = doubleFromBits(__kk_math_pow(doubleToBits(base), doubleToBits(exponent)))
            let f = floatFromBits(__kk_math_pow_float(floatToBits(Float(base)), floatToBits(Float(exponent))))
            if let expectedDouble {
                #expect(d.bitPattern == expectedDouble, "base=\(base), exponent=\(exponent)")
            } else {
                #expect(d.isNaN, "base=\(base), exponent=\(exponent)")
            }
            if let expectedFloat {
                #expect(f.bitPattern == expectedFloat, "base=\(base), exponent=\(exponent)")
            } else {
                #expect(f.isNaN, "base=\(base), exponent=\(exponent)")
            }
        }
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
        let rawMin = __kk_float_roundToLong(floatToBits(-Float.infinity), nil)
        #expect(rawMin == Int(Int64.min))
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
        // Int.min == runtimeNullSentinelInt: verify the raw return passes through
        // kk_unbox_long without being misread as null (regression for Long.MIN_VALUE bug).
        let rawMin = __kk_double_roundToLong(doubleToBits(-Double.infinity), nil)
        #expect(rawMin == Int(Int64.min))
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

    @Test(arguments: Array(0..<4))
    func testCheckedRoundingExceptionAndRecovery(operation: Int) throws {
        let operations: [(Int, UnsafeMutablePointer<Int>?) -> Int] = [
            __kk_float_roundToInt, __kk_double_roundToInt, __kk_float_roundToLong, __kk_double_roundToLong,
        ]
        let apply = operations[operation]
        func bits(_ value: Double) -> Int {
            operation.isMultiple(of: 2) ? kk_float_to_bits(Float(value)) : kk_double_to_bits(value)
        }
        var thrown = 999
        #expect(apply(bits(.nan), &thrown) == 0)
        let exception = try #require(runtimeThrowableBox(from: thrown))
        #expect(exception is RuntimeIllegalArgumentExceptionBox)
        #expect(exception.message == "Cannot round NaN value.")
        #expect(apply(bits(-0.0), &thrown) == 0)
        #expect(thrown == 0)
        #expect(apply(bits(0.5), &thrown) == 1)
        #expect(apply(bits(-1.5), &thrown) == -1)
        #expect(thrown == 0)
        #expect(apply(bits(.infinity), nil) == (operation < 2 ? Int(Int32.max) : Int.max))
        #expect(apply(bits(-.infinity), nil) == (operation < 2 ? Int(Int32.min) : Int.min))
        #expect(apply(bits(.nan), nil) == 0)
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

    @Test func testLogSpecialValuesWithInfiniteBase() {
        // Kotlin/JVM oracle: NaN classification, otherwise exact signed IEEE bits.
        let cases: [(Double, Double, UInt64?, UInt32?)] = [
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x7ff0000000000000), nil, nil),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x3fe0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x4000000000000000), 0xfff0000000000000, 0xff800000),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x3ff0000000000000), nil, nil),
            (Double(bitPattern: 0x8000000000000000), Double(bitPattern: 0x0), nil, nil),
            (Double(bitPattern: 0x8000000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x7ff0000000000000), nil, nil),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x3fe0000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x4000000000000000), 0xfff0000000000000, 0xff800000),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x3ff0000000000000), nil, nil),
            (Double(bitPattern: 0x0), Double(bitPattern: 0x0), nil, nil),
            (Double(bitPattern: 0x0), Double.nan, nil, nil),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x7ff0000000000000), 0x8000000000000000, 0x80000000),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x3fe0000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x4000000000000000), 0xbff0000000000000, 0xbf800000),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x3ff0000000000000), nil, nil),
            (Double(bitPattern: 0x3fe0000000000000), Double(bitPattern: 0x0), nil, nil),
            (Double(bitPattern: 0x3fe0000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x7ff0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x3fe0000000000000), 0x8000000000000000, 0x80000000),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x4000000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x3ff0000000000000), nil, nil),
            (Double(bitPattern: 0x3ff0000000000000), Double(bitPattern: 0x0), nil, nil),
            (Double(bitPattern: 0x3ff0000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x7ff0000000000000), 0x0, 0x0),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x3fe0000000000000), 0xbff0000000000000, 0xbf800000),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x4000000000000000), 0x3ff0000000000000, 0x3f800000),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x3ff0000000000000), nil, nil),
            (Double(bitPattern: 0x4000000000000000), Double(bitPattern: 0x0), nil, nil),
            (Double(bitPattern: 0x4000000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x7ff0000000000000), nil, nil),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x3fe0000000000000), 0xfff0000000000000, 0xff800000),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x4000000000000000), 0x7ff0000000000000, 0x7f800000),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x3ff0000000000000), nil, nil),
            (Double(bitPattern: 0x7ff0000000000000), Double(bitPattern: 0x0), nil, nil),
            (Double(bitPattern: 0x7ff0000000000000), Double.nan, nil, nil),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x7ff0000000000000), nil, nil),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x3fe0000000000000), nil, nil),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x4000000000000000), nil, nil),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x3ff0000000000000), nil, nil),
            (Double(bitPattern: 0xfff0000000000000), Double(bitPattern: 0x0), nil, nil),
            (Double(bitPattern: 0xfff0000000000000), Double.nan, nil, nil),
            (Double.nan, Double(bitPattern: 0x7ff0000000000000), nil, nil),
            (Double.nan, Double(bitPattern: 0x3fe0000000000000), nil, nil),
            (Double.nan, Double(bitPattern: 0x4000000000000000), nil, nil),
            (Double.nan, Double(bitPattern: 0x3ff0000000000000), nil, nil),
            (Double.nan, Double(bitPattern: 0x0), nil, nil),
            (Double.nan, Double.nan, nil, nil),
        ]
        for (x, base, expectedDouble, expectedFloat) in cases {
            let d = doubleFromBits(__kk_math_log(doubleToBits(x), doubleToBits(base)))
            let f = floatFromBits(__kk_math_log_float(floatToBits(Float(x)), floatToBits(Float(base))))
            if let expectedDouble {
                #expect(d.bitPattern == expectedDouble, "x=\(x), base=\(base)")
            } else {
                #expect(d.isNaN, "x=\(x), base=\(base)")
            }
            if let expectedFloat {
                #expect(f.bitPattern == expectedFloat, "x=\(x), base=\(base)")
            } else {
                #expect(f.isNaN, "x=\(x), base=\(base)")
            }
        }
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

#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

// KUU-2773: the asin/acos bit patterns follow java.lang.StrictMath (fdlibm).
// KUU-3035: exp instead uses platform libm (see #11058); the exact references
// for these inputs are correctly rounded, not the fdlibm approximations.
@Suite
struct RuntimeMathFdlibmTests {
    @Test func testExpMatchesCorrectlyRoundedReferenceBitPatterns() {
        let cases: [(Double, UInt64)] = [
            (1.0, 0x4005_BF0A_8B14_5769),
            (0.0, 0x3FF0_0000_0000_0000),
            (-0.0, 0x3FF0_0000_0000_0000),
            (.infinity, 0x7FF0_0000_0000_0000),
            (-.infinity, 0x0000_0000_0000_0000),
            (0.5, 0x3FFA_6129_8E1E_069C),
            (-1.0, 0x3FD7_8B56_362C_EF38),
            (10.0, 0x40D5_829D_CF95_0560),
            (0.1, 0x3FF1_AEC7_B35A_00D4),
            (-745.0, 0x1),
            (709.7, 0x7FED_75AE_7A50_EE14),
        ]
        for (x, bits) in cases {
            #expect(UInt64(bitPattern: Int64(__kk_math_exp(doubleToBits(x)))) == bits, "exp(\(x))")
        }
    }

    @Test func testAsinMatchesFdlibmBitPatterns() {
        let cases: [(Double, UInt64)] = [
            (0.5, 0x3FE0_C152_382D_7366),
            (-0.5, 0xBFE0_C152_382D_7366),
            (0.9, 0x3FF1_EA93_705F_A172),
            (0.1, 0x3FB9_A492_7603_7884),
            (0.99, 0x3FF6_DE3C_6F33_D51D),
            (-0.99, 0xBFF6_DE3C_6F33_D51D),
        ]
        for (x, bits) in cases {
            #expect(UInt64(bitPattern: Int64(__kk_math_asin(doubleToBits(x)))) == bits, "asin(\(x))")
        }
    }

    @Test func testAcosMatchesFdlibmBitPatterns() {
        let cases: [(Double, UInt64)] = [
            (0.5, 0x3FF0_C152_382D_7366),
            (-0.5, 0x4000_C152_382D_7366),
            (0.9, 0x3FDC_DD9F_8F92_2E98),
            (0.1, 0x3FF7_87B2_2CE3_F590),
            (0.99, 0x3FC2_1DF7_2882_BFD8),
            (-0.99, 0x4008_001B_E1BC_011B),
        ]
        for (x, bits) in cases {
            #expect(UInt64(bitPattern: Int64(__kk_math_acos(doubleToBits(x)))) == bits, "acos(\(x))")
        }
    }

    @Test func testSpecialValues() {
        #expect(doubleFromBits(__kk_math_exp(doubleToBits(0.0))) == 1.0)
        #expect(doubleFromBits(__kk_math_exp(doubleToBits(710.0))) == Double.infinity)
        #expect(doubleFromBits(__kk_math_exp(doubleToBits(-746.0))) == 0.0)
        #expect(doubleFromBits(__kk_math_asin(doubleToBits(1.0))) == Double.pi / 2)
        #expect(doubleFromBits(__kk_math_asin(doubleToBits(-0.0))).sign == .minus)
        #expect(doubleFromBits(__kk_math_acos(doubleToBits(1.0))) == 0.0)
        #expect(doubleFromBits(__kk_math_acos(doubleToBits(-1.0))) == Double.pi)
        #expect(doubleFromBits(__kk_math_asin(doubleToBits(1.5))).isNaN)
        #expect(doubleFromBits(__kk_math_acos(doubleToBits(-1.5))).isNaN)
    }

    private func doubleToBits(_ value: Double) -> Int {
        Int(truncatingIfNeeded: value.bitPattern)
    }

    private func doubleFromBits(_ raw: Int) -> Double {
        Double(bitPattern: UInt64(bitPattern: Int64(raw)))
    }
}
#endif
