#if canImport(Testing)
@testable import Runtime
import Testing

private final class RuntimeArrayLoadOverrideProbe: RuntimeArrayBox {
    private(set) var countReads = 0

    override var count: Int {
        countReads += 1
        return super.count
    }

    override var values: [RuntimeValue] {
        get { [RuntimeValue(raw: 456)] }
        set { super.values = newValue }
    }

    override func value(at index: Int) -> RuntimeValue {
        RuntimeValue(raw: 123)
    }
}

@Suite
struct RuntimeNativeByteArrayAccessorsTests {

    @Test
    func arrayLoadPathsPreserveBoundsAndNativeByteView() throws {
        let empty = RuntimeArrayBox(length: 0)
        #expect(empty.legacyRawValueIfInBounds(0) == nil)
        #expect(empty.legacyRawValueIfInBounds(-1) == nil)

        let array = RuntimeArrayBox(length: 3)
        array[0] = -129
        array.setValue(255, at: 1, anyFallbackTag: 9)
        array[2] = 128
        #expect(array.value(at: 1).anyFallbackTag == 9)
        for (i, expected) in [-129, 255, 128].enumerated() {
            #expect(array[i] == expected)
            #expect(array.legacyRawValueIfInBounds(i) == expected)
            #expect(array.value(at: i).legacyRawValue == expected)
        }
        for i in [-1, 3, Int.max] {
            #expect(array.legacyRawValueIfInBounds(i) == nil)
        }

        let bytes = try #require(array.nativeByteAddress(at: 0))
        for (i, expected) in [127, -1, -128].enumerated() {
            #expect(array[i] == expected)
            #expect(array.legacyRawValueIfInBounds(i) == expected)
            #expect(array.value(at: i).legacyRawValue == expected)
        }
        #expect(array.values.map(\.legacyRawValue) == [127, -1, -128])
        #expect(array.elements == [127, -1, -128])
        bytes.pointee = 0xFF
        #expect(array.values.map(\.legacyRawValue) == [-1, -1, -128])
        #expect(array.elements == [-1, -1, -128])
        #expect(array[0] == -1)
        #expect(array.legacyRawValueIfInBounds(0) == -1)
        #expect(array.value(at: 0).legacyRawValue == -1)
        for i in [-1, 3, Int.max] {
            #expect(array.legacyRawValueIfInBounds(i) == nil)
        }
    }

    @Test
    func rawArrayLoadsDoNotDispatchToValueOverride() {
        let array = RuntimeArrayLoadOverrideProbe(length: 1)
        array[0] = 42
        #expect(array.value(at: 0).legacyRawValue == 123)
        #expect(array.values.map(\.legacyRawValue) == [456])
        #expect(array.elements == [42])
        #expect(array[0] == 42)
        #expect(array.legacyRawValueIfInBounds(0) == 42)
        #expect(array.legacyRawValueIfInBounds(1) == nil)
    }

    @Test
    func checkedReadsAvoidSeparateLengthLookupAndPreserveNativeBytes() throws {
        let array = RuntimeArrayLoadOverrideProbe(length: 1)
        array[0] = 255
        let raw = registerRuntimeObject(array)
        let countReads = array.countReads
        var thrown = -1
        #expect(kk_array_get(raw, 0, &thrown) == 255)
        #expect(thrown == 0)

        let bytes = try #require(array.nativeByteAddress(at: 0))
        #expect(kk_array_get(raw, 0, nil) == -1)
        bytes.pointee = 0x80
        #expect(kk_array_get(raw, 0, &thrown) == -128)
        #expect(thrown == 0)
        #expect(array.countReads == countReads)

        for index in [-1, 1, Int.max] {
            #expect(kk_array_get(raw, index, &thrown) == 0)
            let error = try #require(runtimeThrowableBox(from: thrown))
            #expect(runtimeThrowableBoxHasExactType(error, RuntimeArrayIndexOutOfBoundsExceptionBox.self))
            #expect(error.message == "Index \(index) out of bounds for length 1")
            #expect(kk_array_get(raw, 0, &thrown) == -128)
            #expect(thrown == 0)
        }
    }

    @Test
    func testSignedByteArrayLoadsUseLittleEndianLayout() {
        let array = makeByteArray([0x80, 0xFF, 0x34, 0x12, 0x78, 0x56, 0x34, 0x12])

        #expect(kk_native_byteArray_getByteAt(array, 0) == -128)
        #expect(kk_native_byteArray_getShortAt(array, 0) == -128)
        #expect(kk_native_byteArray_getShortAt(array, 2) == 0x1234)
        #expect(kk_native_byteArray_getIntAt(array, 4) == 0x12345678)
    }

    @Test
    func testSignedLongByteArrayLoad() {
        let positive = makeByteArray([0x88, 0x77, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11])
        let negative = makeByteArray([0, 0, 0, 0, 0, 0, 0, 0x80])

        #expect(kk_native_byteArray_getLongAt(positive, 0) == 0x1122334455667788)
        #expect(kk_native_byteArray_getLongAt(negative, 0) == Int.min)
    }
}
#endif

#if canImport(Testing)
@Suite
struct RuntimeNativeByteArraySettersTests {

    @Test
    func testSignedByteArrayStoresUseLittleEndianLayout() {
        let array = makeByteArray(length: 8)

        #expect(kk_native_byteArray_setByteAt(array, 0, -1) == 0)
        #expect(kk_native_byteArray_getByteAt(array, 0) == -1)
        #expect(kk_native_byteArray_getUByteAt(array, 0) == 0xFF)

        #expect(kk_native_byteArray_setShortAt(array, 0, 0x1234) == 0)
        #expect(kk_native_byteArray_getShortAt(array, 0) == 0x1234)
        #expect(kk_array_get(array, 0, nil) == 0x34)
        #expect(kk_array_get(array, 1, nil) == 0x12)

        #expect(kk_native_byteArray_setIntAt(array, 0, 0x12345678) == 0)
        #expect(kk_native_byteArray_getIntAt(array, 0) == 0x12345678)

        #expect(kk_native_byteArray_setLongAt(array, 0, 0x1122334455667788) == 0)
        #expect(kk_native_byteArray_getLongAt(array, 0) == 0x1122334455667788)
    }

    @Test
    func testSignedLongByteArrayStorePreservesBitPattern() {
        let array = makeByteArray(length: 8)

        #expect(kk_native_byteArray_setLongAt(array, 0, Int.min) == 0)
        #expect(kk_native_byteArray_getLongAt(array, 0) == Int.min)
    }
}
#endif

#if canImport(Testing)
@Suite
struct RuntimeNativePrimitiveByteArrayAccessorsTests {

    @Test
    func testPrimitiveByteArrayLoadsUseLittleEndianLayout() {
        let array = makeByteArray([
            0x34, 0x12,
            0x00, 0x00, 0xC0, 0x3F,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0xC0,
        ])

        #expect(kk_native_byteArray_getCharAt(array, 0) == 0x1234)
        #expect(kk_native_byteArray_getFloatAt(array, 2) == kk_float_to_bits(Float(1.5)))
        #expect(kk_native_byteArray_getDoubleAt(array, 6) == kk_double_to_bits(-2.25))
    }
}
#endif

#if canImport(Testing)
@Suite
struct RuntimeNativePrimitiveByteArraySettersTests {

    @Test
    func testPrimitiveByteArrayStoresUseLittleEndianLayout() {
        let array = makeByteArray(length: 14)

        #expect(kk_native_byteArray_setCharAt(array, 0, 0x1234) == 0)
        #expect(kk_native_byteArray_getCharAt(array, 0) == 0x1234)
        #expect(kk_array_get(array, 0, nil) == 0x34)
        #expect(kk_array_get(array, 1, nil) == 0x12)

        #expect(kk_native_byteArray_setFloatAt(array, 2, kk_float_to_bits(Float(1.5))) == 0)
        #expect(kk_native_byteArray_getFloatAt(array, 2) == kk_float_to_bits(Float(1.5)))

        #expect(kk_native_byteArray_setDoubleAt(array, 6, kk_double_to_bits(-2.25)) == 0)
        #expect(kk_native_byteArray_getDoubleAt(array, 6) == kk_double_to_bits(-2.25))
    }
}
#endif

#if canImport(Testing)
@Suite
struct RuntimeNativeUnsignedByteArrayAccessorsTests {

    @Test
    func testUnsignedByteArrayLoadsUseLittleEndianLayout() {
        let array = makeByteArray([0xFF, 0x80, 0x34, 0x12, 0x21, 0x43, 0x65, 0x87])

        #expect(kk_native_byteArray_getUByteAt(array, 0) == 0xFF)
        #expect(kk_native_byteArray_getUShortAt(array, 1) == 0x3480)
        #expect(kk_native_byteArray_getUIntAt(array, 4) == 0x87654321)
    }

    @Test
    func testUnsignedLongByteArrayLoadPreservesBitPattern() {
        let max = makeByteArray(Array(repeating: 0xFF, count: 8))

        #expect(kk_native_byteArray_getULongAt(max, 0) == -1)
    }
}
#endif

#if canImport(Testing)
@Suite
struct RuntimeNativeUnsignedByteArraySettersTests {

    @Test
    func testUnalignedLastValidByteRangesPreservePrefixAndBitPattern() {
        let cases: [(Int, Int, (Int, Int, Int) -> Int, (Int, Int) -> Int)] = [
            (1, 0xEF, kk_native_byteArray_setUByteAt, kk_native_byteArray_getUByteAt),
            (2, 0xCDEF, kk_native_byteArray_setUShortAt, kk_native_byteArray_getUShortAt),
            (4, 0x89ABCDEF, kk_native_byteArray_setUIntAt, kk_native_byteArray_getUIntAt),
            (8, 0x0123456789ABCDEF, kk_native_byteArray_setULongAt, kk_native_byteArray_getULongAt),
        ]
        for (width, value, store, load) in cases {
            let array = makeByteArray([77] + Array(repeating: 0, count: width))
            #expect(store(array, 1, value) == 0)
            #expect(load(array, 1) == value)
            #expect(kk_array_get(array, 0, nil) == 77)
            let expected = [0xEF, 0xCD, 0xAB, 0x89, 0x67, 0x45, 0x23, 0x01]
            for index in 0..<width {
                #expect(kk_array_get(array, index + 1, nil) == Int(Int8(truncatingIfNeeded: expected[index])))
            }
        }
    }


    @Test
    func testUnsignedByteArrayStoresUseLittleEndianLayout() {
        let array = makeByteArray(length: 8)

        #expect(kk_native_byteArray_setUByteAt(array, 0, 0xFF) == 0)
        #expect(kk_native_byteArray_getUByteAt(array, 0) == 0xFF)
        #expect(kk_native_byteArray_getByteAt(array, 0) == -1)

        #expect(kk_native_byteArray_setUShortAt(array, 0, 0xABCD) == 0)
        #expect(kk_native_byteArray_getUShortAt(array, 0) == 0xABCD)

        #expect(kk_native_byteArray_setUIntAt(array, 0, 0x87654321) == 0)
        #expect(kk_native_byteArray_getUIntAt(array, 0) == 0x87654321)

        #expect(kk_native_byteArray_setULongAt(array, 0, 0x1122334455667788) == 0)
        #expect(kk_native_byteArray_getULongAt(array, 0) == 0x1122334455667788)
    }

    @Test
    func testUnsignedLongByteArrayStorePreservesBitPattern() {
        let array = makeByteArray(length: 8)

        #expect(kk_native_byteArray_setULongAt(array, 0, -1) == 0)
        #expect(kk_native_byteArray_getULongAt(array, 0) == -1)
    }
}
#endif

#if canImport(Testing)
@Suite
struct RuntimeCValuesLayoutTests {
    private func expectedNativeBytes(_ values: [Int], width: Int) -> [UInt8] {
        values.flatMap { value -> [UInt8] in
            let bits = UInt64(truncatingIfNeeded: value)
            let little = (0..<width).map { UInt8(truncatingIfNeeded: bits >> ($0 * 8)) }
            return UInt16(1).littleEndian == 1 ? little : Array(little.reversed())
        }
    }

    @Test func constructorsUseNativeWidthAndTruncatedBitPatterns() {
        let values = [0, -1, Int.min, Int.max, 0x11223344, 0x1122334455667788]
        let bytes = RuntimeCValuesBox(bytes: values)
        let ubytes = RuntimeCValuesBox(ubytes: values)
        let uints = RuntimeCValuesBox(uints: values)
        let ulongs = RuntimeCValuesBox(ulongs: values)
        #expect(bytes.pointeeTypeID == runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.ByteVar"))
        #expect(ubytes.pointeeTypeID == runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.UByteVar"))
        for (box, width) in [(bytes, 1), (ubytes, 1), (uints, 4), (ulongs, 8)] {
            #expect(box.storage.count == values.count * width)
            #expect(box.storage.map { UInt8(bitPattern: $0) } == expectedNativeBytes(values, width: width))
        }
    }

    @Test func emptyAndIndependentCopiesRetainAllocationContracts() {
        let empty = [RuntimeCValuesBox(bytes: []), RuntimeCValuesBox(ubytes: []), RuntimeCValuesBox(uints: []), RuntimeCValuesBox(ulongs: [])]
        for box in empty {
            #expect(box.storage.count == 1)
            #expect(box.storage.baseAddress != nil)
            // The allocation is deliberately uninitialized; do not read it.
        }
        for (first, second, width) in [
            (RuntimeCValuesBox(bytes: [-1]), RuntimeCValuesBox(bytes: [-1]), 1),
            (RuntimeCValuesBox(ubytes: [-1]), RuntimeCValuesBox(ubytes: [-1]), 1),
            (RuntimeCValuesBox(uints: [-1]), RuntimeCValuesBox(uints: [-1]), 4),
            (RuntimeCValuesBox(ulongs: [-1]), RuntimeCValuesBox(ulongs: [-1]), 8),
        ] {
            #expect(first.storage.baseAddress != second.storage.baseAddress)
            first.storage[0] = 0
            #expect(first.storage.map { UInt8(bitPattern: $0) } == [0] + Array(repeating: 0xFF, count: width - 1))
            #expect(second.storage.map { UInt8(bitPattern: $0) } == Array(repeating: 0xFF, count: width))
        }
    }
}
#endif

#if canImport(Testing)
// Runtime-level tests for kk_cpointer_toLong / kk_cpointer_address.
//
// A Kotlin-source E2E codegen test for the non-null case cannot be written yet
// because CVar.ptr (needed to obtain a CPointer<T> from an alloc) is not
// implemented.  These Swift tests directly exercise the runtime path so that a
// regression that makes kk_cpointer_toLong always return 0 is caught.
@Suite
struct RuntimeCPointerToLongTests {

    @Test
    func testCPointerToLongNullSentinelReturnsZero() {
        #expect(kk_cpointer_toLong(0) == 0)
        #expect(kk_cpointer_toLong(runtimeNullSentinelInt) == 0)
    }

    @Test
    func testCPointerToLongNonNullReturnsAddress() throws {
        let expectedAddress: UInt = 0x1234_5678
        let handle = kk_cpointer_new(Int(bitPattern: expectedAddress))
        #expect(handle != 0, "Creating a native pointer must return a non-zero handle")

        let result = kk_cpointer_toLong(handle)
        #expect(result == Int(bitPattern: expectedAddress),
                "toLong() should return the raw pointer address")
    }

    @Test
    func testCPointerAddressNonNullReturnsAddress() throws {
        let expectedAddress: UInt = 0xDEAD_BEEF
        let handle = kk_cpointer_new(Int(bitPattern: expectedAddress))
        #expect(handle != 0)

        let result = kk_cpointer_address(handle)
        #expect(result == Int(bitPattern: expectedAddress))
    }

    @Test
    func testCPointerToLongUnregisteredHandleReturnsZero() {
        // A random non-zero value that is NOT a registered runtime object.
        let fakeHandle = 0x9999
        #expect(kk_cpointer_toLong(fakeHandle) == 0)
    }
}

@Suite
struct RuntimeCPointerUTFDecodeTests {
    @Test
    func utf16AndUTF32DecodersPreserveSupplementaryScalars() {
        let utf16: [UInt16] = [0x0041, 0xD83D, 0xDE42, 0]
        let utf32: [Int32] = [0x0041, 0x1F642, 0]
        utf16.withUnsafeBufferPointer { buffer in
            let raw = kk_cpointer_new(Int(bitPattern: buffer.baseAddress))
            #expect(runtimeTestStringValue(kk_cpointer_toKStringFromUtf16(raw)) == "A🙂")
        }
        utf32.withUnsafeBufferPointer { buffer in
            let raw = kk_cpointer_new(Int(bitPattern: buffer.baseAddress))
            #expect(runtimeTestStringValue(kk_cpointer_toKStringFromUtf32(raw)) == "A🙂")
        }
    }

    @Test
    func zeroAndBoxedZeroAddressReturnZero() {
        let noAddress = kk_cpointer_new(0)
        for raw in [0, noAddress] {
            #expect(kk_cpointer_toKStringFromUtf16(raw) == 0)
            #expect(kk_cpointer_toKStringFromUtf32(raw) == 0)
        }
    }
    @Test
    func wideDecodersRejectNonPointerHandles() {
        let array = kk_array_new(0)
        defer { _ = runtimeReleaseObject(array) }
        for raw in [0, runtimeNullSentinelInt, 0x9999, array] {
            #expect(kk_cpointer_toKStringFromUtf16(raw) == 0)
            #expect(kk_cpointer_toKStringFromUtf32(raw) == 0)
        }
    }

    @Test
    func wideDecodersPreserveMalformedAndNULTerminationBehavior() {
        let utf16: [UInt16] = [0x0041, 0xD800, 0x0042, 0xDC00, 0, 0x0043]
        let utf32: [Int32] = [0x0041, -1, 0xD800, 0x110000, 0x1F642, 0, 0x0042]
        utf16.withUnsafeBufferPointer { buffer in
            let raw = kk_cpointer_new(Int(bitPattern: buffer.baseAddress))
            defer { _ = runtimeReleaseObject(raw) }
            let result = kk_cpointer_toKStringFromUtf16(raw)
            defer { _ = runtimeReleaseObject(result) }
            #expect(runtimeKotlinStringUTF16CodeUnits(runtimeTestStringValue(result)) == [0x0041, 0xD800, 0x0042, 0xDC00])
        }
        utf32.withUnsafeBufferPointer { buffer in
            let raw = kk_cpointer_new(Int(bitPattern: buffer.baseAddress))
            defer { _ = runtimeReleaseObject(raw) }
            let result = kk_cpointer_toKStringFromUtf32(raw)
            defer { _ = runtimeReleaseObject(result) }
            #expect(runtimeTestStringValue(result) == "A🙂")
        }
    }

    @Test
    func wideDecodersRejectInvalidatedArenaAllocationTokens() throws {
        let arena = kk_arena_new()
        defer { _ = runtimeReleaseObject(arena) }
        let owner = try #require(resolveCInteropArenaBox(from: arena))
        let array = kk_arena_alloc_array(arena, kk_box_long(2), nominalTypeToken(for: "kotlinx.cinterop.IntVar"))
        defer { _ = runtimeReleaseObject(array) }
        let allocation = try #require(resolveCPointerBox(from: array)?.allocation)
        let utf16: [UInt16] = [0x0041, 0]
        let utf32: [Int32] = [0x0041, 0]
        utf16.withUnsafeBufferPointer { buffer16 in
            utf32.withUnsafeBufferPointer { buffer32 in
                let raw16 = registerRuntimeCPointer(RuntimeCPointerBox(address: UInt(bitPattern: buffer16.baseAddress), owner: owner, allocation: allocation))
                let raw32 = registerRuntimeCPointer(RuntimeCPointerBox(address: UInt(bitPattern: buffer32.baseAddress), owner: owner, allocation: allocation))
                defer {
                    _ = runtimeReleaseObject(raw16)
                    _ = runtimeReleaseObject(raw32)
                }
                let result16 = kk_cpointer_toKStringFromUtf16(raw16)
                let result32 = kk_cpointer_toKStringFromUtf32(raw32)
                defer {
                    _ = runtimeReleaseObject(result16)
                    _ = runtimeReleaseObject(result32)
                }
                #expect(runtimeTestStringValue(result16) == "A")
                #expect(runtimeTestStringValue(result32) == "A")
                var thrown = 0
                _ = kk_arena_clear(arena, &thrown)
                #expect(thrown == 0)
                #expect(allocation.withLive { true } == nil)
                // Buffers stay live so a missing guard fails without dereferencing freed storage.
                #expect(kk_cpointer_toKStringFromUtf16(raw16) == 0)
                #expect(kk_cpointer_toKStringFromUtf32(raw32) == 0)
            }
        }
    }
}
#endif
