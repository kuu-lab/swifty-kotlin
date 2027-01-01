import Foundation
@testable import Runtime
import Testing

private let nativeConcurrentTopLevelJob: @convention(c) (Int) -> Int = { value in
    value + 7
}

@Suite(.runtimeIsolation(.gcAndThreadLocal))
struct RuntimeNativeConcurrentTopLevelTests {
    @Test
    func detachedGraphBridgeRoundTripsTheManagedReference() {
        let value = registerRuntimeObject(RuntimeStringBox("graph"))
        let token = __kk_native_concurrent_detach_object_graph(0, value)

        #expect(token == value)
        #expect(__kk_native_concurrent_attach_object_graph(token) == value)
    }

    @Test
    func liveHandleCastsPreserveNilWrongKindAndFutureState() {
        let wrongKind = registerRuntimeObject(RuntimeStringBox("not a worker or future"))
        // Genuine live callback entries; the nil/wrong-kind worker guard must
        // reject before admitting either callback.
        let producer: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, thrown in
            thrown?.pointee = 0
            return 21
        }
        let job: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, value, thrown in
            thrown?.pointee = 0
            return value * 2
        }
        let producerRaw = unsafeBitCast(producer, to: Int.self)
        let jobRaw = unsafeBitCast(job, to: Int.self)
        for handle in [0, wrongKind] {
            #expect(kk_worker_execute(handle, 0, producerRaw, 0, jobRaw, 0) == 0)
            #expect(kk_worker_request_termination(handle, 1) == 0)
            #expect(kk_worker_is_terminated(handle) == 1)
            #expect(kk_worker_name(handle) == 0)
            #expect(kk_future_is_ready(handle) == 0)
            #expect(kk_future_getState(handle) == 0)
            #expect(__kk_native_concurrent_wait_worker_termination(handle) == 0)
            #expect(kk_worker_process_queue(handle) == 0)
            #expect(kk_worker_park(handle, 0, 0) == 0)
            #expect(kk_worker_platform_thread_id(handle) == 0)
            #expect(kk_worker_execute_after(handle, 0, 0, 0) == 0)
        }

        let future = kk_future_new()
        #expect(kk_future_is_ready(future) == 0)
        #expect(kk_future_getState(future) == 1)
        _ = kk_future_complete(future, 42)
        #expect(kk_future_is_ready(future) == 1)
        #expect(kk_future_getState(future) == 2)
        #expect(kk_future_consume(future) == 42)
        #expect(kk_future_is_ready(future) == 1)
        #expect(kk_future_getState(future) == 0)
    }

    @Test
    func consumeFutureBridgeIsOneShot() {
        let future = kk_future_new()
        _ = kk_future_complete(future, 42)

        #expect(__kk_native_concurrent_consume_future(future) == 42)
        #expect(__kk_native_concurrent_consume_future(future) == 0)
    }

    @Test
    func executeImplBridgeRunsTheJobOnTheWorker() {
        let worker = __kk_native_concurrent_start_worker(1, 0)
        defer { _ = __kk_native_concurrent_terminate_worker(worker) }
        let address = unsafeBitCast(nativeConcurrentTopLevelJob, to: Int.self)
        let job = kk_cpointer_new(address)

        let future = __kk_native_concurrent_execute_impl(worker, 0, 35, job)

        #expect(future != 0)
        #expect(kk_future_result(future) == 42)
    }

    @Test
    func waitForMultipleFuturesReturnsOnlyConsumableFutures() throws {
        let pending = kk_future_new()
        let ready = kk_future_new()
        _ = kk_future_complete(ready, 9)
        let futures = registerRuntimeObject(RuntimeListBox(elements: [pending, ready]))

        let result = __kk_native_concurrent_wait_for_multiple_futures(futures, 25)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: result))
        let set = try #require(tryCast(pointer, to: RuntimeSetBox.self))

        #expect(set.elements == [ready])

        _ = __kk_native_concurrent_consume_future(ready)
        let afterConsume = __kk_native_concurrent_wait_for_multiple_futures(futures, 0)
        let afterConsumePointer = try #require(UnsafeMutableRawPointer(bitPattern: afterConsume))
        let emptySet = try #require(tryCast(afterConsumePointer, to: RuntimeSetBox.self))
        #expect(emptySet.elements.isEmpty)
    }

    @Test
    func waitForMultipleFuturesAcceptsBoxedValueClassElements() throws {
        let pending = kk_future_new()
        let ready = kk_future_new()
        _ = kk_future_complete(ready, 9)
        let futureTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.native.concurrent.Future"))
        let boxedPending = kk_tag_value_class_box(kk_box_int(pending), futureTypeID)
        let boxedReady = kk_tag_value_class_box(kk_box_int(ready), futureTypeID)
        let futures = registerRuntimeObject(RuntimeListBox(elements: [boxedPending, boxedReady]))

        let result = __kk_native_concurrent_wait_for_multiple_futures(futures, 25)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: result))
        let set = try #require(tryCast(pointer, to: RuntimeSetBox.self))

        #expect(set.elements == [boxedReady])
    }

    @Test
    func waitForMultipleFuturesDeduplicatesRepeatedFutureElements() throws {
        let ready = kk_future_new()
        _ = kk_future_complete(ready, 9)
        let futureTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.native.concurrent.Future"))
        let boxedReadyA = kk_value_class_box(ready, futureTypeID)
        let boxedReadyB = kk_value_class_box(ready, futureTypeID)
        let futures = registerRuntimeObject(RuntimeListBox(elements: [boxedReadyA, boxedReadyB]))

        let result = __kk_native_concurrent_wait_for_multiple_futures(futures, 25)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: result))
        let set = try #require(tryCast(pointer, to: RuntimeSetBox.self))

        #expect(set.elements == [boxedReadyA])
    }

    @Test
    func workerIDsRemainStableAcrossActiveRegistryRemoval() {
        let first = __kk_native_concurrent_start_worker(1, 0)
        let second = __kk_native_concurrent_start_worker(1, 0)
        defer {
            _ = __kk_native_concurrent_terminate_worker(second)
            _ = __kk_native_concurrent_wait_worker_termination(second)
        }
        #expect(first != 0)
        #expect(second != 0)
        #expect(first != second)
        let firstID = kk_worker_id(first)
        let secondID = kk_worker_id(second)
        #expect(firstID > 0)
        #expect(secondID > 0)
        #expect(firstID != secondID)
        #expect(kk_worker_id(first) == firstID)
        #expect(kk_worker_id(second) == secondID)
        let firstPointer = kk_cpointer_new(firstID)
        let secondPointer = kk_cpointer_new(secondID)
        #expect(__kk_native_concurrent_worker_from_cpointer(firstPointer) == first)
        #expect(__kk_native_concurrent_worker_from_cpointer(secondPointer) == second)

        _ = __kk_native_concurrent_terminate_worker(first)
        _ = __kk_native_concurrent_wait_worker_termination(first)
        #expect(kk_worker_id(first) == firstID)
        #expect(kk_worker_id(second) == secondID)
        #expect(__kk_native_concurrent_worker_from_cpointer(firstPointer) == 0)
        #expect(__kk_native_concurrent_worker_from_cpointer(secondPointer) == second)
    }

    @Test
    func workerLifecycleBridgesTerminateAndWait() {
        let name = registerRuntimeObject(RuntimeStringBox("top-level-worker"))
        let worker = __kk_native_concurrent_start_worker(1, name)
        #expect(worker != 0)
        #expect(kk_worker_is_terminated(worker) == 0)

        _ = __kk_native_concurrent_terminate_worker(worker)
        _ = __kk_native_concurrent_wait_worker_termination(worker)

        #expect(kk_worker_is_terminated(worker) == 1)
    }
}

import Dispatch
import Foundation
@testable import Runtime
import Testing

private func withThreadLocalTestTypeInfo(
    fieldOffsets: [UInt32],
    body: (UnsafePointer<KTypeInfo>) -> Void
) {
    let typeName = Array("ThreadLocal.Test.Type\0".utf8).map(CChar.init)
    let offsetStorage = fieldOffsets.isEmpty ? [UInt32(0)] : fieldOffsets
    var emptyVtableEntry = UnsafeRawPointer(bitPattern: 0x1)!

    typeName.withUnsafeBufferPointer { nameBuffer in
        offsetStorage.withUnsafeBufferPointer { offsetBuffer in
            withUnsafePointer(to: &emptyVtableEntry) { vtablePointer in
                var typeInfo = KTypeInfo(
                    fqName: nameBuffer.baseAddress!,
                    instanceSize: 0,
                    fieldCount: UInt32(fieldOffsets.count),
                    fieldOffsets: offsetBuffer.baseAddress!,
                    vtableSize: 0,
                    vtable: vtablePointer,
                    itable: nil,
                    gcDescriptor: nil
                )
                withUnsafePointer(to: &typeInfo, body)
            }
        }
    }
}

private func withThreadLocalDummyTypeInfo(_ body: (UnsafeRawPointer) -> Void) {
    withThreadLocalTestTypeInfo(fieldOffsets: []) { typeInfoPtr in
        body(UnsafeRawPointer(typeInfoPtr))
    }
}

private final class ThreadLocalBackgroundValueBox: @unchecked Sendable {
    let pointer = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    init() { pointer.initialize(to: -1) }
    deinit {
        pointer.deinitialize(count: 1)
        pointer.deallocate()
    }
}

// These contexts contain only inert test identities and scalar values. They
// exercise production transitions without touching the singleton or test gate.
@Suite
struct RuntimeThreadLocalStateContextTests {
    @Test(arguments: [0, 42, runtimeNullSentinelInt])
    func independentContextsKeepSameKeysAndOwnerRetirementSeparate(value: Int) {
        let firstOwner = NSObject()
        let secondOwner = NSObject()
        let owner = ObjectIdentifier(firstOwner)
        let otherOwner = ObjectIdentifier(secondOwner)
        withExtendedLifetime((firstOwner, secondOwner)) {
            var first = ThreadLocalState()
            var second = ThreadLocalState()
            let receiver: UInt = 1
            let otherReceiver: UInt = 2

            #expect(first.value(receiver: receiver, owner: owner) == nil)
            first.store(receiver: receiver, owner: owner, value: value)
            first.store(receiver: receiver, owner: otherOwner, value: 17)
            first.store(receiver: otherReceiver, owner: owner, value: 23)
            second.store(receiver: receiver, owner: owner, value: 101)
            second.store(receiver: otherReceiver, owner: owner, value: 102)
            #expect(first.value(receiver: receiver, owner: owner) == value)
            #expect(second.value(receiver: receiver, owner: owner) == 101)
            #expect(first.threadLocalReceiversByOwner[owner] == Set([receiver, otherReceiver]))

            first.store(receiver: otherReceiver, owner: owner, value: 24)
            #expect(first.value(receiver: otherReceiver, owner: owner) == 24)
            for _ in 0..<2 { first.remove(receiver: otherReceiver, owner: owner) }
            #expect(first.threadLocalValues[otherReceiver] == nil)
            #expect(first.threadLocalReceiversByOwner[owner] == Set([receiver]))
            #expect(second.value(receiver: otherReceiver, owner: owner) == 102)

            for _ in 0..<2 { first.retireOwner(owner) }
            #expect(first.value(receiver: receiver, owner: owner) == nil)
            #expect(first.value(receiver: receiver, owner: otherOwner) == 17)
            #expect(first.threadLocalReceiversByOwner[owner] == nil)
            #expect(first.threadLocalReceiversByOwner[otherOwner] == Set([receiver]))
            #expect(second.value(receiver: receiver, owner: owner) == 101)
            #expect(second.threadLocalReceiversByOwner[owner] == Set([receiver, otherReceiver]))

            first.remove(receiver: receiver, owner: otherOwner)
            #expect(first.threadLocalValues.isEmpty && first.threadLocalReceiversByOwner.isEmpty)
            second.retireOwner(owner)
            #expect(second.threadLocalValues.isEmpty && second.threadLocalReceiversByOwner.isEmpty)
        }
    }
}

@Suite(.runtimeIsolation(.gcAndThreadLocal))
struct RuntimeThreadLocalTests {
    @Test func removeClearsCurrentThreadValue() {
        let receiver = __kk_thread_local_new()
        _ = __kk_thread_local_store(receiver, 42)
        #expect(__kk_thread_local_has_value(receiver) == 1)
        #expect(__kk_thread_local_remove(receiver) == 0)
        #expect(__kk_thread_local_has_value(receiver) == 0)
        #expect(__kk_thread_local_value(receiver) == runtimeNullSentinelInt)
    }

    @Test func repeatedRemovalKeepsOtherReceiverAndCleansBothIndexes() throws {
        let first = __kk_thread_local_new()
        let second = __kk_thread_local_new()
        let firstKey = UInt(bitPattern: first)
        let secondKey = UInt(bitPattern: second)
        _ = __kk_thread_local_store(first, 100)
        _ = __kk_thread_local_store(second, 200)
        let owner = try #require(runtimeStorage.withThreadLocalLock { state in
            state.threadLocalValues[firstKey]?.keys.first
        })
        for _ in 0..<2 {
            #expect(__kk_thread_local_remove(first) == 0)
            #expect(__kk_thread_local_has_value(first) == 0)
            #expect(__kk_thread_local_value(first) == runtimeNullSentinelInt)
            #expect(__kk_thread_local_value(second) == 200)
            runtimeStorage.withThreadLocalLock { state in
                #expect(state.threadLocalValues[firstKey] == nil)
                #expect(state.threadLocalValues[secondKey]?[owner] == 200)
                #expect(state.threadLocalReceiversByOwner[owner]?.contains(firstKey) == false)
                #expect(state.threadLocalReceiversByOwner[owner]?.contains(secondKey) == true)
            }
        }
        #expect(__kk_thread_local_remove(second) == 0)
        runtimeStorage.withThreadLocalLock { state in
            #expect(state.threadLocalValues[firstKey] == nil)
            #expect(state.threadLocalValues[secondKey] == nil)
            #expect(state.threadLocalReceiversByOwner[owner] == nil)
        }
    }

    @Test func removingValueReleasesItsGCRoot() {
        withThreadLocalDummyTypeInfo { info in
            let object = kk_alloc(16, info)
            let receiver = __kk_thread_local_new()
            let weak = kk_weak_ref_create(Int(bitPattern: object))
            _ = __kk_thread_local_store(receiver, Int(bitPattern: object))
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) != runtimeNullSentinelInt)
            _ = __kk_thread_local_remove(receiver)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
        }
    }

    @Test(arguments: [0, 42, runtimeNullSentinelInt])
    func storageDistinguishesUninitializedFromStoredValues(value: Int) {
        let receiver = __kk_thread_local_new()
        #expect(__kk_thread_local_has_value(receiver) == 0)
        #expect(__kk_thread_local_value(receiver) == runtimeNullSentinelInt)
        #expect(__kk_thread_local_store(receiver, value) == 0)
        #expect(__kk_thread_local_has_value(receiver) == 1)
        #expect(__kk_thread_local_value(receiver) == value)
    }

    @Test func storageIsThreadLocalAndInstanceLocal() {
        let receiver = __kk_thread_local_new()
        let other = __kk_thread_local_new()
        _ = __kk_thread_local_store(receiver, 12)
        #expect(__kk_thread_local_has_value(other) == 0)
        let background = ThreadLocalBackgroundValueBox()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            if __kk_thread_local_has_value(receiver) == 0 {
                _ = __kk_thread_local_store(receiver, 24)
                background.pointer.pointee = __kk_thread_local_value(receiver)
                _ = __kk_thread_local_remove(receiver)
                if __kk_thread_local_has_value(receiver) != 0 {
                    background.pointer.pointee = -2
                }
            }
            done.signal()
        }
        done.wait()
        #expect(background.pointer.pointee == 24)
        #expect(__kk_thread_local_value(receiver) == 12)
    }

    @Test func storedObjectRemainsRootedAcrossGC() {
        withThreadLocalDummyTypeInfo { info in
            let object = kk_alloc(16, info)
            let receiver = __kk_thread_local_new()
            _ = __kk_thread_local_store(receiver, Int(bitPattern: object))
            #expect(kk_runtime_heap_object_count() == 1)
            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 1)
            #expect(__kk_thread_local_value(receiver) == Int(bitPattern: object))
        }
    }

    @Test func threadExitDropsOnlyThatThreadsRoots() {
        withThreadLocalDummyTypeInfo { info in
            let mainObject = kk_alloc(16, info)
            let workerObject = kk_alloc(16, info)
            let mainRaw = Int(bitPattern: mainObject)
            let workerRaw = Int(bitPattern: workerObject)
            let mainWeak = kk_weak_ref_create(mainRaw)
            let workerWeak = kk_weak_ref_create(workerRaw)
            let first = __kk_thread_local_new()
            let second = __kk_thread_local_new()
            _ = __kk_thread_local_store(first, mainRaw)
            let ready = DispatchSemaphore(value: 0)
            let allowExit = DispatchSemaphore(value: 0)
            let thread = Thread {
                _ = __kk_thread_local_store(first, workerRaw)
                _ = __kk_thread_local_store(second, workerRaw)
                ready.signal()
                allowExit.wait()
            }
            thread.start()
            let didStart = ready.wait(timeout: .now() + 3) == .success
            #expect(didStart)
            guard didStart else {
                allowExit.signal()
                while !thread.isFinished { Thread.sleep(forTimeInterval: 0.005) }
                return
            }
            kk_gc_collect()
            #expect(kk_weak_ref_get(mainWeak) != runtimeNullSentinelInt)
            #expect(kk_weak_ref_get(workerWeak) != runtimeNullSentinelInt)
            allowExit.signal()

            let deadline = Date(timeIntervalSinceNow: 3)
            var cleaned = false
            while Date() < deadline {
                cleaned = thread.isFinished && runtimeStorage.withThreadLocalLock { state in
                    state.threadLocalValues[UInt(bitPattern: first)]?.count == 1
                        && state.threadLocalValues[UInt(bitPattern: second)] == nil
                }
                if cleaned { break }
                Thread.sleep(forTimeInterval: 0.005)
            }
            #expect(cleaned)
            // Do not reset test isolation while a worker can still use it.
            while !thread.isFinished { Thread.sleep(forTimeInterval: 0.005) }
            if cleaned {
                kk_gc_collect()
                #expect(kk_weak_ref_get(workerWeak) == runtimeNullSentinelInt)
                #expect(kk_weak_ref_get(mainWeak) != runtimeNullSentinelInt)
                #expect(__kk_thread_local_value(first) == mainRaw)
                _ = __kk_thread_local_remove(first)
                kk_gc_collect()
                #expect(kk_weak_ref_get(mainWeak) == runtimeNullSentinelInt)
            }
        }
    }

    @Test func concurrentCollectionPreservesPublishedThreadLocalValue() {
        withThreadLocalDummyTypeInfo { info in
            let object = kk_alloc(16, info)
            let receiver = __kk_thread_local_new()
            let weak = kk_weak_ref_create(Int(bitPattern: object))
            let root = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 1)
            root.initialize(to: object)
            kk_register_global_root(root)
            let started = DispatchSemaphore(value: 0)
            let stop = DispatchSemaphore(value: 0)
            let finished = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                started.signal()
                while stop.wait(timeout: .now()) == .timedOut {
                    kk_gc_collect()
                }
                finished.signal()
            }
            started.wait()
            _ = __kk_thread_local_store(receiver, Int(bitPattern: object))
            kk_unregister_global_root(root)
            for _ in 0..<100 { kk_gc_collect() }
            stop.signal()
            finished.wait()
            #expect(kk_weak_ref_get(weak) != runtimeNullSentinelInt)
            _ = __kk_thread_local_remove(receiver)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
            root.deinitialize(count: 1)
            root.deallocate()
        }
    }
}

#if canImport(Testing)
extension RuntimeThreadLocalTests {
    @Test func ignoresNonThreadLocalHandlesWithoutChangingStoredValues() {
        let receiver = __kk_thread_local_new()
        _ = __kk_thread_local_store(receiver, 42)
        let unrelated = registerRuntimeObject(RuntimeListBox(elements: []))
        for invalid in [0, unrelated] {
            _ = __kk_thread_local_store(invalid, 7)
            #expect(__kk_thread_local_has_value(invalid) == 0)
            #expect(__kk_thread_local_value(invalid) == runtimeNullSentinelInt)
            _ = __kk_thread_local_remove(invalid)
        }
        #expect(__kk_thread_local_value(receiver) == 42)
    }
}
#endif
