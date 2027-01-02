#if canImport(Testing)
@testable import Runtime
import Testing

// Expected values below are cross-checked against real kotlinc/JVM output
// (BUG-230): Long/ULong.hashCode() is `(this xor (this ushr 32)).toInt()`,
// Double.hashCode() folds the same way over its IEEE 754 bit pattern, and
// Float.hashCode() is the sign-extended IEEE 754 bit pattern.
@Suite
struct RuntimeNumericHashCodeTests {
    private func arrayOf(_ values: [Int]) -> Int {
        let raw = kk_array_new(values.count)
        for (index, value) in values.enumerated() {
            _ = kk_array_set(raw, index, value, nil)
        }
        return raw
    }

    // MARK: - Unboxed (statically-typed, non-Any receiver) dispatch

    @Test
    func testUnboxedLongHashCode() {
        #expect(kk_any_hashCode(1_099_511_627_776, 8) == 256) // 1L shl 40
        #expect(kk_any_hashCode(-5, 8) == 4)
        #expect(kk_any_hashCode(0, 8) == 0)
        #expect(kk_any_hashCode(-1, 8) == 0)
        #expect(kk_any_hashCode(Int(Int64.max), 8) == -2_147_483_648) // Long.MAX_VALUE
    }

    @Test
    func testUnboxedDoubleHashCode() {
        #expect(kk_any_hashCode(kk_double_to_bits(1.5), 6) == 1_073_217_536)
        #expect(kk_any_hashCode(kk_double_to_bits(-2.5), 6) == -1_073_479_680)
        #expect(kk_any_hashCode(kk_double_to_bits(0.0), 6) == 0)
        #expect(kk_any_hashCode(kk_double_to_bits(Double.nan), 6) == 2_146_959_360)
    }

    @Test
    func testUnboxedFloatHashCode() {
        #expect(kk_any_hashCode(kk_float_to_bits(-2.5), 5) == -1_071_644_672)
        #expect(kk_any_hashCode(kk_float_to_bits(0.0), 5) == 0)
        #expect(kk_any_hashCode(kk_float_to_bits(-0.0), 5) == -2_147_483_648)
        #expect(kk_any_hashCode(kk_float_to_bits(Float.nan), 5) == 2_143_289_344)
    }

    @Test
    func testUnboxedULongHashCode() {
        #expect(kk_any_hashCode(1_099_511_627_776, 7) == 256) // 1UL shl 40
        #expect(kk_any_hashCode(Int(bitPattern: UInt.max), 7) == 0) // ULong.MAX_VALUE
    }

    @Test
    func testUnboxedUnsignedHashCodeUsesSignedStorageRepresentation() {
        #expect(kk_any_hashCode(Int(UInt32.max), 9) == -1)
        #expect(kk_any_hashCode(2_147_483_648, 9) == -2_147_483_648)
        #expect(kk_any_hashCode(200, 10) == -56)
        #expect(kk_any_hashCode(40_000, 11) == -25_536)
    }

    // MARK: - Boxed (Any-erased receiver) dispatch

    @Test
    func testCollectionHashCodeKeepsNegativeZeroDistinct() {
        let double = kk_box_double_nonnull(kk_double_to_bits(-0.0))
        let float = kk_box_float(kk_float_to_bits(-0.0))

        #expect(kk_any_hashCode(registerRuntimeObject(RuntimeListBox(elements: [double])), 0) == -2_147_483_617)
        #expect(kk_any_hashCode(registerRuntimeObject(RuntimeListBox(elements: [float])), 0) == -2_147_483_617)
        #expect(kk_any_hashCode(registerRuntimeObject(RuntimeSetBox(elements: [double])), 0) == -2_147_483_648)
        #expect(kk_any_hashCode(registerRuntimeObject(RuntimeSetBox(elements: [float])), 0) == -2_147_483_648)
        let one = kk_box_int(1)
        #expect(kk_any_hashCode(registerRuntimeObject(RuntimeMapBox(keys: [one], values: [double])), 0) == -2_147_483_647)
        #expect(kk_any_hashCode(registerRuntimeObject(RuntimeMapBox(keys: [double], values: [one])), 0) == -2_147_483_647)
    }

    @Test
    func testBoxedLongHashCode() {
        let shifted = registerRuntimeObject(RuntimeLongBox(1_099_511_627_776))
        #expect(kk_any_hashCode(shifted, 0) == 256)

        // A boxed Long is a heap pointer, not the raw value, so it never
        // collides with runtimeNullSentinelInt the way the unboxed slot does.
        let minValue = registerRuntimeObject(RuntimeLongBox(Int(Int64.min)))
        #expect(minValue != runtimeNullSentinelInt)
        #expect(kk_any_hashCode(minValue, 0) == -2_147_483_648)
    }

    @Test
    func testBoxedULongHashCode() {
        let shifted = registerRuntimeObject(RuntimeULongBox(1_099_511_627_776))
        #expect(kk_any_hashCode(shifted, 0) == 256)

        let signBit = registerRuntimeObject(RuntimeULongBox(Int(Int64.min))) // 2^63
        #expect(kk_any_hashCode(signBit, 0) == -2_147_483_648)
    }

    @Test
    func testValueClassTaggedPrimitiveBoxesKeepLongHashSemantics() {
        let classID = 0x4B55_5534
        let wideLong = 4_294_967_296
        let wideLongBox = kk_value_class_box_primitive(wideLong, classID, 0, 0)
        let minimumLong = Int(Int64.min)
        let minimumLongBox = kk_value_class_box_primitive(minimumLong, classID, 0, 0)
        let signBitULongBox = kk_value_class_box_primitive(minimumLong, classID, 1, 0)

        #expect(kk_any_hashCode(wideLongBox, 0) == 1)
        #expect(kk_any_hashCode(minimumLongBox, 0) == -2_147_483_648)
        #expect(kk_any_hashCode(signBitULongBox, 0) == -2_147_483_648)
    }

    @Test
    func testBoxedUnsignedHashCodePreservesStaticStorageType() {
        let uint = kk_box_uint(Int(UInt32.max))
        let ubyte = kk_box_ubyte(200)
        let ushort = kk_box_ushort(40_000)

        #expect(kk_unbox_int(uint) == Int(UInt32.max))
        #expect(kk_unbox_int(ubyte) == 200)
        #expect(kk_unbox_int(ushort) == 40_000)
        #expect(kk_any_hashCode(uint, 0) == -1)
        #expect(kk_any_hashCode(ubyte, 0) == -56)
        #expect(kk_any_hashCode(ushort, 0) == -25_536)
    }

    @Test
    func testBoxedFloatHashCode() {
        let negative = registerRuntimeObject(RuntimeFloatBox(-2.5))
        #expect(kk_any_hashCode(negative, 0) == -1_071_644_672)

        let nan = registerRuntimeObject(RuntimeFloatBox(Float.nan))
        #expect(kk_any_hashCode(nan, 0) == 2_143_289_344)
    }

    @Test
    func testBoxedDoubleHashCode() {
        let positive = registerRuntimeObject(RuntimeDoubleBox(1.5))
        #expect(kk_any_hashCode(positive, 0) == 1_073_217_536)

        // A boxed Double also sidesteps the null-sentinel collision that
        // -0.0 hits when unboxed (its bit pattern equals Int.min).
        let negativeZero = registerRuntimeObject(RuntimeDoubleBox(-0.0))
        #expect(negativeZero != runtimeNullSentinelInt)
        #expect(kk_any_hashCode(negativeZero, 0) == -2_147_483_648)
    }

    @Test(arguments: [
        UInt64(0x7FF8_0000_0000_0000), 0x7FF0_0000_0000_0001,
        0x7FFF_FFFF_FFFF_FFFF, 0xFFF8_0000_0000_0042,
    ])
    func testDoubleHashCodeCanonicalizesNaNPayloads(bits: UInt64) {
        let raw = Int(bitPattern: UInt(bits))
        let boxed = kk_box_double_nonnull(raw)
        #expect(kk_any_hashCode(raw, 6) == 2_146_959_360)
        #expect(kk_any_hashCode(boxed, 0) == 2_146_959_360)
        let canonical = kk_box_double_nonnull(kk_double_to_bits(Double.nan))
        #expect(kk_unbox_bool(__kk_objects_equals(boxed, canonical, nil)) == 1)
        #expect(runtimeValueHash(boxed) == runtimeValueHash(canonical))
    }

    @Test
    func testBoxedDurationHashCodeMatchesLongXorFold() {
        // Duration hashes Kotlin's tagged payload, not the nanosecond count.
        let fiveSeconds = kk_duration_toDuration_long(5, 3)
        let boxed = registerRuntimeObject(RuntimeDurationBox(rawValue: Int64(fiveSeconds)))
        #expect(kk_any_hashCode(boxed, 0) == kk_any_hashCode(fiveSeconds, 8))
        #expect(kk_any_hashCode(boxed, 0) == 1_410_065_410)

        let zero = registerRuntimeObject(RuntimeDurationBox(nanoseconds: 0))
        #expect(kk_any_hashCode(zero, 0) == kk_any_hashCode(0, 8))

        let infinite = registerRuntimeObject(RuntimeDurationBox(rawValue: Int64.max))
        #expect(kk_any_hashCode(infinite, 0) == kk_any_hashCode(Int(Int64.max), 8))
    }

    @Test
    func testResultHashCodeUsesWrappedValue() {
        let intResult = runtimeResultSuccess(registerRuntimeObject(RuntimeIntBox(1)))
        let stringResult = runtimeResultSuccess(registerRuntimeObject(RuntimeStringBox("abc")))
        let nullResult = runtimeResultSuccess(runtimeNullSentinelInt)

        #expect(kk_any_hashCode(intResult, 0) == 1)
        #expect(kk_any_hashCode(stringResult, 0) == 96_354)
        #expect(kk_any_hashCode(nullResult, 0) == 0)

        let exception = runtimeAllocateThrowable(message: "boom")
        let failure = runtimeResultFailure(exception)
        #expect(kk_any_hashCode(failure, 0) == kk_any_hashCode(exception, 0))
    }

    @Test
    func testObjectHashCodeIsNormalizedToKotlinIntWidth() {
        let array = kk_array_new(0)
        #expect(kk_any_hashCode(array, 0) == Int(Int32(truncatingIfNeeded: array)))

        let classID = 5_000_000_000
        let object = kk_object_new(0, classID)
        #expect(kk_any_hashCode(object, 0) == Int(Int32(truncatingIfNeeded: object)))
    }

    @Test
    func testDataClassObjectHashCodeUsesTypedFieldsAnd32BitFolding() {
        let classID = 0x51_232
        _ = kk_runtime_register_data_class(classID)
        let object = kk_object_new(6, classID)

        _ = kk_array_set_typed(object, 2, 1_099_511_627_776, 8) // Long: 1L shl 40
        _ = kk_array_set_typed(object, 3, kk_float_to_bits(-2.5), 5)
        _ = kk_array_set_typed(object, 4, kk_double_to_bits(-2.5), 6)
        _ = kk_array_set_typed(object, 5, 1_099_511_627_776, 7) // ULong: 1uL shl 40

        // The two header slots are excluded, and every combine step wraps as
        // Kotlin Int rather than accumulating in the host Int width.
        #expect(kk_any_hashCode(object, 0) == 2_031_116_288)

        _ = kk_array_set(object, 2, 1_099_511_627_776, nil)
        #expect(kk_any_hashCode(object, 0) == 2_031_116_288)
    }

    @Test
    func testCanonicalIntHashAndDataClassFoldBoundaries() {
        let rawValues = [0, -1, Int(Int32.min), Int(Int32.max), 1 << 32, (1 << 32) + 7, runtimeNullSentinelInt]
        for raw in rawValues {
            #expect(kk_any_hashCode(raw, 14) == Int(Int32(truncatingIfNeeded: raw)))
            let box = registerRuntimeObject(RuntimeIntBox(raw))
            #expect(kk_any_hashCode(box, 14) == Int(Int32(truncatingIfNeeded: raw)))
        }
        let wrongBox = registerRuntimeObject(RuntimeLongBox(42))
        #expect(kk_any_hashCode(wrongBox, 14) == Int(Int32(truncatingIfNeeded: wrongBox)))
        let classID = 0x51_233
        _ = kk_runtime_register_data_class(classID)
        #expect(kk_any_hashCode(kk_object_new(2, classID), 0) == 0)
        let single = kk_object_new(3, classID)
        _ = kk_array_set_typed(single, 2, -7, 14)
        #expect(kk_any_hashCode(single, 0) == -7)
    }

    // MARK: - List/Set/Map (structural hash over boxed elements)

    @Test
    func testListHashCode() {
        // A generic List<Long> element is boxed (like Any-erasure), so this
        // also exercises the boxed-Long branch through the recursive
        // kk_any_hashCode(element, 0) call.
        let longElement = registerRuntimeObject(RuntimeLongBox(1_099_511_627_776)) // 1L shl 40
        let single = registerRuntimeObject(RuntimeListBox(elements: [longElement]))
        #expect(kk_any_hashCode(single, 0) == 287) // 31*1 + 256

        // 10 elements is long enough that Kotlin's 32-bit-wrapping
        // fold(1) { acc, e -> 31*acc + e.hashCode() } wraps mid-fold; an
        // accumulator that wraps only at 64 bits would diverge here.
        let ints = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]))
        #expect(kk_any_hashCode(ints, 0) == -975_991_962)
    }

    @Test
    func testSetHashCode() {
        let a = registerRuntimeObject(RuntimeFloatBox(-2.5))
        let b = registerRuntimeObject(RuntimeDoubleBox(1.5))
        let set = registerRuntimeObject(RuntimeSetBox(elements: [a, b]))
        #expect(kk_any_hashCode(set, 0) == 1_572_864) // -1071644672 + 1073217536

        let ints = registerRuntimeObject(RuntimeSetBox(elements: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]))
        #expect(kk_any_hashCode(ints, 0) == 55) // sum, no overflow at this size
    }

    @Test
    func testMapHashCode() {
        let key = registerRuntimeObject(RuntimeStringBox("k"))
        let value = registerRuntimeObject(RuntimeLongBox(1_099_511_627_776)) // 1L shl 40
        let map = registerRuntimeObject(RuntimeMapBox(keys: [key], values: [value]))
        #expect(kk_any_hashCode(map, 0) == 363) // "k".hashCode() (107) xor 256
    }

    @Test
    func testStringHashCodeUsesUTF16CodeUnits() {
        let emoji = registerRuntimeObject(RuntimeStringBox("😀"))
        #expect(kk_any_hashCode(emoji, 0) == 1_772_899)

        // The fold wraps at Int32 like Kotlin Int arithmetic: a BMP string
        // long enough to overflow must not leak the untruncated 64-bit
        // running total (kotlinc: "abcdef".hashCode() == -1424385949).
        let wrapped = registerRuntimeObject(RuntimeStringBox("abcdef"))
        #expect(kk_any_hashCode(wrapped, 0) == -1_424_385_949)
    }

    // MARK: - Pair/Triple/object structural hash (Int32-wrapped accumulation)

    // KUU-632: these branches combine element hashCodes with 31*acc+h. The
    // combine must wrap as Kotlin Int (Int32) at every step — the same
    // contract the List/Set/Map branches above already follow. Expected
    // values below are cross-checked against real kotlinc/JVM output; the
    // element hashCodes are large enough that the combine overflows Int32
    // mid-computation.
    @Test
    func testPairHashCodeWrapsAtInt32() {
        // Pair("abcdef", "ghijkl") — kotlinc prints 1841790624.
        let first = registerRuntimeObject(RuntimeStringBox("abcdef"))
        let second = registerRuntimeObject(RuntimeStringBox("ghijkl"))
        let pair = kk_pair_new(first, second)
        #expect(kk_any_hashCode(pair, 0) == 1_841_790_624)

        // Raw Int elements hash as themselves; 31 * 2_000_000_000 overflows
        // Int32 on the very first combine.
        let intPair = kk_pair_new(2_000_000_000, 1_500_000_000)
        #expect(kk_any_hashCode(intPair, 0) == -924_509_440)
    }

    @Test
    func testTripleHashCodeWrapsAtInt32() {
        // Triple("abcdef", "ghijkl", "mnopqr") = 31*(31*h1 + h2) + h3 with
        // a wrap at each step — kotlinc prints 191550019.
        let first = registerRuntimeObject(RuntimeStringBox("abcdef"))
        let second = registerRuntimeObject(RuntimeStringBox("ghijkl"))
        let third = registerRuntimeObject(RuntimeStringBox("mnopqr"))
        let triple = kk_triple_new(first, second, third)
        #expect(kk_any_hashCode(triple, 0) == 191_550_019)
    }

    @Test
    func testPlainObjectHashCodeUsesIdentityAndIgnoresFieldMutation() {
        let object = kk_object_new(3, 12_345)
        let other = kk_object_new(3, 12_345)
        let hash = kk_any_hashCode(object, 0)
        #expect(hash == Int(Int32(truncatingIfNeeded: object)))
        #expect(kk_any_hashCode(other, 0) == Int(Int32(truncatingIfNeeded: other)))
        #expect(hash != kk_any_hashCode(other, 0))
        _ = kk_array_set(object, 0, 2_000_000_000, nil)
        _ = kk_array_set(object, 1, 1_900_000_000, nil)
        _ = kk_array_set(object, 2, 1_800_000_000, nil)
        #expect(kk_any_hashCode(object, 0) == hash)
    }

    // MARK: - Array.contentDeepHashCode (Int32-wrapped deep fold)

    // KUU-631: __kk_array_contentDeepHashCode recurses into nested arrays
    // like java.util.Arrays.deepHashCode, folding 31*acc + elementHash in
    // 32-bit wrapping Int at every step. The accumulator used to be the
    // host's 64-bit Int, which only agreed while the running total stayed
    // inside Int32 range. Expected values are cross-checked against real
    // kotlinc/JVM output.
    @Test
    func testContentDeepHashCodeWrapsAtInt32() {
        // arrayOf(arrayOf(1, 2), arrayOf(3, 4)) — kotlinc prints 32833.
        let nested = arrayOf([arrayOf([1, 2]), arrayOf([3, 4])])
        #expect(__kk_array_contentDeepHashCode(nested) == 32_833)
        // Reordered content hashes differently: kotlinc prints 32863.
        let reordered = arrayOf([arrayOf([1, 2]), arrayOf([4, 3])])
        #expect(__kk_array_contentDeepHashCode(reordered) == 32_863)

        // The 3-deep repro from the issue — combines overflow Int32
        // mid-fold; kotlinc prints 32768128.
        let deep = arrayOf([
            arrayOf([arrayOf([1, 2]), arrayOf([3, 4])]),
            arrayOf([arrayOf([5, 6]), arrayOf([7, 8])]),
            arrayOf([arrayOf([9, 10]), arrayOf([11, 12])]),
        ])
        #expect(__kk_array_contentDeepHashCode(deep) == 32_768_128)

        // Array(40) { it * 31 + 7 } — long flat fold wraps too; kotlinc
        // prints 280475373.
        let longFlat = arrayOf((0 ..< 40).map { $0 * 31 + 7 })
        #expect(__kk_array_contentDeepHashCode(longFlat) == 280_475_373)
    }

    @Test
    func testContentDeepHashCodeNestedAndStringElements() {
        func stringBox(_ value: String) -> Int {
            registerRuntimeObject(RuntimeStringBox(value))
        }

        // Large element hashCodes overflow the combine within 2-3 elements;
        // kotlinc prints -1928340619.
        let strings = arrayOf([
            stringBox("averylongstringvaluethathashesbig"),
            stringBox("anotherlongstringvalueforthepair"),
            stringBox("yetanotherstringtooverflow"),
        ])
        #expect(__kk_array_contentDeepHashCode(strings) == -1_928_340_619)

        // arrayOf(intArrayOf(1..10), arrayOf("𐀀", "😀")) — the inner fold
        // itself wraps, and supplementary-plane characters hash by UTF-16
        // code units; kotlinc prints -134319553.
        let mixed = arrayOf([
            arrayOf([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
            arrayOf([stringBox("𐀀"), stringBox("😀")]),
        ])
        #expect(__kk_array_contentDeepHashCode(mixed) == -134_319_553)

        // Self-referencing arrays contribute 0 for the revisited handle
        // rather than recursing forever (defensive — JVM raises
        // StackOverflowError instead, so no kotlinc value to match).
        let selfRef = kk_array_new(1)
        _ = kk_array_set(selfRef, 0, selfRef, nil)
        #expect(__kk_array_contentDeepHashCode(selfRef) == 31)
    }
}
#endif

#if canImport(Testing)
@Suite
struct RuntimeNativeIdentityHashCodeTests {
    @Test
    func testIdentityHashCodeIsStableForRuntimeObject() {
        let objectRaw = kk_array_new(0)
        let first = kk_native_identityHashCode(objectRaw)
        let second = kk_native_identityHashCode(objectRaw)

        #expect(first != 0)
        #expect(first == second)
    }

    @Test
    func testIdentityHashCodeReturnsZeroForNull() {
        #expect(kk_native_identityHashCode(0) == 0)
        #expect(kk_native_identityHashCode(runtimeNullSentinelInt) == 0)
    }
}
#endif

#if canImport(Testing)
@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeStoredStringHashTests {
    private func dataClass(_ fields: [RuntimeValue]) throws -> Int {
        let classID = Int(runtimeStableNominalTypeID(fqName: "sample.StoredHashFields"))
        _ = kk_runtime_register_data_class(classID)
        let raw = kk_object_new(fields.count + 2, classID)
        let box = try #require(runtimeArrayBox(from: raw))
        box.values = [RuntimeValue(raw: 0), RuntimeValue(raw: 0)] + fields
        _ = kk_runtime_register_data_class_fields(classID, ((1 << fields.count) - 1) << 2)
        return raw
    }

    private func flatValue(_ storage: RuntimeFlatStringStorage) -> RuntimeValue {
        // Deliberately supply a non-authoritative hash; the UTF-16 payload
        // of the flat ABI, not its cached hash word, is authoritative.
        RuntimeValue(stringData: Int(bitPattern: storage.data),
            length: storage.length, byteCount: storage.byteCount, hash: 123456)
    }

    @Test
    func storedStringHashMatchesBoxedUTF16AndMixedFields() throws {
        let cases: [[UInt16]] = [
            [], [0], [65, 0, 66], [0x65, 0x301], [0xE9], [0xD83D, 0xDE00],
            [0xD800], [0xDC00], [0xD800, 65, 0xDC00], [65, 97], [66, 66],
        ]
        for units in cases {
            let encoded = runtimeKotlinStringFromUTF16CodeUnits(units)
            let storage = RuntimeFlatStringStorage(encoded)
            try withExtendedLifetime(storage) {
                let boxed = registerRuntimeObject(RuntimeStringBox(encoded))
                let fields = [flatValue(storage), RuntimeValue(raw: 1_099_511_627_776, anyFallbackTag: 8),
                    RuntimeValue(charScalar: 65), RuntimeValue(raw: runtimeNullSentinelInt)]
                let raw = try dataClass(fields)
                let expectedStringHash = units.reduce(Int32(0)) { 31 &* $0 &+ Int32($1) }
                #expect(kk_any_hashCode(boxed, 0) == Int(expectedStringHash))
                let expected = [Int(expectedStringHash), 256, 65, 0]
                    .dropFirst().reduce(expectedStringHash) { 31 &* $0 &+ Int32(truncatingIfNeeded: $1) }
                let hash = kk_any_hashCode(raw, 0)
                #expect(hash == Int(expected))
                print("STORED_HASH=\(kk_any_hashCode(boxed, 0))|\(hash)")
                var fallbackFields = fields
                fallbackFields[0] = RuntimeValue(raw: boxed)
                let fallbackRaw = try dataClass(fallbackFields)
                #expect(kk_any_hashCode(fallbackRaw, 0) == Int(expected))
            }
        }
        // The legacy raw Long.MIN payload is the runtime null sentinel; do
        // not reinterpret it in this string-only change.
        let rawSentinel = try dataClass([RuntimeValue(raw: Int.min, anyFallbackTag: 8)])
        #expect(kk_any_hashCode(rawSentinel, 0) == kk_any_hashCode(Int.min, 8))
        let boxedMin = registerRuntimeObject(RuntimeLongBox(Int.min))
        let boxedMinField = try dataClass([RuntimeValue(raw: boxedMin)])
        #expect(kk_any_hashCode(boxedMinField, 0) == -2_147_483_648)
        var missing = RuntimeValue(stringData: 0, length: 0, byteCount: 0, hash: 123)
        missing.anyFallbackTag = 2
        let missingRaw = try dataClass([missing])
        #expect(kk_any_hashCode(missingRaw, 0) == kk_any_hashCode(0, 2))

        // Only an owned byte is read; lossy UTF-8 and a negative count keep
        // the exact legacy decoder behavior.
        let malformed = RuntimeFlatStringStorage("x")
        malformed.data[0] = 0xFF
        try withExtendedLifetime(malformed) {
            var value = flatValue(malformed)
            let malformedRaw = try dataClass([value])
            #expect(kk_any_hashCode(malformedRaw, 0) == 0xFFFD)
            value.payload2 = -1
            let negativeCountRaw = try dataClass([value])
            #expect(kk_any_hashCode(negativeCountRaw, 0) == 0)
        }
    }

    @Test
    func repeatedStructuralHashesDoNotRegisterStringBoxes() throws {
        let storage = RuntimeFlatStringStorage("Aa")
        try withExtendedLifetime(storage) {
            let raw = try dataClass([flatValue(storage)])
            let before = runtimeStorage.withGCLock { $0.objectPointers.count }
            for _ in 0..<32 {
                #expect(kk_any_hashCode(raw, 0) == 2112)
            }
            let after = runtimeStorage.withGCLock { $0.objectPointers.count }
            print("STORED_STRING_HASH_REGISTERED_DELTA=\(after - before)")
            #expect(after == before)
        }
    }
}
#endif
