import Dispatch
import Foundation
import RuntimeCAtomics
import Testing
@testable import Runtime

private final class RuntimeHandleReleaseProbe: @unchecked Sendable {
    let value: Int
    private let deinitialized: DispatchSemaphore

    init(value: Int, deinitialized: DispatchSemaphore) {
        self.value = value
        self.deinitialized = deinitialized
    }

    deinit {
        // A final release under the nonrecursive GC lock would deadlock.
        runtimeStorage.withGCLock { _ in }
        deinitialized.signal()
    }
}

@Suite(.serialized, .runtimeIsolation(.all))
struct RuntimeObjectOwnershipTests {
    @Test
    func releaseRemovesHandleBeforeDroppingARCReference() {
        let object = kk_object_new(2, 503)
        _ = kk_object_register_vtable_method(object, 0, 0x1234)

        #expect(runtimeIsRegisteredObject(object))
        #expect(kk_object_type_id(object) == 503)
        #expect(kk_object_release(object) == 1)

        #expect(!runtimeIsRegisteredObject(object))
        #expect(runtimeObjectTypeID(rawValue: object) == nil)
        #expect(kk_object_release(object) == 0)

        // Both canonical resolvers must keep a returned object alive after its
        // registry owner is released. Failed casts must not leak a retain.
        let deinitialized = DispatchSemaphore(value: 0)
        let retainedRaw = registerRuntimeObject(RuntimeHandleReleaseProbe(
            value: 7, deinitialized: deinitialized
        ))
        var typed = resolveRuntimeHandle(retainedRaw, as: RuntimeHandleReleaseProbe.self)
        var untyped = resolveRuntimeObjectHandle(retainedRaw)
        #expect(typed?.value == 7)
        #expect((untyped as? RuntimeHandleReleaseProbe) === typed)
        #expect(resolveRuntimeHandle(retainedRaw, as: RuntimeArrayBox.self) == nil)
        #expect(kk_object_release(retainedRaw) == 1)
        #expect(resolveRuntimeObjectHandle(retainedRaw) == nil)
        #expect(typed?.value == 7)
        typed = nil
        withExtendedLifetime(untyped) {
            #expect(deinitialized.wait(timeout: .now()) == .timedOut)
        }
        untyped = nil
        #expect(deinitialized.wait(timeout: .now() + 3) == .success)

        // Low bits on primitive handles are tags, not the ARC object address.
        // A value outside the identity cache gives this control one real owner.
        let tagged = kk_box_int(20_000)
        var primitive = resolveRuntimeObjectHandle(tagged) as? RuntimeIntBox
        #expect(primitive?.value == 20_000)
        #expect(resolveRuntimeHandle(tagged, as: RuntimeHandleReleaseProbe.self) == nil)
        #expect(kk_object_release(tagged) == 1)
        #expect(primitive?.value == 20_000)
        #expect(resolveRuntimeObjectHandle(tagged) == nil)
        primitive = nil

        // Use the real atomic kernel as well: removal of its external owner
        // must not free storage while an already resolved operation holds it.
        let atomicRaw = kk_atomic_ref_create(17)
        var atomic = resolveRuntimeHandle(atomicRaw, as: AtomicRefBox.self)
        #expect(kk_object_release(atomicRaw) == 1)
        atomic?.store(23)
        #expect(atomic?.load() == 23)
        #expect(resolveRuntimeHandle(atomicRaw, as: AtomicRefBox.self) == nil)
        atomic = nil

        // Race registry release against each real canonical resolver. A valid
        // result or nil is allowed; retaining a freed pointer is never allowed.
        // This is a bounded race regression, not a scheduler-fairness proof.
        let baseline = runtimeObjectPointerCount()
        for value in 0 ..< 256 {
            let finalized = DispatchSemaphore(value: 0)
            let raw = registerRuntimeObject(RuntimeHandleReleaseProbe(
                value: value, deinitialized: finalized
            ))
            let ready = DispatchSemaphore(value: 0)
            let start = DispatchSemaphore(value: 0)
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global().async {
                defer { group.leave() }
                ready.signal()
                #expect(start.wait(timeout: .now() + 3) == .success)
                #expect(kk_object_release(raw) == 1)
            }
            #expect(ready.wait(timeout: .now() + 3) == .success)
            start.signal()
            var resolved: AnyObject?
            if value.isMultiple(of: 2) {
                resolved = resolveRuntimeHandle(raw, as: RuntimeHandleReleaseProbe.self)
            } else {
                resolved = resolveRuntimeObjectHandle(raw)
            }
            if let probe = resolved as? RuntimeHandleReleaseProbe {
                #expect(probe.value == value)
            }
            let completed = group.wait(timeout: .now() + 3) == .success
            #expect(completed)
            // Do not reset runtime isolation under an undrained worker. The
            // existing outer finite gate watchdog handles a genuine deadlock.
            if !completed { group.wait() }
            #expect(resolveRuntimeHandle(raw, as: RuntimeHandleReleaseProbe.self) == nil)
            #expect(resolveRuntimeObjectHandle(raw) == nil)
            #expect(kk_object_release(raw) == 0)
            resolved = nil
            #expect(finalized.wait(timeout: .now() + 3) == .success)
        }
        #expect(runtimeObjectPointerCount() == baseline)
    }

    @Test
    func releaseDoesNotBreakPinnedObjectOwnership() {
        let object = kk_box_int(7)
        let pinned = kk_pin_object(object)

        #expect(kk_object_release(object) == 0)
        #expect(kk_pinned_get(pinned) == object)
        #expect(kk_unpin_object(pinned) == object)
        #expect(kk_object_release(object) == 1)
    }

    @Test
    func pinnedGetKeepsRegisteredTypeAndNullAdmission() throws {
        let object = registerRuntimeObject(RuntimeStringBox("pinned value"))
        let wrong = registerRuntimeObject(RuntimeStringBox("not a pin"))
        let tagged = kk_box_int(12_345)
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))
        defer {
            _ = runtimeReleaseObject(tagged)
            _ = runtimeReleaseObject(wrong)
            _ = runtimeReleaseObject(object)
        }
        let pin = kk_pin_object(object)
        defer { _ = kk_unpin_object(pin) }
        #expect(kk_pinned_get(pin) == object)
        for raw in [0, runtimeNullSentinelInt, wrong, tagged] {
            #expect(kk_pinned_get(raw) == 0)
        }
        #expect(kk_pinned_get(pin) == object)
        #expect(runtimeStringFromRaw(object) == "pinned value")
    }

    @Test
    func releasingCachedBoxesDoesNotLeaveStaleHandles() {
        let primitive = kk_box_int(7)
        #expect(kk_box_int(7) == primitive)
        #expect(kk_object_release(primitive) == 1)
        let replacement = kk_box_int(7)
        #expect(kk_unbox_int(replacement) == 7)
        #expect(kk_object_release(replacement) == 1)

        let entry = kk_enum_box_ordinal(3, 0, 91_903)
        #expect(kk_enum_box_ordinal(3, 0, 91_903) == entry)
        #expect(kk_object_release(entry) == 1)
        let replacementEntry = kk_enum_box_ordinal(3, 0, 91_903)
        #expect(kk_unbox_int(replacementEntry) == 3)
        #expect(kk_object_release(replacementEntry) == 1)
    }

    @Test
    func borrowedSentinelsAreNotPassedToARCRelease() {
        let suspended = Int(bitPattern: kk_coroutine_suspended())
        let flowStopped = __kk_flow_stopped()
        let nonCancellable = kk_non_cancellable_instance()

        #expect(kk_object_release(suspended) == 0)
        #expect(kk_object_release(flowStopped) == 0)
        #expect(kk_object_release(nonCancellable) == 0)
    }

    @Test
    func boxedAllocationLoopKeepsRegistryAndResidentMemoryBounded() {
        let baselineObjectCount = runtimeObjectPointerCount()
        let baselineResidentBytes = runtimeCaptureMemorySnapshot().totalBytes
        var peakObjectCount = baselineObjectCount
        var peakResidentBytes = baselineResidentBytes

        // Keep the loop outside the shared primitive cache so it does not
        // consume a canonical box retained by another test or runtime user.
        for value in 20_000 ..< 120_000 {
            let object = kk_box_int(value)
            if value.isMultiple(of: 256) {
                peakObjectCount = max(peakObjectCount, runtimeObjectPointerCount())
                peakResidentBytes = max(
                    peakResidentBytes,
                    runtimeCaptureMemorySnapshot().totalBytes
                )
            }
            #expect(kk_unbox_int(object) == value)
            #expect(kk_object_release(object) == 1)
        }

        #expect(runtimeObjectPointerCount() == baselineObjectCount)
        #expect(peakObjectCount <= baselineObjectCount + 1)
        // The allocator may retain freed pages, so the RSS assertion uses a
        // generous fixed envelope while the registry count proves no linear
        // accumulation of live box ownership.
        #expect(peakResidentBytes <= baselineResidentBytes + 64 * 1024 * 1024)
    }

    private func runtimeIsRegisteredObject(_ raw: Int) -> Bool {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: raw) else {
            return false
        }
        return runtimeStorage.withGCLock { state in
            state.objectPointers.contains(UInt(bitPattern: pointer))
        }
    }

    private func runtimeObjectPointerCount() -> Int {
        runtimeStorage.withGCLock { state in
            state.objectPointers.count
        }
    }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCInteropAliasTests {

    @Test
    func rawNativePtrFreeUsesBothAllocatorsAndDoesNotDoubleFree() throws {
        let heap = kk_native_heap_get()
        let arena = kk_arena_new()
        let heapBox = try #require(resolveCInteropNativeHeapBox(from: heap))
        let arenaBox = try #require(resolveCInteropArenaBox(from: arena))
        defer {
            var thrown = 0
            _ = kk_arena_clear(arena, &thrown)
            #expect(thrown == 0)
            _ = runtimeReleaseObject(arena)
            _ = runtimeReleaseObject(heap)
        }

        let allocators: [(Int, (UInt) -> Bool)] = [(heap, heapBox.freeNow), (arena, arenaBox.freeNow)]
        for (scope, freeNow) in allocators {
            let pointer = kk_arena_alloc_raw(scope, kk_box_long(64), kk_box_int(32))
            let address = try #require(resolveCInteropNativePtrBox(from: pointer)).address
            #expect(address != 0)
            #expect(address % 32 == 0)
            defer { _ = runtimeReleaseObject(pointer) }

            #expect(kk_native_placement_free(scope, pointer) == 0)
            // Probe the actual allocator registry before any allocation can
            // reuse this address. On the unfixed baseline this frees the leak.
            let allocationWasStillTracked = freeNow(address)
            #expect(!allocationWasStillTracked)
            #expect(kk_native_placement_free(scope, pointer) == 0)
        }
    }

    @Test
    func rawNativePtrFreeDoesNotFreeThroughTheWrongAllocatorOrNull() throws {
        let heap = kk_native_heap_get()
        let arena = kk_arena_new()
        let heapBox = try #require(resolveCInteropNativeHeapBox(from: heap))
        let arenaBox = try #require(resolveCInteropArenaBox(from: arena))
        defer {
            var thrown = 0
            _ = kk_arena_clear(arena, &thrown)
            #expect(thrown == 0)
            _ = runtimeReleaseObject(arena)
            _ = runtimeReleaseObject(heap)
        }

        let heapPointer = kk_arena_alloc_raw(heap, kk_box_long(8), kk_box_int(8))
        let arenaPointer = kk_arena_alloc_raw(arena, kk_box_long(8), kk_box_int(8))
        let heapAddress = try #require(resolveCInteropNativePtrBox(from: heapPointer)).address
        let arenaAddress = try #require(resolveCInteropNativePtrBox(from: arenaPointer)).address
        let nullPointer = kk_native_null_ptr()
        defer {
            _ = runtimeReleaseObject(heapPointer)
            _ = runtimeReleaseObject(arenaPointer)
            _ = runtimeReleaseObject(nullPointer)
        }

        #expect(kk_native_placement_free(arena, heapPointer) == 0)
        #expect(kk_native_placement_free(heap, arenaPointer) == 0)
        #expect(kk_native_placement_free(0, heapPointer) == 0)
        #expect(kk_native_placement_free(heap, nullPointer) == 0)
        #expect(kk_native_placement_free(arena, 0) == 0)
        // Both correct owners still track their own allocations after the
        // invalid frees; release them directly to prove that fact and clean up.
        let heapStillTracked = heapBox.freeNow(heapAddress)
        let arenaStillTracked = arenaBox.freeNow(arenaAddress)
        #expect(heapStillTracked)
        #expect(arenaStillTracked)
    }
    @Test
    func byteVarPointersProduceConcreteVariableTypes() throws {
        let bytes = UnsafeMutablePointer<UInt8>.allocate(capacity: 3)
        defer { bytes.deallocate() }
        bytes.initialize(from: [255, 0, 65], count: 3)
        let byteVarOf = nominalTypeToken(for: "kotlinx.cinterop.ByteVarOf")
        let intVar = nominalTypeToken(for: "kotlinx.cinterop.IntVar")
        for name in ["ByteVar", "ByteVarOf"] {
            let pointeeTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.\(name)")
            let pointer = registerRuntimeObject(RuntimeCPointerBox(
                address: UInt(bitPattern: bytes), pointeeTypeID: pointeeTypeID))
            let pointed = kk_cpointer_pointed(pointer)
            let indexed = kk_cpointer_get(pointer, kk_box_int(2))
            defer {
                _ = runtimeReleaseObject(indexed)
                _ = runtimeReleaseObject(pointed)
                _ = runtimeReleaseObject(pointer)
            }
            #expect(kk_op_is(pointed, byteVarOf) == 1)
            #expect(kk_op_is(indexed, byteVarOf) == 1)
            #expect(kk_op_is(pointed, intVar) == 0)
            #expect(kk_cvar_byte_load(pointed) == -1)
            #expect(kk_cvar_byte_load(indexed) == 65)
            let roundTrip = kk_cvar_ptr(pointed)
            defer { _ = runtimeReleaseObject(roundTrip) }
            #expect(try #require(resolveCPointerBox(from: roundTrip)).pointeeTypeID == pointeeTypeID)
        }
        let intTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.IntVar")
        let other = registerRuntimeObject(RuntimeCPointerBox(
            address: UInt(bitPattern: bytes), pointeeTypeID: intTypeID))
        let otherPointed = kk_cpointer_pointed(other)
        defer {
            _ = runtimeReleaseObject(otherPointed)
            _ = runtimeReleaseObject(other)
        }
        #expect(kk_op_is(otherPointed, intVar) == 1)
        #expect(kk_op_is(otherPointed, byteVarOf) == 0)
    }

    @Test
    func nativeHeapFreesAcrossAccessorCallsAndPreservesBorrowedIdentity() throws {
        let first = kk_native_heap_get()
        let second = kk_native_heap_get()
        let box = try #require(resolveCInteropNativeHeapBox(from: first))
        #expect(first == second)
        #expect(kk_op_is(first, nominalTypeToken(for: "kotlinx.cinterop.NativeFreeablePlacement")) == 1)
        let value = kk_arena_alloc_var(first, nominalTypeToken(for: "kotlinx.cinterop.IntVar"))
        let address = try #require(resolveCInteropVarBox(from: value)).address
        defer {
            _ = box.freeNow(address)
            _ = runtimeReleaseObject(value)
        }
        _ = kk_native_placement_free(second, value)
        // The second accessor must have removed the first allocation; a
        // duplicate free must not release the already-freed address.
        #expect(!box.freeNow(address))
        _ = kk_native_placement_free(second, value)
        let array = kk_arena_alloc_array(first, kk_box_long(2), nominalTypeToken(for: "kotlinx.cinterop.IntVar"))
        let arrayAddress = try #require(resolveCPointerBox(from: array)).address
        defer {
            _ = box.freeNow(arrayAddress)
            _ = runtimeReleaseObject(array)
        }
        _ = kk_native_placement_free(second, array)
        #expect(!box.freeNow(arrayAddress))
        _ = kk_native_placement_free(second, array)
        #expect(!runtimeReleaseObject(first))

        kk_gc_collect()
        #expect(kk_native_heap_get() == first)
        #expect(resolveCInteropNativeHeapBox(from: first) === box)
        kk_runtime_reset_metadata()
        #expect(kk_native_heap_get() == first)
        #expect(kk_op_is(first, nominalTypeToken(for: "kotlinx.cinterop.NativeFreeablePlacement")) == 1)
        #expect(kk_runtime_reset_gc())
        #expect(kk_native_heap_get() == first)
        #expect(resolveCInteropNativeHeapBox(from: first) === box)
    }

    @Test
    func nativeHeapConcurrentAccessAndFreeShareOneRegistry() throws {
        let singleton = kk_native_heap_get()
        let box = try #require(resolveCInteropNativeHeapBox(from: singleton))
        DispatchQueue.concurrentPerform(iterations: 16) { _ in
            let owner = kk_native_heap_get()
            let disposer = kk_native_heap_get()
            #expect(owner == singleton)
            #expect(disposer == singleton)
            let value = kk_arena_alloc_array(owner, kk_box_long(2), nominalTypeToken(for: "kotlinx.cinterop.IntVar"))
            guard let address = resolveCPointerBox(from: value)?.address else {
                Issue.record("nativeHeap allocation must return a CPointer")
                return
            }
            let original = resolveCInteropNativeHeapBox(from: owner)
            let disposingBox = resolveCInteropNativeHeapBox(from: disposer)
            #expect(original === box)
            #expect(disposingBox === box)
            // Exercise freeNow once per address, since another concurrent
            // allocation may reuse a freed address immediately.
            let freed = disposingBox?.freeNow(address) == true
            #expect(freed)
            if !freed { _ = original?.freeNow(address) }
            _ = runtimeReleaseObject(value)
        }
    }
}

private final class RawHandle: @unchecked Sendable {
    var value = 0
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeArrayBoxReceiverCacheTests {
    @Test func cachedReceiverIsRejectedAfterRelease() {
        let array = kk_array_new(2)
        _ = kk_array_set(array, 0, 11, nil)
        #expect(kk_array_get_inbounds(array, 0) == 11)
        #expect(runtimeArrayBox(from: array) != nil)
        let epoch = kkrt_atomic_word_load(runtimePointerSetRemovalEpoch)
        #expect(kk_object_release(array) == 1)
        #expect(kkrt_atomic_word_load(runtimePointerSetRemovalEpoch) > epoch)
        #expect(runtimeArrayBox(from: array) == nil)
    }

    @Test func warmReceiverIsServedFromTheCacheUntilARemoval() {
        let array = kk_array_new(1)
        let other = kk_array_new(1)
        #expect(runtimeCachedArrayBox(array) == nil)
        let epoch = kkrt_atomic_word_load(runtimePointerSetRemovalEpoch)
        _ = kk_array_set(array, 0, 3, nil)
        if kkrt_atomic_word_load(runtimePointerSetRemovalEpoch) == epoch {
            #expect(runtimeCachedArrayBox(array).map { Unmanaged.passUnretained($0).toOpaque() }
                == UnsafeMutableRawPointer(bitPattern: array))
        }
        #expect(kk_object_release(other) == 1)
        #expect(runtimeCachedArrayBox(array) == nil)
        #expect(runtimeArrayBox(from: array) != nil)
        #expect(kk_object_release(array) == 1)
    }

    @Test func receiversSharingACacheWayResolveToTheirOwnBoxes() {
        let arrays = (0 ..< 16).map { index -> Int in
            let array = kk_array_new(1)
            _ = kk_array_set(array, 0, index, nil)
            return array
        }
        for _ in 0 ..< 3 {
            for (index, array) in arrays.enumerated() {
                #expect(kk_array_get_inbounds(array, 0) == index)
                #expect(runtimeArrayBox(from: array).map { Unmanaged.passUnretained($0).toOpaque() }
                    == UnsafeMutableRawPointer(bitPattern: array))
            }
        }
        for array in arrays { #expect(kk_object_release(array) == 1) }
    }

    @Test func releaseOnAnotherThreadInvalidatesThisThreadsCache() {
        let handle = RawHandle()
        handle.value = kk_array_new(1)
        #expect(runtimeArrayBox(from: handle.value) != nil)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            #expect(runtimeArrayBox(from: handle.value) != nil)
            #expect(kk_object_release(handle.value) == 1)
            done.signal()
        }
        #expect(done.wait(timeout: .now() + .seconds(5)) == .success)
        #expect(runtimeArrayBox(from: handle.value) == nil)
    }

    @Test func unregisteredRawValuesAreNeverServedFromTheCache() {
        let list = runtimeMakeListRaw([1, 2])
        #expect(runtimeArrayBox(from: list) == nil)
        #expect(runtimeArrayBox(from: list) == nil)
        #expect(runtimeArrayBox(from: 12_345) == nil)
        #expect(kk_object_release(list) == 1)
    }
}
