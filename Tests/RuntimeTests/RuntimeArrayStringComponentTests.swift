@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeArrayStringComponentTests {
    private func nominal(_ name: String, element: Int = 0) -> Int {
        let token = RuntimeTypeTokenEncoding.nominalBase
            | (runtimeStableNominalTypeID(fqName: name) << RuntimeTypeTokenEncoding.payloadShift)
        return __kk_array_component_type(Int(token), element)
    }

    private func flat(_ storage: RuntimeFlatStringStorage) -> RuntimeValue {
        RuntimeValue(stringData: Int(bitPattern: storage.data),
                     length: storage.length, byteCount: storage.byteCount, hash: storage.hash)
    }

    @Test
    func storedStringsFollowBoxedTypeChecksWithoutRegisteringAnyObjects() {
        let string = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.stringBase), 0)
        let any = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.anyBase), 0)
        let int = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.intBase), 0)
        let accepted = [string, any, nominal("kotlin.String"), nominal("kotlin.CharSequence"), nominal("kotlin.Comparable"),
                        nominal("java.io.Serializable")]
        let rejected = [int, nominal("kotlin.Number"), nominal("kotlin.Array", element: string),
                        nominal("kotlin.String", element: string), nominal("test.Unrelated"), 0]
        let control = RuntimeValue(raw: runtimeMakeStringRaw("boxed"))
        for target in accepted + rejected {
            #expect(runtimeArrayElementIsAssignable(control, sourceComponent: nil, to: target) == accepted.contains(target))
        }
        let samples = [
            RuntimeFlatStringStorage(""),
            RuntimeFlatStringStorage(runtimeKotlinStringFromUTF16CodeUnits([0, 0xD800, 65, 0xDC00])),
            RuntimeFlatStringStorage("x"),
        ]
        samples[2].data[0] = 0xFF
        withExtendedLifetime(samples) {
            let before = runtimeStorage.withGCLock { $0.objectPointers.count }
            for value in samples.map(flat) {
                for target in accepted + rejected {
                    #expect(runtimeArrayElementIsAssignable(value, sourceComponent: int, to: target) == accepted.contains(target))
                }
                #expect(!runtimeArrayElementIsAssignable(value, sourceComponent: string, to: nil))
            }
            let after = runtimeStorage.withGCLock { $0.objectPointers.count }
            #expect(after == before)
        }
    }

    @Test
    func stringNominalAncestrySurvivesMetadataReset() {
        let stringComponent = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.stringBase), 0)
        let serializableID = runtimeStableNominalTypeID(fqName: "java.io.Serializable")
        let charSequenceID = runtimeStableNominalTypeID(fqName: "kotlin.CharSequence")
        let comparableID = runtimeStableNominalTypeID(fqName: "kotlin.Comparable")
        let numberID = runtimeStableNominalTypeID(fqName: "kotlin.Number")
        let stringID = runtimeStableNominalTypeID(fqName: "kotlin.String")
        let customID = runtimeStableNominalTypeID(fqName: "test.CustomStringLikeSequence")
        let wrapperID = runtimeStableNominalTypeID(fqName: "test.WrappedSerializableString")
        let serializableToken = runtimeNominalTypeToken(serializableID)
        for _ in 0..<2 {
            kk_runtime_reset_metadata()
            // The reset owner must restore ancestry before any String-ID getter
            // or value/component check can lazily repair it.
            for id in [charSequenceID, comparableID, serializableID] {
                #expect(runtimeIsAssignable(sourceTypeID: stringID, targetTypeID: id))
            }
            // The array component query must not depend on a preceding boxed check.
            #expect(runtimeArrayComponentIsAssignable(stringComponent, to: nominal("java.io.Serializable")))
            for text in ["", "x\u{0000}y", "😀"] {
                let value = runtimeMakeStringRaw(text)
                for id in [stringID, charSequenceID, comparableID, serializableID] {
                    #expect(kk_op_is(value, runtimeNominalTypeToken(id)) == 1)
                }
                #expect(kk_op_is(value, runtimeNominalTypeToken(numberID)) == 0)
                var thrown = 0
                #expect(kk_op_cast(value, serializableToken, &thrown) == value)
                #expect(thrown == 0)
            }

            runtimeRegisterTypeEdge(childTypeID: customID, parentTypeID: charSequenceID)
            let custom = kk_object_new(0, Int(customID))
            #expect(kk_op_is(custom, runtimeNominalTypeToken(charSequenceID)) == 1)
            let original = runtimeMakeStringRaw("wrapped")
            let wrapper = kk_tag_value_class_box(original, Int(wrapperID))
            #expect(kk_op_is(wrapper, runtimeNominalTypeToken(wrapperID)) == 1)
            #expect(kk_op_is(original, serializableToken) == 1)
            for value in [custom, wrapper, runtimeNullSentinelInt] {
                #expect(kk_op_is(value, serializableToken) == 0)
            }
        }
    }

    @Test
    func missingBackingRawAndPrimitiveValuesStillUseSourceComponentProof() {
        let missing = RuntimeValue(stringData: 0, length: 0, byteCount: 0, hash: 0)
        let string = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.stringBase), 0)
        let int = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.intBase), 0)
        let char = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.charBase), 0)
        #expect(!runtimeArrayElementIsAssignable(missing, sourceComponent: nil, to: string))
        #expect(runtimeArrayElementIsAssignable(missing, sourceComponent: int, to: int))
        #expect(runtimeArrayElementIsAssignable(RuntimeValue(raw: runtimeNullSentinelInt), sourceComponent: nil, to: nil))
        #expect(!runtimeArrayElementIsAssignable(RuntimeValue(raw: 65), sourceComponent: int, to: char))
        #expect(!runtimeArrayElementIsAssignable(RuntimeValue(charScalar: 65), sourceComponent: char, to: int))
        #expect(runtimeArrayElementIsAssignable(RuntimeValue(charScalar: 65), sourceComponent: char, to: char))
        #expect(!runtimeArrayElementIsAssignable(RuntimeValue(raw: kk_box_int(65)), sourceComponent: string, to: string))
    }

    @Test
    func arraycopyKeepsTheFlatPrefixAndStopsAtTheFirstIncompatibleValue() throws {
        let storage = RuntimeFlatStringStorage(runtimeKotlinStringFromUTF16CodeUnits([0xD800, 0, 0xDC00]))
        defer { withExtendedLifetime(storage) {} }
        let source = kk_array_new(4)
        let target = kk_array_new(4)
        let strings = __kk_array_component_type(Int(RuntimeTypeTokenEncoding.stringBase), 0)
        _ = __kk_array_tag_component(source, __kk_array_component_type(Int(RuntimeTypeTokenEncoding.anyBase), 0))
        _ = __kk_array_tag_component(target, strings)
        let input = try #require(runtimeArrayBox(from: source))
        let output = try #require(runtimeArrayBox(from: target))
        input.values = [RuntimeValue(raw: runtimeNullSentinelInt), flat(storage), RuntimeValue(raw: kk_box_int(1)), flat(storage)]
        let marker = runtimeMakeStringRaw("old")
        output.values = Array(repeating: RuntimeValue(raw: marker), count: 4)
        var thrown = -1
        #expect(kk_system_arraycopy(source, 0, target, 0, 4, &thrown) == 0)
        let error = try #require(runtimeThrowableBox(from: thrown))
        #expect(error.exceptionFQName == "java.lang.ArrayStoreException")
        #expect(output.values[0].payload0 == runtimeNullSentinelInt)
        #expect(output.values[1].tag == RuntimeValue.stringTag)
        #expect(output.values[1].payload0 == Int(bitPattern: storage.data))
        #expect(output.values[2].payload0 == marker)
        #expect(output.values[3].payload0 == marker)
    }
}
