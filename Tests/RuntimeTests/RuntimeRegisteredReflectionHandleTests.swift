@testable import Runtime
import Testing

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
}
