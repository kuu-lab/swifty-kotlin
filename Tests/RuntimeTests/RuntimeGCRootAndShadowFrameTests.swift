@testable import Runtime
import Dispatch
import Foundation
import RuntimeABI
import Testing

private final class PollFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
    }
}

private final class RootSlots: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<Int>
    let count: Int

    init(count: Int) {
        self.count = count
        pointer = .allocate(capacity: count)
        pointer.initialize(repeating: 0, count: count)
    }

    deinit {
        pointer.deinitialize(count: count)
        pointer.deallocate()
    }

    var raw: UnsafeMutableRawPointer { UnsafeMutableRawPointer(pointer) }
}

private final class Observed: @unchecked Sendable {
    var depths: [Int] = []
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeGCFrameEnterExitTests {
    @Test func abiSpecListsTheMergedFrameEntryPoints() throws {
        let enter = try #require(RuntimeABISpec.gcFunctions.first { $0.name == "__kk_gc_frame_enter" })
        #expect(enter.parameters.map(\.type) == [.nullableOpaquePointer, .intptr])
        let traced = try #require(RuntimeABISpec.gcFunctions.first { $0.name == "__kk_gc_frame_enter_traced" })
        #expect(traced.parameters.map(\.type) == [.nullableOpaquePointer, .intptr, .intptr, .intptr, .intptr, .intptr])
        let exit = try #require(RuntimeABISpec.gcFunctions.first { $0.name == "__kk_gc_frame_exit" })
        #expect(exit.parameters.map(\.type) == [.intptr, .intptr])
    }

    @Test func frameRootSlotsKeepObjectsAliveWhileParkedAndReleaseWhenCleared() {
        withDummyTypeInfo { typeInfo in
            let object = Int(bitPattern: kk_alloc(16, typeInfo))
            let weak = kk_weak_ref_create(object)
            let slots = RootSlots(count: 2)
            slots.pointer[1] = object
            let firstPhase = PollFlag()
            let secondPhase = PollFlag()
            let ready = DispatchSemaphore(value: 0)
            let cleared = DispatchSemaphore(value: 0)
            let finished = DispatchSemaphore(value: 0)

            DispatchQueue.global().async {
                kk_gc_frame_enter(slots.raw, slots.count)
                for depth in 0 ..< 100 {
                    kk_gc_frame_enter(nil, 0)
                    kk_gc_shadow_set(-1, depth)
                }
                for depth in 0 ..< 100 { kk_gc_frame_exit(depth, 0) }
                ready.signal()
                while !firstPhase.isStopped { __kk_gc_safepoint() }
                slots.pointer[1] = 0
                cleared.signal()
                while !secondPhase.isStopped { __kk_gc_safepoint() }
                kk_gc_frame_exit(0, 0)
                finished.signal()
            }
            #expect(ready.wait(timeout: .now() + .seconds(5)) == .success)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) != runtimeNullSentinelInt)
            firstPhase.stop()
            #expect(cleared.wait(timeout: .now() + .seconds(5)) == .success)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
            secondPhase.stop()
            #expect(finished.wait(timeout: .now() + .seconds(5)) == .success)
        }
    }

    @Test func returnedAndThrownReferencesAreHandedOffToTheParentFrame() {
        withDummyTypeInfo { typeInfo in
            let result = Int(bitPattern: kk_alloc(16, typeInfo))
            let resultWeak = kk_weak_ref_create(result)
            kk_gc_shadow_push()
            kk_gc_frame_enter(nil, 0)
            kk_gc_frame_exit(result, 0)
            kk_gc_collect()
            #expect(kk_weak_ref_get_rooted(resultWeak, 0) != runtimeNullSentinelInt)
            kk_gc_shadow_set(0, 0)
            kk_gc_shadow_set(-1, 0)

            let thrown = Int(bitPattern: kk_alloc(16, typeInfo))
            let thrownWeak = kk_weak_ref_create(thrown)
            kk_gc_frame_enter(nil, 0)
            kk_gc_frame_exit(0, thrown)
            kk_gc_collect()
            #expect(kk_weak_ref_get_rooted(thrownWeak, 1) != runtimeNullSentinelInt)
            kk_gc_shadow_set(1, 0)
            kk_gc_shadow_set(-1, 0)
            kk_gc_shadow_pop(0, 0)
            kk_gc_collect()
            #expect(kk_weak_ref_get(resultWeak) == runtimeNullSentinelInt)
            #expect(kk_weak_ref_get(thrownWeak) == runtimeNullSentinelInt)
        }
    }

    @Test func outermostFrameExitKeepsTheReturnedReferenceAsPendingRoot() {
        withDummyTypeInfo { typeInfo in
            let result = Int(bitPattern: kk_alloc(16, typeInfo))
            let weak = kk_weak_ref_create(result)
            kk_gc_frame_enter(nil, 0)
            kk_gc_frame_exit(result, 0)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) != runtimeNullSentinelInt)
            kk_gc_shadow_push()
            kk_gc_shadow_set(-1, 0)
            kk_gc_shadow_pop(0, 0)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
        }
    }

    @Test func rootedChildUnderRootlessParentKeepsEarlierReturnPending() {
        withDummyTypeInfo { typeInfo in
            let first = Int(bitPattern: kk_alloc(16, typeInfo))
            let second = Int(bitPattern: kk_alloc(16, typeInfo))
            let firstWeak = kk_weak_ref_create(first)
            let secondWeak = kk_weak_ref_create(second)
            let slots = RootSlots(count: 1)
            kk_gc_shadow_push()
            kk_gc_frame_enter(slots.raw, slots.count)
            kk_gc_frame_exit(first, 0)
            kk_gc_frame_enter(slots.raw, slots.count)
            kk_gc_frame_exit(second, 0)
            kk_gc_collect()
            #expect(kk_weak_ref_get(firstWeak) != runtimeNullSentinelInt)
            #expect(kk_weak_ref_get(secondWeak) != runtimeNullSentinelInt)
            kk_gc_shadow_set(-1, 0)
            kk_gc_shadow_pop(0, 0)
            kk_gc_collect()
            #expect(kk_weak_ref_get(firstWeak) == runtimeNullSentinelInt)
            #expect(kk_weak_ref_get(secondWeak) == runtimeNullSentinelInt)
        }
    }

    @Test func tracedFrameOwnsItsLogicalStackTraceEntry() {
        let className = strdup("Traced")!
        let methodName = strdup("call")!
        let fileName = strdup("Traced.kt")!
        defer { free(className); free(methodName); free(fileName) }
        let classRaw = Int(bitPattern: className)
        let methodRaw = Int(bitPattern: methodName)
        let fileRaw = Int(bitPattern: fileName)
        let before = runtimeCurrentLogicalStackTrace().count
        kk_gc_frame_enter_traced(nil, 0, classRaw, methodRaw, fileRaw, 7)
        kk_gc_frame_enter(nil, 0)
        let inner = runtimeCurrentLogicalStackTrace()
        #expect(inner.count == before + 1)
        #expect(inner.first?.methodName == "call")
        #expect(inner.first?.line == 7)
        kk_gc_frame_exit(0, 0)
        #expect(runtimeCurrentLogicalStackTrace().count == before + 1)
        kk_gc_frame_exit(0, 0)
        #expect(runtimeCurrentLogicalStackTrace().count == before)
    }

    @Test func legacyAndFrameOwnedStackTraceEntriesKeepCallOrder() {
        let labels: [String] = ["Outer", "legacyMid", "Inner", "Mid.kt", "inner.kt", "outer"]
        let names: [UnsafeMutablePointer<CChar>] = labels.map { label in label.withCString { strdup($0)! } }
        defer { names.forEach { free($0) } }
        let raw = names.map { Int(bitPattern: $0) }
        let base = runtimeCurrentLogicalStackTrace().count
        kk_gc_frame_enter_traced(nil, 0, raw[0], raw[5], raw[4], 1)
        _ = kk_runtime_stack_trace_enter(raw[0], raw[1], raw[3], 2)
        kk_gc_shadow_push()
        kk_gc_frame_enter_traced(nil, 0, raw[2], raw[2], raw[4], 3)
        _ = kk_runtime_stack_trace_set_location(raw[4], 30)
        var trace = runtimeCurrentLogicalStackTrace()
        #expect(trace.count == base + 3)
        #expect(trace.prefix(3).map(\.methodName) == ["Inner", "legacyMid", "outer"])
        #expect(trace.first?.line == 30)
        kk_gc_frame_exit(0, 0)
        _ = kk_runtime_stack_trace_set_location(raw[3], 20)
        trace = runtimeCurrentLogicalStackTrace()
        #expect(trace.prefix(2).map(\.methodName) == ["legacyMid", "outer"])
        #expect(trace.first?.line == 20)
        kk_gc_shadow_pop(0, 0)
        _ = kk_runtime_stack_trace_exit()
        _ = kk_runtime_stack_trace_set_location(raw[4], 10)
        trace = runtimeCurrentLogicalStackTrace()
        #expect(trace.count == base + 1)
        #expect(trace.first?.line == 10)
        kk_gc_frame_exit(0, 0)
        #expect(runtimeCurrentLogicalStackTrace().count == base)
    }

    @Test func mergedAndLegacyFramesInterleaveWithBalancedDepth() {
        let observed = Observed()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            kk_gc_frame_enter(nil, 0)
            observed.depths.append(kk_gc_shadow_depth())
            kk_gc_shadow_push()
            kk_gc_frame_enter(nil, 0)
            observed.depths.append(kk_gc_shadow_depth())
            kk_gc_frame_exit(0, 0)
            kk_gc_shadow_pop(0, 0)
            observed.depths.append(kk_gc_shadow_depth())
            kk_gc_frame_exit(0, 0)
            observed.depths.append(kk_gc_shadow_depth())
            done.signal()
        }
        #expect(done.wait(timeout: .now() + .seconds(5)) == .success)
        #expect(observed.depths == [1, 3, 1, 0])
    }
}

private final class ObservedDepths: @unchecked Sendable {
    var afterPush = 0
    var afterPop = 0
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeGCShadowFrameReuseTests {
    @Test func enrolledFrameReuseKeepsOuterSlotRootedAndBalancesDepth() {
        withDummyTypeInfo { typeInfo in
            let object = Int(bitPattern: kk_alloc(16, typeInfo))
            let weak = kk_weak_ref_create(object)
            let flag = PollFlag()
            let ready = DispatchSemaphore(value: 0)
            let release = DispatchSemaphore(value: 0)
            let finished = DispatchSemaphore(value: 0)
            let observed = ObservedDepths()

            DispatchQueue.global().async {
                __kk_gc_mutator_enter()
                kk_gc_shadow_push()
                kk_gc_shadow_set(0, object)
                for round in 0 ..< 20 {
                    for depth in 0 ..< 150 {
                        kk_gc_shadow_push()
                        kk_gc_shadow_set(0, depth)
                    }
                    if round == 0 { observed.afterPush = kk_gc_shadow_depth() }
                    for depth in 0 ..< 150 {
                        kk_gc_shadow_pop(depth, 0)
                        kk_gc_shadow_set(-1, depth)
                    }
                }
                observed.afterPop = kk_gc_shadow_depth()
                ready.signal()
                while !flag.isStopped { __kk_gc_safepoint() }
                release.wait()
                kk_gc_shadow_pop(0, 0)
                __kk_gc_mutator_leave()
                finished.signal()
            }
            #expect(ready.wait(timeout: .now() + .seconds(5)) == .success)
            kk_gc_collect()
            flag.stop()
            #expect(observed.afterPush == 151)
            #expect(observed.afterPop == 1)
            #expect(kk_weak_ref_get(weak) != runtimeNullSentinelInt)
            release.signal()
            #expect(finished.wait(timeout: .now() + .seconds(5)) == .success)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
        }
    }

    @Test func reusedFrameDoesNotKeepPreviousCallSlotsAlive() {
        withDummyTypeInfo { typeInfo in
            let object = Int(bitPattern: kk_alloc(16, typeInfo))
            let weak = kk_weak_ref_create(object)
            let flag = PollFlag()
            let ready = DispatchSemaphore(value: 0)
            let release = DispatchSemaphore(value: 0)
            let finished = DispatchSemaphore(value: 0)

            DispatchQueue.global().async {
                __kk_gc_mutator_enter()
                kk_gc_shadow_push()
                kk_gc_shadow_push()
                kk_gc_shadow_set(0, object)
                kk_gc_shadow_pop(0, 0)
                kk_gc_shadow_push()
                kk_gc_shadow_set(1, 7)
                ready.signal()
                while !flag.isStopped { __kk_gc_safepoint() }
                release.wait()
                kk_gc_shadow_pop(0, 0)
                kk_gc_shadow_pop(0, 0)
                __kk_gc_mutator_leave()
                finished.signal()
            }
            #expect(ready.wait(timeout: .now() + .seconds(5)) == .success)
            kk_gc_collect()
            flag.stop()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
            release.signal()
            #expect(finished.wait(timeout: .now() + .seconds(5)) == .success)
        }
    }
}

#if canImport(Testing)
/// A process-global runtime reset must not invalidate handles of boxes the
/// runtime still retains. Swift Testing suites share one process, so an
/// isolation reset from one suite used to clear `objectPointers` while another
/// suite still owned live range / array / string handles, and the next use of
/// such a handle aborted the whole test process with a KSWIFTK-RUNTIME-0001
/// invalid-handle panic (`__kk_range_random`, `kk_native_byteArray_getLongAt`,
/// `runtimeStringUTF16CodeUnits`).
@Suite(.serialized, .runtimeIsolation(.all))
struct RuntimeHandleResolutionResetTests {
    @Test
    func testRangeHandleStaysUsableAcrossGCReset() {
        let range = kk_op_rangeTo(1, 5)

        #expect(kk_runtime_reset_gc())

        #expect(runtimeRangeBox(from: range) != nil)
        var thrown = 0
        let value = __kk_range_random(range, &thrown)
        #expect(thrown == 0)
        #expect((1...5).contains(value))
    }

    @Test
    func testArrayHandleStaysUsableAcrossGCReset() {
        let array = kk_array_new(8)
        for index in 0..<8 {
            _ = kk_array_set(array, index, index + 1, nil)
        }

        #expect(kk_runtime_reset_gc())

        #expect(runtimeArrayBox(from: array) != nil)
        #expect(kk_native_byteArray_getLongAt(array, 0) == 0x0807_0605_0403_0201)
    }

    @Test
    func testStringHandleStaysUsableAcrossGCReset() {
        let string = makeString("ab")

        #expect(kk_runtime_reset_gc())

        #expect(runtimeStringFromRaw(string) == "ab")
        #expect(runtimeStringUTF16CodeUnits(string) == Array("ab".utf16))
    }

    /// A full reset releases the boxes it owns (KClass cache, thread locals), so
    /// their handles must stop resolving instead of pointing at freed memory.
    @Test
    func testResetDropsRegistrationOfBoxesItReleases() {
        let threadLocal = __kk_thread_local_new()
        let kClass = __kk_kclass_create(0x1234_5678, makeString("Sample"))
        #expect(runtimeIsObjectPointerRaw(threadLocal))
        #expect(runtimeIsObjectPointerRaw(kClass))

        #expect(runtimeTryForceReset())

        #expect(!runtimeIsObjectPointerRaw(threadLocal))
        #expect(!runtimeIsObjectPointerRaw(kClass))
    }

    @Test
    func testValueStateResetsClearAllTablesAndKeepOtherLiveHandles() {
        let first = __kk_thread_local_new()
        let second = __kk_thread_local_new()
        _ = __kk_thread_local_store(first, 42)
        _ = __kk_thread_local_store(second, runtimeNullSentinelInt)
        runtimeStorage.withThreadLocalLock { state in
            #expect(state.threadLocalBoxes.contains(UInt(bitPattern: first)))
            #expect(state.threadLocalBoxes.contains(UInt(bitPattern: second)))
            #expect(!state.threadLocalValues.isEmpty)
            #expect(!state.threadLocalReceiversByOwner.isEmpty)
        }

        let callback: @convention(c) (UnsafeMutablePointer<Int>?) -> Int = { _ in 1 }
        let body = unsafeBitCast(callback, to: Int.self)
        let callable = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: body, closureRaw: 0, arity: 0))
        _ = kk_callable_ref_tag_kfunction(callable, makeString("reset"), makeString("kotlin.Int"), 0, 0)
        __kk_function_value_set_callable_ref_identity(callable, body, runtimeNullSentinelInt, 0, 0, 0)
        __kk_callable_adapter_set_identity(callable, 0, body, runtimeNullSentinelInt, 0, 0, 0)
        _ = kk_function_value_tag_arity(callable, 0)
        __kk_function_set_description(callable, makeString("reset description"), 0)
        __kk_function_set_enclosing_class(callable, makeString("ResetOwner"))
        runtimeStorage.withDelegateLock { state in
            #expect(state.callableRefMetadataByValue[callable] != nil)
            #expect(state.functionValueCallableRefIdentityByValue[callable] != nil)
            #expect(state.callableAdapterIdentityByValue[callable] != nil)
            #expect(state.functionTypePayloadByValue[callable] == 0)
            #expect(state.functionDescriptionsByValue[callable] == "reset description")
            #expect(state.functionEnclosingClassNamesByPointer[body] == "ResetOwner")
        }

        for _ in 0..<2 {
            kk_runtime_reset_thread_local()
            kk_runtime_reset_delegate()
            runtimeStorage.withThreadLocalLock { state in
                #expect(state.threadLocalBoxes.isEmpty)
                #expect(state.threadLocalValues.isEmpty)
                #expect(state.threadLocalReceiversByOwner.isEmpty)
            }
            runtimeStorage.withDelegateLock { state in
                #expect(state.callableRefMetadataByValue.isEmpty)
                #expect(state.functionValueCallableRefIdentityByValue.isEmpty)
                #expect(state.callableAdapterIdentityByValue.isEmpty)
                #expect(state.functionTypePayloadByValue.isEmpty)
                #expect(state.functionDescriptionsByValue.isEmpty)
                #expect(state.functionEnclosingClassNamesByPointer.isEmpty)
            }
            #expect(!runtimeIsObjectPointerRaw(first))
            #expect(!runtimeIsObjectPointerRaw(second))
            #expect(runtimeIsObjectPointerRaw(callable))
        }
    }

    /// Handles created concurrently with repeated resets must all stay usable:
    /// this is the shape of the CI flake, where one suite reset global state
    /// while another suite was resolving its own freshly created handles.
    @Test
    func testHandlesStayUsableWhileAnotherThreadResetsGlobalState() {
        let resetsFinished = DispatchSemaphore(value: 0)
        let successfulReset = DispatchSemaphore(value: 0)
        let startResets = DispatchSemaphore(value: 0)
        let firstRange = kk_op_rangeTo(1, 5)
        DispatchQueue.global(qos: .userInitiated).async {
            startResets.wait()
            for _ in 0..<500 {
                if kk_runtime_reset_gc() { successfulReset.signal() }
            }
            resetsFinished.signal()
        }
        startResets.signal()
        #expect(successfulReset.wait(timeout: .now() + 5) == .success)
        #expect(runtimeRangeBox(from: firstRange) != nil)

        for _ in 0..<500 {
            let range = kk_op_rangeTo(1, 5)
            var thrown = 0
            let value = __kk_range_random(range, &thrown)
            #expect(thrown == 0)
            #expect((1...5).contains(value))

            let string = makeString("xy")
            #expect(runtimeStringUTF16CodeUnits(string) == Array("xy".utf16))
        }

        #expect(resetsFinished.wait(timeout: .now() + 60) == .success)
    }

    private func makeString(_ value: String) -> Int {
        registerRuntimeObject(RuntimeStringBox(value))
    }

    private func runtimeIsObjectPointerRaw(_ raw: Int) -> Bool {
        guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else {
            return false
        }
        return runtimeIsObjectPointer(ptr)
    }
}
#endif
