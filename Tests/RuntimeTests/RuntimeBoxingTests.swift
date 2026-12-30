@testable import Runtime
import Testing

#if canImport(Testing)
@Suite
struct RuntimeBoxingTests {
    // MARK: - kk_box_int / kk_unbox_int

    @Test
    func testBoxAndUnboxIntRoundTrip() {
        let boxed = kk_box_int(42)
        let unboxed = kk_unbox_int(boxed)
        #expect(unboxed == 42)
    }

    @Test
    func testBoxIntNullSentinelPassesThrough() {
        let sentinel = Int(Int64.min)
        let result = kk_box_int(sentinel)
        #expect(result == sentinel)
    }

    @Test
    func testUnboxIntPreservesNullSentinel() {
        let sentinel = Int(Int64.min)
        let result = kk_unbox_int(sentinel)
        #expect(result == sentinel)
    }

    @Test
    func testUnboxIntNonBoxedValueReturnsValueUnchanged() {
        // A small integer that was never boxed should pass through
        let result = kk_unbox_int(7)
        #expect(result == 7)
    }

    @Test
    func testBoxIntNegativeValue() {
        let boxed = kk_box_int(-100)
        let unboxed = kk_unbox_int(boxed)
        #expect(unboxed == -100)
    }

    @Test
    func testBoxIntZero() {
        let boxed = kk_box_int(0)
        let unboxed = kk_unbox_int(boxed)
        #expect(unboxed == 0)
    }

    @Test
    func testBoxedZeroMatchesRawZeroAsMapKey() {
        let map = registerRuntimeObject(RuntimeMapBox(keys: [kk_box_int(0)], values: [123]))
        #expect(kk_map_get(map, 0) == 123)
    }

    // MARK: - scalar/handle aliasing (KUU-857)

    @Test
    func testBoxIntScalarAliasingLiveBoxAddressBoxesNormally() {
        // KUU-857: a raw scalar that numerically equals a live RuntimeIntBox's
        // address must not satisfy the "already a registered object"
        // pass-through — otherwise the scalar is returned unboxed and
        // kk_unbox_int reads the *colliding* box's payload as the value
        // (the intermittent wrong DeepRecursive sums on Linux CI).
        let collider = kk_box_int(4242)
        let colliderAddress = Int(
            bitPattern: runtimePrimitiveBoxBasePointer(from: collider)
                ?? UnsafeMutableRawPointer(bitPattern: collider)!
        )
        let boxed = kk_box_int(colliderAddress)
        #expect(kk_unbox_int(boxed) == colliderAddress)
    }

    @Test
    func testBoxIntAlreadyBoxedHandlePassesThrough() {
        // A genuine primitive-box handle must still pass through unchanged.
        let boxed = kk_box_int(4242)
        #expect(kk_box_int(boxed) == boxed)
    }

    @Test
    func testBoxLongNonnullScalarAliasingLiveObjectAddressBoxesNormally() {
        // KUU-3725: a provably-non-null Long scalar whose bit pattern equals
        // a live object's address must still be boxed as its own value.
        // The registered-object pass-through must not fire for it — otherwise
        // `Long.toString()` renders the colliding object (on the failing
        // Linux nightly a RuntimeKTypeBox at the address printed
        // "kotlin.Any?" inside Duration's "1.kotlin.Any?0s").
        let collider = registerRuntimeObject(RuntimeStringBox("kotlin.Any?"))
        let boxed = kk_box_long_nonnull(collider)
        #expect(boxed != collider)
        #expect(kk_unbox_long(boxed) == collider)
        #expect(runtimeElementToString(boxed) == "\(collider)")
    }

    @Test
    func testBoxLongNonnullAlreadyBoxedHandlePassesThrough() {
        // Idempotent re-boxing of a tagged primitive-box handle must still
        // pass through unchanged for the non-null entry point.
        let boxed = kk_box_long_nonnull(4242)
        #expect(kk_box_long_nonnull(boxed) == boxed)
        #expect(kk_unbox_long(boxed) == 4242)
    }

    @Test
    func testBoxULongNonnullScalarAliasingLiveObjectAddressBoxesNormally() {
        let collider = registerRuntimeObject(RuntimeStringBox("kotlin.Any?"))
        let boxed = kk_box_ulong_nonnull(collider)
        #expect(boxed != collider)
        #expect(kk_unbox_ulong(boxed) == collider)
    }

    @Test
    func testBoxDoubleNonnullScalarAliasingLiveObjectAddressBoxesNormally() {
        let collider = registerRuntimeObject(RuntimeStringBox("kotlin.Any?"))
        let boxed = kk_box_double_nonnull(collider)
        #expect(boxed != collider)
        #expect(kk_unbox_double(boxed) == collider)
    }

    @Test
    func testStaticNonnullScalarAliasingLiveObjectAddressBoxesNormally() {
        // The `_nonnull_static` variants share the same raw-object
        // pass-through hazard and must reject it identically.
        let collider = registerRuntimeObject(RuntimeStringBox("kotlin.Any?"))
        let boxedLong = kk_box_long_nonnull_static(collider)
        #expect(boxedLong != collider)
        #expect(kk_unbox_long_static(boxedLong) == collider)
        let boxedDouble = kk_box_double_nonnull_static(collider)
        #expect(boxedDouble != collider)
        #expect(kk_unbox_double_static(boxedDouble) == collider)
    }

    @Test
    func testBoxLongNullableScalarAliasingLiveObjectAddressDocumentsResidual() {
        // The nullable entry point keeps the raw-object pass-through only for
        // known primitive-slot carriers (erased object handles such as
        // RuntimeRangeBox can flow through a Long-ABI slot), so a scalar
        // colliding with one of those live addresses is still indistinguishable
        // there while unrelated objects box normally.
        let rangeCarrier = registerRuntimeObject(RuntimeRangeBox(first: 1, last: 5, step: 1))
        #expect(kk_box_long(rangeCarrier) == rangeCarrier)

        let object = registerRuntimeObject(RuntimeStringBox("kotlin.Any?"))
        #expect(kk_box_long(object) != object)
    }

    // MARK: - kk_box_float / kk_unbox_float

    @Test
    func testBoxAndUnboxFloatRoundTrip() {
        let bits = Int(Float(1.5).bitPattern)
        let boxed = kk_box_float(bits)
        #expect(kk_unbox_float(boxed) == bits)
    }

    @Test
    func testBoxFloatDoesNotPassThroughAnUnrelatedPrimitiveBox() {
        let unrelatedBox = kk_box_int(1)
        let expectedBits = Int(Float(bitPattern: UInt32(truncatingIfNeeded: unrelatedBox)).bitPattern)
        let boxedFloat = kk_box_float(unrelatedBox)

        #expect(kk_unbox_float(boxedFloat) == expectedBits)
    }

    // MARK: - kk_box_bool / kk_unbox_bool

    @Test(arguments: [0, 1])
    func testBooleanBoxIdentityIsSharedAcrossBoxingEntryPoints(value: Int) {
        let boxed = kk_box_bool(value)
        #expect(kk_box_bool(value) == boxed)
        #expect(kk_box_bool_static(value) == boxed)
        #expect(kk_box_bool(boxed) == boxed)
        #expect(kk_box_bool_static(boxed) == boxed)
        #expect(kk_unbox_bool(boxed) == value)
        #expect(kk_unbox_bool_static(boxed) == value)
        #expect(kk_box_bool(1 - value) != boxed)
        #expect(kk_box_int(value) != boxed)
    }

    @Test
    func testBooleanBoxCacheNormalizesTruthyValuesAndPreservesNull() {
        #expect(kk_box_bool(42) == kk_box_bool(1))
        #expect(kk_box_bool_static(-1) == kk_box_bool(1))
        #expect(kk_box_bool_static(runtimeNullSentinelInt) == runtimeNullSentinelInt)
        #expect(kk_unbox_bool_static(runtimeNullSentinelInt) == runtimeNullSentinelInt)
        #expect(kk_box_bool(0) != runtimeNullSentinelInt)
    }

    @Test
    func testBoxAndUnboxBoolTrueRoundTrip() {
        let boxed = kk_box_bool(1)
        let unboxed = kk_unbox_bool(boxed)
        #expect(unboxed == 1)
    }

    @Test
    func testBoxAndUnboxBoolFalseRoundTrip() {
        let boxed = kk_box_bool(0)
        let unboxed = kk_unbox_bool(boxed)
        #expect(unboxed == 0)
    }

    @Test
    func testBoxBoolNullSentinelPassesThrough() {
        let sentinel = Int(Int64.min)
        let result = kk_box_bool(sentinel)
        #expect(result == sentinel)
    }

    @Test
    func testUnboxBoolPreservesNullSentinel() {
        let sentinel = Int(Int64.min)
        let result = kk_unbox_bool(sentinel)
        #expect(result == sentinel)
    }

    @Test
    func testUnboxBoolNonBoxedNonZeroReturnsOne() {
        // A non-zero non-boxed value should return 1 (truthy)
        let result = kk_unbox_bool(42)
        #expect(result == 1)
    }

    @Test
    func testUnboxBoolNonBoxedZeroReturnsZero() {
        // Unboxing 0 that was never boxed returns 0 (nil pointer guard path)
        let result = kk_unbox_bool(0)
        #expect(result == 0)
    }

    @Test
    func testBoxBoolPassesThroughAlreadyBoxedFalse() {
        let boxed = kk_box_bool(0)
        let doubleBoxed = kk_box_bool(boxed)
        #expect(kk_unbox_bool(doubleBoxed) == 0)
    }

    @Test
    func testBoxBoolPassesThroughAlreadyBoxedTrue() {
        let boxed = kk_box_bool(1)
        let doubleBoxed = kk_box_bool(boxed)
        #expect(kk_unbox_bool(doubleBoxed) == 1)
    }

    // MARK: - Multiple boxes

    // MARK: - kk_unbox_long sentinel edge case

    @Test
    func testUnboxLongRawLongMinReturnsLongMin() {
        // runtimeNullSentinelInt == Int64.min == Long.MIN_VALUE.
        // Passing Long.MIN_VALUE as a raw (unboxed) intptr_t must return Long.MIN_VALUE,
        // not 0. This is the passthrough path: Int.min is never a heap pointer.
        #expect(kk_unbox_long(Int.min) == Int.min)
    }

    @Test
    func ordinaryUnboxPreservesExactTypedPayloadsAndMismatches() {
        let float = Float(bitPattern: 0x7FC0_0001)
        let double = Double(bitPattern: 0x7FF8_0000_0000_0001)
        let floatBits = Int(float.bitPattern)
        let doubleBits = Int(bitPattern: UInt(double.bitPattern))
        let mismatched = [registerRuntimeObject(RuntimeStringBox("not a primitive")),
                          kk_box_bool(1)]
        let rows: [(unbox: (Int) -> Int, tagged: Int, untagged: Int, expected: Int)] = [
            (kk_unbox_long, kk_box_long_nonnull(Int.min), registerRuntimeObject(RuntimeLongBox(Int.min)), Int.min),
            (kk_unbox_ulong, kk_box_ulong_nonnull(-1), registerRuntimeObject(RuntimeULongBox(-1)), -1),
            (kk_unbox_float, kk_box_float(floatBits), registerRuntimeObject(RuntimeFloatBox(float)), floatBits),
            (kk_unbox_double, kk_box_double_nonnull(doubleBits), registerRuntimeObject(RuntimeDoubleBox(double)), doubleBits),
            (kk_unbox_char, kk_box_char(0xD800), registerRuntimeObject(RuntimeCharBox(0xD800)), 0xD800),
        ]
        for row in rows {
            #expect(runtimePrimitiveBoxBasePointer(from: row.tagged) != nil)
            #expect(runtimeIsRegisteredObjectPointer(UInt(bitPattern: row.tagged)))
            #expect(runtimeIsRegisteredObjectPointer(UInt(bitPattern: row.untagged)))
            #expect(row.unbox(row.tagged) == row.expected)
            #expect(row.unbox(row.untagged) == row.expected)
            for raw in [0, 17, -17, runtimeNullSentinelInt] + mismatched {
                #expect(row.unbox(raw) == raw)
            }
        }
    }

    @Test
    func testMultipleBoxedIntsAreIndependent() {
        let boxed1 = kk_box_int(10)
        let boxed2 = kk_box_int(20)
        #expect(kk_unbox_int(boxed1) == 10)
        #expect(kk_unbox_int(boxed2) == 20)
    }

    // MARK: - Statically-known primitive fast paths

    @Test
    func testStaticIntBoxUsesTaggedHandleAndLegacyUnbox() {
        let boxed = kk_box_int_static(42)

        #expect(runtimePrimitiveBoxBasePointer(from: boxed) != nil)
        #expect(kk_unbox_int_static(boxed) == 42)
        #expect(kk_unbox_int(boxed) == 42)
        #expect(kk_unbox_int_static(5) == 5)
        #expect(runtimeElementToString(boxed) == "42")
        #expect(runtimeValuesEqual(boxed, kk_box_int(42)))
    }

    @Test
    func testStaticPrimitiveBoxesPreserveTypedPayloads() {
        let longBox = kk_box_long_nonnull_static(Int.min)
        let doubleBits = Int(bitPattern: UInt(0x8000_0000_0000_0000))
        let doubleBox = kk_box_double_nonnull_static(doubleBits)
        let boolBox = kk_box_bool_static(1)
        let charBox = kk_box_char_static(0x1F600)

        #expect(kk_unbox_long_static(longBox) == Int.min)
        #expect(kk_unbox_double_static(doubleBox) == doubleBits)
        #expect(kk_unbox_bool_static(boolBox) == 1)
        #expect(kk_unbox_char_static(charBox) == 0x1F600)
    }

    @Test
    func staticUnboxExportsMatchOrdinaryRegisteredAndRawInputs() {
        let floatBits = Int(Float(-0.0).bitPattern)
        let doubleBits = Int(bitPattern: UInt(Double(-0.0).bitPattern))
        let cases: [(plain: (Int) -> Int, specialized: (Int) -> Int,
                     tagged: Int, untagged: Int, expected: Int, raw: Int, rawExpected: Int)] = [
            (kk_unbox_int, kk_unbox_int_static, kk_box_int_static(-9),
             registerRuntimeObject(RuntimeIntBox(-9)), -9, 17, 17),
            (kk_unbox_bool, kk_unbox_bool_static, kk_box_bool_static(0),
             registerRuntimeObject(RuntimeBoolBox(false)), 0, 17, 1),
            (kk_unbox_long, kk_unbox_long_static, kk_box_long_nonnull_static(Int.min),
             registerRuntimeObject(RuntimeLongBox(Int.min)), Int.min, -17, -17),
            (kk_unbox_ulong, kk_unbox_ulong_static, kk_box_ulong_nonnull_static(Int.min),
             registerRuntimeObject(RuntimeULongBox(Int.min)), Int.min, -1, -1),
            (kk_unbox_float, kk_unbox_float_static, kk_box_float_static(floatBits),
             registerRuntimeObject(RuntimeFloatBox(-0.0)), floatBits, floatBits, floatBits),
            (kk_unbox_double, kk_unbox_double_static, kk_box_double_nonnull_static(doubleBits),
             registerRuntimeObject(RuntimeDoubleBox(-0.0)), doubleBits, doubleBits, doubleBits),
            (kk_unbox_double_nonnull, kk_unbox_double_nonnull_static, kk_box_double_nonnull_static(doubleBits),
             registerRuntimeObject(RuntimeDoubleBox(-0.0)), doubleBits, doubleBits, doubleBits),
            (kk_unbox_char, kk_unbox_char_static, kk_box_char_static(90),
             registerRuntimeObject(RuntimeCharBox(90)), 90, 65, 65),
        ]
        for row in cases {
            #expect(runtimePrimitiveBoxBasePointer(from: row.tagged) != nil)
            #expect(runtimeIsRegisteredObjectPointer(UInt(bitPattern: row.tagged)))
            #expect(runtimeIsRegisteredObjectPointer(UInt(bitPattern: row.untagged)))
            for boxed in [row.tagged, row.untagged] {
                #expect(row.plain(boxed) == row.expected)
                #expect(row.specialized(boxed) == row.expected)
            }
            #expect(row.plain(row.raw) == row.rawExpected)
            #expect(row.specialized(row.raw) == row.rawExpected)
            #expect(row.plain(0) == 0)
            #expect(row.specialized(0) == 0)
            #expect(row.plain(runtimeNullSentinelInt) == runtimeNullSentinelInt)
            #expect(row.specialized(runtimeNullSentinelInt) == runtimeNullSentinelInt)
        }
    }

    @Test
    func testStaticNullableBoxesKeepNullSentinel() {
        let sentinel = Int(Int64.min)

        #expect(kk_box_int_static(sentinel) == sentinel)
        #expect(kk_box_long_static(sentinel) == sentinel)
        #expect(kk_box_double_static(sentinel) == sentinel)
        #expect(kk_unbox_int_static(sentinel) == sentinel)
        #expect(kk_unbox_long_static(sentinel) == Int.min)
        #expect(kk_unbox_double_static(sentinel) == sentinel)
    }

    @Test
    func testStaticBoxPreservesRegisteredRuntimeObjectHandle() {
        let range = kk_op_rangeTo(1, 3)

        #expect(kk_box_int_static(range) == range)
        #expect(kk_range_first(range) == 1)
        #expect(kk_range_last(range) == 3)
    }

    /// An Int that never went through `kk_box_*_static` can still match the
    /// tagged-handle bit pattern (a hash code, uninitialized memory, or any
    /// other value flowing through a static unbox call site) — the pattern
    /// alone is not collision-proof, so `runtimePrimitiveBoxBasePointer`
    /// returns a non-nil pointer for it. `kk_unbox_*_static` must still
    /// reject it via the registry check rather than treat it as a live
    /// handle: doing otherwise reinterprets unrelated bits as an
    /// `Unmanaged<AnyObject>` and crashes (observed as `swift_retain`
    /// faulting on a bogus pointer during a stdlib companion's static init
    /// in CI). Without the registry check, this test crashes the process
    /// rather than failing an expectation — `fakeBaseBits` is deliberately an
    /// unmapped address, not an arbitrary choice.
    @Test
    func testUnboxStaticRejectsUnregisteredTagCollision() {
        let fakeBaseBits: UInt = 0x0000_1234_5678_0000
        let fakeTagged = Int(bitPattern: fakeBaseBits | runtimePrimitiveBoxTag)

        #expect(runtimePrimitiveBoxBasePointer(from: fakeTagged) != nil)
        #expect(kk_unbox_int_static(fakeTagged) == fakeTagged)
        #expect(kk_unbox_double_static(fakeTagged) == fakeTagged)
    }
}
#endif

extension RuntimeBoxingTests {
    @Test
    func boxIntScalarAliasingUnrelatedObjectAddressBoxesNormally() {
        // The nullable/ambiguous Int entry points share the Long/Double hazard:
        // a 32-bit Int scalar can coincide with a low heap address (seen in the
        // O2 kotlinc diff as 0x40000000 rendering as `kotlin.Array@40000000`).
        let collider = registerRuntimeObject(RuntimeStringBox("kotlin.Any?"))
        let boxed = kk_box_int(collider)
        #expect(boxed != collider)
        #expect(kk_unbox_int(boxed) == collider)

        let boxedStatic = kk_box_int_static(collider)
        #expect(boxedStatic != collider)
        #expect(kk_unbox_int_static(boxedStatic) == collider)
    }
}

#if canImport(Testing)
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
