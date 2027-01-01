@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeIndexedValuePayloadTests {
    private func registerIndexedValue() {
        _ = kk_runtime_register_data_class(Int(indexedValueRuntimeTypeID))
        _ = kk_runtime_register_data_class_fields(Int(indexedValueRuntimeTypeID), 0b1100)
    }

    private func next(_ value: RuntimeValue) -> Int {
        let cursor = registerRuntimeObject(RuntimeIndexingIteratorBox(values: [value]))
        var thrown = 0
        let entry = kk_indexing_iterable_next(cursor, &thrown)
        #expect(thrown == 0)
        return entry
    }

    @Test
    func flatTextAllocatesOnlyTheIndexedObjectsUntilReadThroughTheRawABI() throws {
        _ = kk_runtime_register_data_class(Int(indexedValueRuntimeTypeID))
        let units: [UInt16] = [0xD800, 65, 0xDC00, 0]
        let text = runtimeKotlinStringFromUTF16CodeUnits(units)
        var length = 0, bytes = 0, hash = 0
        let data = runtimeRegisterFlatString(text, outLength: &length, outByteCount: &bytes, outHash: &hash)
        let input = RuntimeValue(stringData: Int(bitPattern: data), length: length, byteCount: bytes, hash: hash)
        let before = runtimeStorage.withGCLock { $0.objectPointers.count }
        let entries = (0 ..< 32).map { runtimeIndexedValueNew(index: $0, value: input) }
        #expect(kk_any_hashCode(entries[0], 0) == 1_649_131_521)
        let after = runtimeStorage.withGCLock { $0.objectPointers.count }
        #expect(after - before == entries.count)
        let entry = next(input)
        let field = try #require(runtimeArrayBox(from: entry)?.values[3])
        #expect(field.tag == RuntimeValue.stringTag)
        #expect(field.payload0 == input.payload0)
        #expect(kk_structural_eq(entry, entries[0]) == 1)
        #expect(kk_structural_eq(entry, entries[1]) == 0)
        kk_gc_shadow_push()
        defer { kk_gc_shadow_pop(0, 0) }
        kk_gc_shadow_set(0, entry)
        kk_gc_collect()
        let raw = kk_array_get_inbounds(entry, 3)
        #expect(runtimeKotlinStringUTF16CodeUnits(runtimeRenderAnyForPrint(raw)) == units)
    }

    @Test
    func erasedFieldDistinguishesCharacterFromIntegerWithTheSameBits() {
        registerIndexedValue()
        let letter = next(RuntimeValue(charScalar: 65))
        let number = next(RuntimeValue(raw: 65, anyFallbackTag: 14))
        let char = kk_array_get_inbounds(letter, 3)
        let int = kk_array_get(number, 3, nil)
        #expect(kk_op_is(char, Int(RuntimeTypeTokenEncoding.charBase)) == 1)
        #expect(kk_op_is(char, Int(RuntimeTypeTokenEncoding.intBase)) == 0)
        #expect(kk_op_is(int, Int(RuntimeTypeTokenEncoding.intBase)) == 1)
        #expect(kk_op_is(int, Int(RuntimeTypeTokenEncoding.charBase)) == 0)
        #expect(kk_unbox_char(char) == 65)
        #expect(kk_unbox_int(int) == 65)
        #expect(runtimeRenderAnyForPrint(letter) == "IndexedValue(index=0, value=A)")
        #expect(runtimeRenderAnyForPrint(number) == "IndexedValue(index=0, value=65)")
        #expect(kk_structural_eq(letter, number) == 0)
        #expect(kk_structural_eq(letter, next(RuntimeValue(raw: kk_box_char(65)))) == 1)
        #expect(kk_structural_eq(number, next(RuntimeValue(raw: 65, anyFallbackTag: 1))) == 1)
        #expect(kk_any_hashCode(letter, 0) == 65)
        #expect(kk_any_hashCode(number, 0) == 65)
    }

    @Test
    func boxedSentinelBitsAndNullStayDistinctAfterCollection() throws {
        registerIndexedValue()
        let negative = kk_box_double_nonnull(Int.min)
        let minimum = kk_box_long_nonnull(Int.min)
        let signed = next(RuntimeValue(raw: negative, anyFallbackTag: 6))
        let long = next(RuntimeValue(raw: minimum, anyFallbackTag: 8))
        let absent = next(RuntimeValue(raw: runtimeNullSentinelInt, anyFallbackTag: 8))
        kk_gc_shadow_push()
        defer { kk_gc_shadow_pop(0, 0) }
        for (slot, raw) in [signed, long, absent].enumerated() {
            kk_gc_shadow_set(slot, raw)
        }
        kk_gc_collect()
        #expect(kk_array_get_inbounds(signed, 3) == negative)
        #expect(kk_array_get_inbounds(long, 3) == minimum)
        #expect(kk_array_get_inbounds(absent, 3) == runtimeNullSentinelInt)
        #expect(runtimeRenderAnyForPrint(signed) == "IndexedValue(index=0, value=-0.0)")
        #expect(runtimeRenderAnyForPrint(long) == "IndexedValue(index=0, value=-9223372036854775808)")
        #expect(runtimeRenderAnyForPrint(absent) == "IndexedValue(index=0, value=null)")
        #expect(kk_any_hashCode(signed, 0) == Int(Int32.min))
        #expect(kk_any_hashCode(long, 0) == Int(Int32.min))
        #expect(kk_any_hashCode(absent, 0) == 0)
        #expect(kk_structural_eq(signed, long) == 0)
        #expect(kk_structural_eq(absent, long) == 0)
        let field = try #require(runtimeArrayBox(from: long)?.values[3])
        #expect(field.anyFallbackTag == 8)
    }

    @Test
    func eachPrimitiveFallbackUsesItsOwnErasedBox() throws {
        let kinds: [(Int32, Int64)] = [
            (1, RuntimeTypeTokenEncoding.intBase), (2, RuntimeTypeTokenEncoding.booleanBase),
            (4, RuntimeTypeTokenEncoding.charBase), (5, RuntimeTypeTokenEncoding.floatBase),
            (6, RuntimeTypeTokenEncoding.doubleBase), (7, RuntimeTypeTokenEncoding.ulongBase),
            (8, RuntimeTypeTokenEncoding.longBase), (9, RuntimeTypeTokenEncoding.uintBase),
            (10, RuntimeTypeTokenEncoding.ubyteBase), (11, RuntimeTypeTokenEncoding.ushortBase),
            (12, RuntimeTypeTokenEncoding.byteBase), (13, RuntimeTypeTokenEncoding.shortBase),
            (14, RuntimeTypeTokenEncoding.intBase),
        ]
        for (tag, type) in kinds {
            let entry = next(RuntimeValue(raw: 1, anyFallbackTag: tag))
            let field = try #require(runtimeArrayBox(from: entry)?.values[3])
            #expect(field.anyFallbackTag == tag)
            #expect(kk_op_is(field.payload0, Int(type)) == 1)
            #expect(kk_op_is(field.payload0, Int(RuntimeTypeTokenEncoding.charBase)) == (tag == 4 ? 1 : 0))
        }
    }

    @Test
    func fallbackMetadataAndLegacyHandlesKeepTheirMeaning() throws {
        let boolean = next(RuntimeValue(raw: 1, anyFallbackTag: 2))
        let field = try #require(runtimeArrayBox(from: boolean)?.values[3])
        #expect(field.anyFallbackTag == 2)
        #expect(runtimeRenderAnyForPrint(boolean) == "IndexedValue(index=0, value=true)")
        let object = runtimeMakeStringRaw("kept")
        #expect(kk_array_get_inbounds(next(RuntimeValue(raw: object, anyFallbackTag: 1)), 3) == object)
        #expect(kk_array_get_inbounds(runtimeIndexedValueNew(index: 3, value: 65), 3) == 65)
        let missing = RuntimeValue(stringData: 0, length: 0, byteCount: 0, hash: 0)
        #expect(kk_array_get_inbounds(next(missing), 3) == 0)
    }
}
