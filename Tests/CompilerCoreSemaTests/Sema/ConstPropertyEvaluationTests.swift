#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ConstPropertyEvaluationTests {
    @Test
    func foldsCharArithmeticComparisonsAndInversion() throws {
        let ctx = try semaContext(from: """
        package expressions
        const val A = 1 + 2
        const val B = "x" + "y"
        const val C = A * 10
        const val D = 1 shl 4
        const val E = 'a' + 1
        const val F = A == 3
        const val PREVIOUS = E - 1
        const val DISTANCE = 'z' - 'a'
        const val WRAPPED = '\\uFFFF' + 1
        const val UNDERFLOW = '\\u0000' - 1
        const val EQ = E == 'b'
        const val NE = A != 4
        const val LT = 'a' < E
        const val LE = A <= 3
        const val GT = 9007199254740993L > 9007199254740992L
        const val GE = D >= C
        const val FLAGS = (F && LT) || GE
        const val BOOL_EQ = FLAGS == true
        const val TEXT_EQ = B == "xy"
        const val FLOAT_LT = 1.5f < 2.0f
        const val DOUBLE_GE = 2.0 >= 1.5
        const val FLOAT_ROUNDED = 16777217f == 16777216f
        const val MIXED_LT = A < 3.5
        const val MIXED_ROUNDED = 16777217 > 16777216f
        const val NAN_EQ = Double.NaN == Double.NaN
        const val NAN_NE = Double.NaN != Double.NaN
        const val NAN_LE = Double.NaN <= 0.0
        const val SIGNED_ZERO = -0.0 == 0.0
        const val INVERTED = D.inv()
        const val LONG_INVERTED = 0L.inv()
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let expected: [String: KIRExprKind] = [
            "A": .intLiteral(3), "B": .stringLiteral(ctx.interner.intern("xy")),
            "C": .intLiteral(30), "D": .intLiteral(16), "E": .charLiteral(98),
            "F": .boolLiteral(true), "PREVIOUS": .charLiteral(97),
            "DISTANCE": .intLiteral(25), "WRAPPED": .charLiteral(0),
            "UNDERFLOW": .charLiteral(65535), "EQ": .boolLiteral(true),
            "NE": .boolLiteral(true), "LT": .boolLiteral(true),
            "LE": .boolLiteral(true), "GT": .boolLiteral(true),
            "GE": .boolLiteral(false), "FLAGS": .boolLiteral(true),
            "BOOL_EQ": .boolLiteral(true), "TEXT_EQ": .boolLiteral(true),
            "FLOAT_LT": .boolLiteral(true), "DOUBLE_GE": .boolLiteral(true),
            "FLOAT_ROUNDED": .boolLiteral(true), "NAN_EQ": .boolLiteral(true),
            "MIXED_LT": .boolLiteral(true), "MIXED_ROUNDED": .boolLiteral(false),
            "NAN_NE": .boolLiteral(false), "NAN_LE": .boolLiteral(false),
            "SIGNED_ZERO": .boolLiteral(false),
            "INVERTED": .intLiteral(-17), "LONG_INVERTED": .longLiteral(-1),
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(fqName: ["expressions", name].map { ctx.interner.intern($0) }))
            #expect(sema.symbols.constValueExprKind(for: symbol) == value, "Incorrect constant for \(name)")
            let property = try #require(sema.symbols.propertyType(for: symbol))
            if case .charLiteral = value { #expect(property == sema.types.charType) }
            if case .boolLiteral = value { #expect(property == sema.types.booleanType) }
        }
    }

    @Test
    func foldsDeclaredFloatingModConstants() throws {
        let ctx = try semaContext(from: """
        package floatingModConstants
        const val FLOAT_FLOAT: Float = (-7.0f).mod(other = 3.0f)
        const val FLOAT_DOUBLE: Double = (-7.0f).mod(other = 3.0)
        const val DOUBLE_FLOAT: Double = (-7.0).mod(other = 3.0f)
        const val DOUBLE_DOUBLE: Double = 7.0.mod(other = -3.0)
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let expected: [String: KIRExprKind] = [
            "FLOAT_FLOAT": .floatLiteral(2.0),
            "FLOAT_DOUBLE": .doubleLiteral(2.0),
            "DOUBLE_FLOAT": .doubleLiteral(2.0),
            "DOUBLE_DOUBLE": .doubleLiteral(-2.0),
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(fqName: ["floatingModConstants", name].map { ctx.interner.intern($0) }))
            #expect(sema.symbols.constValueExprKind(for: symbol) == value, "Incorrect constant for \(name)")
        }
    }

    @Test
    func foldsFloatingPointArithmeticAndDivisionByZero() throws {
        let source = """
        package floatingConstants
        const val FLOAT_INFINITY = 1.0F / 0.0F
        const val NEGATIVE_FLOAT_INFINITY = -1.0F / 0.0F
        const val FLOAT_NAN = 0.0F / 0.0F
        const val FLOAT_SUM = 1.5F + 0.5F
        const val DOUBLE_INFINITY = 1.0 / 0.0
        const val DOUBLE_NAN = 0.0 / 0.0
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let sema = try #require(ctx.sema)

        for (name, expected) in [
            ("FLOAT_INFINITY", Double.infinity),
            ("NEGATIVE_FLOAT_INFINITY", -Double.infinity),
            ("FLOAT_SUM", 2.0),
        ] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["floatingConstants", name].map { ctx.interner.intern($0) }))
            guard case let .floatLiteral(value) = sema.symbols.constValueExprKind(for: symbol) else {
                Issue.record("Missing Float constant for \(name)")
                continue
            }
            #expect(value == expected)
        }

        let doubleInfinity = try #require(sema.symbols.lookup(fqName: ["floatingConstants", "DOUBLE_INFINITY"].map { ctx.interner.intern($0) }))
        guard case let .doubleLiteral(doubleInfinityValue) = sema.symbols.constValueExprKind(for: doubleInfinity) else {
            Issue.record("Missing Double Infinity constant")
            return
        }
        #expect(doubleInfinityValue == .infinity)

        let floatNaN = try #require(sema.symbols.lookup(fqName: ["floatingConstants", "FLOAT_NAN"].map { ctx.interner.intern($0) }))
        guard case let .floatLiteral(floatNaNValue) = sema.symbols.constValueExprKind(for: floatNaN) else {
            Issue.record("Missing Float NaN constant")
            return
        }
        #expect(floatNaNValue.isNaN)

        let doubleNaN = try #require(sema.symbols.lookup(fqName: ["floatingConstants", "DOUBLE_NAN"].map { ctx.interner.intern($0) }))
        guard case let .doubleLiteral(doubleNaNValue) = sema.symbols.constValueExprKind(for: doubleNaN) else {
            Issue.record("Missing Double NaN constant")
            return
        }
        #expect(doubleNaNValue.isNaN)
        
    }

    @Test
    func foldsResolvedReferencesAndBitwiseCalls() throws {
        let ctx = try semaContext(from: [
            """
            package constants
            import constants.Later.CODE as importedCode
            class Limits { companion object { const val MIN: Long = Long.MIN_VALUE } }
            interface Sized { companion object { const val BITS: Int = Int.SIZE_BITS } }
            const val COMPANION_MIN: Long = Limits.MIN
            const val COMPANION_BITS: Int = Sized.BITS
            object First { const val CODE: Int = Later.CODE + 1 }
            const val IMPORTED: Int = importedCode
            const val LONG_BASE: Long = 1
            const val LONG_SHIFT: Long = LONG_BASE shl 63
            const val SHIFTED: Int = 0xFF ushr 4
            const val UNSIGNED_SHIFT: Int = -1 ushr 1
            const val MASKED: Int = 1 shl 32
            const val NEGATIVE_SHIFT: Int = 1 shl -1
            const val BITS: Int = (0xF0 or 0x0F) xor (0xFF and 0x0F)
            const val LONG_MASKED: Long = -1L ushr 64
            const val LONG_BITS: Long = (0xF0L or 0x0FL) xor (0xFFL and 0x0FL)
            const val INFERRED_LONG = 2147483648
            const val INFERRED_SHIFT: Long = INFERRED_LONG shr 31
            const val DOT: Int = 255.ushr(4)
            const val WRAP: Int = Int.MAX_VALUE + 1
            const val NESTED: Int = (First.CODE shl 1) + SHIFTED
            """,
            """
            package constants
            object Later { const val CODE: Int = 65 }
            """,
        ], includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let expectedInts: [String: Int64] = [
            "CODE": 66, "IMPORTED": 65, "SHIFTED": 15, "UNSIGNED_SHIFT": 2147483647,
            "MASKED": 1, "NEGATIVE_SHIFT": -2147483648, "BITS": 240,
            "DOT": 15, "WRAP": -2147483648, "NESTED": 147, "COMPANION_BITS": 32,
        ]
        for (name, value) in expectedInts {
            let path = name == "CODE" ? ["constants", "First", name] : ["constants", name]
            let symbol = try #require(sema.symbols.lookup(fqName: path.map { ctx.interner.intern($0) }))
            guard case let .intLiteral(actual) = sema.symbols.constValueExprKind(for: symbol) else {
                Issue.record("Missing Int constant for \(name)")
                continue
            }
            #expect(actual == value)
        }
        for (name, value) in [("LONG_BASE", Int64(1)), ("LONG_SHIFT", Int64.min), ("LONG_MASKED", -1), ("LONG_BITS", 240), ("COMPANION_MIN", Int64.min), ("INFERRED_LONG", 2147483648), ("INFERRED_SHIFT", 1)] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["constants", name].map { ctx.interner.intern($0) }))
            guard case let .longLiteral(actual) = sema.symbols.constValueExprKind(for: symbol) else {
                Issue.record("Missing Long constant for \(name)")
                continue
            }
            #expect(actual == value)
        }
        let min = try #require(sema.symbols.allSymbols().first {
            $0.name == ctx.interner.intern("MIN") && $0.flags.contains(.constValue)
        })
        guard case let .longLiteral(value) = sema.symbols.constValueExprKind(for: min.id) else {
            Issue.record("Missing Long.MIN_VALUE constant")
            return
        }
        #expect(value == Int64.min)
    }

    @Test
    func foldsUnsignedPrimitiveCompanionConstants() throws {
        let ctx = try semaContext(from: """
        package unsignedConstants
        const val UBYTE_MIN = UByte.MIN_VALUE
        const val UBYTE_MAX = UByte.MAX_VALUE
        const val UBYTE_BITS = UByte.SIZE_BITS
        const val UBYTE_BYTES = UByte.SIZE_BYTES
        const val USHORT_MIN = UShort.MIN_VALUE
        const val USHORT_MAX = UShort.MAX_VALUE
        const val USHORT_BITS = UShort.SIZE_BITS
        const val USHORT_BYTES = UShort.SIZE_BYTES
        const val UINT_MIN = UInt.MIN_VALUE
        const val UINT_MAX = UInt.MAX_VALUE
        const val UINT_BITS = UInt.SIZE_BITS
        const val UINT_BYTES = UInt.SIZE_BYTES
        const val ULONG_MIN = ULong.MIN_VALUE
        const val ULONG_MAX = ULong.MAX_VALUE
        const val ULONG_BITS = ULong.SIZE_BITS
        const val ULONG_BYTES = ULong.SIZE_BYTES
        const val EXPLICIT_COMPANION_MAX: UInt = UInt.Companion.MAX_VALUE
        const val ALIASED_MAX = UINT_MAX
        """, includeStdlib: true)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let expected: [String: KIRExprKind] = [
            "UBYTE_MIN": .uintLiteral(0),
            "UBYTE_MAX": .uintLiteral(255),
            "UBYTE_BITS": .intLiteral(8),
            "UBYTE_BYTES": .intLiteral(1),
            "USHORT_MIN": .uintLiteral(0),
            "USHORT_MAX": .uintLiteral(65535),
            "USHORT_BITS": .intLiteral(16),
            "USHORT_BYTES": .intLiteral(2),
            "UINT_MIN": .uintLiteral(0),
            "UINT_MAX": .uintLiteral(UInt64(UInt32.max)),
            "UINT_BITS": .intLiteral(32),
            "UINT_BYTES": .intLiteral(4),
            "ULONG_MIN": .ulongLiteral(0),
            "ULONG_MAX": .ulongLiteral(UInt64.max),
            "ULONG_BITS": .intLiteral(64),
            "ULONG_BYTES": .intLiteral(8),
            "EXPLICIT_COMPANION_MAX": .uintLiteral(UInt64(UInt32.max)),
            "ALIASED_MAX": .uintLiteral(UInt64(UInt32.max)),
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["unsignedConstants", name].map { ctx.interner.intern($0) }
            ))
            #expect(sema.symbols.constValueExprKind(for: symbol) == value, "Incorrect constant for \(name)")
        }
    }

    @Test
    func foldsPrimitiveMemberCallsAndAliasedStringConcatenation() throws {
        let ctx = try semaContext(from: [
            """
            package memberConstants.source
            const val TRUE = true
            const val TEXT = "source"
            const val LONG = 5L
            """,
            """
            package memberConstants.consumer
            import memberConstants.source.TRUE as importedTrue
            import memberConstants.source.TEXT as importedText
            import memberConstants.source.LONG as importedLong
            const val NOT = importedTrue.not()
            const val AND = importedTrue.and(true)
            const val OR = false.or(importedTrue)
            const val XOR = importedTrue.xor(false)
            const val CHAR_PLUS = 'A'.plus(2)
            const val CHAR_MINUS = 'z'.minus('a')
            const val BYTE_PLUS = 120.toByte().plus(10.toByte())
            const val LONG_PLUS = importedLong.plus(3L)
            const val LONG_REM = importedLong.rem(3L)
            const val INT_FLOOR_DIV = (-7).floorDiv(3)
            const val INT_FLOOR_MOD = (-7).mod(3)
            const val DOUBLE_FLOOR_MOD = (-7.0).mod(3.0)
            const val DOUBLE_MOD_ZERO = 1.0.mod(0.0)
            const val STRING_MEMBER_PLUS = importedText.plus("!")
            const val STRING_MIXED_MEMBER_PLUS = importedText.plus(5)
            const val STRING_BINARY_PLUS = importedText + "?"
            """,
        ], includeStdlib: true)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let expected: [String: KIRExprKind] = [
            "NOT": .boolLiteral(false),
            "AND": .boolLiteral(true),
            "OR": .boolLiteral(true),
            "XOR": .boolLiteral(true),
            "CHAR_PLUS": .charLiteral(67),
            "CHAR_MINUS": .intLiteral(25),
            "BYTE_PLUS": .intLiteral(130),
            "LONG_PLUS": .longLiteral(8),
            "LONG_REM": .longLiteral(2),
            "INT_FLOOR_DIV": .intLiteral(-3),
            "INT_FLOOR_MOD": .intLiteral(2),
            "DOUBLE_FLOOR_MOD": .doubleLiteral(2),
            "STRING_MEMBER_PLUS": .stringLiteral(ctx.interner.intern("source!")),
            "STRING_MIXED_MEMBER_PLUS": .stringLiteral(ctx.interner.intern("source5")),
            "STRING_BINARY_PLUS": .stringLiteral(ctx.interner.intern("source?")),
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["memberConstants", "consumer", name].map { ctx.interner.intern($0) }
            ))
            #expect(sema.symbols.constValueExprKind(for: symbol) == value, "Incorrect constant for \(name)")
        }
        let zeroDivisorMod = try #require(sema.symbols.lookup(
            fqName: ["memberConstants", "consumer", "DOUBLE_MOD_ZERO"].map { ctx.interner.intern($0) }
        ))
        guard case let .doubleLiteral(doubleModZeroValue) = sema.symbols.constValueExprKind(for: zeroDivisorMod) else {
            Issue.record("Missing Double modulo-by-zero constant")
            return
        }
        #expect(doubleModZeroValue.isNaN)
    }

    @Test
    func foldsSmallSubnormalConcatenationWithJavaDigits() throws {
        let ctx = try semaContext(from: """
        package subnormalTextConstants
        const val DOUBLE_TWO = "" + 2 * Double.MIN_VALUE
        const val DOUBLE_TEN = "" + 10 * Double.MIN_VALUE
        const val FLOAT_THREE = "" + 3 * Float.MIN_VALUE
        const val FLOAT_MIN = "" + Float.MIN_VALUE
        const val FLOAT_SEVENTY_ONE = "" + 71 * Float.MIN_VALUE
        """, includeStdlib: true)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let expected = [
            "DOUBLE_TWO": "9.9E-324", "DOUBLE_TEN": "4.9E-323",
            "FLOAT_THREE": "4.2E-45", "FLOAT_MIN": "1.4E-45", "FLOAT_SEVENTY_ONE": "9.9E-44",
        ]
        for (name, text) in expected {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["subnormalTextConstants", name].map { ctx.interner.intern($0) }
            ))
            #expect(
                sema.symbols.constValueExprKind(for: symbol) == .stringLiteral(ctx.interner.intern(text)),
                "Incorrect constant for \(name)"
            )
        }
    }

    @Test
    func foldsMixedIntLongFloorDivAndModWithKotlinResultTypes() throws {
        let ctx = try semaContext(from: """
        package mixedFloorConstants
        const val INT_MOD_LONG = 7.mod(-3L)
        const val INT_FLOOR_DIV_LONG = 7.floorDiv(-3L)
        const val LONG_MOD_INT = (-5L).mod(3)
        const val INT_MOD_BYTE: Byte = 7.mod((-3).toByte())
        const val LONG_MOD_INT_WRAPS = (5L.mod(3) + Int.MAX_VALUE).toLong()
        const val LONG_FLOOR_DIV_INT = Long.MAX_VALUE.floorDiv(-1)
        """, includeStdlib: true)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let expected: [String: KIRExprKind] = [
            "INT_MOD_LONG": .longLiteral(-2),
            "INT_FLOOR_DIV_LONG": .longLiteral(-3),
            "LONG_MOD_INT": .intLiteral(1),
            "INT_MOD_BYTE": .intLiteral(-2),
            "LONG_MOD_INT_WRAPS": .longLiteral(-2_147_483_647),
            "LONG_FLOOR_DIV_INT": .longLiteral(-9_223_372_036_854_775_807),
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["mixedFloorConstants", name].map { ctx.interner.intern($0) }
            ))
            #expect(sema.symbols.constValueExprKind(for: symbol) == value, "Incorrect constant for \(name)")
        }
    }

    @Test
    func doesNotFoldAUserExtensionInTheKotlinPackage() throws {
        let context = try semaContext(from: """
        package kotlin
        fun Int.mod(other: Int): Int = 91
        fun Double.mod(marker: Float): Double = 91.0
        fun Int.toLong(): Long = 91L
        const val USER_VALUE = 7.mod(3)
        const val USER_CONVERTED = 7.toLong()
        const val USER_FLOATING_VALUE = 7.0.mod(marker = 3.0f)
        """, expecting: [.error("KSWIFTK-SEMA-0083", count: 2)], includeStdlib: false)
        #expect(context.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0083" }.count == 2)
        let sema = try #require(context.sema)
        let converted = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "USER_CONVERTED"].map { context.interner.intern($0) }
        ))
        #expect(sema.symbols.constValueExprKind(for: converted) == .longLiteral(7))
    }

    @Test
    func foldsFloatingFloorModWithInfiniteDivisor() throws {
        let ctx = try semaContext(from: """
        package infiniteModConstants
        const val DOUBLE_NEGATIVE = (-1.0).mod(Double.POSITIVE_INFINITY)
        const val DOUBLE_POSITIVE = 1.0.mod(Double.NEGATIVE_INFINITY)
        const val DOUBLE_SAME_SIGN = 1.0.mod(Double.POSITIVE_INFINITY)
        const val FLOAT_NEGATIVE = (-1.0f).mod(Float.POSITIVE_INFINITY)
        """, includeStdlib: true)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let expected: [String: KIRExprKind] = [
            "DOUBLE_NEGATIVE": .doubleLiteral(.infinity),
            "DOUBLE_POSITIVE": .doubleLiteral(-.infinity),
            "DOUBLE_SAME_SIGN": .doubleLiteral(1.0),
            "FLOAT_NEGATIVE": .floatLiteral(.infinity),
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["infiniteModConstants", name].map { ctx.interner.intern($0) }
            ))
            #expect(sema.symbols.constValueExprKind(for: symbol) == value, "Incorrect constant for \(name)")
        }
    }

    @Test
    func foldsCharCodeNumericConversionConstInitializers() throws {
        let ctx = try semaContext(from: """
        package charCodeConstants
        private const val CR: Byte = '\\r'.code.toByte()
        private const val LF: Byte = '\\n'.code.toByte()
        const val CODE: Int = '\\r'.code
        const val WIDE_CODE: Long = '\\uFFFF'.code.toLong()
        """, includeStdlib: true)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let expected: [String: KIRExprKind] = [
            "CR": .intLiteral(13),
            "LF": .intLiteral(10),
            "CODE": .intLiteral(13),
            "WIDE_CODE": .longLiteral(65535),
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["charCodeConstants", name].map { ctx.interner.intern($0) }
            ))
            #expect(sema.symbols.constValueExprKind(for: symbol) == value, "Incorrect constant for \(name)")
        }
    }

    /// kotlinc's constant evaluator orders floating-point values with
    /// `compareTo` (-0.0 < 0.0, NaN above everything), folds `mod` with an
    /// infinite divisor through the sign adjustment, and evaluates
    /// `Double`/`Float` conversions with saturation.
    @Test
    func foldsFloatingPointOrderingModAndConversionsLikeKotlinc() throws {
        let ctx = try semaContext(from: """
        package floatingConstEval
        const val INF = 1.0 / 0.0
        const val NAN_LT = 0.0 < Double.NaN
        const val NAN_GE = Double.NaN >= 1.0
        const val NEG_ZERO_LT = -0.0 < 0.0
        const val NEG_ZERO_GE = -0.0 >= 0.0
        const val FLOAT_NAN_GT = Float.NaN > Float.POSITIVE_INFINITY
        const val MIXED_NAN_LT = 1 < Double.NaN
        const val MOD_POS_INF = (-1.0).mod(INF)
        const val MOD_NEG_INF = 1.0.mod(-INF)
        const val FLOAT_MOD_INF = (-1.0f).mod(1.0f / 0.0f)
        const val TO_INT = 3.9.toInt()
        const val NEG_TO_INT = (-3.9).toInt()
        const val NAN_TO_INT = Double.NaN.toInt()
        const val BIG_TO_INT = 1.0E300.toInt()
        const val SMALL_TO_LONG = (-1.0E300).toLong()
        const val FLOAT_TO_LONG = (-2.5f).toLong()
        const val TO_FLOAT = 1.1.toFloat()
        const val TO_DOUBLE = 0.1f.toDouble()
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let expected: [String: KIRExprKind] = [
            "NAN_LT": .boolLiteral(true), "NAN_GE": .boolLiteral(true),
            "NEG_ZERO_LT": .boolLiteral(true), "NEG_ZERO_GE": .boolLiteral(false),
            "FLOAT_NAN_GT": .boolLiteral(true), "MIXED_NAN_LT": .boolLiteral(true),
            "MOD_POS_INF": .doubleLiteral(.infinity), "MOD_NEG_INF": .doubleLiteral(-.infinity),
            "FLOAT_MOD_INF": .floatLiteral(.infinity),
            "TO_INT": .intLiteral(3), "NEG_TO_INT": .intLiteral(-3), "NAN_TO_INT": .intLiteral(0),
            "BIG_TO_INT": .intLiteral(Int64(Int32.max)), "SMALL_TO_LONG": .longLiteral(.min),
            "FLOAT_TO_LONG": .longLiteral(-2),
            "TO_FLOAT": .floatLiteral(Double(Float(1.1))), "TO_DOUBLE": .doubleLiteral(Double(Float(0.1))),
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(fqName: ["floatingConstEval", name].map { ctx.interner.intern($0) }))
            #expect(sema.symbols.constValueExprKind(for: symbol) == value, "Incorrect constant for \(name)")
        }
    }

    /// `1u + 2u` is not foldable here, so the String concatenation must not
    /// render it as the text "1" + "2"; kotlinc rejects the initializer.
    @Test
    func rejectsUnsignedArithmeticInsideStringConcatenation() throws {
        let ctx = try semaContext(from: """
        package unsignedConcat
        const val TEXT = "u " + (1u + 2u)
        const val LONG_TEXT = "l " + (1uL + 2uL)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0083", atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0083")
        #expect(errors.count == 2, "Expected unsigned arithmetic concat to be non-constant: \(errors)")
        let sema = try #require(ctx.sema)
        for name in ["TEXT", "LONG_TEXT"] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["unsignedConcat", name].map { ctx.interner.intern($0) }))
            #expect(sema.symbols.constValueExprKind(for: symbol) == nil)
        }
    }

    @Test
    func foldsPrimitiveCompareToToStringAndUnaryMemberCalls() throws {
        let ctx = try semaContext(from: """
        package primitiveMemberConstants
        const val ONE_BYTE = 1.toByte()
        const val BYTE_COMPARE = ONE_BYTE.compareTo(2.toByte())
        const val MIXED_COMPARE = 1.compareTo(2L)
        const val CHAR_COMPARE = 'A'.compareTo('B')
        const val BOOLEAN_COMPARE = true.compareTo(false)
        const val FLOAT_COMPARE = 1.5f.compareTo(1.25f)
        const val NAN_COMPARE = Double.NaN.compareTo(1.0)
        const val NEGATIVE_ZERO_COMPARE = (-0.0).compareTo(0.0)
        const val BYTE_UNARY_PLUS = ONE_BYTE.unaryPlus()
        const val BYTE_UNARY_MINUS = ONE_BYTE.unaryMinus()
        const val INT_UNARY_PLUS = 1.unaryPlus()
        const val LONG_UNARY_MINUS = 1L.unaryMinus()
        const val FLOAT_UNARY_MINUS = 1.0f.unaryMinus()
        const val DOUBLE_UNARY_PLUS = (-0.0).unaryPlus()
        const val BOOLEAN_STRING = true.toString()
        const val CHAR_STRING = 'A'.toString()
        const val BYTE_STRING = ONE_BYTE.toString()
        const val FLOAT_STRING = 1.25f.toString()
        const val NAN_STRING = Double.NaN.toString()
        val runtimeInt = 1
        const val NOT_CONSTANT = runtimeInt.toString()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0083", atLeast: true)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1)
        #expect(errors.first?.code == "KSWIFTK-SEMA-0083")

        let sema = try #require(ctx.sema)
        let expected: [String: KIRExprKind] = [
            "BYTE_COMPARE": .intLiteral(-1),
            "MIXED_COMPARE": .intLiteral(-1),
            "CHAR_COMPARE": .intLiteral(-1),
            "BOOLEAN_COMPARE": .intLiteral(1),
            "FLOAT_COMPARE": .intLiteral(1),
            "NAN_COMPARE": .intLiteral(1),
            "NEGATIVE_ZERO_COMPARE": .intLiteral(-1),
            "BYTE_UNARY_PLUS": .intLiteral(1),
            "BYTE_UNARY_MINUS": .intLiteral(-1),
            "INT_UNARY_PLUS": .intLiteral(1),
            "LONG_UNARY_MINUS": .longLiteral(-1),
            "FLOAT_UNARY_MINUS": .floatLiteral(-1.0),
            "BOOLEAN_STRING": .stringLiteral(ctx.interner.intern("true")),
            "CHAR_STRING": .stringLiteral(ctx.interner.intern("A")),
            "BYTE_STRING": .stringLiteral(ctx.interner.intern("1")),
            "FLOAT_STRING": .stringLiteral(ctx.interner.intern("1.25")),
            "NAN_STRING": .stringLiteral(ctx.interner.intern("NaN")),
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["primitiveMemberConstants", name].map { ctx.interner.intern($0) }
            ))
            #expect(sema.symbols.constValueExprKind(for: symbol) == value, "Incorrect constant for \(name)")
        }

        let doubleUnaryPlus = try #require(sema.symbols.lookup(
            fqName: ["primitiveMemberConstants", "DOUBLE_UNARY_PLUS"].map { ctx.interner.intern($0) }
        ))
        guard case let .doubleLiteral(doubleUnaryPlusValue) = sema.symbols.constValueExprKind(for: doubleUnaryPlus) else {
            Issue.record("Missing Double constant for DOUBLE_UNARY_PLUS")
            return
        }
        #expect(doubleUnaryPlusValue == 0.0)
        #expect(doubleUnaryPlusValue.sign == .minus)

        let rejected = try #require(sema.symbols.lookup(
            fqName: ["primitiveMemberConstants", "NOT_CONSTANT"].map { ctx.interner.intern($0) }
        ))
        #expect(sema.symbols.constValueExprKind(for: rejected) == nil)
    }

    @Test
    func foldsLengthOfStringLiteralsAndConstProperties() throws {
        let ctx = try semaContext(from: """
        package stringLengthConstants
        const val BARS = "▁▂▃▄▅▆▇█"
        const val BARS_LENGTH = BARS.length
        const val LAST_BAR_INDEX = BARS.length - 1
        const val LITERAL_LENGTH = "abc".length
        const val UTF16_LENGTH = "😀".length
        const val CONCAT_LENGTH = ("a" + BARS).length
        val runtimeText = "abc"
        const val NOT_CONSTANT = runtimeText.length
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0083", atLeast: true)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1)
        #expect(errors.first?.code == "KSWIFTK-SEMA-0083")

        let sema = try #require(ctx.sema)
        let expected: [String: Int64] = [
            "BARS_LENGTH": 8,
            "LAST_BAR_INDEX": 7,
            "LITERAL_LENGTH": 3,
            "UTF16_LENGTH": 2,
            "CONCAT_LENGTH": 9,
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["stringLengthConstants", name].map { ctx.interner.intern($0) }
            ))
            #expect(sema.symbols.constValueExprKind(for: symbol) == .intLiteral(value), "Incorrect constant for \(name)")
        }
        let rejected = try #require(sema.symbols.lookup(
            fqName: ["stringLengthConstants", "NOT_CONSTANT"].map { ctx.interner.intern($0) }
        ))
        #expect(sema.symbols.constValueExprKind(for: rejected) == nil)
    }

    @Test
    func foldsMixedTypeStringConcatenationConstInitializers() throws {
        let ctx = try semaContext(from: """
        package mixedStringConstants
        const val SIGNED_VALUE = 5
        const val UNSIGNED_VALUE = 5u
        const val SIGNED_LITERAL = "x" + 5
        const val UNSIGNED_LITERAL = "x" + 5u
        const val SIGNED_REFERENCE = "x" + SIGNED_VALUE
        const val UNSIGNED_REFERENCE = "x" + UNSIGNED_VALUE
        val RUNTIME_VALUE = 5
        const val NOT_CONSTANT = "x" + RUNTIME_VALUE
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0083", atLeast: true)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1)
        #expect(errors.first?.code == "KSWIFTK-SEMA-0083")

        let sema = try #require(ctx.sema)
        for name in ["SIGNED_LITERAL", "UNSIGNED_LITERAL", "SIGNED_REFERENCE", "UNSIGNED_REFERENCE"] {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["mixedStringConstants", name].map { ctx.interner.intern($0) }
            ))
            #expect(sema.symbols.constValueExprKind(for: symbol) == .stringLiteral(ctx.interner.intern("x5")))
        }
        let rejected = try #require(sema.symbols.lookup(
            fqName: ["mixedStringConstants", "NOT_CONSTANT"].map { ctx.interner.intern($0) }
        ))
        #expect(sema.symbols.constValueExprKind(for: rejected) == nil)
    }

    /// KUU-3199: kotlinc's constant evaluator folds builtin member calls on
    /// const receivers — Char->Float/Double conversions, String toString/
    /// compareTo/get (including the `s[i]` indexed form), and Float/Double
    /// `mod` across Float/Double argument mixing.
    @Test
    func foldsConstReceiverMemberCallsLikeKotlinc() throws {
        let ctx = try semaContext(from: """
        package constReceiverCalls
        const val ONE_BYTE = 1.toByte()
        const val CONVERT1 = ONE_BYTE.toByte()
        const val CONVERT2 = ONE_BYTE.toInt().toChar()
        const val EQ1 = ONE_BYTE == (2.toByte())
        const val MINUS1 = ONE_BYTE.minus(ONE_BYTE)
        const val CHAR = 'A'
        const val CHAR_TO_FLOAT = CHAR.toFloat()
        const val CHAR_TO_DOUBLE = CHAR.toDouble()
        const val CHAR_TO_FLOAT_LITERAL = 'B'.toFloat()
        const val STRING = "hi"
        const val STRING_TOSTRING = STRING.toString()
        const val LITERAL_TOSTRING = "he".toString()
        const val STRING_COMPARE = STRING.compareTo("he")
        const val STRING_COMPARE_SAME = STRING.compareTo(STRING)
        const val STRING_COMPARE_PREFIX = "he".compareTo(STRING)
        const val STRING_GET = STRING[1]
        const val LITERAL_GET = "abc"[0]
        const val CONCAT_GET = ("a" + STRING)[2]
        const val FLOAT_MOD_DOUBLE = 1.5f.mod(2.0)
        const val DOUBLE_MOD_FLOAT = 2.0.mod(1.5f)
        fun nonConstFun(): Int = 5
        const val BAD = nonConstFun()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0083", atLeast: true)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0083")

        let sema = try #require(ctx.sema)
        let expected: [String: KIRExprKind] = [
            "CONVERT1": .intLiteral(1),
            "CONVERT2": .charLiteral(1),
            "EQ1": .boolLiteral(false),
            "MINUS1": .intLiteral(0),
            "CHAR_TO_FLOAT": .floatLiteral(65),
            "CHAR_TO_DOUBLE": .doubleLiteral(65),
            "CHAR_TO_FLOAT_LITERAL": .floatLiteral(66),
            "STRING_TOSTRING": .stringLiteral(ctx.interner.intern("hi")),
            "LITERAL_TOSTRING": .stringLiteral(ctx.interner.intern("he")),
            // JVM String.compareTo yields the UTF-16 unit/length difference.
            "STRING_COMPARE": .intLiteral(4),
            "STRING_COMPARE_SAME": .intLiteral(0),
            "STRING_COMPARE_PREFIX": .intLiteral(-4),
            "STRING_GET": .charLiteral(105),
            "LITERAL_GET": .charLiteral(97),
            "CONCAT_GET": .charLiteral(105),
            "FLOAT_MOD_DOUBLE": .doubleLiteral(1.5),
            "DOUBLE_MOD_FLOAT": .doubleLiteral(0.5),
        ]
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["constReceiverCalls", name].map { ctx.interner.intern($0) }
            ))
            #expect(sema.symbols.constValueExprKind(for: symbol) == value, "Incorrect constant for \(name)")
        }
        let rejected = try #require(sema.symbols.lookup(
            fqName: ["constReceiverCalls", "BAD"].map { ctx.interner.intern($0) }
        ))
        #expect(sema.symbols.constValueExprKind(for: rejected) == nil)
    }

    /// KUU-3199: kotlinc never treats an unsigned value as a compile-time
    /// constant, so member calls on unsigned receivers stay rejected even
    /// when their result is a signed primitive or a String.
    @Test
    func rejectsMemberCallsOnUnsignedReceivers() throws {
        let ctx = try semaContext(from: """
        package unsignedReceiverCalls
        const val UNSIGNED_COMPARE = 1u.compareTo(2u)
        const val UNSIGNED_TOSTRING = 1u.toString()
        const val UNSIGNED_CONCAT_CALL = "x" + 1u.toString()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0083", atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0083")
        #expect(errors.count == 3, "Expected unsigned receiver calls to be non-constant: \(errors)")
        let sema = try #require(ctx.sema)
        for name in ["UNSIGNED_COMPARE", "UNSIGNED_TOSTRING", "UNSIGNED_CONCAT_CALL"] {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["unsignedReceiverCalls", name].map { ctx.interner.intern($0) }
            ))
            #expect(sema.symbols.constValueExprKind(for: symbol) == nil)
        }
    }

    @Test
    func constValWithGetterReportsGetterDiagnostic() throws {
        let ctx = makeContextFromSource("""
        package constants
        const val A: Int get() = 1
        const val B: Int
        """, includeStdlib: true)
        try runSema(ctx)
        let errors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0081")
        // kotlinc: getter-bearing const reports "cannot have a getter" at the
        // accessor; bare const reports "must have an initializer".
        #expect(errors.count == 2)
        #expect(errors.contains { $0.message == "const 'val' cannot have a getter." })
        #expect(errors.contains { $0.message == "'const val' must have an initializer." })
        // "property must be initialized" also fires for the bare const, like
        // kotlinc, but not for the getter-bearing one (its accessor
        // initializes it).
        let uninit = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0424")
        #expect(uninit.count == 1)
    }

    @Test
    func rejectsNonConstPropertiesUserCallsAndCycles() throws {
        let ctx = try semaContext(from: """
        package invalidConstants
        object Source {
            val plain: Int = 65
            val computed: Int get() = 65
            const val A: Int = B
            const val B: Int = A
        }
        fun compute(): Int = 65
        infix fun Int.custom(other: Int): Int = this + other
        infix fun Byte.ushr(other: Int): Int = 999
        infix fun Int.shl(other: Byte): Int = 999
        fun Byte.inv(): Int = 999
        const val SMALL: Byte = 1
        const val PLAIN: Int = Source.plain
        const val COMPUTED: Int = Source.computed
        const val CALL: Int = compute()
        const val INFIX: Int = 1 custom 2
        const val CUSTOM_SHIFT: Int = SMALL ushr 1
        const val CUSTOM_ARGUMENT: Int = 1 shl SMALL
        const val ZERO: Int = 1 / 0
        const val CONDITIONAL: Int = if (true) 1 else 2
        const val CUSTOM_INVERSION: Int = SMALL.inv()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0083", atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0083")
        #expect(errors.count == 11, "Expected all nonconstant initializers to be rejected: \(errors)")
        let sema = try #require(ctx.sema)
        for name in ["PLAIN", "COMPUTED", "CALL", "INFIX", "CUSTOM_SHIFT", "CUSTOM_ARGUMENT", "ZERO", "CONDITIONAL", "CUSTOM_INVERSION"] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["invalidConstants", name].map { ctx.interner.intern($0) }))
            #expect(sema.symbols.constValueExprKind(for: symbol) == nil)
        }
    }
}
#endif
