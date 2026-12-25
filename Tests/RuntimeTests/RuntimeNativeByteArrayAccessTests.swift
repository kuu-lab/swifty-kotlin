#if canImport(Testing)
@testable import Runtime
import Testing

@Suite
struct RuntimeNativeByteArrayAccessorsTests {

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
@testable import Runtime
import Testing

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
@testable import Runtime
import Testing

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
@testable import Runtime
import Testing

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
@testable import Runtime
import Testing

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
@testable import Runtime
import Testing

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
