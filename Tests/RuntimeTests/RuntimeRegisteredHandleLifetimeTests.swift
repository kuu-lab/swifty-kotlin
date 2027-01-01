@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeReflectionHandleLifetimeTests {
    @Test(arguments: [true, false])
    func propertyFlagsRetainValidatedStubUntilLastOwnerDrops(isLateinit: Bool) {
        // Independent registered stubs, not cached property identities.
        let raw = registerRuntimeObject(RuntimeKPropertyStub(
            name: 0, returnType: 0, isLateinit: isLateinit, isConst: !isLateinit
        ))
        var retained = runtimeReflectionObject(from: raw, as: RuntimeKPropertyStub.self)
        weak var observed: RuntimeKPropertyStub? = retained
        #expect(retained?.isLateinit == isLateinit)
        #expect(retained?.isConst == !isLateinit)
        #expect(kk_kproperty_stub_is_lateinit(raw) == (isLateinit ? 1 : 0))
        #expect(kk_kproperty_stub_is_const(raw) == (isLateinit ? 0 : 1))
        #expect(runtimeReleaseObject(raw))
        #expect(observed != nil)

        withExtendedLifetime(retained) {
            // The object remains alive, but its old handle is not registered.
            #expect(runtimeReflectionObject(from: raw, as: RuntimeKPropertyStub.self) == nil)
            #expect(kk_kproperty_stub_is_lateinit(raw) == 0)
            #expect(kk_kproperty_stub_is_const(raw) == 0)
            #expect(retained?.isLateinit == isLateinit)
            #expect(retained?.isConst == !isLateinit)
        }
        retained = nil
        #expect(observed == nil)
    }

    @Test func memberRegistryPreservesCallableTypeAndRegistrationOrder() throws {
        let registry = RuntimeKMemberRegistry()
        let classRaw = registerRuntimeObject(RuntimeKClassBox(typeToken: 2, nameHint: 0))
        let first = registerRuntimeObject(RuntimeKFunctionBox(nameRaw: 0, arity: 0))
        let property = registerRuntimeObject(RuntimeKPropertyStub(name: 0, returnType: 0))
        let last = registerRuntimeObject(RuntimeKFunctionBox(nameRaw: 0, arity: 1))
        let wrong = registerRuntimeObject(RuntimeStringBox("not a callable"))
        let tagged = kk_box_int(12_346)
        defer {
            registry.reset()
            for raw in [classRaw, first, property, last, wrong, tagged] {
                _ = runtimeReleaseObject(raw)
            }
        }
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))
        for raw in [0, runtimeNullSentinelInt, wrong, tagged] {
            registry.register(classRaw: classRaw, memberRaw: raw, isMemberExtension: true)
            #expect(!registry.isMemberExtension(raw))
        }
        registry.register(classRaw: classRaw, memberRaw: first)
        registry.register(classRaw: classRaw, memberRaw: property, isMemberExtension: true)
        registry.register(classRaw: classRaw, memberRaw: last)
        #expect(registry.members(for: classRaw) == [first, property, last])
        #expect(registry.functions(for: classRaw) == [first, last])
        #expect(registry.properties(for: classRaw) == [property])
        #expect(registry.isMemberExtension(property))
        #expect(!registry.isMemberExtension(first))
        #expect(!registry.isMemberExtension(last))
    }

    @Test func reflectionLookupRejectsWrongTypeAndNormalizesTaggedHandle() throws {
        let wrong = registerRuntimeObject(RuntimeStringBox("not a property"))
        defer { _ = runtimeReleaseObject(wrong) }
        let tagged = kk_box_int(12_345)
        defer { _ = runtimeReleaseObject(tagged) }
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))

        for raw in [0, runtimeNullSentinelInt, wrong, tagged] {
            #expect(runtimeReflectionObject(from: raw, as: RuntimeKPropertyStub.self) == nil)
            #expect(kk_kproperty_stub_is_lateinit(raw) == 0)
            #expect(kk_kproperty_stub_is_const(raw) == 0)
        }
        let value = try #require(runtimeReflectionObject(from: tagged, as: RuntimeIntBox.self))
        #expect(value.value == 12_345)
    }
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeRegisteredReflectionHandleTests {
    @Test func ktypeArgumentsRequireRegisteredListEvenWhenObjectIsRetained() throws {
        let classifier = __kk_kclass_create(2, 0)
        let elementType = __kk_ktype_create(classifier, 0, 0)
        defer { _ = runtimeReleaseObject(elementType) }
        let projection = __kk_ktypeprojection_create(elementType, 2)
        defer { _ = runtimeReleaseObject(projection) }
        let list = RuntimeListBox(elements: [projection])
        let listRaw = registerRuntimeObject(list)
        let validType = __kk_ktype_create(classifier, listRaw, 1)
        defer { _ = runtimeReleaseObject(validType) }
        let valid = try #require(resolveRuntimeHandle(validType, as: RuntimeKTypeBox.self))
        #expect(valid.argumentRaws == [projection])
        #expect(valid.classifierRaw == classifier)
        #expect(valid.isMarkedNullable)

        let wrong = registerRuntimeObject(RuntimeStringBox("not a list"))
        defer { _ = runtimeReleaseObject(wrong) }
        #expect(runtimeReleaseObject(listRaw))
        withExtendedLifetime(list) {
            for invalidRaw in [listRaw, wrong, 0, runtimeNullSentinelInt] {
                let raw = __kk_ktype_create(classifier, invalidRaw, 1)
                defer { _ = runtimeReleaseObject(raw) }
                let box = resolveRuntimeHandle(raw, as: RuntimeKTypeBox.self)
                #expect(box?.argumentRaws.isEmpty == true)
                #expect(box?.classifierRaw == classifier)
                #expect(box?.isMarkedNullable == true)
            }
        }
    }

    @Test func ktypeAndProjectionAccessorsRequireRegisteredHandles() throws {
        let classifier = __kk_kclass_create(Int(RuntimeTypeTokenEncoding.intBase), 0)
        let typeRaw = __kk_ktype_create(classifier, 0, 1)
        let type = try #require(resolveRuntimeHandle(typeRaw, as: RuntimeKTypeBox.self))
        let projectionRaw = __kk_ktypeprojection_create(typeRaw, 2)
        let projection = try #require(resolveRuntimeHandle(projectionRaw, as: RuntimeKTypeProjectionBox.self))
        let tagged = kk_box_int(12_345)
        defer { _ = runtimeReleaseObject(tagged) }
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))
        #expect(__kk_ktype_is_runtime(typeRaw) == 1)
        #expect(__kk_ktype_classifier(typeRaw) == classifier)
        #expect(__kk_ktype_isMarkedNullable(typeRaw) == 1)
        #expect(__kk_ktypeprojection_get_type(projectionRaw) == typeRaw)
        #expect(__kk_ktypeprojection_get_variance(projectionRaw) != runtimeNullSentinelInt)
        #expect(runtimeReleaseObject(typeRaw))
        #expect(runtimeReleaseObject(projectionRaw))
        // Real objects remain retained, but their raw handles are no longer registered.
        withExtendedLifetime((type, projection)) {
            for invalid in [typeRaw, projectionRaw, classifier, tagged, 0, runtimeNullSentinelInt] {
                #expect(__kk_ktype_is_runtime(invalid) == 0)
                #expect(__kk_ktype_classifier(invalid) == runtimeNullSentinelInt)
                #expect(__kk_ktype_isMarkedNullable(invalid) == 0)
                #expect(kk_list_size(__kk_ktype_arguments(invalid)) == 0)
                #expect(__kk_ktype_with_nullability(invalid, 0) == invalid)
                #expect(__kk_ktypeprojection_get_type(invalid) == runtimeNullSentinelInt)
                #expect(__kk_ktypeprojection_get_variance(invalid) == runtimeNullSentinelInt)
            }
            #expect(type.classifierRaw == classifier)
            #expect(projection.typeRaw == typeRaw)
        }
    }

    @Test func throwableOptionsRequireMembershipForBothBoxRepresentations() throws {
        let nativeRaw = runtimeAllocateThrowable(message: "native")
        let native = try #require(resolveRuntimeHandle(nativeRaw, as: RuntimeThrowableBox.self))
        native.stackTraceAddresses = [11, 22]
        let object = RuntimeObjectBox(length: 0, classID: 123)
        let objectRaw = registerRuntimeObject(object)
        object.throwableStackTraceAddresses = [33, 44]

        #expect(__kk_throwable_set_options(nativeRaw, 0, 0) == nativeRaw)
        #expect(!native.suppressionEnabled)
        #expect(!native.writableStackTrace)
        #expect(native.stackTraceAddresses.isEmpty)
        #expect(__kk_throwable_set_options(objectRaw, 0, 0) == objectRaw)
        #expect(!object.throwableSuppressionEnabled)
        #expect(!object.throwableWritableStackTrace)
        #expect(object.throwableStackTraceAddresses == [])

        native.stackTraceAddresses = [55]
        object.throwableStackTraceAddresses = [66]
        #expect(runtimeReleaseObject(nativeRaw))
        #expect(runtimeReleaseObject(objectRaw))
        // Retained objects deliberately outlive removal from the registry.
        // This verifies invalid lookups without resurrecting dangling pointers.
        withExtendedLifetime((native, object)) {
            #expect(__kk_throwable_set_options(nativeRaw, 1, 1) == nativeRaw)
            #expect(__kk_throwable_set_options(objectRaw, 1, 1) == objectRaw)
            #expect(!native.suppressionEnabled)
            #expect(!native.writableStackTrace)
            #expect(native.stackTraceAddresses == [55])
            #expect(!object.throwableSuppressionEnabled)
            #expect(!object.throwableWritableStackTrace)
            #expect(object.throwableStackTraceAddresses == [66])

            let wrong = registerRuntimeObject(RuntimeStringBox("not a throwable"))
            defer { _ = runtimeReleaseObject(wrong) }
            for invalidRaw in [wrong, 0, runtimeNullSentinelInt] {
                #expect(__kk_throwable_set_options(invalidRaw, 0, 0) == invalidRaw)
            }
        }
    }

    @Test func inheritedMembersFollowUniqueBreadthFirstClassOrder() throws {
        let ids = ["Leaf", "Left", "Right", "Root"].map {
            runtimeStableNominalTypeID(fqName: "test.ReflectionDiamond.\($0)")
        }
        let classRaws = ids.map { __kk_kclass_create(runtimeNominalTypeToken($0), 0) }
        let members = ["leaf", "left", "right", "root"].map {
            __kk_kfunction_create(runtimeMakeStringRaw($0), 0, 0, 0, 1, 0)
        }
        for (classRaw, member) in zip(classRaws, members) {
            _ = __kk_kclass_register_member(classRaw, member)
        }
        // Register the edges in reverse ID order. Runtime ordering still follows
        // sorted, unique breadth-first discovery; the common root occurs once.
        let orderedParents = [1, 2].sorted { ids[$0] < ids[$1] }
        for parent in orderedParents.reversed() {
            _ = kk_type_register_super(Int(ids[0]), Int(ids[parent]))
            _ = kk_type_register_super(Int(ids[parent]), Int(ids[3]))
        }
        let expected = [members[0]] + orderedParents.map { members[$0] } + [members[3]]
        for getter in [__kk_kclass_members, __kk_kclass_member_functions] {
            let raw = getter(classRaws[0])
            let list = try #require(resolveRuntimeHandle(raw, as: RuntimeListBox.self))
            #expect(list.elements == expected)
        }
        let declared = try #require(resolveRuntimeHandle(
            __kk_kclass_declared_member_functions(classRaws[0]), as: RuntimeListBox.self
        ))
        #expect(declared.elements == [members[0]])
    }
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeStringHandleResolutionTests {
    @Test func registeredStringExtractionKeepsStrongReferenceAcrossUnregistration() throws {
        let raw = registerRuntimeObject(RuntimeStringBox("A😀Z"))
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: raw))
        var retained = extractStringBox(from: pointer)
        weak var observed: RuntimeStringBox? = retained
        #expect(retained?.value == "A😀Z")
        #expect(extractString(from: pointer) == "A😀Z")
        #expect(runtimeStringOrBuilderUTF16Units(from: raw) == [0x41, 0xD83D, 0xDE00, 0x5A])

        // Keep the actual object alive while proving registry membership still
        // controls subsequent extraction. No freed address is dereferenced.
        #expect(runtimeReleaseObject(raw))
        #expect(observed != nil)
        withExtendedLifetime(retained) {
            #expect(extractStringBox(from: pointer) == nil)
            #expect(extractString(from: pointer) == nil)
            #expect(runtimeStringOrBuilderUTF16Units(from: raw) == nil)
            #expect(retained?.utf16CodeUnits == [0x41, 0xD83D, 0xDE00, 0x5A])
        }
        retained = nil
        #expect(observed == nil)
    }

    @Test func stringExtractionRejectsNullWrongTypeAndTaggedPrimitive() throws {
        let wrong = registerRuntimeObject(RuntimeListBox(elements: []))
        defer { _ = runtimeReleaseObject(wrong) }
        // Outside the primitive identity-cache range; this test owns its handle.
        let tagged = kk_box_int(12_345)
        defer { _ = runtimeReleaseObject(tagged) }
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))

        #expect(extractStringBox(from: nil) == nil)
        for raw in [0, runtimeNullSentinelInt, wrong, tagged] {
            #expect(extractStringBox(from: UnsafeMutableRawPointer(bitPattern: raw)) == nil)
            #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: raw)) == nil)
            #expect(runtimeStringOrBuilderUTF16Units(from: raw) == nil)
        }
    }
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeChannelHandleLifetimeTests {
    @Test func channelLookupKeepsOwnerAliveButRejectsUnregisteredHandle() {
        let raw = kk_channel_create(1)
        var retained = runtimeChannelHandleObject(from: raw)
        weak var observed: RuntimeChannelHandle? = retained
        #expect(retained != nil)
        #expect(runtimeReleaseObject(raw))
        #expect(observed != nil)
        withExtendedLifetime(retained) {
            #expect(runtimeChannelHandleObject(from: raw) == nil)
        }
        retained = nil
        #expect(observed == nil)
    }

    @Test func arrayElementReadRequiresRegisteredArrayAndValidIndex() throws {
        let raw = kk_array_new(2)
        _ = kk_array_set(raw, 0, 11, nil)
        _ = kk_array_set(raw, 1, 22, nil)
        let retained = try #require(resolveRuntimeHandle(raw, as: RuntimeArrayBox.self))
        #expect(runtimeReadArrayElement(arrayRaw: raw, index: 0) == 11)
        #expect(runtimeReadArrayElement(arrayRaw: raw, index: 1) == 22)
        #expect(runtimeReadArrayElement(arrayRaw: raw, index: -1) == 0)
        #expect(runtimeReadArrayElement(arrayRaw: raw, index: 2) == 0)
        #expect(runtimeReleaseObject(raw))
        // Hold the actual array alive; registry validation, not accidental
        // dereference of freed memory, must reject the old handle.
        withExtendedLifetime(retained) {
            #expect(runtimeReadArrayElement(arrayRaw: raw, index: 0) == 0)
            #expect(runtimeReadArrayElement(arrayRaw: raw, index: 1) == 0)
            #expect(retained[0] == 11)
            #expect(retained[1] == 22)
        }
    }

    @Test func registeredLookupsRejectNullWrongTypeAndTaggedPrimitive() throws {
        let wrong = registerRuntimeObject(RuntimeStringBox("not a channel or array"))
        defer { _ = runtimeReleaseObject(wrong) }
        let tagged = kk_box_int(12_345)
        defer { _ = runtimeReleaseObject(tagged) }
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))
        for raw in [0, runtimeNullSentinelInt, wrong, tagged] {
            #expect(runtimeChannelHandleObject(from: raw) == nil)
            #expect(runtimeReadArrayElement(arrayRaw: raw, index: 0) == 0)
        }
    }
}
