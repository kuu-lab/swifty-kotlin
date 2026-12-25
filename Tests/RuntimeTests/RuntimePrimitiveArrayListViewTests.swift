@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeSignedArrayAsListTests {
    @Test(arguments: ["Boolean", "Char", "Float", "Double", "Long", "Int", "Byte", "Short"])
    func typedLiveViewPreservesPrimitiveValues(kind: String) throws {
        let words: [Int]
        let expected: String
        let reversedExpected: String
        let second: String
        let makeView: (Int) -> Int
        switch kind {
        case "Boolean":
            words = [1, 0]
            expected = "[true, false]"
            reversedExpected = "[false, true]"
            second = "false"
            makeView = kk_booleanArray_asList
        case "Int", "Byte", "Short":
            // KUU-4016: the integer views must box their elements the same way
            // the floating/boolean/char views already did; a raw word leaks
            // into Comparable/`is`/toString generic consumers otherwise.
            words = [3, 1]
            expected = "[3, 1]"
            reversedExpected = "[1, 3]"
            second = "1"
            switch kind {
            case "Int": makeView = kk_intArray_asList
            case "Byte": makeView = kk_byteArray_asList
            default: makeView = kk_shortArray_asList
            }
        case "Char":
            words = [99, 97]
            expected = "[c, a]"
            reversedExpected = "[a, c]"
            second = "a"
            makeView = kk_charArray_asList
        case "Float":
            words = [Int(Float(1.5).bitPattern), Int(Float(-0.0).bitPattern)]
            expected = "[1.5, -0.0]"
            reversedExpected = "[-0.0, 1.5]"
            second = "-0.0"
            makeView = kk_floatArray_asList
        case "Double":
            words = [Int(bitPattern: UInt(Double(1.5).bitPattern)), Int.min]
            expected = "[1.5, -0.0]"
            reversedExpected = "[-0.0, 1.5]"
            second = "-0.0"
            makeView = kk_doubleArray_asList
        default:
            words = [Int.min, 7]
            expected = "[-9223372036854775808, 7]"
            reversedExpected = "[7, -9223372036854775808]"
            second = "7"
            makeView = kk_longArray_asList
        }
        let array = RuntimeArrayBox(length: words.count)
        array.elements = words
        let raw = makeView(registerRuntimeObject(array))
        let view = try #require(runtimeListBox(from: raw))
        #expect(runtimeElementToString(raw) == expected)

        // Writes keep primitive storage raw; reads and iterators stay typed.
        view[1] = view[0]
        #expect(array.elements == [words[0], words[0]])
        array.elements[0] = words[1]
        #expect(runtimeElementToString(raw) == reversedExpected)
        let iterator = kk_list_iterator(raw)
        var thrown = 0
        let element = kk_list_iterator_next(iterator, &thrown)
        #expect(thrown == 0)
        #expect(runtimeElementToString(element) == second)
        view.withMutableValues { $0.reverse() }
        #expect(array.elements == [words[0], words[1]])
        #expect(runtimeElementToString(makeView(kk_array_new(0))) == "[]")
    }
}

import Foundation
@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeUnsignedArrayAsListTests {
    private func makeRuntimeArray(_ elements: [Int]) -> Int {
        let box = RuntimeArrayBox(length: elements.count)
        box.elements = elements
        return registerRuntimeObject(box)
    }

    private func arrayElements(from raw: Int) -> [Int] {
        runtimeArrayBox(from: raw)?.elements ?? []
    }

    // List elements are boxed generic values; `.elements` exposes their raw ABI
    // handles, so tests unbox them to compare logical primitive values.
    private func listElements(from raw: Int, unbox: (Int) -> Int) -> [Int] {
        (runtimeListBox(from: raw)?.elements ?? []).map(unbox)
    }

    @Test func unsignedPrimitiveArraySignedViewsShareBackingStorage() {
        let ubyteRaw = makeRuntimeArray([1, 2])
        let byteRaw = kk_uByteArray_asByteArray(ubyteRaw)
        #expect(byteRaw != ubyteRaw)
        runtimeArrayBox(from: byteRaw)?.elements[1] = 127
        #expect(arrayElements(from: ubyteRaw) == [1, 127])

        let ushortRaw = makeRuntimeArray([10, 20])
        let shortRaw = kk_uShortArray_asShortArray(ushortRaw)
        #expect(shortRaw != ushortRaw)
        runtimeArrayBox(from: shortRaw)?.elements[0] = 32_767
        #expect(arrayElements(from: ushortRaw) == [32_767, 20])

        let uintRaw = makeRuntimeArray([100, 200])
        let intRaw = kk_uIntArray_asIntArray(uintRaw)
        #expect(intRaw != uintRaw)
        runtimeArrayBox(from: intRaw)?.elements[1] = 900
        #expect(arrayElements(from: uintRaw) == [100, 900])

        let ulongRaw = makeRuntimeArray([1000, 2000])
        let longRaw = kk_uLongArray_asLongArray(ulongRaw)
        #expect(longRaw != ulongRaw)
        runtimeArrayBox(from: longRaw)?.elements[0] = 9_000
        #expect(arrayElements(from: ulongRaw) == [9_000, 2000])
    }

    @Test func signedPrimitiveArrayUnsignedViewsShareBackingStorage() {
        let byteRaw = makeRuntimeArray([1, 2, 3])
        let ubyteRaw = kk_byteArray_asUByteArray(byteRaw)
        #expect(ubyteRaw != byteRaw)
        runtimeArrayBox(from: byteRaw)?.elements[1] = 9
        #expect(arrayElements(from: ubyteRaw) == [1, 9, 3])

        let shortRaw = makeRuntimeArray([10, 20, 30])
        let ushortRaw = kk_shortArray_asUShortArray(shortRaw)
        #expect(ushortRaw != shortRaw)

        let intRaw = makeRuntimeArray([100, 200])
        let uintRaw = kk_intArray_asUIntArray(intRaw)
        #expect(uintRaw != intRaw)

        let longRaw = makeRuntimeArray([1000, 2000])
        let ulongRaw = kk_longArray_asULongArray(longRaw)
        #expect(ulongRaw != longRaw)
    }

    @Test func uIntArrayToListNormalizesSignedBackingAndCopiesElements() {
        let intRaw = makeRuntimeArray([-1, -2_147_483_648, 0, 2_147_483_647])
        let uintRaw = kk_intArray_asUIntArray(intRaw)
        let listRaw = kk_uIntArray_toList(uintRaw)

        #expect(listElements(from: listRaw, unbox: kk_unbox_int) == [4_294_967_295, 2_147_483_648, 0, 2_147_483_647])
        #expect(arrayElements(from: intRaw) == [-1, -2_147_483_648, 0, 2_147_483_647])
        runtimeArrayBox(from: intRaw)?.elements[0] = 1
        #expect(listElements(from: listRaw, unbox: kk_unbox_int).first == 4_294_967_295)
        #expect(listElements(from: kk_uIntArray_toList(makeRuntimeArray([])), unbox: kk_unbox_int).isEmpty)
    }

    @Test func uByteArrayAsListViewReflectsMutations() throws {
        let arrayRaw = makeRuntimeArray([1, 2, 3])
        let listRaw = kk_uByteArray_asList(arrayRaw)

        #expect(listElements(from: listRaw, unbox: kk_unbox_int) == [1, 2, 3])

        let arrayBox = try #require(runtimeArrayBox(from: arrayRaw), "Expected a runtime array box.")
        arrayBox.elements[1] = 9

        #expect(listElements(from: listRaw, unbox: kk_unbox_int) == [1, 9, 3])
    }

    @Test func uShortArrayAsListViewReflectsMutations() throws {
        let arrayRaw = makeRuntimeArray([10, 20, 30])
        let listRaw = kk_uShortArray_asList(arrayRaw)

        #expect(listElements(from: listRaw, unbox: kk_unbox_int) == [10, 20, 30])

        let arrayBox = try #require(runtimeArrayBox(from: arrayRaw), "Expected a runtime array box.")
        arrayBox.elements[1] = 90

        #expect(listElements(from: listRaw, unbox: kk_unbox_int) == [10, 90, 30])
    }

    @Test func uLongArrayAsListViewReflectsMutations() throws {
        let arrayRaw = makeRuntimeArray([1000, 2000, 3000])
        let listRaw = kk_uLongArray_asList(arrayRaw)

        #expect(listElements(from: listRaw, unbox: kk_unbox_ulong) == [1000, 2000, 3000])

        let arrayBox = try #require(runtimeArrayBox(from: arrayRaw), "Expected a runtime array box.")
        arrayBox.elements[1] = 9000

        #expect(listElements(from: listRaw, unbox: kk_unbox_ulong) == [1000, 9000, 3000])
    }

    @Test func unsignedPrimitiveArrayToTypedArrayCopiesElements() {
        let ubyteRaw = makeRuntimeArray([1, 2, 3])
        let ubyteCopy = __kk_array_copyOf(ubyteRaw)
        #expect(ubyteCopy != ubyteRaw)
        #expect(arrayElements(from: ubyteCopy) == [1, 2, 3])

        let ushortRaw = makeRuntimeArray([10, 20, 30])
        let ushortCopy = __kk_array_copyOf(ushortRaw)
        #expect(ushortCopy != ushortRaw)
        #expect(arrayElements(from: ushortCopy) == [10, 20, 30])

        let uintRaw = makeRuntimeArray([100, 200])
        let uintCopy = __kk_array_copyOf(uintRaw)
        runtimeArrayBox(from: uintCopy)?.elements[1] = 900
        #expect(arrayElements(from: uintRaw) == [100, 200])
        #expect(arrayElements(from: uintCopy) == [100, 900])

        let ulongRaw = makeRuntimeArray([1000, 2000])
        let ulongCopy = __kk_array_copyOf(ulongRaw)
        runtimeArrayBox(from: ulongCopy)?.elements[0] = 9000
        #expect(arrayElements(from: ulongRaw) == [1000, 2000])
        #expect(arrayElements(from: ulongCopy) == [9000, 2000])
    }

}
