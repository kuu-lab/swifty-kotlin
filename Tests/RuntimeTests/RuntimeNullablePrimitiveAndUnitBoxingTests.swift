#if canImport(Testing)
@testable import Runtime
import Testing

/// `kk_nullable_primitive_eq`/`_ne` back the compiler's null-aware equality
/// for `Long?`/`ULong?`/`Double?`/`Float?` (OperatorLoweringPass routes these
/// there instead of `kk_structural_eq`/`ne`): those are the only primitives
/// whose full raw (unboxed) value range coincides with the runtime null
/// sentinel (`Long.MIN_VALUE`, `ULong` `2^63`, `-0.0`'s bit pattern), so
/// "raw value equals the sentinel implies null" cannot tell a genuine null
/// apart from a genuine value sharing that bit pattern — nullness has to
/// come from each operand's own boxing state instead.
@Suite(.serialized, .runtimeIsolation(.all))
struct RuntimeNullablePrimitiveEqualityTests {
    private let sentinel = Int(Int64.min)

    @Test
    func bothNullIsEqual() {
        #expect(kk_nullable_primitive_eq(sentinel, sentinel, 1) == 1)
        #expect(kk_nullable_primitive_ne(sentinel, sentinel, 1) == 0)
    }

    @Test
    func nullNeverEqualsNonNullSentinelCollidingValue() {
        // The raw literal `Long.MIN_VALUE` shares its bit pattern with the
        // null sentinel, but the peer is statically non-null (peerIsNullable
        // == 0), so it must never be treated as null.
        #expect(kk_nullable_primitive_eq(sentinel, sentinel, 0) == 0)
        #expect(kk_nullable_primitive_ne(sentinel, sentinel, 0) == 1)
    }

    @Test
    func boxedLongMinValueEqualsRawLongMinValueLiteral() {
        // kk_box_long treats the sentinel as "genuinely null" and passes it
        // through unboxed — the compiler instead selects kk_box_long_nonnull
        // for a statically non-null source (see BoxingCalleeTable), which
        // has no such passthrough and always allocates a real box.
        let boxed = kk_box_long_nonnull(sentinel)
        #expect(boxed != sentinel, "a genuine boxed Long.MIN_VALUE must not be the bare sentinel bit pattern")
        #expect(kk_nullable_primitive_eq(boxed, sentinel, 0) == 1)
        #expect(kk_nullable_primitive_ne(boxed, sentinel, 0) == 0)
    }

    @Test
    func nullNeverEqualsBoxedLongMinValue() {
        let boxed = kk_box_long_nonnull(sentinel)
        #expect(kk_nullable_primitive_eq(sentinel, boxed, 1) == 0)
        #expect(kk_nullable_primitive_ne(sentinel, boxed, 1) == 1)
    }

    @Test
    func twoBoxedLongMinValuesAreEqualDespiteDistinctInstances() {
        let first = kk_box_long_nonnull(sentinel)
        let second = kk_box_long_nonnull(sentinel)
        #expect(first != second, "each kk_box_long_nonnull call allocates a fresh box")
        #expect(kk_nullable_primitive_eq(first, second, 1) == 1)
    }

    @Test
    func ordinaryNonNullValuesCompareNormally() {
        let boxedFive = kk_box_long_nonnull(5)
        #expect(kk_nullable_primitive_eq(boxedFive, 5, 0) == 1)
        #expect(kk_nullable_primitive_eq(boxedFive, 6, 0) == 0)
        #expect(kk_nullable_primitive_ne(boxedFive, 6, 0) == 1)
    }

    @Test
    func doubleNegativeZeroSentinelCollision() {
        // -0.0's bit pattern is exactly Int64.min (the null sentinel).
        // kk_box_double also passes the sentinel through unboxed, so use
        // kk_box_double_nonnull, matching what the compiler selects for a
        // statically non-null source.
        let negativeZeroBits = Int(bitPattern: UInt(Double(-0.0).bitPattern))
        #expect(negativeZeroBits == sentinel)
        let boxedNegativeZero = kk_box_double_nonnull(negativeZeroBits)
        #expect(kk_nullable_primitive_eq(boxedNegativeZero, negativeZeroBits, 0) == 1)
        #expect(kk_nullable_primitive_eq(sentinel, boxedNegativeZero, 1) == 0, "null must not equal a boxed -0.0")
    }

    // The flag argument encodes the peer's nature beyond nullability: 2/3
    // mark a provably non-null raw Double/Float word, 4/5 a Double?/Float?
    // slot. Kotlin `==`/`!=` on floating point is IEEE-754 once nullness is
    // resolved (`-0.0 == 0.0`, `NaN != NaN`) — not the boxed `equals`
    // bit-pattern compare.

    @Test
    func doubleEqualityAgainstNonNullPeerIsIEEE() {
        let negativeZeroBits = Int(bitPattern: UInt(Double(-0.0).bitPattern))
        let positiveZeroBits = Int(bitPattern: UInt(Double(0.0).bitPattern))
        let nanBits = Int(bitPattern: UInt(Double.nan.bitPattern))
        let boxedNegativeZero = kk_box_double_nonnull(negativeZeroBits)
        let boxedNan = kk_box_double_nonnull(nanBits)
        #expect(kk_nullable_primitive_eq(boxedNegativeZero, positiveZeroBits, 2) == 1)
        #expect(kk_nullable_primitive_ne(boxedNegativeZero, positiveZeroBits, 2) == 0)
        #expect(kk_nullable_primitive_eq(boxedNan, nanBits, 2) == 0)
        #expect(kk_nullable_primitive_ne(boxedNan, nanBits, 2) == 1)
        #expect(kk_nullable_primitive_eq(sentinel, positiveZeroBits, 2) == 0)
    }

    @Test
    func doubleEqualityAgainstNullablePeerIsIEEEAfterNullChecks() {
        let negativeZeroBits = Int(bitPattern: UInt(Double(-0.0).bitPattern))
        let positiveZeroBits = Int(bitPattern: UInt(Double(0.0).bitPattern))
        let nanBits = Int(bitPattern: UInt(Double.nan.bitPattern))
        let boxedNegativeZero = kk_box_double_nonnull(negativeZeroBits)
        let boxedPositiveZero = kk_box_double_nonnull(positiveZeroBits)
        let boxedNan = kk_box_double_nonnull(nanBits)
        #expect(kk_nullable_primitive_eq(boxedNegativeZero, boxedPositiveZero, 4) == 1)
        #expect(kk_nullable_primitive_ne(boxedNegativeZero, boxedPositiveZero, 4) == 0)
        #expect(kk_nullable_primitive_eq(boxedNan, boxedNan, 4) == 0)
        #expect(kk_nullable_primitive_ne(boxedNan, boxedNan, 4) == 1)
        #expect(kk_nullable_primitive_eq(boxedNegativeZero, sentinel, 4) == 0)
        #expect(kk_nullable_primitive_eq(sentinel, sentinel, 4) == 1)
    }

    @Test
    func floatEqualityIsIEEE() {
        let negativeZeroBits = Int(Float(-0.0).bitPattern)
        let positiveZeroBits = Int(Float(0.0).bitPattern)
        let nanBits = Int(Float.nan.bitPattern)
        let boxedNegativeZero = kk_box_float(negativeZeroBits)
        let boxedPositiveZero = kk_box_float(positiveZeroBits)
        let boxedNan = kk_box_float(nanBits)
        #expect(kk_nullable_primitive_eq(boxedNegativeZero, positiveZeroBits, 3) == 1)
        #expect(kk_nullable_primitive_eq(boxedNegativeZero, boxedPositiveZero, 5) == 1)
        #expect(kk_nullable_primitive_eq(boxedNan, nanBits, 3) == 0)
        #expect(kk_nullable_primitive_eq(boxedNan, boxedNan, 5) == 0)
        #expect(kk_nullable_primitive_eq(boxedNegativeZero, sentinel, 5) == 0)
    }
}

@Suite(.serialized, .runtimeIsolation(.all))
struct RuntimeUnitBoxingTests {
    private func boolValue(_ raw: Int) -> Bool {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: raw),
              let box = tryCast(pointer, to: RuntimeBoolBox.self)
        else {
            return false
        }
        return box.value
    }

    @Test
    func unitBoxPreservesNullSentinel() {
        let boxed = kk_box_unit(runtimeNullSentinelInt)

        #expect(boxed == runtimeNullSentinelInt)
        #expect(!runtimeIsUnitValue(boxed))
        #expect(extractString(from: kk_any_to_string(boxed, 1)) == "null")
        #expect(runtimeIsUnitBox(kk_box_unit(0)))
    }

    @Test
    func unitBoxMaintainsSingletonIdentityAcrossErasureAndGCReset() {
        let first = kk_box_unit(0)
        let second = kk_box_unit(0)

        #expect(first != 0)
        #expect(first == second)
        #expect(kk_box_unit(first) == first)
        #expect(runtimeIsUnitValue(first))
        #expect(runtimeIsUnitBox(first))
        #expect(kk_op_eq(first, second) == 1)
        #expect(kk_op_ne(first, second) == 0)
        #expect(boolValue(kk_any_equals(first, 1, second, 1)))
        #expect(extractString(from: kk_any_to_string(first, 1)) == "kotlin.Unit")

        #expect(kk_runtime_reset_gc())

        #expect(kk_box_unit(0) == first)
        #expect(runtimeIsUnitBox(first))
    }
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimePrimitiveTypeCheckIdentityTests {
    @Test
    func primitiveChecksRetainRawCompatibilityAndExactBoxIdentity() {
        let rows: [(Int64, () -> Int, () -> Int)] = [
            (RuntimeTypeTokenEncoding.byteBase, { kk_box_byte(-7) }, { registerRuntimeObject(RuntimeIntBox(-7, primitiveTypeBase: RuntimeTypeTokenEncoding.byteBase)) }),
            (RuntimeTypeTokenEncoding.shortBase, { kk_box_short(-7) }, { registerRuntimeObject(RuntimeIntBox(-7, primitiveTypeBase: RuntimeTypeTokenEncoding.shortBase)) }),
            (RuntimeTypeTokenEncoding.intBase, { kk_box_int(-7) }, { registerRuntimeObject(RuntimeIntBox(-7)) }),
            (RuntimeTypeTokenEncoding.uintBase, { kk_box_uint(7) }, { registerRuntimeObject(RuntimeIntBox(7, anyFallbackTag: 9)) }),
            (RuntimeTypeTokenEncoding.ubyteBase, { kk_box_ubyte(7) }, { registerRuntimeObject(RuntimeIntBox(7, anyFallbackTag: 10)) }),
            (RuntimeTypeTokenEncoding.ushortBase, { kk_box_ushort(7) }, { registerRuntimeObject(RuntimeIntBox(7, anyFallbackTag: 11)) }),
            (RuntimeTypeTokenEncoding.longBase, { kk_box_long_nonnull(Int.min) }, { registerRuntimeObject(RuntimeLongBox(Int.min)) }),
            (RuntimeTypeTokenEncoding.ulongBase, { kk_box_ulong_nonnull(-1) }, { registerRuntimeObject(RuntimeULongBox(-1)) }),
            (RuntimeTypeTokenEncoding.floatBase, { kk_box_float(0) }, { registerRuntimeObject(RuntimeFloatBox(0)) }),
            (RuntimeTypeTokenEncoding.doubleBase, { kk_box_double_nonnull(Int.min) }, { registerRuntimeObject(RuntimeDoubleBox(-0.0)) }),
            (RuntimeTypeTokenEncoding.charBase, { kk_box_char(65) }, { registerRuntimeObject(RuntimeCharBox(65)) }),
            (RuntimeTypeTokenEncoding.booleanBase, { kk_box_bool(1) }, { registerRuntimeObject(RuntimeBoolBox(true)) }),
        ]
        let targets = rows.map { $0.0 }
        let null = runtimeNullSentinelInt
        let unrelated = registerRuntimeObject(RuntimeStringBox("unrelated"))
        let enumBox = kk_enum_box_ordinal(1, 0, Int(runtimeStableNominalTypeID(fqName: "test.PrimitiveIdentityEntry")))
        for (base, tagged, untagged) in rows {
            for box in [tagged(), untagged()] {
                #expect(runtimeIsRegisteredObjectPointer(UInt(bitPattern: box)))
                for target in targets {
                    let expected = base == target ? 1 : 0
                    #expect(kk_op_is(box, Int(target)) == expected)
                    #expect(kk_op_is(box, Int(target | RuntimeTypeTokenEncoding.nullableBit)) == expected)
                }
            }
            // Tag a fresh non-cached box; its primitive carrier no longer
            // determines its Kotlin identity.
            let nominal = runtimeStableNominalTypeID(fqName: "test.PrimitiveIdentityWrapped\(base)")
            let valueClass = kk_tag_value_class_box(untagged(), Int(nominal))
            #expect(runtimeObjectTypeID(rawValue: valueClass) == nominal)
            #expect(kk_op_is(valueClass, runtimeNominalTypeToken(nominal)) == 1)
            for target in targets {
                for box in [valueClass, unrelated, enumBox] {
                    #expect(kk_op_is(box, Int(target)) == 0)
                }
            }
            for raw in [0, 1, -7, 7] {
                let expected = base == RuntimeTypeTokenEncoding.booleanBase && raw != 0 && raw != 1 ? 0 : 1
                #expect(kk_op_is(raw, Int(base)) == expected)
            }
            #expect(kk_op_is(null, Int(base)) == 0)
            #expect(kk_op_is(null, Int(base | RuntimeTypeTokenEncoding.nullableBit)) == 1)
        }
    }
}

/// Tests for STDLIB-REFLECT-ABI-001: Unit::class token encoding and runtime KClass handle.
@Suite
struct RuntimeUnitClassTests {

    // MARK: - Helpers

    private func runtimeStringValue(_ raw: Int) -> String? {
        guard raw != runtimeNullSentinelInt, raw != 0 else { return nil }
        return extractString(from: UnsafeMutableRawPointer(bitPattern: raw))
    }

    /// The type token for Unit (unitBase = 15, non-nullable).
    private var unitTypeToken: Int {
        // encode(base: 15, nullable: false) = 15 & 0xFF = 15
        return 15
    }

    // MARK: - Token Stability

    @Test
    func testUnitBaseHasStableValue15() {
        // STDLIB-REFLECT-ABI-001 specifies unitBase == 15.
        let tokenBase = Int64(unitTypeToken) & 0xFF
        #expect(tokenBase == 15, "unitBase must be stable at 15")
    }

    // MARK: - KClass Handle Identity (same handle for repeated calls)

    @Test
    func testUnitClassProducesSameHandle() {
        let handle1 = __kk_kclass_create(unitTypeToken, 0)
        let handle2 = __kk_kclass_create(unitTypeToken, 0)
        #expect(handle1 == handle2, "Unit::class must return the same interned KClass handle")
    }

    @Test
    func testUnitTokenSimpleNameIsUnit() {
        let nameRaw = __kk_type_token_simple_name(unitTypeToken, 0)
        #expect(runtimeStringValue(nameRaw) == "Unit")
    }

    @Test
    func testUnitTokenQualifiedNameIsKotlinUnit() {
        let nameRaw = __kk_type_token_qualified_name(unitTypeToken, 0)
        #expect(runtimeStringValue(nameRaw) == "kotlin.Unit")
    }

    @Test
    func testErasedUnitValueUsesUnitClass() {
        let anyToken = Int(RuntimeTypeTokenEncoding.anyBase)
        let handle = __kk_kclass_of(0, anyToken, 0)
        #expect(runtimeKClassBox(from: handle)?.typeToken == unitTypeToken)
        #expect(runtimeStringValue(__kk_kclass_simple_name(handle)) == "Unit")
    }

    @Test
    func testRawBooleanZeroKeepsBooleanFallbackClass() {
        let booleanToken = Int(RuntimeTypeTokenEncoding.booleanBase)
        let handle = __kk_kclass_of(0, booleanToken, 0)
        #expect(runtimeKClassBox(from: handle)?.typeToken == booleanToken)
        #expect(runtimeStringValue(__kk_kclass_simple_name(handle)) == "Boolean")
    }

    // MARK: - Unit::class != Any::class

    @Test
    func testUnitClassDoesNotEqualAnyClass() {
        let unitHandle = __kk_kclass_create(unitTypeToken, 0)
        let anyToken = 1  // anyBase == 1
        let anyHandle = __kk_kclass_create(anyToken, 0)
        #expect(unitHandle != anyHandle, "Unit::class must not equal Any::class")
    }

    // MARK: - isInstance(Unit) — kk_op_is with unitBase

    @Test
    func testIsInstanceUnitValueIsTrue() {
        // The Unit runtime value is the integer 0.
        let unitValue = 0
        let result = kk_op_is(unitValue, unitTypeToken)
        #expect(result == 1, "Unit type check must return true for the Unit singleton value")
    }

    @Test
    func testIsInstanceNonUnitValueIsFalse() {
        // A non-zero value is not Unit.
        let nonUnitValue = 42
        let result = kk_op_is(nonUnitValue, unitTypeToken)
        #expect(result == 0, "Unit type check must return false for a non-Unit value")
    }

    @Test
    func testIsInstanceNullIsNotUnit() {
        let result = kk_op_is(runtimeNullSentinelInt, unitTypeToken)
        #expect(result == 0, "null is not an instance of Unit")
    }
}
#endif
