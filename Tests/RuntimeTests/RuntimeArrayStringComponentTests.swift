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
        let accepted = [string, any, nominal("kotlin.String"), nominal("kotlin.CharSequence"), nominal("kotlin.Comparable")]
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
