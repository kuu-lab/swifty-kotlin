#if canImport(Testing)
@testable import Runtime
import Testing

// STDLIB-004: Boundary and element-correctness tests for primitive arrays.
// These tests exercise the shared RuntimeArrayBox ABI at the level of actual
// element types (Int, Boolean, Char, Double, Long) and verify the thrown-
// channel protocol for out-of-bounds accesses.
@Suite
struct RuntimePrimitiveArrayElementTests {

    @Test
    func primitiveArraySizeReadersPreserveLengthAndNullSentinel() {
        // All primitive arrays use the same RuntimeArrayBox representation.
        let readers: [(Int) -> Int] = [
            kk_intArray_size, kk_longArray_size, kk_byteArray_size,
            kk_shortArray_size, kk_uIntArray_size, kk_uLongArray_size,
            kk_doubleArray_size, kk_floatArray_size, kk_booleanArray_size,
            kk_charArray_size, kk_uByteArray_size, kk_uShortArray_size,
        ]
        let empty = kk_array_new(0)
        let populated = kk_array_new(3)
        let another = kk_array_new(7)
        let nonArray = registerRuntimeObject(RuntimeListBox(elements: [1, 2]))
        for read in readers {
            #expect(read(empty) == 0)
            #expect(read(populated) == 3)
            #expect(read(another) == 7)
            #expect(read(populated) == 3) // Same receiver after another cache access.
            #expect(read(0) == 0)
            #expect(read(runtimeNullSentinelInt) == 0)
            #expect(read(nonArray) == 0)
            for handle in [empty, populated, another, nonArray, 0, runtimeNullSentinelInt] {
                #expect(read(handle) == kk_array_size(handle))
            }
        }
    }

    // MARK: - Int elements

    @Test
    func testIntArrayStoresAndRetrievesBoxedIntegers() {
        let array = kk_array_new(3)
        var thrown = 0

        let boxed42 = kk_box_int(42)
        let boxedNeg = kk_box_int(-100)

        #expect(kk_array_set(array, 0, boxed42, &thrown) == boxed42)
        #expect(thrown == 0)

        #expect(kk_array_set(array, 2, boxedNeg, &thrown) == boxedNeg)
        #expect(thrown == 0)

        let got0 = kk_array_get(array, 0, &thrown)
        #expect(thrown == 0)
        #expect(kk_unbox_int(got0) == 42)

        let got2 = kk_array_get(array, 2, &thrown)
        #expect(thrown == 0)
        #expect(kk_unbox_int(got2) == -100)
    }

    @Test
    func testIntArrayZeroInitializedAfterKkArrayNew() {
        let array = kk_array_new(4)
        for i in 0 ..< 4 {
            var thrown = 0
            let got = kk_array_get(array, i, &thrown)
            #expect(thrown == 0)
            // kk_array_new zero-fills slots; the raw value stored is 0.
            #expect(got == 0, "slot \(i) should be zero after kk_array_new")
        }
    }

    // MARK: - Boolean elements

    @Test
    func testBooleanArrayStoresTrueAndFalse() {
        let array = kk_array_new(2)
        var thrown = 0

        let trueBoxed = kk_box_bool(1)
        let falseBoxed = kk_box_bool(0)

        #expect(kk_array_set(array, 0, trueBoxed, &thrown) == trueBoxed)
        #expect(kk_array_set(array, 1, falseBoxed, &thrown) == falseBoxed)

        let got0 = kk_array_get(array, 0, &thrown)
        #expect(thrown == 0)
        #expect(kk_unbox_bool(got0) != 0, "element 0 should be true")

        let got1 = kk_array_get(array, 1, &thrown)
        #expect(thrown == 0)
        #expect(kk_unbox_bool(got1) == 0, "element 1 should be false")
    }

    // MARK: - Char elements

    @Test
    func testCharArrayPreservesUnicodeCodepoints() {
        let array = kk_array_new(3)
        var thrown = 0

        // 'A' = 65, 'Z' = 90, U+1F600 = 128512 (emoji)
        let charA = kk_box_char(65)
        let charZ = kk_box_char(90)
        let charEmoji = kk_box_char(128512)

        #expect(kk_array_set(array, 0, charA, &thrown) == charA)
        #expect(kk_array_set(array, 1, charZ, &thrown) == charZ)
        #expect(kk_array_set(array, 2, charEmoji, &thrown) == charEmoji)

        #expect(kk_unbox_char(kk_array_get(array, 0, &thrown)) == 65)
        #expect(thrown == 0)
        #expect(kk_unbox_char(kk_array_get(array, 1, &thrown)) == 90)
        #expect(kk_unbox_char(kk_array_get(array, 2, &thrown)) == 128512)
    }

    // MARK: - Double elements

    @Test
    func testDoubleArrayPreservesBitPattern() {
        let array = kk_array_new(2)
        var thrown = 0

        // Pass Double values as their bit-pattern integers; this mirrors how
        // the compiled Kotlin path uses kk_box_double / kk_unbox_double.
        let piInt = Int(bitPattern: UInt(Double.pi.bitPattern))
        let e = 2.718281828459045
        let eInt = Int(bitPattern: UInt(e.bitPattern))

        let boxedPi = kk_box_double(piInt)
        let boxedE = kk_box_double(eInt)

        #expect(kk_array_set(array, 0, boxedPi, &thrown) == boxedPi)
        #expect(kk_array_set(array, 1, boxedE, &thrown) == boxedE)

        let gotPi = kk_unbox_double(kk_array_get(array, 0, &thrown))
        #expect(thrown == 0)
        // Compare bit patterns to avoid floating-point comparison issues.
        #expect(
            gotPi == piInt,
            "Double bit-pattern must survive round-trip through array"
        )

        let gotE = kk_unbox_double(kk_array_get(array, 1, &thrown))
        #expect(gotE == eInt)
    }

    @Test
    func testCheckedDoubleArrayAllocationPreservesConstructorContract() throws {
        var thrown = 0
        let array = kk_array_new_checked(3, &thrown)

        #expect(thrown == 0)
        #expect(array != 0)
        #expect(kk_array_size(array) == 3)
        for index in 0 ..< 3 {
            #expect(kk_array_get(array, index, &thrown) == 0)
            #expect(thrown == 0)
        }

        var negativeThrown = 0
        let negative = kk_array_new_checked(-1, &negativeThrown)

        #expect(negative == 0)
        #expect(negativeThrown != 0)
        let ptr = try #require(
            UnsafeMutableRawPointer(bitPattern: negativeThrown),
            "negative allocation must return a throwable"
        )
        let box = try #require(
            tryCast(ptr, to: RuntimeThrowableBox.self),
            "negative allocation must return a RuntimeThrowableBox"
        )
        #expect(
            box.exceptionHierarchyFQNames.contains("kotlin.NegativeArraySizeException"),
            "negative allocation must throw NegativeArraySizeException"
        )
    }

    @Test
    func primitiveArrayListConversionsCopyStorage() throws {
        let floatNegativeZero = Int(Float(-0.0).bitPattern)
        let doubleOne = Int(bitPattern: UInt(Double(1.0).bitPattern))
        let rows: [(convert: (Int) -> Int, unbox: (Int) -> Int, token: Int64,
                    storage: [Int], logical: [Int], display: String)] = [
            (kk_intArray_toList, kk_unbox_int, RuntimeTypeTokenEncoding.intBase,
             [Int(Int32.min), 7], [Int(Int32.min), 7], "[-2147483648, 7]"),
            (kk_longArray_toList, kk_unbox_long, RuntimeTypeTokenEncoding.longBase,
             [Int.min, Int.max], [Int.min, Int.max], "[-9223372036854775808, 9223372036854775807]"),
            (kk_byteArray_toList, kk_unbox_int, RuntimeTypeTokenEncoding.byteBase,
             [-128, 127], [-128, 127], "[-128, 127]"),
            (kk_shortArray_toList, kk_unbox_int, RuntimeTypeTokenEncoding.shortBase,
             [-32768, 32767], [-32768, 32767], "[-32768, 32767]"),
            (kk_uIntArray_toList, kk_unbox_int, RuntimeTypeTokenEncoding.uintBase,
             [-1, Int(Int32.min)], [4294967295, 2147483648], "[4294967295, 2147483648]"),
            (kk_uLongArray_toList, kk_unbox_ulong, RuntimeTypeTokenEncoding.ulongBase,
             [Int.min, -1], [Int.min, -1], "[9223372036854775808, 18446744073709551615]"),
            (kk_doubleArray_toList, kk_unbox_double, RuntimeTypeTokenEncoding.doubleBase,
             [Int.min, doubleOne], [Int.min, doubleOne], "[-0.0, 1.0]"),
            (kk_floatArray_toList, kk_unbox_float, RuntimeTypeTokenEncoding.floatBase,
             [floatNegativeZero, Int(Float(1.5).bitPattern)],
             [floatNegativeZero, Int(Float(1.5).bitPattern)], "[-0.0, 1.5]"),
            (kk_booleanArray_toList, kk_unbox_bool, RuntimeTypeTokenEncoding.booleanBase,
             [1, 0], [1, 0], "[true, false]"),
            (kk_charArray_toList, kk_unbox_char, RuntimeTypeTokenEncoding.charBase,
             [0x3042, 90], [0x3042, 90], "[あ, Z]"),
            (kk_uByteArray_toList, kk_unbox_int, RuntimeTypeTokenEncoding.ubyteBase,
             [-1, -128], [255, 128], "[255, 128]"),
            (kk_uShortArray_toList, kk_unbox_int, RuntimeTypeTokenEncoding.ushortBase,
             [-1, -32768], [65535, 32768], "[65535, 32768]"),
        ]
        let array = RuntimeArrayBox(length: 2)
        let raw = registerRuntimeObject(array)
        let empty = registerRuntimeObject(RuntimeArrayBox(length: 0))
        for row in rows {
            array.elements = row.storage
            let listRaw = row.convert(raw)
            let list = try #require(runtimeListBox(from: listRaw))
            #expect(list.elements.count == 2)
            #expect(!list.isEffectivelyFixedSize)
            #expect(runtimeObjectTypeID(rawValue: listRaw) == listRuntimeTypeID)
            #expect(list.elements.map(row.unbox) == row.logical)
            #expect(runtimeElementToString(listRaw) == row.display)
            for element in list.elements {
                #expect(element != runtimeNullSentinelInt)
                #expect(runtimeIsRegisteredObjectPointer(UInt(bitPattern: element)))
                #expect(kk_op_is(element, Int(row.token)) == 1)
            }
            #expect(array.elements == row.storage)
            array.elements = [0, 0]
            #expect(list.elements.map(row.unbox) == row.logical)
            #expect(runtimeElementToString(listRaw) == row.display)
            #expect(runtimeListBox(from: row.convert(empty))?.elements == [])
        }
    }

    // MARK: - Long elements

    @Test
    func testLongArrayPreservesLargeSignedValues() {
        let array = kk_array_new(3)
        var thrown = 0

        let minLong = kk_box_long(Int.min)
        let maxLong = kk_box_long(Int.max)
        let negOne = kk_box_long(-1)

        #expect(kk_array_set(array, 0, minLong, &thrown) == minLong)
        #expect(kk_array_set(array, 1, maxLong, &thrown) == maxLong)
        #expect(kk_array_set(array, 2, negOne, &thrown) == negOne)

        #expect(kk_unbox_long(kk_array_get(array, 0, &thrown)) == Int.min)
        #expect(thrown == 0)
        #expect(kk_unbox_long(kk_array_get(array, 1, &thrown)) == Int.max)
        #expect(kk_unbox_long(kk_array_get(array, 2, &thrown)) == -1)
    }

    // MARK: - Boundary behaviour

    @Test
    func testReadNegativeIndexSetsThrown() {
        let array = kk_array_new(3)
        var thrown = 0

        _ = kk_array_get(array, -1, &thrown)

        #expect(thrown != 0, "negative index must set the thrown channel")
    }

    @Test
    func testReadIndexEqualToSizeSetsThrown() {
        let size = 5
        let array = kk_array_new(size)
        var thrown = 0

        _ = kk_array_get(array, size, &thrown)

        #expect(thrown != 0, "index == size must set the thrown channel (one past end)")
    }

    @Test
    func testReadIndexFarBeyondSizeSetsThrown() {
        let array = kk_array_new(2)
        var thrown = 0

        _ = kk_array_get(array, 1000, &thrown)

        #expect(thrown != 0, "large out-of-bounds index must set the thrown channel")
    }

    @Test
    func testWriteOutOfBoundsSetsThrown() {
        let array = kk_array_new(2)
        var thrown = 0

        _ = kk_array_set(array, 2, kk_box_int(99), &thrown)

        #expect(thrown != 0, "out-of-bounds write must set the thrown channel")
    }

    @Test
    func testThrownExceptionIsArrayIndexOutOfBounds() throws {
        let array = kk_array_new(1)
        var thrown = 0

        _ = kk_array_get(array, 5, &thrown)

        #expect(thrown != 0)
        let ptr = try #require(
            UnsafeMutableRawPointer(bitPattern: thrown),
            "thrown channel value is not a valid pointer"
        )
        let box = try #require(
            tryCast(ptr, to: RuntimeThrowableBox.self),
            "thrown value must be a RuntimeThrowableBox"
        )
        #expect(
            box.exceptionHierarchyFQNames.contains("kotlin.ArrayIndexOutOfBoundsException"),
            "thrown exception must be kotlin.ArrayIndexOutOfBoundsException; got: \(box.exceptionFQName)"
        )
    }

    // MARK: - In-bounds reads do not set thrown

    @Test
    func testInBoundsAccessClearsThrownChannel() {
        let array = kk_array_new(3)
        var thrown = 99  // pre-set to a non-zero value

        _ = kk_array_set(array, 1, kk_box_int(7), &thrown)
        #expect(thrown == 0, "in-bounds set must clear the thrown channel")

        _ = kk_array_get(array, 1, &thrown)
        #expect(thrown == 0, "in-bounds get must clear the thrown channel")
    }
}
#endif

#if canImport(Testing)
// Bulk CharArray <-> String primitives backing the pure-Kotlin StringBuilder.
@Suite(.serialized)
struct RuntimeCharArrayBulkTests {
    private func makeCharArray(_ units: [UInt16]) -> Int {
        let raw = kk_array_new(units.count)
        for (index, unit) in units.enumerated() {
            _ = kk_array_set(raw, index, Int(unit), nil)
        }
        return raw
    }

    private func units(of arrayRaw: Int) -> [Int] {
        (0 ..< runtimeArrayBox(from: arrayRaw)!.count).map { kk_unbox_char(kk_array_get(arrayRaw, $0, nil)) }
    }

    @Test
    func rangeToStringPreservesSurrogatesAndDecodesBoxedChars() {
        let chars = makeCharArray([0x61, 0xD83D, 0xDE00, 0xD800, 0x62])
        _ = kk_array_set(chars, 4, kk_box_char(0x00E9), nil)

        #expect(runtimeStringUTF16CodeUnits(__kk_chararray_range_to_string(chars, 0, 5)) == [0x61, 0xD83D, 0xDE00, 0xD800, 0xE9])
        #expect(runtimeStringUTF16CodeUnits(__kk_chararray_range_to_string(chars, 1, 4)) == [0xD83D, 0xDE00, 0xD800])
        #expect(runtimeTestStringValue(__kk_chararray_range_to_string(chars, 2, 2)) == "")
    }

    @Test
    func stringCopyIntoCharArrayWritesOnlyTheRequestedWindow() {
        let destination = makeCharArray(Array(repeating: 0x2E, count: 6))
        let source = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits([0x77, 0xD800, 0x79, 0x7A]))

        _ = __kk_string_copy_into_chararray(source, 1, 3, destination, 2)

        #expect(units(of: destination) == [0x2E, 0x2E, 0xD800, 0x79, 0x2E, 0x2E])
    }

    @Test
    func copyRangeIsOverlapSafeInBothDirections() {
        let right = makeCharArray([0x30, 0x31, 0x32, 0x33, 0x00, 0x00])
        _ = __kk_chararray_copy_range(right, 1, right, 2, 3)
        #expect(units(of: right) == [0x30, 0x31, 0x31, 0x32, 0x33, 0x00])

        let left = makeCharArray([0x30, 0x31, 0x32, 0x33, 0x34])
        _ = __kk_chararray_copy_range(left, 2, left, 0, 3)
        #expect(units(of: left) == [0x32, 0x33, 0x34, 0x33, 0x34])

        let destination = makeCharArray([0, 0, 0])
        _ = __kk_chararray_copy_range(left, 0, destination, 1, 2)
        #expect(units(of: destination) == [0, 0x32, 0x33])
    }
}
#endif

#if canImport(Testing)
// KUU-634: CharArray.concatToString() must treat elements as UTF-16 code
// units — surrogate pairs recombine into supplementary scalars and isolated
// surrogates survive via the marker representation. The old scalar loop
// silently dropped every surrogate unit.
@Suite(.serialized)
struct RuntimeCharArrayConcatToStringTests {
    @Test
    func testSurrogatePairCombinesIntoSupplementaryScalar() {
        let value = concat([0xD800, 0xDC00])

        #expect(value.unicodeScalars.count == 1)
        #expect(value.unicodeScalars.first?.value == 0x10000)
        #expect(runtimeKotlinStringUTF16CodeUnits(value) == [0xD800, 0xDC00])
    }

    @Test
    func testIsolatedSurrogateSurvivesRoundTrip() {
        let value = concat([0x0041, 0xDC00, 0x0042])

        #expect(runtimeKotlinStringUTF16CodeUnits(value) == [0x0041, 0xDC00, 0x0042])
    }

    @Test
    func testBmpContentConcatenatesVerbatim() {
        #expect(concat([0x0048, 0x0065, 0x006C, 0x006C, 0x006F]) == "Hello")
        #expect(concat([]).isEmpty)
    }

    private func concat(_ units: [Int]) -> String {
        let array = kk_array_new(units.count)
        var thrown = 0
        for (index, unit) in units.enumerated() {
            _ = kk_array_set(array, index, kk_box_char(unit), &thrown)
            #expect(thrown == 0)
        }
        let raw = __kk_chararray_concatToString(array)
        return extractString(from: UnsafeMutableRawPointer(bitPattern: raw)) ?? "<invalid>"
    }
}
#endif
