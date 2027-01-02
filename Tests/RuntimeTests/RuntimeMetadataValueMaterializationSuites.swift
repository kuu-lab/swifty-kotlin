@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.metadataOnly))
struct RuntimeEnumTests {
    @Test
    func enumNameReadsDeclaredNameFromTaggedBox() {
        let first = kk_enum_box_ordinal(0, runtimeMakeStringRaw("FIRST"), 91_201)
        let second = kk_enum_box_ordinal(1, runtimeMakeStringRaw("SECOND"), 91_201)
        let other = kk_enum_box_ordinal(1, runtimeMakeStringRaw("OTHER"), 91_202)
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: kk_enum_name(first))) == "FIRST")
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: kk_enum_name(second))) == "SECOND")
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: kk_enum_name(other))) == "OTHER")
        #expect(kk_unbox_int(first) == 0)
        #expect(kk_unbox_int(second) == 1)

        let clone = runtimeClonePrimitiveBox(second) as? RuntimeIntBox
        #expect(clone?.enumEntryName == "SECOND")
        #expect(clone?.renderedString == "SECOND")
        let values = kk_array_new(1)
        _ = kk_array_set(values, 0, second, nil)
        let token = (Int64(91_201) << RuntimeTypeTokenEncoding.payloadShift)
            | RuntimeTypeTokenEncoding.nominalBase
        _ = kk_enum_register_values(Int(token), values, 1)
        let restored = kk_array_get(kk_enum_values_for_token(Int(token)), 0, nil)
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: kk_enum_name(restored))) == "SECOND")
        #expect(extractString(from: kk_any_member_to_string(restored)) == "SECOND")
    }

    @Test
    func typedEnumEntriesAreSerializableThroughNominalIdentity() {
        let enumID = runtimeStableNominalTypeID(fqName: "test.SerializableEnum")
        let otherEnumID = runtimeStableNominalTypeID(fqName: "test.OtherSerializableEnum")
        let serializableID = runtimeStableNominalTypeID(fqName: "java.io.Serializable")
        let serializable = runtimeNominalTypeToken(serializableID)
        let enumToken = runtimeNominalTypeToken(enumID)
        let first = kk_enum_box_ordinal(0, runtimeMakeStringRaw("FIRST"), Int(enumID))
        let last = kk_enum_box_ordinal(1, runtimeMakeStringRaw("LAST"), Int(enumID))
        let other = kk_enum_box_ordinal(0, runtimeMakeStringRaw("OTHER"), Int(otherEnumID))

        let values = kk_array_new(2)
        _ = kk_array_set(values, 0, first, nil)
        _ = kk_array_set(values, 1, last, nil)
        _ = kk_enum_register_values(enumToken, values, 2)
        let entries = kk_enum_make_entries_list_cached(values, 2, Int(enumID))

        func checkSerializable(_ raw: Int, _ classID: Int64) {
            #expect(runtimeObjectTypeID(rawValue: raw) == classID)
            #expect(runtimeIsAssignable(sourceTypeID: classID, targetTypeID: serializableID))
            #expect(kk_op_is(raw, serializable) == 1)
            #expect(kk_op_safe_cast(raw, serializable) == raw)
            var thrown = 0
            #expect(kk_op_cast(raw, serializable, &thrown) == raw)
            #expect(thrown == 0)
            #expect(kk_op_is(raw, Int(RuntimeTypeTokenEncoding.intBase)) == 0)
        }

        for raw in [first, last, kk_array_get(kk_enum_values_for_token(enumToken), 0, nil), kk_list_get(entries, 1, nil)] {
            checkSerializable(raw, enumID)
        }
        checkSerializable(other, otherEnumID)
        #expect(kk_op_is(other, enumToken) == 0)
        #expect(kk_enum_box_ordinal(0, 0, Int(enumID)) == first)

        // Re-materializing both a direct cached entry and a registered values
        // entry restores the concrete enum edge without changing identity.
        kk_runtime_reset_metadata()
        let restored = kk_array_get(kk_enum_values_for_token(enumToken), 1, nil)
        #expect(restored == last)
        checkSerializable(restored, enumID)
        let reboxedOther = kk_enum_box_ordinal(0, 0, Int(otherEnumID))
        #expect(reboxedOther == other)
        checkSerializable(reboxedOther, otherEnumID)

        let customID = runtimeStableNominalTypeID(fqName: "test.NonSerializableEnumControl")
        let custom = kk_object_new(0, Int(customID))
        let wrapped = kk_value_class_box(restored, Int(runtimeStableNominalTypeID(fqName: "test.WrappedEnum")))
        let tagged = kk_tag_value_class_box(restored, Int(runtimeStableNominalTypeID(fqName: "test.TaggedEnum")))
        let untyped = kk_enum_box_ordinal(0, 0, 0)
        #expect(tagged != restored)
        checkSerializable(restored, enumID)
        for raw in [custom, wrapped, tagged, untyped, kk_box_uint(1)] {
            #expect(kk_op_is(raw, serializable) == 0)
            #expect(kk_op_safe_cast(raw, serializable) == runtimeNullSentinelInt)
            var thrown = 0
            _ = kk_op_cast(raw, serializable, &thrown)
            #expect(thrown != 0)
            #expect(kk_op_is(thrown, runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: "kotlin.ClassCastException"))) == 1)
        }
        let nullOnlyID = runtimeStableNominalTypeID(fqName: "test.NullOnlyEnum")
        #expect(kk_enum_box_ordinal(runtimeNullSentinelInt, 0, Int(nullOnlyID)) == runtimeNullSentinelInt)
        #expect(kk_op_is(runtimeNullSentinelInt, serializable) == 0)
        #expect(!runtimeIsAssignable(sourceTypeID: nullOnlyID, targetTypeID: serializableID))
        #expect(!runtimeIsAssignable(sourceTypeID: customID, targetTypeID: serializableID))
    }

    @Test
    func emptyEnumEntriesUseDistinctStableCacheKeys() {
        let firstEnumID = 91_001
        let secondEnumID = 91_002

        let firstEntries = kk_enum_make_entries_list_cached(kk_array_new(0), 0, firstEnumID)
        let firstEntriesAgain = kk_enum_make_entries_list_cached(kk_array_new(0), 0, firstEnumID)
        let secondEntries = kk_enum_make_entries_list_cached(kk_array_new(0), 0, secondEnumID)

        #expect(firstEntries == firstEntriesAgain)
        #expect(firstEntries != secondEntries)
    }

    @Test
    func enumBoxEqualityIncludesEnumClassIdentity() {
        let firstEnumEntry = kk_enum_box_ordinal(0, 0, 91_101)
        let sameEnumEntry = kk_enum_box_ordinal(0, 0, 91_101)
        let otherEnumEntry = kk_enum_box_ordinal(0, 0, 91_102)

        #expect(kk_unbox_bool(kk_any_member_equals(firstEnumEntry, sameEnumEntry)) == 1)
        #expect(kk_unbox_bool(kk_any_member_equals(firstEnumEntry, otherEnumEntry)) == 0)
        #expect(kk_unbox_bool(kk_any_member_equals(firstEnumEntry, kk_box_int(0))) == 0)
    }

    @Test
    func enumEntryHashCodeMatchesAcrossDirectAndBoxedRepresentations() {
        let enumClassID = 91_301
        let firstDirectHash = kk_enum_hash_code(0, enumClassID)
        let secondDirectHash = kk_enum_hash_code(1, enumClassID)
        let firstBox = kk_enum_box_ordinal(0, 0, enumClassID)
        let secondBox = kk_enum_box_ordinal(1, 0, enumClassID)

        #expect(firstDirectHash != 0)
        #expect(secondDirectHash != 1)
        #expect(kk_enum_hash_code(0, enumClassID) == firstDirectHash)
        #expect(kk_any_member_hashCode(firstBox) == firstDirectHash)
        #expect(kk_any_member_hashCode(secondBox) == secondDirectHash)
    }

    @Test
    func enumCompareToReturnsOrdinalDifferenceForRawAndBoxedValues() {
        let first = kk_enum_box_ordinal(0, runtimeMakeStringRaw("FIRST"), 91_401)
        let last = kk_enum_box_ordinal(2, runtimeMakeStringRaw("LAST"), 91_401)

        #expect(kk_enum_compareTo(0, 2) == -2)
        #expect(kk_enum_compareTo(2, 0) == 2)
        #expect(kk_enum_compareTo(1, 1) == 0)
        #expect(kk_enum_compareTo(first, last) == -2)
        #expect(kk_enum_compareTo(last, first) == 2)
    }
}

private func reflectedAnnotationFactory(_ thrown: UnsafeMutablePointer<Int>?) -> Int {
    thrown?.pointee = 0
    return kk_object_new(0, 73101)
}

private func throwingAnnotationFactory(_ thrown: UnsafeMutablePointer<Int>?) -> Int {
    thrown?.pointee = runtimeAllocateIllegalArgumentException(message: "annotation factory")
    return runtimeNullSentinelInt
}

@Suite(.runtimeIsolation(.metadataOnly))
struct RuntimeTypedAnnotationFactoryTests {
    private func klass(_ name: String) -> (Int, Int) {
        let token = Int(truncatingIfNeeded: (runtimeStableNominalTypeID(fqName: name) << 9) | 6)
        _ = __kk_kclass_register_metadata(token, runtimeMakeStringRaw(name), runtimeMakeStringRaw(name), 0, 0, 0, 0, 0)
        return (token, __kk_kclass_create(token, 0))
    }

    @Test func javaFieldLookupKeepsNearestSuperclassAndFreshWrappers() throws {
        func registerClass(_ name: String, supertypes: String = "", flags: Int = 0) -> (Int, Int) {
            let token = Int(truncatingIfNeeded: runtimeTypeToken(forQualifiedName: name))
            _ = __kk_kclass_register_metadata(token, runtimeMakeStringRaw(name), runtimeMakeStringRaw(name),
                                               runtimeMakeStringRaw(supertypes), flags, 0, 0, 0)
            return (token, runtimeJavaClassHandle(typeToken: token, nameHint: runtimeMakeStringRaw(name)))
        }
        let (rootToken, root) = registerClass("sample.FieldRoot")
        let (interfaceToken, _) = registerClass("sample.FieldInterface", flags: 1 << 3)
        let (middleToken, _) = registerClass("sample.FieldMiddle", supertypes: "sample.FieldRoot")
        let (leafToken, leaf) = registerClass(
            "sample.FieldLeaf", supertypes: "sample.FieldInterface|sample.FieldMiddle"
        )
        let shadow = runtimeMakeStringRaw("shadow")
        let inherited = runtimeMakeStringRaw("inherited")
        let own = runtimeMakeStringRaw("own")
        func field(_ token: Int, _ name: Int, _ annotation: String) {
            _ = __kk_java_class_register_declared_field(token, name)
            _ = __kk_java_field_register_single_annotation(token, name, runtimeMakeStringRaw(annotation), 0, 0)
        }
        field(rootToken, shadow, "sample.Root")
        field(rootToken, inherited, "sample.Root")
        field(interfaceToken, shadow, "sample.Interface")
        field(middleToken, shadow, "sample.Middle")
        field(leafToken, own, "sample.Leaf")
        func verify(_ make: () -> Int, name: String, annotation: String) throws -> Int {
            let count = runtimeStorage.withGCLock { $0.objectPointers.count }
            let raw = make()
            #expect(runtimeStorage.withGCLock { $0.objectPointers.count } == count + 1)
            #expect(runtimeObjectTypeID(rawValue: raw) == runtimeStableNominalTypeID(fqName: "java.lang.reflect.Field"))
            let box = try #require(runtimeReflectionObject(from: raw, as: RuntimeJavaFieldBox.self))
            #expect(box.metadata.name == name)
            #expect(box.metadata.annotations.map(\.annotationFQName) == [annotation])
            return raw
        }
        let declared = try verify({ __kk_java_class_get_declared_field(root, shadow) },
                                  name: "shadow", annotation: "sample.Root")
        let nearest = try verify({ __kk_java_class_get_field(leaf, shadow) },
                                 name: "shadow", annotation: "sample.Middle")
        #expect(declared != nearest)
        _ = try verify({ __kk_java_class_get_field(leaf, inherited) },
                       name: "inherited", annotation: "sample.Root")
        let direct = try verify({ __kk_java_class_get_declared_field(leaf, own) },
                                name: "own", annotation: "sample.Leaf")
        let viaLookup = try verify({ __kk_java_class_get_field(leaf, own) },
                                   name: "own", annotation: "sample.Leaf")
        #expect(direct != viaLookup)
        // A new subclass registration must take precedence over the inherited
        // snapshot without modifying the previously created wrapper.
        field(leafToken, shadow, "sample.Leaf")
        _ = try verify({ __kk_java_class_get_field(leaf, shadow) },
                       name: "shadow", annotation: "sample.Leaf")
        #expect(runtimeReflectionObject(from: nearest, as: RuntimeJavaFieldBox.self)?
            .metadata.annotations.map(\.annotationFQName) == ["sample.Middle"])
    }

    @Test func javaFieldLegacyRegistrationSharesFactoryRecordAndMaterialization() throws {
        let (token, _) = klass("sample.FieldAnnotations")
        let classRaw = runtimeJavaClassHandle(typeToken: token, nameHint: runtimeMakeStringRaw("sample.FieldAnnotations"))
        let fieldName = runtimeMakeStringRaw("entry")
        let named = runtimeMakeStringRaw("sample.Named")
        let empty = runtimeMakeStringRaw("sample.Empty")
        let encoded = runtimeMakeStringRaw("first|second")
        #expect(__kk_java_class_register_declared_field(token, fieldName) == 0)
        #expect(__kk_java_field_register_single_annotation(token, fieldName, named, encoded, 1) == 0)
        #expect(__kk_java_field_register_single_annotation(token, fieldName, empty, encoded, 0) == 0)
        let initial = try #require(runtimeJavaFieldRegistry.field(for: token, name: "entry"))
        #expect(initial.annotations.map(\.arguments) == [["first", "second"], []])
        #expect(initial.annotations.map(\.factory) == [0, 0])
        let bridge: KKThunkEntryPoint = reflectedAnnotationFactory
        let factory = unsafeBitCast(bridge, to: Int.self)
        #expect(__kk_java_field_register_annotation_factory(token, fieldName, named, encoded, 1, factory) == 0)
        #expect(__kk_java_field_register_single_annotation(token, fieldName, named, encoded, 1) == 0)
        let field = __kk_java_class_get_declared_field(classRaw, fieldName)
        #expect(runtimeStringFromRaw(__kk_java_field_get_name(field)) == "entry")
        let metadata = try #require(runtimeReflectionObject(from: field, as: RuntimeJavaFieldBox.self))
        #expect(metadata.metadata.annotations.map(\.annotationFQName) == ["sample.Empty", "sample.Named"])
        #expect(metadata.metadata.annotations.map(\.arguments) == [[], ["first", "second"]])
        #expect(metadata.metadata.annotations.map(\.factory) == [0, factory])
        var thrown = -1
        let array = try #require(runtimeArrayBox(from: __kk_java_field_get_annotations_typed(field, &thrown)))
        #expect(thrown == 0 && array.elements.count == 2)
        #expect(runtimeReflectionObject(from: array.elements[0], as: RuntimeAnnotationBox.self) != nil)
        #expect(runtimeObjectTypeID(rawValue: array.elements[1]) == 73101)
        // Missing names stay rejected and nonzero factory failures still pass
        // through the unchanged typed annotation retrieval.
        #expect(__kk_java_field_register_single_annotation(token, 0, named, encoded, 1) == 0)
        #expect(runtimeJavaFieldRegistry.field(for: token, name: "") == nil)
        let bad: KKThunkEntryPoint = throwingAnnotationFactory
        _ = __kk_java_field_register_annotation_factory(token, fieldName, runtimeMakeStringRaw("sample.Throwing"), 0, 0,
                                                         unsafeBitCast(bad, to: Int.self))
        let refreshed = __kk_java_class_get_declared_field(classRaw, fieldName)
        #expect(__kk_java_field_get_annotations_typed(refreshed, &thrown) == runtimeNullSentinelInt)
        #expect(runtimeThrowableBox(from: thrown)?.message == "annotation factory")
    }

    @Test func materializesActualObjectsAndPreservesRecordsAcrossRegistration() throws {
        let (token, value) = klass("sample.TaggedFactory")
        let bridge: KKThunkEntryPoint = reflectedAnnotationFactory
        for _ in 0..<2 {
            _ = __kk_kclass_register_annotation_factory(token, runtimeMakeStringRaw("sample.Named"), 0, 0,
                                                        unsafeBitCast(bridge, to: Int.self))
        }
        _ = klass("sample.TaggedFactory")
        var thrown = 0
        for _ in 0..<2 {
            let list = try #require(runtimeReflectionObject(from: __kk_kclass_get_annotations_typed(value, &thrown),
                                                            as: RuntimeListBox.self))
            #expect(thrown == 0)
            #expect(list.elements.count == 1)
            #expect(runtimeReflectionObject(from: try #require(list.elements.first), as: RuntimeObjectBox.self) != nil)
        }
        let found = __kk_kclass_find_annotation_typed(value, (73101 << 9) | 6, &thrown)
        #expect(runtimeReflectionObject(from: found, as: RuntimeObjectBox.self) != nil)
        #expect(__kk_kclass_find_annotation_typed(value, (73102 << 9) | 6, &thrown) == runtimeNullSentinelInt)
        // The pre-existing ABI retains its legacy record representation.
        let legacy = try #require(runtimeReflectionObject(from: __kk_kclass_get_annotations(value), as: RuntimeListBox.self))
        #expect(runtimeReflectionObject(from: try #require(legacy.elements.first), as: RuntimeAnnotationBox.self) != nil)
    }

    @Test func factoryExceptionsReachBothReflectionOperations() {
        let (token, value) = klass("sample.ThrowingFactory")
        let bridge: KKThunkEntryPoint = throwingAnnotationFactory
        _ = __kk_kclass_register_annotation_factory(token, runtimeMakeStringRaw("sample.Throwing"), 0, 0,
                                                    unsafeBitCast(bridge, to: Int.self))
        var thrown = 0
        #expect(__kk_kclass_get_annotations_typed(value, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
        thrown = 0
        #expect(__kk_kclass_find_annotation_typed(value, (73101 << 9) | 6, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
    }

    @Test func legacyMetadataReregistrationDoesNotAccumulateAnnotations() throws {
        let (token, value) = klass("sample.LegacyFactory")
        for _ in 0..<3 {
            _ = klass("sample.LegacyFactory")
            _ = __kk_kclass_register_single_annotation(token, runtimeMakeStringRaw("sample.Legacy"), 0, 0)
            let list = try #require(runtimeReflectionObject(from: __kk_kclass_get_annotations(value), as: RuntimeListBox.self))
            #expect(list.elements.count == 1)
        }
    }

    @Test func factoryAndLegacyRegistrationsShareTheSameAnnotationValue() throws {
        let (token, value) = klass("sample.MixedFactory")
        let bridge: KKThunkEntryPoint = reflectedAnnotationFactory
        let name = runtimeMakeStringRaw("sample.Named")
        _ = __kk_kclass_register_single_annotation(token, name, 0, 0)
        _ = __kk_kclass_register_annotation_factory(token, name, 0, 0, unsafeBitCast(bridge, to: Int.self))
        _ = klass("sample.MixedFactory")
        _ = __kk_kclass_register_single_annotation(token, name, 0, 0)
        var thrown = 0
        let list = try #require(runtimeReflectionObject(from: __kk_kclass_get_annotations_typed(value, &thrown), as: RuntimeListBox.self))
        #expect(thrown == 0 && list.elements.count == 1)
        #expect(runtimeReflectionObject(from: try #require(list.elements.first), as: RuntimeObjectBox.self) != nil)
        // A repeatable occurrence with different arguments remains distinct.
        runtimeKClassMetadataRegistry.appendAnnotations(typeToken: token,
            annotations: [RuntimeAnnotationRecord(annotationFQName: "sample.Named", arguments: ["different"])])
        #expect(runtimeKClassMetadataRegistry.lookup(typeToken: token)?.annotations.count == 2)
    }

    @Test func classAnnotationRegistrationPreservesEncodedArgumentsAndFactoryFlags() throws {
        let (token, _) = klass("sample.EncodedClassAnnotations")
        let bridge: KKThunkEntryPoint = reflectedAnnotationFactory
        let factory = unsafeBitCast(bridge, to: Int.self)
        let args = runtimeMakeStringRaw("a||b|")
        let empty = runtimeMakeStringRaw("")

        #expect(__kk_kclass_register_single_annotation(token, runtimeMakeStringRaw("sample.Single"), args, 1) == 0)
        #expect(__kk_kclass_register_annotation_factory(token, runtimeMakeStringRaw("sample.Factory"), args, 1, factory) == 0)
        #expect(__kk_kclass_register_single_annotation(token, runtimeMakeStringRaw("sample.SingleZero"), args, 0) == 0)
        #expect(__kk_kclass_register_annotation_factory(token, runtimeMakeStringRaw("sample.FactoryZero"), args, 0, factory) == 0)
        #expect(__kk_kclass_register_single_annotation(token, runtimeMakeStringRaw("sample.SingleNegative"), 0, -1) == 0)
        #expect(__kk_kclass_register_annotation_factory(token, runtimeMakeStringRaw("sample.FactoryNegative"), args, -1, factory) == 0)
        #expect(__kk_kclass_register_single_annotation(token, runtimeMakeStringRaw("sample.Empty"), empty, 2) == 0)
        #expect(__kk_kclass_register_annotation_factory(token, runtimeMakeStringRaw("sample.Missing"), 0, 2, factory) == 0)
        #expect(__kk_kclass_register_single_annotation(token, 0, empty, 1) == 0)
        let hidden = runtimeMakeStringRaw("kotlin.Metadata")
        #expect(__kk_kclass_register_single_annotation(token, hidden, args, 1) == 0)
        #expect(__kk_kclass_register_annotation_factory(token, hidden, args, 1, factory) == 0)

        let records = try #require(runtimeKClassMetadataRegistry.lookup(typeToken: token)).annotations
        #expect(records.map(\.annotationFQName) == [
            "sample.Single", "sample.Factory", "sample.SingleZero", "sample.FactoryZero",
            "sample.SingleNegative", "sample.FactoryNegative", "sample.Empty", "sample.Missing", "Unknown",
        ])
        #expect(records.map(\.arguments) == [["a", "", "b", ""], ["a", "", "b", ""], [], [], [], [], [], [], []])
        #expect(records.map(\.factory) == [0, factory, 0, factory, 0, factory, 0, factory, 0])
    }

    @Test func callableAnnotationRegistrationPreservesEncodedArgumentsAndFactoryReplacement() throws {
        let raw = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 0, closureRaw: 0, arity: 0))
        _ = kk_callable_ref_tag_kfunction(raw, runtimeMakeStringRaw("encodedAnnotations"), 0, 0, 0)
        let empty = registerRuntimeObject(RuntimeListBox(elements: []))
        _ = __kk_kcallable_register(raw, 0, 0, empty, empty, 1, 0, 0, empty)
        let bridge: KKThunkEntryPoint = reflectedAnnotationFactory
        let factory = unsafeBitCast(bridge, to: Int.self)

        let args = runtimeMakeStringRaw("a||b|")
        let argsName = runtimeMakeStringRaw("sample.Args")
        #expect(__kk_kcallable_register_single_annotation(raw, argsName, args, 1) == 0)
        #expect(__kk_kcallable_register_single_annotation(raw, argsName, args, 1) == 0)
        #expect(__kk_kcallable_register_single_annotation(raw, runtimeMakeStringRaw("sample.CountZero"), args, 0) == 0)
        #expect(__kk_kcallable_register_annotation_factory(raw, runtimeMakeStringRaw("sample.Empty"), 0, 2, factory) == 0)

        let mixed = runtimeMakeStringRaw("sample.Mixed")
        let encoded = runtimeMakeStringRaw("value=7")
        #expect(__kk_kcallable_register_single_annotation(raw, mixed, encoded, 1) == 0)
        #expect(__kk_kcallable_register_annotation_factory(raw, mixed, encoded, 1, factory) == 0)
        #expect(__kk_kcallable_register_single_annotation(raw, mixed, encoded, 1) == 0)
        #expect(__kk_kcallable_register_annotation_factory(raw, mixed, encoded, 1, factory) == 0)
        #expect(__kk_kcallable_register_single_annotation(raw, mixed, runtimeMakeStringRaw("value=8"), 1) == 0)

        let hidden = runtimeMakeStringRaw("kotlin.Metadata")
        #expect(__kk_kcallable_register_single_annotation(raw, hidden, args, 1) == 0)
        #expect(__kk_kcallable_register_annotation_factory(raw, hidden, args, 1, factory) == 0)
        #expect(__kk_kcallable_register_single_annotation(0, argsName, args, 1) == 0)
        #expect(__kk_kcallable_register_annotation_factory(0, argsName, args, 1, factory) == 0)

        #expect(__kk_kcallable_register_single_annotation(raw, 0, runtimeMakeStringRaw(""), 1) == 0)
        #expect(__kk_kcallable_register_annotation_factory(raw, 0, runtimeMakeStringRaw(""), -1, factory) == 0)

        let records = runtimeStorage.withDelegateLock { $0.callableRefMetadataByValue[raw]?.annotations ?? [] }
        #expect(records.map(\.annotationFQName) == [
            "sample.Args", "sample.Args", "sample.CountZero", "sample.Empty", "sample.Mixed", "sample.Mixed", "Unknown",
        ])
        #expect(records.map(\.arguments) == [["a", "", "b", ""], ["a", "", "b", ""], [], [], ["value=7"], ["value=8"], []])
        #expect(records.map(\.factory) == [0, 0, 0, factory, factory, 0, factory])
    }

    @Test func classAndCallableAnnotationDecodingStayEquivalent() throws {
        let (token, _) = klass("sample.SharedAnnotationDecode")
        let raw = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 0, closureRaw: 0, arity: 0))
        _ = kk_callable_ref_tag_kfunction(raw, runtimeMakeStringRaw("sharedAnnotations"), 0, 0, 0)
        let emptyList = registerRuntimeObject(RuntimeListBox(elements: []))
        _ = __kk_kcallable_register(raw, 0, 0, emptyList, emptyList, 1, 0, 0, emptyList)
        let bridge: KKThunkEntryPoint = reflectedAnnotationFactory
        let factory = unsafeBitCast(bridge, to: Int.self)
        let encoded = runtimeMakeStringRaw("a||b|")
        let empty = runtimeMakeStringRaw("")

        for (index, row) in [(encoded, 1), (encoded, 0), (encoded, -1), (empty, 2), (0, 2)].enumerated() {
            let (arguments, count) = row
            let plain = runtimeMakeStringRaw("sample.SharedPlain\(index)")
            let typed = runtimeMakeStringRaw("sample.SharedFactory\(index)")
            #expect(__kk_kclass_register_single_annotation(token, plain, arguments, count) == 0)
            #expect(__kk_kcallable_register_single_annotation(raw, plain, arguments, count) == 0)
            #expect(__kk_kclass_register_annotation_factory(token, typed, arguments, count, factory) == 0)
            #expect(__kk_kcallable_register_annotation_factory(raw, typed, arguments, count, factory) == 0)
        }
        let hidden = runtimeMakeStringRaw("kotlin.Metadata")
        #expect(__kk_kclass_register_single_annotation(token, hidden, encoded, 1) == 0)
        #expect(__kk_kcallable_register_single_annotation(raw, hidden, encoded, 1) == 0)

        let classRecords = try #require(runtimeKClassMetadataRegistry.lookup(typeToken: token)).annotations
        let callableRecords = runtimeStorage.withDelegateLock { $0.callableRefMetadataByValue[raw]?.annotations ?? [] }
        #expect(classRecords.count == 10 && callableRecords.count == 10)
        #expect(classRecords.map(\.annotationFQName) == callableRecords.map(\.annotationFQName))
        #expect(classRecords.map(\.arguments) == callableRecords.map(\.arguments))
        #expect(classRecords.map(\.factory) == callableRecords.map(\.factory))
        #expect(classRecords.prefix(2).map(\.arguments) == [["a", "", "b", ""], ["a", "", "b", ""]])
        #expect(classRecords.dropFirst(2).allSatisfy { $0.arguments.isEmpty })
    }

    @Test func callableFactoriesPropagateExceptionsAndKeepLegacyRecords() throws {
        let raw = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 0, closureRaw: 0, arity: 0))
        _ = kk_callable_ref_tag_kfunction(raw, runtimeMakeStringRaw("marked"), 0, 0, 0)
        let empty = registerRuntimeObject(RuntimeListBox(elements: []))
        _ = __kk_kcallable_register(raw, 0, 0, empty, empty, 1, 0, 0, empty)
        let bridge: KKThunkEntryPoint = reflectedAnnotationFactory
        _ = __kk_kcallable_register_annotation_factory(raw, runtimeMakeStringRaw("sample.Named"), 0, 0,
                                                       unsafeBitCast(bridge, to: Int.self))
        _ = __kk_kcallable_register_single_annotation(raw, runtimeMakeStringRaw("sample.Named"), 0, 0)
        var thrown = 0
        let list = try #require(runtimeReflectionObject(from: __kk_kcallable_get_annotations_typed(raw, &thrown),
                                                        as: RuntimeListBox.self))
        #expect(thrown == 0 && list.elements.count == 1)
        #expect(runtimeReflectionObject(from: try #require(list.elements.first), as: RuntimeObjectBox.self) != nil)
        let throwing: KKThunkEntryPoint = throwingAnnotationFactory
        _ = __kk_kcallable_register_annotation_factory(raw, runtimeMakeStringRaw("sample.Throwing"), 0, 0,
                                                       unsafeBitCast(throwing, to: Int.self))
        #expect(__kk_kcallable_get_annotations_typed(raw, &thrown) == runtimeNullSentinelInt)
        #expect(thrown != 0)
    }
}

@Suite(.runtimeIsolation(.metadataOnly))
struct RuntimeJavaReflectionArrayTests {
    @Test
    func methodsParametersAndInterfacesPreserveTypedArrayOrderAndIdentity() throws {
        func registerClass(_ name: String, supertypes: String = "", flags: Int = 0) -> Int {
            let token = runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: name))
            _ = __kk_kclass_register_metadata(
                token, runtimeMakeStringRaw(name), runtimeMakeStringRaw(String(name.split(separator: ".").last!)),
                supertypes.isEmpty ? 0 : runtimeMakeStringRaw(supertypes), flags, 0, 0, 0
            )
            return token
        }
        func klass(_ token: Int) -> Int {
            runtimeJavaClassHandle(typeToken: token, nameHint: 0)
        }
        func typedArray(_ raw: Int, componentName: String) throws -> [Int] {
            let box = try #require(runtimeArrayBox(from: raw))
            #expect(runtimeArrayHasType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.Array")))
            let componentToken = runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: componentName))
            #expect(box.componentType == __kk_array_component_type(componentToken, 0))
            return box.elements
        }
        func registerMethod(_ token: Int, name: String, parameters: [Int], publicFlag: Int) {
            let signature = parameters.map(String.init).joined(separator: ",")
                + "|\(RuntimeTypeTokenEncoding.intBase)|int"
            _ = __kk_java_class_register_declared_method(
                token, runtimeMakeStringRaw(name), runtimeMakeStringRaw(signature), publicFlag
            )
        }

        let parent = registerClass("sample.ReflectionParent")
        let ifaceA = registerClass("sample.ReflectionFirst", flags: 1 << 3)
        let ifaceB = registerClass("sample.ReflectionSecond", flags: 1 << 3)
        let child = registerClass("sample.ReflectionChild",
            supertypes: "sample.ReflectionParent|sample.ReflectionSecond|sample.ReflectionFirst|sample.ReflectionSecond")
        let intToken = Int(RuntimeTypeTokenEncoding.intBase)
        let stringToken = Int(RuntimeTypeTokenEncoding.stringBase)
        registerMethod(child, name: "zPublic", parameters: [intToken, stringToken, intToken], publicFlag: 2)
        registerMethod(child, name: "aPrivate", parameters: [], publicFlag: 0)
        registerMethod(parent, name: "inherited", parameters: [], publicFlag: 2)
        let methodClass = "java.lang.reflect.Method"
        let classClass = "java.lang.Class"
        let declared = try typedArray(__kk_java_class_get_declared_methods(klass(child)), componentName: methodClass)
        let publicMethods = try typedArray(__kk_java_class_get_methods(klass(child)), componentName: methodClass)
        let methodID = runtimeStableNominalTypeID(fqName: methodClass)
        for method in declared + publicMethods {
            #expect(runtimeObjectTypeID(rawValue: method) == methodID)
        }
        #expect(declared.map { resolveRuntimeHandle($0, as: RuntimeJavaMethodBox.self)?.metadata.name }
            == ["zPublic", "aPrivate"])
        #expect(publicMethods.map { resolveRuntimeHandle($0, as: RuntimeJavaMethodBox.self)?.metadata.name }
            == ["zPublic", "inherited"])

        let first = try #require(declared.first)
        let last = try #require(declared.last)
        #expect(runtimeStringFromRaw(__kk_java_method_get_name(first)) == "zPublic")
        #expect(runtimeStringFromRaw(__kk_java_method_get_name(last)) == "aPrivate")
        #expect(__kk_java_method_is_synthetic(first) == 0)
        let returned = try #require(resolveRuntimeHandle(__kk_java_method_get_return_type(first), as: RuntimeJavaClassBox.self))
        #expect(returned.typeToken == intToken)
        let syntheticMetadata = try #require(RuntimeJavaMethodMetadata(name: "generated", signature: "|\(intToken)|int", flags: 1))
        let synthetic = registerRuntimeObject(RuntimeJavaMethodBox(metadata: syntheticMetadata), typeID: methodID)
        #expect(__kk_java_method_is_synthetic(synthetic) == 1)
        let params = try typedArray(__kk_java_method_get_parameter_types(first), componentName: classClass)
        #expect(params == [klass(intToken), klass(stringToken), klass(intToken)])
        let emptyParams = try typedArray(__kk_java_method_get_parameter_types(last), componentName: classClass)
        #expect(emptyParams.isEmpty)
        let emptyMethods = try typedArray(
            __kk_java_class_get_declared_methods(klass(ifaceA)), componentName: methodClass)
        #expect(emptyMethods.isEmpty)

        let interfaces = try typedArray(__kk_class_interfaces(klass(child)), componentName: classClass)
        #expect(interfaces == [klass(ifaceB), klass(ifaceA)])
        let primitiveInterfaces = try typedArray(
            __kk_class_interfaces(__kk_kclass_java_class(__kk_kclass_create(intToken, 0))), componentName: classClass)
        #expect(primitiveInterfaces.isEmpty)
        let intArray = runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: "kotlin.IntArray"))
        let arrayInterfaces = try typedArray(__kk_class_interfaces(klass(intArray)), componentName: classClass)
        let cloneable = Int(truncatingIfNeeded: runtimeTypeToken(forQualifiedName: "kotlin.Cloneable"))
        let serializable = Int(truncatingIfNeeded: runtimeTypeToken(forQualifiedName: "java.io.Serializable"))
        #expect(arrayInterfaces == [klass(cloneable), klass(serializable)])
    }
}
