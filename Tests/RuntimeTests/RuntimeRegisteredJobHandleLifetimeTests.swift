@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeRegisteredJobHandleLifetimeTests {
    @Test func childHandleLookupRequiresRegistrationWhileOwnerLives() {
        let job = RuntimeJobHandle()
        let child = RuntimeChildHandleBox(parent: job, childHandle: 0)
        let raw = registerRuntimeObject(child)
        #expect(runtimeJobFamilyNominalTypeID(rawValue: raw) == runtimeStableNominalTypeID(fqName: "kotlinx.coroutines.ChildHandle"))
        #expect(kk_child_handle_parent(raw) == job.sourceIdentityHandle)
        #expect(runtimeReleaseObject(raw))
        withExtendedLifetime(child) {
            #expect(runtimeJobFamilyNominalTypeID(rawValue: raw) == nil)
            #expect(kk_child_handle_parent(raw) == runtimeNullSentinelInt)
            #expect(kk_child_handle_dispose(raw) == 0)
        }
    }

    @Test func jobWrapperDebugStringRejectsUnregisteredRetainedWrapper() {
        let jobRaw = kk_job_new()
        defer { _ = runtimeReleaseObject(jobRaw) }
        let wrapper = RuntimeObjectBox(length: 0, classID: 123)
        let raw = registerRuntimeObject(wrapper)
        #expect(__kk_job_bind_wrapper(raw, jobRaw, 0) == jobRaw)
        #expect(runtimeJobWrapperDebugString(raw) != nil)
        #expect(runtimeReleaseObject(raw))
        withExtendedLifetime(wrapper) {
            #expect(runtimeJobWrapperDebugString(raw) == nil)
        }
    }

    @Test func cancellationRecognitionKeepsTypeDiscriminationAndMembership() throws {
        let nativeRaw = runtimeAllocateCancellationException(message: "cancelled")
        let native = try #require(resolveRuntimeHandle(nativeRaw, as: RuntimeCancellationBox.self))
        let source = RuntimeObjectBox(length: 0, classID: runtimeStableNominalTypeID(
            fqName: "kotlin.coroutines.cancellation.CancellationException"
        ))
        let sourceRaw = registerRuntimeObject(source)
        #expect(kk_is_cancellation_exception(nativeRaw) == 1)
        #expect(kk_is_cancellation_exception(sourceRaw) == 1)
        #expect(runtimeReleaseObject(nativeRaw))
        #expect(runtimeReleaseObject(sourceRaw))
        withExtendedLifetime((native, source)) {
            #expect(kk_is_cancellation_exception(nativeRaw) == 0)
            #expect(kk_is_cancellation_exception(sourceRaw) == 0)

            let wrong = registerRuntimeObject(RuntimeStringBox("not cancellation"))
            defer { _ = runtimeReleaseObject(wrong) }
            let tagged = kk_box_int(12_345)
            defer { _ = runtimeReleaseObject(tagged) }
            for raw in [wrong, tagged, 0, runtimeNullSentinelInt] {
                #expect(kk_is_cancellation_exception(raw) == 0)
                #expect(runtimeJobWrapperDebugString(raw) == nil)
            }
        }
    }
}
