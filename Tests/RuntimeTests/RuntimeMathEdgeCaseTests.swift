#if canImport(Testing)
import Testing
@testable import Runtime

@Suite
struct RuntimeMathEdgeCaseTests {
    enum DoubleExpectation: Sendable {
        case nan
        case anyInf
        case posInf
        case negInf
        case posZero
        case negZero
        case exact(Double)
        case approx(Double, tol: Double = 1e-12)
    }

    enum FloatExpectation: Sendable {
        case nan
        case anyInf
        case posInf
        case negInf
        case posZero
        case negZero
        case exact(Float)
        case approx(Float, tol: Float = 1e-6)
    }

    enum UnaryDoubleOp: String, Sendable {
        case sqrt, ceil, floor, truncate, round, exp, ln, log2, log10
        case sin, cos, tan, asin, acos, atan
        case sinh, cosh, tanh, acosh, asinh, atanh
        case cbrt, ulp, nextUp, nextDown

        func apply(_ raw: Int) -> Int {
            switch self {
            case .sqrt: __kk_math_sqrt(raw)
            case .ceil: __kk_math_ceil(raw)
            case .floor: __kk_math_floor(raw)
            case .truncate: __kk_math_truncate(raw)
            case .round: __kk_math_round(raw)
            case .exp: __kk_math_exp(raw)
            case .ln: __kk_math_ln(raw)
            case .log2: __kk_math_log2(raw)
            case .log10: __kk_math_log10(raw)
            case .sin: __kk_math_sin(raw)
            case .cos: __kk_math_cos(raw)
            case .tan: __kk_math_tan(raw)
            case .asin: __kk_math_asin(raw)
            case .acos: __kk_math_acos(raw)
            case .atan: __kk_math_atan(raw)
            case .sinh: __kk_math_sinh(raw)
            case .cosh: __kk_math_cosh(raw)
            case .tanh: __kk_math_tanh(raw)
            case .acosh: __kk_math_acosh(raw)
            case .asinh: __kk_math_asinh(raw)
            case .atanh: __kk_math_atanh(raw)
            case .cbrt: __kk_math_cbrt(raw)
            case .ulp: __kk_double_ulp(raw)
            case .nextUp: __kk_double_nextUp(raw)
            case .nextDown: __kk_double_nextDown(raw)
            }
        }
    }

    enum BinaryDoubleOp: String, Sendable {
        case pow, hypot, log, atan2, ieeeRem, nextTowards

        func apply(_ a: Int, _ b: Int) -> Int {
            switch self {
            case .pow: __kk_math_pow(a, b)
            case .hypot: __kk_math_hypot(a, b)
            case .log: __kk_math_log(a, b)
            case .atan2: __kk_math_atan2(a, b)
            case .ieeeRem: __kk_math_IEEErem(a, b)
            case .nextTowards: __kk_math_nextTowards(a, b)
            }
        }
    }

    enum UnaryFloatOp: String, Sendable {
        case sqrt, ceil, floor, truncate, round, exp, ln, log2, log10
        case sin, cos, tan, asin, acos
        case sinh, cosh, tanh, acosh, asinh, atanh
        case cbrt, ulp, nextUp, nextDown

        func apply(_ raw: Int) -> Int {
            switch self {
            case .sqrt: __kk_math_sqrt_float(raw)
            case .ceil: __kk_math_ceil_float(raw)
            case .floor: __kk_math_floor_float(raw)
            case .truncate: __kk_math_truncate_float(raw)
            case .round: __kk_math_round_float(raw)
            case .exp: __kk_math_exp_float(raw)
            case .ln: __kk_math_ln_float(raw)
            case .log2: __kk_math_log2_float(raw)
            case .log10: __kk_math_log10_float(raw)
            case .sin: __kk_math_sin_float(raw)
            case .cos: __kk_math_cos_float(raw)
            case .tan: __kk_math_tan_float(raw)
            case .asin: __kk_math_asin_float(raw)
            case .acos: __kk_math_acos_float(raw)
            case .sinh: __kk_math_sinh_float(raw)
            case .cosh: __kk_math_cosh_float(raw)
            case .tanh: __kk_math_tanh_float(raw)
            case .acosh: __kk_math_acosh_float(raw)
            case .asinh: __kk_math_asinh_float(raw)
            case .atanh: __kk_math_atanh_float(raw)
            case .cbrt: __kk_math_cbrt_float(raw)
            case .ulp: __kk_float_ulp(raw)
            case .nextUp: __kk_float_nextUp(raw)
            case .nextDown: __kk_float_nextDown(raw)
            }
        }
    }

    enum BinaryFloatOp: String, Sendable {
        case pow, hypot, log, atan2, ieeeRem, nextTowards

        func apply(_ a: Int, _ b: Int) -> Int {
            switch self {
            case .pow: __kk_math_pow_float(a, b)
            case .hypot: __kk_math_hypot_float(a, b)
            case .log: __kk_math_log_float(a, b)
            case .atan2: __kk_math_atan2_float(a, b)
            case .ieeeRem: __kk_math_IEEErem_float(a, b)
            case .nextTowards: __kk_math_nextTowards_float(a, b)
            }
        }
    }

    private func doubleToBits(_ value: Double) -> Int { Int(truncatingIfNeeded: value.bitPattern) }
    private func doubleFromBits(_ raw: Int) -> Double { Double(bitPattern: UInt64(bitPattern: Int64(raw))) }
    private func floatToBits(_ value: Float) -> Int { Int(value.bitPattern) }
    private func floatFromBits(_ raw: Int) -> Float { Float(bitPattern: UInt32(truncatingIfNeeded: raw)) }

    private func assertDouble(_ actual: Double, _ expected: DoubleExpectation, sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        switch expected {
        case .nan:
            #expect(actual.isNaN, sourceLocation: sourceLocation)
        case .anyInf:
            #expect(actual.isInfinite, sourceLocation: sourceLocation)
        case .posInf:
            #expect(actual.isInfinite && actual > 0, sourceLocation: sourceLocation)
        case .negInf:
            #expect(actual.isInfinite && actual < 0, sourceLocation: sourceLocation)
        case .posZero:
            #expect(actual == 0.0 && actual.sign != .minus, sourceLocation: sourceLocation)
        case .negZero:
            #expect(actual == 0.0 && actual.sign == .minus, sourceLocation: sourceLocation)
        case let .exact(value):
            #expect(actual == value, sourceLocation: sourceLocation)
        case let .approx(value, tol):
            #expect(abs(actual - value) <= tol, sourceLocation: sourceLocation)
        }
    }

    private func assertFloat(_ actual: Float, _ expected: FloatExpectation, sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        switch expected {
        case .nan:
            #expect(actual.isNaN, sourceLocation: sourceLocation)
        case .anyInf:
            #expect(actual.isInfinite, sourceLocation: sourceLocation)
        case .posInf:
            #expect(actual.isInfinite && actual > 0, sourceLocation: sourceLocation)
        case .negInf:
            #expect(actual.isInfinite && actual < 0, sourceLocation: sourceLocation)
        case .posZero:
            #expect(actual == 0.0 && actual.sign != .minus, sourceLocation: sourceLocation)
        case .negZero:
            #expect(actual == 0.0 && actual.sign == .minus, sourceLocation: sourceLocation)
        case let .exact(value):
            #expect(actual == value, sourceLocation: sourceLocation)
        case let .approx(value, tol):
            #expect(abs(actual - value) <= tol, sourceLocation: sourceLocation)
        }
    }

    private static let unaryDoubleCases: [(UnaryDoubleOp, Double, DoubleExpectation)] = [
        (.sqrt, 0.0, .exact(0.0)),
        (.sqrt, -0.0, .negZero),
        (.sqrt, .infinity, .posInf),
        (.sqrt, .nan, .nan),
        (.sqrt, -1.0, .nan),
        (.ceil, .nan, .nan),
        (.ceil, .infinity, .anyInf),
        (.ceil, -.infinity, .anyInf),
        (.ceil, -0.0, .exact(0.0)),
        (.floor, .nan, .nan),
        (.floor, .infinity, .anyInf),
        (.floor, -.infinity, .anyInf),
        (.floor, -0.0, .negZero),
        (.truncate, .nan, .nan),
        (.truncate, .infinity, .anyInf),
        (.truncate, -.infinity, .anyInf),
        (.truncate, 2.9, .exact(2.0)),
        (.truncate, -2.9, .exact(-2.0)),
        (.truncate, -0.0, .negZero),
        (.truncate, 0.0, .posZero),
        (.round, .infinity, .anyInf),
        (.round, -.infinity, .anyInf),
        (.round, -0.0, .exact(0.0)),
        (.exp, .nan, .nan),
        (.exp, .infinity, .anyInf),
        (.exp, -.infinity, .exact(0.0)),
        (.ln, 0.0, .negInf),
        (.ln, -1.0, .nan),
        (.ln, .nan, .nan),
        (.ln, .infinity, .posInf),
        (.log2, 1.0, .exact(0.0)),
        (.log2, .nan, .nan),
        (.log2, 0.0, .negInf),
        (.log2, -1.0, .nan),
        (.log2, .infinity, .posInf),
        (.log10, 1.0, .exact(0.0)),
        (.log10, .nan, .nan),
        (.log10, 0.0, .negInf),
        (.log10, -1.0, .nan),
        (.log10, .infinity, .posInf),
        (.sin, .nan, .nan),
        (.sin, .infinity, .nan),
        (.cos, .nan, .nan),
        (.cos, .infinity, .nan),
        (.tan, .nan, .nan),
        (.tan, .infinity, .nan),
        (.tan, -.infinity, .nan),
        (.asin, 2.0, .nan),
        (.asin, -2.0, .nan),
        (.acos, 2.0, .nan),
        (.atan, .infinity, .approx(.pi / 2)),
        (.atan, -.infinity, .approx(-.pi / 2)),
        (.sinh, 0.0, .approx(0.0)),
        (.sinh, .infinity, .anyInf),
        (.sinh, -.infinity, .negInf),
        (.sinh, .nan, .nan),
        (.cosh, 0.0, .approx(1.0)),
        (.cosh, .infinity, .anyInf),
        (.cosh, -.infinity, .posInf),
        (.cosh, .nan, .nan),
        (.tanh, 0.0, .approx(0.0)),
        (.tanh, .infinity, .approx(1.0)),
        (.tanh, -.infinity, .approx(-1.0)),
        (.tanh, .nan, .nan),
        (.acosh, 1.0, .approx(0.0)),
        (.acosh, 0.5, .nan),
        (.acosh, .infinity, .anyInf),
        (.asinh, 0.0, .approx(0.0)),
        (.asinh, .nan, .nan),
        (.atanh, 0.0, .approx(0.0)),
        (.atanh, 2.0, .nan),
        (.atanh, 1.0, .anyInf),
        (.atanh, -1.0, .negInf),
        (.cbrt, -8.0, .approx(-2.0)),
        (.cbrt, 0.0, .exact(0.0)),
        (.cbrt, .nan, .nan),
        (.cbrt, .infinity, .anyInf),
        (.cbrt, -0.0, .negZero),
        (.cbrt, -.infinity, .negInf),
        (.ulp, 0.0, .exact(Double(0.0).ulp)),
        (.ulp, -0.0, .exact(Double(0.0).ulp)),
        (.ulp, .infinity, .exact(.infinity)),
        (.ulp, -.infinity, .exact(.infinity)),
        (.ulp, .nan, .nan),
        (.nextUp, .greatestFiniteMagnitude, .posInf),
        (.nextUp, .nan, .nan),
        (.nextUp, -.infinity, .exact(-.greatestFiniteMagnitude)),
        (.nextDown, -.greatestFiniteMagnitude, .negInf),
        (.nextDown, .nan, .nan),
        (.nextDown, .infinity, .exact(.greatestFiniteMagnitude)),
    ]

    @Test(arguments: Self.unaryDoubleCases)
    func testUnaryDoubleEdgeCases(op: UnaryDoubleOp, input: Double, expected: DoubleExpectation) {
        assertDouble(doubleFromBits(op.apply(doubleToBits(input))), expected)
    }

    private static let binaryDoubleCases: [(BinaryDoubleOp, Double, Double, DoubleExpectation)] = [
        (.pow, .nan, 2.0, .nan),
        (.pow, 2.0, .nan, .nan),
        (.pow, .nan, 0.0, .exact(1.0)),
        (.pow, .infinity, 0.0, .exact(1.0)),
        (.pow, 0.0, 0.0, .exact(1.0)),
        (.pow, .infinity, 2.0, .anyInf),
        (.pow, 1.0, .nan, .exact(1.0)),
        (.pow, 1.0, .infinity, .exact(1.0)),
        (.pow, -2.0, 0.5, .nan),
        (.pow, -3.0, 1.5, .nan),
        (.pow, 0.0, -1.0, .posInf),
        (.pow, -0.0, -1.0, .negInf),
        (.pow, -0.0, -3.0, .negInf),
        (.pow, -0.0, -2.0, .posInf),
        (.pow, -1.0, .infinity, .exact(1.0)),
        (.pow, -1.0, -.infinity, .exact(1.0)),
        (.pow, .infinity, -1.0, .posZero),
        (.hypot, .infinity, .nan, .anyInf),
        (.hypot, .infinity, .infinity, .anyInf),
        (.hypot, .nan, 0.0, .nan),
        (.hypot, 0.0, 0.0, .exact(0.0)),
        (.log, -1.0, 2.0, .nan),
        (.log, 0.0, 2.0, .negInf),
        (.log, 4.0, -2.0, .nan),
        (.log, 4.0, 0.0, .nan),
        (.log, 1.0, 1.0, .nan),
        (.log, 2.0, 1.0, .nan),
        (.log, .infinity, 2.0, .posInf),
        (.log, .nan, 2.0, .nan),
        (.log, 4.0, .nan, .nan),
        (.atan2, .infinity, .infinity, .approx(.pi / 4)),
        (.atan2, -0.0, 1.0, .negZero),
        (.atan2, 0.0, -1.0, .approx(.pi)),
        (.atan2, -0.0, -1.0, .approx(-.pi)),
        (.atan2, .infinity, 1.0, .approx(.pi / 2)),
        (.atan2, -.infinity, 1.0, .approx(-.pi / 2)),
        (.atan2, 1.0, .infinity, .approx(0.0)),
        (.atan2, -1.0, .infinity, .negZero),
        (.atan2, 1.0, -.infinity, .approx(.pi)),
        (.atan2, -1.0, -.infinity, .approx(-.pi)),
        (.atan2, .nan, 1.0, .nan),
        (.atan2, 1.0, .nan, .nan),
        (.atan2, 0.0, 0.0, .posZero),
        (.atan2, -0.0, 0.0, .negZero),
        (.atan2, 0.0, -0.0, .approx(.pi)),
        (.atan2, -0.0, -0.0, .approx(-.pi)),
        (.atan2, 0.0, .infinity, .posZero),
        (.atan2, -0.0, .infinity, .negZero),
        (.atan2, 0.0, -.infinity, .approx(.pi)),
        (.atan2, -0.0, -.infinity, .approx(-.pi)),
        (.atan2, -.infinity, .infinity, .approx(-.pi / 4)),
        (.atan2, .infinity, -.infinity, .approx(3 * .pi / 4)),
        (.atan2, -.infinity, -.infinity, .approx(-3 * .pi / 4)),
        (.ieeeRem, 5.0, 3.0, .approx(-1.0)),
        (.ieeeRem, .nan, 1.0, .nan),
        (.ieeeRem, 5.0, 0.0, .nan),
        (.nextTowards, 1.0, .infinity, .exact(Double(1.0).nextUp)),
        (.nextTowards, 1.0, -.infinity, .exact(Double(1.0).nextDown)),
        (.nextTowards, 1.0, 1.0, .exact(1.0)),
        (.nextTowards, .nan, 1.0, .nan),
    ]

    @Test(arguments: Self.binaryDoubleCases)
    func testBinaryDoubleEdgeCases(op: BinaryDoubleOp, lhs: Double, rhs: Double, expected: DoubleExpectation) {
        assertDouble(doubleFromBits(op.apply(doubleToBits(lhs), doubleToBits(rhs))), expected)
    }

    private static let unaryFloatCases: [(UnaryFloatOp, Float, FloatExpectation)] = [
        (.sqrt, 0.0, .exact(0.0)),
        (.sqrt, .nan, .nan),
        (.sqrt, -1.0, .nan),
        (.sqrt, .infinity, .posInf),
        (.ceil, .nan, .nan),
        (.ceil, .infinity, .anyInf),
        (.ceil, -.infinity, .anyInf),
        (.floor, .nan, .nan),
        (.floor, .infinity, .anyInf),
        (.floor, -.infinity, .anyInf),
        (.floor, -0.0, .negZero),
        (.truncate, 2.9, .exact(2.0)),
        (.truncate, -2.9, .exact(-2.0)),
        (.truncate, .nan, .nan),
        (.truncate, -0.0, .negZero),
        (.round, .infinity, .anyInf),
        (.round, -.infinity, .anyInf),
        (.exp, .nan, .nan),
        (.exp, .infinity, .anyInf),
        (.exp, -.infinity, .exact(0.0)),
        (.ln, 0.0, .negInf),
        (.ln, -1.0, .nan),
        (.ln, .nan, .nan),
        (.log2, 1.0, .exact(0.0)),
        (.log2, 0.0, .negInf),
        (.log2, .nan, .nan),
        (.log2, -1.0, .nan),
        (.log2, .infinity, .posInf),
        (.log10, 1.0, .exact(0.0)),
        (.log10, 0.0, .negInf),
        (.log10, .nan, .nan),
        (.log10, -1.0, .nan),
        (.log10, .infinity, .posInf),
        (.sin, .nan, .nan),
        (.sin, .infinity, .nan),
        (.cos, .nan, .nan),
        (.asin, 2.0, .nan),
        (.acos, 2.0, .nan),
        (.tan, .infinity, .nan),
        (.tan, -.infinity, .nan),
        (.sinh, 0.0, .approx(0.0)),
        (.sinh, .nan, .nan),
        (.sinh, -.infinity, .negInf),
        (.cosh, 0.0, .approx(1.0)),
        (.cosh, .nan, .nan),
        (.cosh, -.infinity, .posInf),
        (.tanh, .infinity, .approx(1.0)),
        (.tanh, -.infinity, .approx(-1.0)),
        (.tanh, .nan, .nan),
        (.acosh, 1.0, .approx(0.0)),
        (.acosh, 0.5, .nan),
        (.asinh, 0.0, .approx(0.0)),
        (.atanh, 1.0, .anyInf),
        (.atanh, -1.0, .negInf),
        (.cbrt, -8.0, .approx(-2.0)),
        (.cbrt, 0.0, .exact(0.0)),
        (.cbrt, .nan, .nan),
        (.cbrt, -0.0, .negZero),
        (.cbrt, .infinity, .anyInf),
        (.cbrt, -.infinity, .negInf),
        (.ulp, 0.0, .exact(Float(0.0).ulp)),
        (.ulp, -0.0, .exact(.leastNonzeroMagnitude)),
        (.ulp, .infinity, .exact(.infinity)),
        (.ulp, -.infinity, .exact(.infinity)),
        (.ulp, .nan, .nan),
        (.nextUp, .greatestFiniteMagnitude, .anyInf),
        (.nextUp, -.infinity, .exact(-.greatestFiniteMagnitude)),
        (.nextDown, .nan, .nan),
        (.nextDown, .infinity, .exact(.greatestFiniteMagnitude)),
    ]

    @Test(arguments: Self.unaryFloatCases)
    func testUnaryFloatEdgeCases(op: UnaryFloatOp, input: Float, expected: FloatExpectation) {
        assertFloat(floatFromBits(op.apply(floatToBits(input))), expected)
    }

    private static let binaryFloatCases: [(BinaryFloatOp, Float, Float, FloatExpectation)] = [
        (.pow, -2.0, 0.5, .nan),
        (.pow, 0.0, -1.0, .posInf),
        (.pow, -0.0, -1.0, .negInf),
        (.pow, -1.0, .infinity, .exact(1.0)),
        (.pow, -1.0, -.infinity, .exact(1.0)),
        (.pow, .infinity, -1.0, .posZero),
        (.pow, 2.0, 3.0, .approx(8.0)),
        (.pow, .nan, 2.0, .nan),
        (.hypot, .infinity, .nan, .anyInf),
        (.hypot, .nan, 0.0, .nan),
        (.log, -1.0, 2.0, .nan),
        (.log, 0.0, 2.0, .negInf),
        (.log, 4.0, -2.0, .nan),
        (.log, 4.0, 0.0, .nan),
        (.log, 1.0, 1.0, .nan),
        (.log, 2.0, 1.0, .nan),
        (.log, .infinity, 2.0, .posInf),
        (.log, .nan, 2.0, .nan),
        (.atan2, .nan, 1.0, .nan),
        (.atan2, 1.0, .nan, .nan),
        (.atan2, .infinity, 1.0, .approx(.pi / 2)),
        (.atan2, -.infinity, 1.0, .approx(-.pi / 2)),
        (.atan2, -0.0, 0.0, .negZero),
        (.atan2, -.infinity, .infinity, .approx(-.pi / 4)),
        (.atan2, .infinity, -.infinity, .approx(3 * .pi / 4)),
        (.atan2, -.infinity, -.infinity, .approx(-3 * .pi / 4)),
        (.ieeeRem, 5.0, 3.0, .approx(-1.0)),
        (.ieeeRem, .nan, 1.0, .nan),
        (.nextTowards, 1.0, .infinity, .exact(Float(1.0).nextUp)),
        (.nextTowards, 1.0, -.infinity, .exact(Float(1.0).nextDown)),
        (.nextTowards, .nan, 1.0, .nan),
    ]

    @Test(arguments: Self.binaryFloatCases)
    func testBinaryFloatEdgeCases(op: BinaryFloatOp, lhs: Float, rhs: Float, expected: FloatExpectation) {
        assertFloat(floatFromBits(op.apply(floatToBits(lhs), floatToBits(rhs))), expected)
    }

    @Test(arguments: [
        (2.0, 3, DoubleExpectation.approx(8.0)),
        (0.0, -1, .posInf),
        (-0.0, -1, .negInf),
        (.infinity, -1, .posZero),
    ])
    func testPowDoubleIntEdgeCases(base: Double, exp: Int, expected: DoubleExpectation) {
        assertDouble(doubleFromBits(__kk_math_pow_int(doubleToBits(base), exp)), expected)
    }

    @Test(arguments: [
        (Float(2.0), 3, FloatExpectation.approx(8.0)),
        (0.0, -1, .posInf),
        (-0.0, -1, .negInf),
        (.infinity, -1, .posZero),
    ])
    func testPowFloatIntEdgeCases(base: Float, exp: Int, expected: FloatExpectation) {
        assertFloat(floatFromBits(__kk_math_pow_float_int(floatToBits(base), exp)), expected)
    }

    @Test
    func testUlpFiniteBoundaries() {
        for (value, expected) in [
            (Double.leastNonzeroMagnitude, Double.leastNonzeroMagnitude),
            (.leastNormalMagnitude, .leastNonzeroMagnitude),
            (1.0, Double(sign: .plus, exponent: -52, significand: 1)),
            (.greatestFiniteMagnitude, Double(sign: .plus, exponent: 971, significand: 1)),
        ] {
            #expect(doubleFromBits(__kk_double_ulp(doubleToBits(value))) == expected)
            #expect(doubleFromBits(__kk_double_ulp(doubleToBits(-value))) == expected)
        }
        for (value, expected) in [
            (Float.leastNonzeroMagnitude, Float.leastNonzeroMagnitude),
            (.leastNormalMagnitude, .leastNonzeroMagnitude),
            (1.0, Float(sign: .plus, exponent: -23, significand: 1)),
            (.greatestFiniteMagnitude, Float(sign: .plus, exponent: 104, significand: 1)),
        ] {
            #expect(floatFromBits(__kk_float_ulp(floatToBits(value))) == expected)
            #expect(floatFromBits(__kk_float_ulp(floatToBits(-value))) == expected)
        }
    }

    @Test
    func testIntegerAndFloatingConversionEdgeCases() {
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
}
#endif
