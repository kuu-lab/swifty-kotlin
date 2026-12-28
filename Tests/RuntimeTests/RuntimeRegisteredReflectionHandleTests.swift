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
