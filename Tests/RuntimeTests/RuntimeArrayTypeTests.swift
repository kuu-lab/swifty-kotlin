@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeArrayTypeTests {
    @Test
    func taggedArrayMatchesItsNominalTypeAndSurvivesCopy() throws {
        let array = kk_array_new(2)
        let intArrayTypeID = runtimeStableNominalTypeID(fqName: "kotlin.IntArray")
        _ = kk_array_tag_type(array, Int(intArrayTypeID))

        #expect(kk_op_is(array, nominalTypeToken(for: "kotlin.IntArray")) == 1)
        #expect(kk_op_is(array, nominalTypeToken(for: "kotlin.LongArray")) == 0)

        let copy = __kk_array_copyOf(array)
        #expect(kk_op_is(copy, nominalTypeToken(for: "kotlin.IntArray")) == 1)
    }

    @Test
    func primitiveArrayTypeLookupUsesDeclarationPriorityRegardlessOfTagInsertionOrder() {
        let ordered: [(String, RuntimePrimitiveArrayElementKind)] = [
            ("BooleanArray", .boolean), ("ByteArray", .byte), ("CharArray", .char),
            ("DoubleArray", .double), ("FloatArray", .float), ("IntArray", .int),
            ("LongArray", .long), ("ShortArray", .short), ("UByteArray", .uByte),
            ("UShortArray", .uShort), ("UIntArray", .uInt), ("ULongArray", .uLong),
        ]
        func tag(_ raw: Int, _ name: String) {
            _ = kk_array_tag_type(raw, Int(runtimeStableNominalTypeID(fqName: "kotlin.\(name)")))
        }
        func expectIdentity(_ raw: Int, _ name: String, _ kind: RuntimePrimitiveArrayElementKind?) {
            let fqName = "kotlin.\(name)"
            let token = runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: fqName))
            let identity = runtimeArrayKClassIdentity(rawValue: raw)
            #expect(runtimePrimitiveArrayElementKind(rawValue: raw) == kind)
            #expect(identity?.typeToken == token)
            if let identity {
                #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: identity.nameHint)) == fqName)
            }
            #expect(runtimeArrayKClassQualifiedName(typeToken: token) == fqName)
        }
        let untagged = kk_array_new(0)
        #expect(runtimePrimitiveArrayElementKind(rawValue: untagged) == nil)
        #expect(runtimeArrayKClassIdentity(rawValue: untagged) == nil)
        tag(untagged, "UnrecognizedArrayTypeFixture")
        #expect(runtimePrimitiveArrayElementKind(rawValue: untagged) == nil)
        #expect(runtimeArrayKClassIdentity(rawValue: untagged) == nil)
        tag(untagged, "Array")
        expectIdentity(untagged, "Array", nil)

        // Cover all ordered primitive pairs, including duplicate registration.
        for first in ordered.indices {
            for second in ordered.indices {
                let raw = kk_array_new(0)
                tag(raw, "Array")
                tag(raw, "UnrecognizedArrayTypeFixture")
                tag(raw, ordered[first].0)
                tag(raw, ordered[second].0)
                let winner = ordered[min(first, second)]
                expectIdentity(raw, winner.0, winner.1)
            }
        }
        let all = kk_array_new(0)
        for row in ordered.reversed() {
            tag(all, row.0)
        }
        expectIdentity(all, ordered[0].0, ordered[0].1)
    }

    // KUU-4436: floating-point arrays inherit Any.toString() on the JVM, so
    // they spell the same `[D@hash`/`[F@hash` identity as every other array.
    // KUU-4001: identity toString spells the JVM array descriptor
    // (`[I`, `[Ljava.lang.Object;`), not `kotlin.*Array`.
    @Test(arguments: [
        ("Array", "[Ljava.lang.Object;"),
        ("BooleanArray", "[Z"),
        ("ByteArray", "[B"),
        ("CharArray", "[C"),
        ("DoubleArray", "[D"),
        ("FloatArray", "[F"),
        ("IntArray", "[I"),
        ("LongArray", "[J"),
        ("ShortArray", "[S"),
    ])
    func arrayRenderingUsesStableIdentity(typeName: String, jvmDescriptor: String) {
        let array = kk_array_new(1)
        let fqName = "kotlin.\(typeName)"
        _ = kk_array_tag_type(array, Int(runtimeStableNominalTypeID(fqName: fqName)))
        let hash = String(UInt32(truncatingIfNeeded: kk_any_hashCode(array, 0)), radix: 16)
        let expected = "\(jvmDescriptor)@\(hash)"

        #expect(runtimeElementToString(array) == expected)
        #expect(runtimeRenderAnyForPrint(array) == expected)
        #expect(extractString(from: kk_any_to_string(array, 0)) == expected)

        var thrown = 0
        _ = kk_array_set(array, 0, 42, &thrown)
        #expect(thrown == 0)
        #expect(runtimeElementToString(array) == expected)
        #expect(runtimeElementToString(__kk_array_copyOf(array)) != expected)
    }

    /// Unsigned arrays are value classes over their signed storage: their
    /// toString renders `U*Array(storage=[...])` contents, never identity.
    @Test(arguments: ["UByteArray", "UShortArray", "UIntArray", "ULongArray"])
    func unsignedArrayRenderingShowsStorage(typeName: String) {
        let array = kk_array_new(1)
        _ = kk_array_tag_type(array, Int(runtimeStableNominalTypeID(fqName: "kotlin.\(typeName)")))
        #expect(runtimeElementToString(array) == "\(typeName)(storage=[0])")
        #expect(runtimeRenderAnyForPrint(array) == "\(typeName)(storage=[0])")
        #expect(extractString(from: kk_any_to_string(array, 0)) == "\(typeName)(storage=[0])")

        var thrown = 0
        _ = kk_array_set(array, 0, 42, &thrown)
        #expect(thrown == 0)
        #expect(runtimeElementToString(array) == "\(typeName)(storage=[42])")
        // The copy renders equal contents, so its spelling matches here;
        // identity would differ, contents do not.
        #expect(runtimeElementToString(__kk_array_copyOf(array)) == "\(typeName)(storage=[42])")
    }

    /// KUU-4001: component-tagged `Array<E>` renders the element's JVM
    /// descriptor — `[Ljava.lang.Integer;`, `[[I`, `[[Ljava.lang.String;`.
    @Test
    func componentTaggedArrayRendersJvmElementDescriptor() {
        func nominal(_ name: String) -> Int {
            Int(RuntimeTypeTokenEncoding.nominalBase | (runtimeStableNominalTypeID(fqName: name) << RuntimeTypeTokenEncoding.payloadShift))
        }
        func taggedArray(component: Int) -> Int {
            let array = kk_array_new(1)
            _ = kk_array_tag_type(array, Int(truncatingIfNeeded: runtimeStableNominalTypeID(fqName: "kotlin.Array")))
            _ = __kk_array_tag_component(array, component)
            return array
        }

        let intComponent = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.intBase), 0)
        #expect(runtimeElementToString(taggedArray(component: intComponent))
            .hasPrefix("[Ljava.lang.Integer;@"))

        let stringComponent = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.stringBase), 0)
        #expect(runtimeElementToString(taggedArray(component: stringComponent))
            .hasPrefix("[Ljava.lang.String;@"))

        // Compiled programs carry KClass metadata for builtin array classes;
        // the descriptor's qualified-name lookup resolves through it.
        let intArrayName = runtimeMakeStringRaw("kotlin.IntArray")
        _ = __kk_kclass_register_metadata(
            nominal("kotlin.IntArray"), intArrayName, intArrayName, 0, 0, -1, -1, -1
        )
        let intArrayComponent = __kk_array_component_type(nominal("kotlin.IntArray"), 0)
        #expect(runtimeElementToString(taggedArray(component: intArrayComponent))
            .hasPrefix("[[I@"))

        let stringArrayComponent = __kk_array_component_type(nominal("kotlin.Array"), stringComponent)
        #expect(runtimeElementToString(taggedArray(component: stringArrayComponent))
            .hasPrefix("[[Ljava.lang.String;@"))

        let anyComponent = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.anyBase), 0)
        #expect(runtimeElementToString(taggedArray(component: anyComponent))
            .hasPrefix("[Ljava.lang.Object;@"))
    }

    @Test
    func nestedAndCyclicArraysRenderContentsOnlyForDeepConversion() {
        let inner = kk_array_new(2)
        var thrown = 0
        _ = kk_array_set(inner, 0, 1, &thrown)
        _ = kk_array_set(inner, 1, 2, &thrown)
        let outer = kk_array_new(1)
        _ = kk_array_set(outer, 0, inner, &thrown)
        #expect(thrown == 0)

        let innerIdentity = runtimeElementToString(inner)
        let list = kk_list_of(outer, 1)
        #expect(runtimeElementToString(list) == "[\(innerIdentity)]")
        #expect(runtimeRenderAnyForPrint(list) == "[\(innerIdentity)]")
        #expect(extractString(from: __kk_array_contentDeepToString(outer)) == "[[1, 2]]")

        _ = kk_array_set(outer, 0, outer, &thrown)
        #expect(thrown == 0)
        #expect(runtimeElementToString(outer).hasPrefix("kotlin.Array@"))
        #expect(runtimeRenderAnyForPrint(outer) == runtimeElementToString(outer))
        #expect(extractString(from: __kk_array_contentDeepToString(outer)) == "[[...]]")
    }

    private func taggedArray(_ fqName: String, elements: [Int]) -> Int {
        let array = kk_array_new(elements.count)
        _ = kk_array_tag_type(array, Int(runtimeStableNominalTypeID(fqName: fqName)))
        var thrown = 0
        for (index, element) in elements.enumerated() {
            _ = kk_array_set(array, index, element, &thrown)
        }
        return array
    }

    private func outerArray(of raw: Int) -> Int {
        let outer = kk_array_new(1)
        var thrown = 0
        _ = kk_array_set(outer, 0, raw, &thrown)
        return outer
    }

    @Test
    func deepOperationsReadPrimitiveArrayElementsByValue() {
        let doubles = taggedArray("kotlin.DoubleArray", elements: [
            kk_double_to_bits(1.0), kk_double_to_bits(-0.0),
        ])
        let booleans = taggedArray("kotlin.BooleanArray", elements: [1, 0])
        let chars = taggedArray("kotlin.CharArray", elements: [97, 122])
        let ulongs = taggedArray("kotlin.ULongArray", elements: [-1])
        let outer = kk_array_new(4)
        var thrown = 0
        _ = kk_array_set(outer, 0, doubles, &thrown)
        _ = kk_array_set(outer, 1, booleans, &thrown)
        _ = kk_array_set(outer, 2, chars, &thrown)
        _ = kk_array_set(outer, 3, ulongs, &thrown)
        #expect(thrown == 0)

        #expect(extractString(from: __kk_array_contentDeepToString(outer))
            == "[[1.0, -0.0], [true, false], [a, z], [18446744073709551615]]")
    }

    @Test
    func deepHashCodeUsesPrimitiveElementSemantics() {
        // Arrays.hashCode(double[]) folds the element's full bit pattern
        // (Double.hashCode), and canonicalizes every NaN payload.
        let one = outerArray(of: taggedArray("kotlin.DoubleArray", elements: [kk_double_to_bits(1.0)]))
        let negativeZero = outerArray(of: taggedArray("kotlin.DoubleArray", elements: [kk_double_to_bits(-0.0)]))
        let payloadNaN = outerArray(of: taggedArray(
            "kotlin.DoubleArray",
            elements: [kk_double_to_bits(Double(bitPattern: 0x7FF4_0000_0000_0001))]
        ))
        #expect(__kk_array_contentDeepHashCode(one) == 1_072_693_310)
        #expect(__kk_array_contentDeepHashCode(negativeZero) == -2_147_483_586)
        #expect(__kk_array_contentDeepHashCode(payloadNaN) == 2_146_959_422)

        let boolTrue = outerArray(of: taggedArray("kotlin.BooleanArray", elements: [1]))
        let boolFalse = outerArray(of: taggedArray("kotlin.BooleanArray", elements: [0]))
        #expect(__kk_array_contentDeepHashCode(boolTrue) == 1_293)
        #expect(__kk_array_contentDeepHashCode(boolFalse) == 1_299)

        let longMin = outerArray(of: taggedArray("kotlin.LongArray", elements: [Int.min]))
        #expect(__kk_array_contentDeepHashCode(longMin) == -2_147_483_586)

        // Unsigned arrays hash their signed storage value.
        let ubyte = outerArray(of: taggedArray("kotlin.UByteArray", elements: [200]))
        #expect(__kk_array_contentDeepHashCode(ubyte) == 6)
    }

    @Test
    func deepEqualsRequiresSamePrimitiveArrayKind() {
        let oneDouble = taggedArray("kotlin.DoubleArray", elements: [kk_double_to_bits(1.0)])
        let sameBitsLong = taggedArray("kotlin.LongArray", elements: [kk_double_to_bits(1.0)])
        let oneDoubleCopy = taggedArray("kotlin.DoubleArray", elements: [kk_double_to_bits(1.0)])
        let payloadNaN = taggedArray(
            "kotlin.DoubleArray",
            elements: [kk_double_to_bits(Double(bitPattern: 0x7FF4_0000_0000_0001))]
        )
        let canonicalNaN = taggedArray("kotlin.DoubleArray", elements: [kk_double_to_bits(.nan)])
        let negativeZero = taggedArray("kotlin.DoubleArray", elements: [kk_double_to_bits(-0.0)])
        let positiveZero = taggedArray("kotlin.DoubleArray", elements: [kk_double_to_bits(0.0)])
        let oneGeneric = outerArray(of: oneDouble)
        let sameBitsLongOuter = outerArray(of: sameBitsLong)

        #expect(kk_unbox_bool(__kk_array_contentDeepEquals(oneGeneric, outerArray(of: oneDoubleCopy))) == 1)
        // Same element bit pattern, different array kind: not deep-equal.
        #expect(kk_unbox_bool(__kk_array_contentDeepEquals(oneGeneric, sameBitsLongOuter)) == 0)
        // NaN payloads canonicalize: payload NaN == canonical NaN.
        #expect(kk_unbox_bool(__kk_array_contentDeepEquals(
            outerArray(of: payloadNaN), outerArray(of: canonicalNaN)
        )) == 1)
        // -0.0 != 0.0 (Double.equals semantics).
        #expect(kk_unbox_bool(__kk_array_contentDeepEquals(
            outerArray(of: negativeZero), outerArray(of: positiveZero)
        )) == 0)
        // A primitive array never deep-equals a generic Array<Double>,
        // even when the boxed element is the same value.
        var thrown = 0
        let genericInner = kk_array_new(1)
        _ = kk_array_set(genericInner, 0, kk_box_double(kk_double_to_bits(1.0)), &thrown)
        #expect(thrown == 0)
        #expect(kk_unbox_bool(__kk_array_contentDeepEquals(
            oneGeneric, outerArray(of: genericInner)
        )) == 0)
    }
    @Test(arguments: ["Byte", "Short", "Int", "Long"])
    func signedAndUnsignedViewsKeepTheirKindsAndShareStorage(width: String) throws {
        let toUnsigned: (Int) -> Int
        let toSigned: (Int) -> Int
        let unsignedMax: String
        switch width {
        case "Byte":
            toUnsigned = kk_byteArray_asUByteArray
            toSigned = kk_uByteArray_asByteArray
            unsignedMax = "255"
        case "Short":
            toUnsigned = kk_shortArray_asUShortArray
            toSigned = kk_uShortArray_asShortArray
            unsignedMax = "65535"
        case "Int":
            toUnsigned = kk_intArray_asUIntArray
            toSigned = kk_uIntArray_asIntArray
            unsignedMax = "4294967295"
        default:
            toUnsigned = kk_longArray_asULongArray
            toSigned = kk_uLongArray_asLongArray
            unsignedMax = "18446744073709551615"
        }
        let unsignedWord = width == "Long" ? -1 : Int(unsignedMax)!
        // Exercise both signed and zero-extended unsigned storage encodings.
        let signedName = "kotlin.\(width)Array"
        let unsignedName = "kotlin.U\(width)Array"
        let scenarios = [
            (
                startAsUnsigned: false,
                originalKindName: signedName,
                copyKindName: unsignedName,
                originalElements: [-1, 1]
            ),
            (
                startAsUnsigned: true,
                originalKindName: unsignedName,
                copyKindName: signedName,
                originalElements: [unsignedWord, 1]
            ),
        ]
        for scenario in scenarios {
            let original = taggedArray(scenario.originalKindName, elements: scenario.originalElements)
            let (signed, unsigned, view): (Int, Int, Int)
            if scenario.startAsUnsigned {
                view = toSigned(original)
                signed = view
                unsigned = original
            } else {
                view = toUnsigned(original)
                signed = original
                unsigned = view
            }
            #expect(view != original)
            #expect(toSigned(unsigned) == signed)
            #expect(toUnsigned(signed) == unsigned)
            #expect(kk_op_is(signed, nominalTypeToken(for: signedName)) == 1)
            #expect(kk_op_is(signed, nominalTypeToken(for: unsignedName)) == 0)
            #expect(kk_op_is(unsigned, nominalTypeToken(for: unsignedName)) == 1)
            #expect(kk_op_is(unsigned, nominalTypeToken(for: signedName)) == 0)

            let signedOuter = outerArray(of: signed)
            let unsignedOuter = outerArray(of: unsigned)
            #expect(extractString(from: __kk_array_contentDeepToString(signedOuter)) == "[[-1, 1]]")
            #expect(extractString(from: __kk_array_contentDeepToString(unsignedOuter))
                == "[[\(unsignedMax), 1]]")
            #expect(kk_unbox_bool(__kk_array_contentDeepEquals(signedOuter, unsignedOuter)) == 0)
            let equalUnsigned = outerArray(of: taggedArray(unsignedName, elements: [unsignedWord, 1]))
            let equalSigned = outerArray(of: taggedArray(signedName, elements: [-1, 1]))
            #expect(kk_unbox_bool(__kk_array_contentDeepEquals(signedOuter, equalSigned)) == 1)
            #expect(kk_unbox_bool(__kk_array_contentDeepEquals(unsignedOuter, equalUnsigned)) == 1)
            #expect(__kk_array_contentDeepHashCode(unsignedOuter) == __kk_array_contentDeepHashCode(equalUnsigned))
            #expect(__kk_array_contentDeepHashCode(signedOuter) == __kk_array_contentDeepHashCode(unsignedOuter))

            let copy = __kk_array_copyOf(view)
            #expect(kk_op_is(copy, nominalTypeToken(for: scenario.copyKindName)) == 1)
            let signedBox = try #require(runtimeArrayBox(from: signed))
            let unsignedBox = try #require(runtimeArrayBox(from: unsigned))
            signedBox[0] = 42
            #expect(unsignedBox[0] == 42)
            unsignedBox.setValue(RuntimeValue(raw: 7), at: 1)
            #expect(signedBox[1] == 7)
            unsignedBox.elements = [8, 9]
            #expect(signedBox.elements == [8, 9])
            signedBox.values = [RuntimeValue(raw: 10), RuntimeValue(raw: 11)]
            #expect(unsignedBox.elements == [10, 11])
            #expect(runtimeArrayBox(from: copy)?.elements == scenario.originalElements)
        }
    }

}

import RuntimeABI

@Suite
struct RuntimeArrayComponentABITests {
    @Test
    func privateComponentBridgesKeepPointerSizedABIAndTypedKParameterArity() throws {
        let expected: [(String, Int)] = [("__kk_array_component_type", 2), ("__kk_array_tag_component", 2),
            ("__kk_array_new_same_component", 2), ("__kk_kparameter_set_array_component", 2)]
        let functions = RuntimeABISpec.arrayFunctions + RuntimeABISpec.kParameterFunctions
        for (name, arity) in expected {
            let spec = try #require(functions.first { $0.name == name })
            #expect(spec.parameters.count == arity)
            #expect(spec.parameters.allSatisfy { $0.type == .intptr })
            #expect(spec.returnType == .intptr && !spec.isThrowing)
        }
        let parameter = try #require(functions.first { $0.name == "__kk_kparameter_create_typed" })
        #expect(parameter.parameters.count == 7, "existing public parameter registration ABI stays intact")
    }
}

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
