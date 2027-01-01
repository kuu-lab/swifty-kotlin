#if canImport(Testing)
import Testing
@testable import Runtime

private let ksp1365IteratorHasNextThunk: @convention(c) (
    Int,
    UnsafeMutablePointer<Int>?
) -> Int = { _, outThrown in
    outThrown?.pointee = 0
    return 1
}

private let ksp1365IteratorNextThunk: @convention(c) (
    Int,
    UnsafeMutablePointer<Int>?
) -> Int = { _, outThrown in
    outThrown?.pointee = 0
    return 0x61
}

private let ksp1365ThrowingIteratorNextThunk: @convention(c) (
    Int,
    UnsafeMutablePointer<Int>?
) -> Int = { _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: "iterator failure")
    return 0x61
}

@Suite(.serialized)
struct RuntimeCharSequenceAsFamilyTests {
    @Test
    func testGenericIteratorNextBoxesSourceCharIteratorValue() {
        let typeID = runtimeStableNominalTypeID(fqName: "kotlin.text.CharSequenceCharIterator")
        let iterator = RuntimeObjectBox(length: 0, classID: typeID)
        let iteratorRaw = registerRuntimeObject(iterator)
        runtimeRegisterObjectType(rawValue: iteratorRaw, classID: typeID)
        registerIteratorItable(
            raw: iteratorRaw,
            hasNext: ksp1365IteratorHasNextThunk,
            next: ksp1365IteratorNextThunk
        )

        let next = kk_iterator_next(iteratorRaw)

        #expect(next != 0x61)
        #expect(kk_unbox_char(next) == 0x61)
    }

    @Test
    func testGenericIteratorNextDoesNotBoxFailureSentinel() {
        let typeID = runtimeStableNominalTypeID(fqName: "kotlin.text.CharSequenceCharIterator")
        let iterator = RuntimeObjectBox(length: 0, classID: typeID)
        let iteratorRaw = registerRuntimeObject(iterator)
        runtimeRegisterObjectType(rawValue: iteratorRaw, classID: typeID)
        registerIteratorItable(
            raw: iteratorRaw,
            hasNext: ksp1365IteratorHasNextThunk,
            next: ksp1365ThrowingIteratorNextThunk
        )

        var thrown = 0
        let next = kk_iterator_next(iteratorRaw, &thrown)

        #expect(next == 0)
        #expect(thrown != 0)
    }
}

private final class CountingCharSequenceBox {
    let length: Int
    var lengthCalls = 0
    var getCalls = 0
    var getThrown = 0

    init(length: Int, getThrown: Int = 0) {
        self.length = length
        self.getThrown = getThrown
    }
}

private final class CharSequenceDefaultValueBox {
    let value: Int
    let thrown: Int
    var calls = 0

    init(value: Int, thrown: Int = 0) {
        self.value = value
        self.thrown = thrown
    }
}

private let countingCharSequenceGet: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, index, outThrown in
    guard let box = resolveRuntimeHandle(raw, as: CountingCharSequenceBox.self) else {
        outThrown?.pointee = 0
        return 0
    }
    box.getCalls += 1
    outThrown?.pointee = box.getThrown
    return 97 + index
}

private let countingCharSequenceLength: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, outThrown in
    guard let box = resolveRuntimeHandle(raw, as: CountingCharSequenceBox.self) else {
        outThrown?.pointee = 0
        return 0
    }
    box.lengthCalls += 1
    outThrown?.pointee = 0
    return box.length
}

private let charSequenceDefaultValue: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, outThrown in
    guard let box = resolveRuntimeHandle(raw, as: CharSequenceDefaultValueBox.self) else {
        outThrown?.pointee = 0
        return 0
    }
    box.calls += 1
    outThrown?.pointee = box.thrown
    return box.value
}

@Suite(.serialized)
struct RuntimeCharSequenceIfEmptyTests {
    @Test
    func testCustomCharSequenceUsesLengthWithoutCallingGet() {
        let receiver = makeCharSequence(length: 3, getThrown: runtimeAllocateIllegalStateException(message: "get must not run"))
        let fallback = makeDefaultValue(value: runtimeMakeStringRaw("fallback"))
        var thrown = -1

        let result = kk_charsequence_ifEmpty(
            receiver.raw,
            unsafeBitCast(charSequenceDefaultValue, to: Int.self),
            fallback.raw,
            &thrown
        )

        #expect(result == receiver.raw)
        #expect(thrown == 0)
        #expect(receiver.box.lengthCalls == 1)
        #expect(receiver.box.getCalls == 0)
        #expect(fallback.box.calls == 0)
    }

    @Test
    func testEmptyCustomCharSequenceRunsDefaultAndPropagatesItsException() {
        let receiver = makeCharSequence(length: 0)
        let fallback = runtimeMakeStringRaw("fallback")
        let defaultValue = makeDefaultValue(value: fallback)
        var thrown = -1

        let result = kk_charsequence_ifEmpty(
            receiver.raw,
            unsafeBitCast(charSequenceDefaultValue, to: Int.self),
            defaultValue.raw,
            &thrown
        )

        #expect(result == fallback)
        #expect(thrown == 0)
        #expect(receiver.box.lengthCalls == 1)
        #expect(receiver.box.getCalls == 0)
        #expect(defaultValue.box.calls == 1)

        let exception = runtimeAllocateIllegalStateException(message: "default failed")
        let throwingDefault = makeDefaultValue(value: 0, thrown: exception)
        var defaultThrown = 0
        let throwingResult = kk_charsequence_ifEmpty(
            receiver.raw,
            unsafeBitCast(charSequenceDefaultValue, to: Int.self),
            throwingDefault.raw,
            &defaultThrown
        )

        #expect(throwingResult == 0)
        #expect(defaultThrown == exception)
        #expect(receiver.box.lengthCalls == 2)
        #expect(receiver.box.getCalls == 0)
        #expect(throwingDefault.box.calls == 1)
    }

    @Test
    func testInvalidHandles() {
        let fallback = runtimeMakeStringRaw("fallback")
        let defaultValue = makeDefaultValue(value: fallback)
        var thrown = -1

        for invalidHandle in [0, runtimeNullSentinelInt, 1] {
            thrown = -1
            let invalidResult = kk_charsequence_ifEmpty(
                invalidHandle,
                unsafeBitCast(charSequenceDefaultValue, to: Int.self),
                defaultValue.raw,
                &thrown
            )
            #expect(invalidResult == 0)
            #expect(thrown == 0)
        }
        #expect(defaultValue.box.calls == 0)
    }

    private func makeCharSequence(
        length: Int,
        getThrown: Int = 0
    ) -> (raw: Int, box: CountingCharSequenceBox) {
        let box = CountingCharSequenceBox(length: length, getThrown: getThrown)
        let raw = registerRuntimeObject(box)
        let interfaceTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.CharSequence"))
        _ = kk_object_register_itable_iface(raw, interfaceTypeID, 0)
        _ = kk_object_register_itable_method(
            raw,
            0,
            0,
            unsafeBitCast(countingCharSequenceGet, to: Int.self)
        )
        _ = kk_object_register_itable_method(
            raw,
            0,
            2,
            unsafeBitCast(countingCharSequenceLength, to: Int.self)
        )
        return (raw, box)
    }

    private func makeDefaultValue(
        value: Int,
        thrown: Int = 0
    ) -> (raw: Int, box: CharSequenceDefaultValueBox) {
        let box = CharSequenceDefaultValueBox(value: value, thrown: thrown)
        return (registerRuntimeObject(box), box)
    }
}

@Suite(.serialized)
struct RuntimeSourceIteratorTests {
    @Test
    func testCharSequenceIteratorNominalTypePreservesCharValues() {
        let typeID = runtimeStableNominalTypeID(fqName: "kotlin.text.CharSequenceCharIterator")
        let iterator = RuntimeObjectBox(length: 0, classID: typeID)
        let iteratorRaw = registerRuntimeObject(iterator)
        runtimeRegisterObjectType(rawValue: iteratorRaw, classID: typeID)

        let value = runtimeSourceIteratorValue(kk_box_char(0x0061), iteratorRaw: iteratorRaw)

        #expect(runtimeObjectTypeID(rawValue: iteratorRaw) == typeID)
        #expect(value.tag == RuntimeValue.charTag)
        #expect(value.payload0 == 0x0061)
    }

    @Test
    func testCharIteratorSubtypeNominalTypePreservesCharValues() {
        let charIteratorTypeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.CharIterator")
        let iteratorTypeID = runtimeStableNominalTypeID(fqName: "test.CharIteratorSubclass")
        runtimeRegisterTypeEdge(childTypeID: iteratorTypeID, parentTypeID: charIteratorTypeID)

        let iterator = RuntimeObjectBox(length: 0, classID: iteratorTypeID)
        let iteratorRaw = registerRuntimeObject(iterator)
        runtimeRegisterObjectType(rawValue: iteratorRaw, classID: iteratorTypeID)

        let value = runtimeSourceIteratorValue(kk_box_char(0x0062), iteratorRaw: iteratorRaw)

        #expect(value.tag == RuntimeValue.charTag)
        #expect(value.payload0 == 0x0062)
    }

    @Test
    func testStringBackedNonCharIteratorDoesNotInferCharElementType() {
        let sourceRaw = registerRuntimeObject(RuntimeStringBox("abc"))
        let iteratorTypeID = runtimeStableNominalTypeID(fqName: "test.StringBackedIntIterator")
        let iterator = RuntimeObjectBox(length: 4, classID: iteratorTypeID)
        iterator[2] = sourceRaw
        let iteratorRaw = registerRuntimeObject(iterator)
        runtimeRegisterObjectType(rawValue: iteratorRaw, classID: iteratorTypeID)

        let value = runtimeSourceIteratorValue(kk_box_int(42), iteratorRaw: iteratorRaw)

        #expect(value.tag == RuntimeValue.rawTag)
        #expect(kk_unbox_int(value.payload0) == 42)
    }

    @Test
    func testPrimitiveIteratorSubtypeNominalTypesBoxScalarValues() throws {
        func makeIteratorRaw(parentFQName: String, childFQName: String) -> Int {
            let parentTypeID = runtimeStableNominalTypeID(fqName: parentFQName)
            let childTypeID = runtimeStableNominalTypeID(fqName: childFQName)
            runtimeRegisterTypeEdge(childTypeID: childTypeID, parentTypeID: parentTypeID)
            let iterator = RuntimeObjectBox(length: 0, classID: childTypeID)
            let raw = registerRuntimeObject(iterator)
            runtimeRegisterObjectType(rawValue: raw, classID: childTypeID)
            return raw
        }

        let floatBits = Int(Float(1.5).bitPattern)
        let floatIterator = makeIteratorRaw(
            parentFQName: "kotlin.collections.FloatIterator",
            childFQName: "test.FloatIteratorSubclass"
        )
        let floatBox = try #require(runtimeBoxSourceIteratorPrimitiveValue(floatBits, iteratorRaw: floatIterator))
        #expect(kk_unbox_float(floatBox) == floatBits)

        let doubleBits = Int(Double(2.5).bitPattern)
        let doubleIterator = makeIteratorRaw(
            parentFQName: "kotlin.collections.DoubleIterator",
            childFQName: "test.DoubleIteratorSubclass"
        )
        let doubleBox = try #require(runtimeBoxSourceIteratorPrimitiveValue(doubleBits, iteratorRaw: doubleIterator))
        #expect(kk_unbox_double_nonnull(doubleBox) == doubleBits)

        let booleanIterator = makeIteratorRaw(
            parentFQName: "kotlin.collections.BooleanIterator",
            childFQName: "test.BooleanIteratorSubclass"
        )
        let trueBox = try #require(runtimeBoxSourceIteratorPrimitiveValue(1, iteratorRaw: booleanIterator))
        #expect(kk_unbox_bool(trueBox) == 1)
        let falseBox = try #require(runtimeBoxSourceIteratorPrimitiveValue(0, iteratorRaw: booleanIterator))
        #expect(kk_unbox_bool(falseBox) == 0)
    }
}

private let ifBlankWhitespaceFallback: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, thrown in
    thrown?.pointee = 0
    return raw
}

private let flatDefaultValueThrowing: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, thrown in
    thrown?.pointee = raw
    return 0
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeIfBlankWhitespaceTests {
    @Test
    func flatStringAndCharSequenceUseKotlinWhitespace() {
        let fallback = runtimeMakeStringRaw("fallback")
        let callback = unsafeBitCast(ifBlankWhitespaceFallback, to: Int.self)
        let cases: [([UInt16], Bool)] = [
            ([], true), ([0x09, 0x20, 0xA0, 0x2029], true),
            ([0x1C], true), ([0x1D], true), ([0x1E], true), ([0x1F], true),
            ([0x85], false), ([0x200B], false), ([0x20, 0x85], false),
            ([0x20, 0x61], false), ([0xD800], false), ([0xDC00], false),
        ]
        for (units, blank) in cases {
            let source = runtimeKotlinStringFromUTF16CodeUnits(units)
            let expected = blank ? Array("fallback".utf16) : units
            let raw = runtimeMakeStringRaw(source)
            var thrown = -1
            let sequenceResult = kk_charsequence_ifBlank(raw, callback, fallback, &thrown)
            #expect(thrown == 0)
            #expect(sequenceResult == (blank ? fallback : raw))

            var length = 0, byteCount = 0, hash = 0
            let data = runtimeRegisterFlatString(source, outLength: &length, outByteCount: &byteCount, outHash: &hash)
            var outLength = 0, outByteCount = 0, outHash = 0
            let flatResult = kk_string_ifBlank_flat(
                data.map { UnsafePointer($0) }, length, byteCount, hash, callback, fallback,
                &outLength, &outByteCount, &outHash, &thrown
            )
            #expect(thrown == 0)
            let text = runtimeStringFromFlatFields(
                data: flatResult.map { UnsafePointer($0) }, length: outLength, byteCount: outByteCount, hash: outHash
            )
            #expect(runtimeKotlinStringUTF16CodeUnits(text) == expected)
        }
    }

    @Test
    func flatDefaultValuePreservesCallbackAndOutputSlots() {
        typealias Entry = (
            UnsafePointer<UInt8>?, Int, Int, Int, Int, Int,
            UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int>?,
            UnsafeMutablePointer<Int>?
        ) -> UnsafeMutablePointer<UInt8>?
        let fallback = runtimeMakeStringRaw("fallback")
        let exception = runtimeAllocateThrowable(message: "defaultValue failed")
        let callback = unsafeBitCast(ifBlankWhitespaceFallback, to: Int.self)
        let throwing = unsafeBitCast(flatDefaultValueThrowing, to: Int.self)
        let cases: [(Entry, String, Bool)] = [
            (kk_string_ifBlank_flat, "", true),
            (kk_string_ifBlank_flat, " \u{00A0}", true),
            (kk_string_ifBlank_flat, "text", false),
            (kk_string_ifEmpty_flat, "", true),
            (kk_string_ifEmpty_flat, " \u{00A0}", false),
            (kk_string_ifEmpty_flat, "text", false),
        ]
        for (entry, source, usesDefault) in cases {
            var length = 0, byteCount = 0, hash = 0
            let data = runtimeRegisterFlatString(source, outLength: &length, outByteCount: &byteCount, outHash: &hash)
            let input = data.map { UnsafePointer($0) }
            let invocations: [(Int, Int, String?, Int)] = [
                (0, 0, usesDefault ? "" : source, 0),
                (callback, fallback, usesDefault ? "fallback" : source, 0),
                (callback, runtimeNullSentinelInt, usesDefault ? nil : source, 0),
                (throwing, exception, usesDefault ? "" : source, usesDefault ? exception : 0),
            ]
            for (fn, capture, expected, expectedThrown) in invocations {
                var outLength = -1, outByteCount = -2, outHash = -3
                var thrown = -4
                let result = entry(
                    input, length, byteCount, hash, fn, capture,
                    &outLength, &outByteCount, &outHash, &thrown
                )
                #expect(thrown == expectedThrown)
                if let expected {
                    let text = runtimeStringFromFlatFields(
                        data: result.map { UnsafePointer($0) }, length: outLength, byteCount: outByteCount, hash: outHash
                    )
                    #expect(text == expected)
                    #expect(outLength == expected.utf16.count)
                    #expect(outByteCount == expected.utf8.count)
                } else {
                    #expect(result == nil)
                    #expect(outLength == -1)
                    #expect(outByteCount == -2)
                    #expect(outHash == -3)
                }
            }
        }
    }
}
#endif
