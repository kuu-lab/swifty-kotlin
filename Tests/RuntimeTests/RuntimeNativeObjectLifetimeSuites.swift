@testable import Runtime
import Testing

// MARK: - ABI-004 / ABI-005 Runtime Tests

/// Tests for STDLIB-NATIVE-REF-ABI-004 (recursive freeze) and
/// ABI-005 (idempotent kk_unpin_object).
@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeNativeABIEdgeCaseTests {
    @Test func objectSlotStorageCountsResizesAndSharedViewsOnlyOnce() {
        let stride = UInt64(MemoryLayout<RuntimeValue>.stride)
        let baseline = runtimeLiveObjectSlotStorageBytes()
        do {
            let array = RuntimeArrayBox(length: 3)
            array.elements = [1, 2, 3, 4]
            #expect(runtimeLiveObjectSlotStorageBytes() == baseline)
            withExtendedLifetime(array) {}
        }

        var object: RuntimeObjectBox? = RuntimeObjectBox(length: 2, classID: 0x24163)
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline + 2 * stride)
        object?.values = [RuntimeValue(raw: 1), RuntimeValue(raw: 2), RuntimeValue(raw: 3)]
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline + 3 * stride)
        object?.elements = [1]
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline + stride)

        let raw = registerRuntimeObject(object!)
        let alias = object!.primitiveView(rawValue: raw, sourceTypeID: 0x24163, targetTypeID: 0x24164)
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline + stride)
        #expect(kk_object_release(raw) == 1)
        object = nil
        // The plain RuntimeArrayBox view shares and retains object storage.
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline + stride)
        runtimeArrayBox(from: alias)?.elements = [1, 2, 3, 4]
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline + 4 * stride)
        #expect(kk_object_release(alias) == 1)
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline)
    }

    @Test func managedAndRetainedObjectSlotStorageFollowTheirActualLifetimes() {
        kk_gc_collect()
        let stride = UInt64(MemoryLayout<RuntimeValue>.stride)
        let baseline = runtimeLiveObjectSlotStorageBytes()
        let managed = kk_object_new(5, 0x24163)
        let retained = kk_value_class_box(7, 0x24164)
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline + 8 * stride)

        // Reset clears raw GC records and roots but preserves these registered
        // ARC boxes. Accounting must not blindly reset the live storage count.
        #expect(kk_runtime_reset_gc())
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline + 8 * stride)
        kk_gc_collect()
        #expect(!runtimeStorage.withGCLock { $0.objectPointers.contains(UInt(bitPattern: managed)) })
        #expect(runtimeStorage.withGCLock { $0.objectPointers.contains(UInt(bitPattern: retained)) })
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline + 3 * stride)

        #expect(kk_object_release(retained) == 1)
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline)

        // Explicit registration release can leave a strong Swift owner alive;
        // count allocation lifetime, not just membership in objectPointers.
        var local: RuntimeObjectBox? = RuntimeObjectBox(length: 4, classID: 0x24165)
        let raw = registerRuntimeObject(local!)
        #expect(kk_object_release(raw) == 1)
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline + 4 * stride)
        local = nil
        #expect(runtimeLiveObjectSlotStorageBytes() == baseline)
    }

    @Test func testObjectBoxInitialDefaultsAreIndependent() {
        let first = RuntimeObjectBox(length: 2, classID: 41)
        let second = RuntimeObjectBox(length: 1, classID: 42)
        #expect(first.classID == 41)
        #expect(second.classID == 42)
        #expect(first.elements == [0, 0])
        #expect(second.elements == [0])
        for box in [first, second] {
            #expect(box.coroutineJobHandle == 0)
            #expect(box.backingListBox == nil)
            #expect(box.backingSetBox == nil)
            #expect(box.backingMapBox == nil)
            #expect(box.backingMapRaw == 0)
            #expect(box.throwableMessage == nil)
            #expect(box.throwableMessageRaw == 0)
            #expect(box.throwableCause == 0)
            #expect(!box.throwableCauseInitialized)
            #expect(box.throwableStackTraceAddresses == nil)
            #expect(box.throwableStackTraceFrames == nil)
            #expect(box.throwableStackTraceElementsRaw == 0)
            #expect(box.throwableSuppressed.isEmpty)
            #expect(box.throwableSuppressionEnabled)
            #expect(box.throwableWritableStackTrace)
            #expect(!box.annotationReflectionMaterialized)
        }
        first.throwableSuppressed.append(7)
        first.throwableSuppressionEnabled = false
        first.throwableCauseInitialized = true
        #expect(first.throwableSuppressed == [7])
        #expect(second.throwableSuppressed.isEmpty)
        #expect(second.throwableSuppressionEnabled)
        #expect(!second.throwableCauseInitialized)
    }

    // MARK: - ABI-004: Recursive freeze

    /// Freezing a parent object must also freeze a directly referenced child.
    @Test func testFreezeParentAlsoFreezesDirectChild() {
        // Create parent and child as RuntimeObjectBox objects with 1 field slot.
        let child = RuntimeObjectBox(length: 0, classID: 1)
        let childRaw = registerRuntimeObject(child)

        let parent = RuntimeObjectBox(length: 1, classID: 2)
        parent.elements[0] = childRaw
        let parentRaw = registerRuntimeObject(parent)

        // Before freeze: neither is frozen.
        #expect(kk_is_frozen(parentRaw) == 0, "parent should not be frozen before freeze()")
        #expect(kk_is_frozen(childRaw) == 0, "child should not be frozen before freeze()")

        _ = runtimeFreezeObject(parentRaw)

        #expect(kk_is_frozen(parentRaw) == 1, "parent must be frozen after freeze()")
        #expect(kk_is_frozen(childRaw) == 1, "child reachable from parent must be frozen (ABI-004)")
    }

    @Test func testObjectDirectChildReferencesPreserveOrderDuplicatesAndJobMirror() {
        func reference() -> Int {
            registerRuntimeObject(RuntimeObjectBox(length: 0, classID: 1))
        }
        let field = reference()
        let job = reference()
        let message = reference()
        let cause = reference()
        let trace = reference()
        let suppressed = reference()
        let nested = reference()
        let backingMap = registerRuntimeObject(RuntimeMapBox(keys: [], values: []))
        let object = RuntimeObjectBox(length: 1, classID: 2)
        object[0] = field
        _ = registerRuntimeObject(object)
        object.withCoroutineJobHandle { $0 = job }
        object.backingMapRaw = backingMap
        object.throwableMessageRaw = message
        object.throwableCause = cause
        object.throwableStackTraceElementsRaw = trace
        object.throwableSuppressed = [suppressed, 0, cause, suppressed]
        object.backingListBox = RuntimeListBox(elements: [nested])

        let expected = [field, job, backingMap, message, cause, trace, suppressed, cause, suppressed, nested]
        #expect(object.childRefs == expected)
        let locked = runtimeStorage.withGCLock { state in
            object.gcChildRefsLocked(state: state)
        }
        #expect(locked == expected)

        object.withCoroutineJobHandle { $0 = 0 }
        object.throwableCause = 0
        object.throwableSuppressed = [0, suppressed]
        let cleared = [field, backingMap, message, trace, suppressed, nested]
        #expect(object.childRefs == cleared)
        let clearedLocked = runtimeStorage.withGCLock { state in
            object.gcChildRefsLocked(state: state)
        }
        #expect(clearedLocked == cleared)
    }

    /// Freezing the root of a two-level chain must freeze all levels.
    @Test func testFreezeRecursiveTwoLevels() {
        let grandchild = RuntimeObjectBox(length: 0, classID: 10)
        let grandchildRaw = registerRuntimeObject(grandchild)

        let child = RuntimeObjectBox(length: 1, classID: 11)
        child.elements[0] = grandchildRaw
        let childRaw = registerRuntimeObject(child)

        let parent = RuntimeObjectBox(length: 1, classID: 12)
        parent.elements[0] = childRaw
        let parentRaw = registerRuntimeObject(parent)

        _ = runtimeFreezeObject(parentRaw)

        #expect(kk_is_frozen(parentRaw) == 1, "root must be frozen")
        #expect(kk_is_frozen(childRaw) == 1, "mid-level child must be frozen")
        #expect(kk_is_frozen(grandchildRaw) == 1, "leaf grandchild must be frozen")
    }

    /// Freeze on a cyclic graph (A → B → A) must terminate and freeze all nodes.
    @Test func testFreezeWithCycleTerminates() {
        // A and B each have 1 element slot. We create them then set up A.elements[0] = B
        // and B.elements[0] = A.
        let a = RuntimeObjectBox(length: 1, classID: 20)
        let b = RuntimeObjectBox(length: 1, classID: 21)
        let aRaw = registerRuntimeObject(a)
        let bRaw = registerRuntimeObject(b)

        a.elements[0] = bRaw
        b.elements[0] = aRaw

        // This must return (not hang) and mark both objects frozen.
        _ = runtimeFreezeObject(aRaw)

        #expect(kk_is_frozen(aRaw) == 1, "node A must be frozen in cyclic graph")
        #expect(kk_is_frozen(bRaw) == 1, "node B must be frozen in cyclic graph")
    }

    /// Freezing a node with a zero child ref must not crash (zero refs are skipped).
    @Test func testFreezeObjectWithZeroChildRef() {
        let obj = RuntimeObjectBox(length: 1, classID: 30)
        obj.elements[0] = 0 // null / zero ref
        let raw = registerRuntimeObject(obj)

        // Must not crash.
        _ = runtimeFreezeObject(raw)
        #expect(kk_is_frozen(raw) == 1, "object with zero child ref must still be frozen")
    }

    /// Freezing an already-frozen object must be idempotent and not crash.
    @Test func testFreezingAlreadyFrozenObjectIsIdempotent() {
        let obj = RuntimeObjectBox(length: 0, classID: 40)
        let raw = registerRuntimeObject(obj)

        _ = runtimeFreezeObject(raw)
        _ = runtimeFreezeObject(raw) // second call must not crash

        #expect(kk_is_frozen(raw) == 1)
    }

    /// Freeze using a RuntimeListBox — list elements must be frozen too.
    @Test func testFreezeListBoxChildrenAreFrozen() {
        let item = RuntimeObjectBox(length: 0, classID: 50)
        let itemRaw = registerRuntimeObject(item)

        let list = RuntimeListBox(elements: [itemRaw])
        let listRaw = registerRuntimeObject(list)

        _ = runtimeFreezeObject(listRaw)

        #expect(kk_is_frozen(listRaw) == 1, "list must be frozen")
        #expect(kk_is_frozen(itemRaw) == 1, "list element must be frozen")
    }

    // MARK: - ABI-005: Idempotent kk_unpin_object

    /// Calling kk_unpin_object twice on the same handle must not crash.
    @Test func testUnpinObjectTwiceDoesNotCrash() {
        let obj = RuntimeObjectBox(length: 0, classID: 100)
        let objRaw = registerRuntimeObject(obj)
        let pinHandle = kk_pin_object(objRaw)

        #expect(pinHandle != 0, "pin handle must be non-zero")

        let result1 = kk_unpin_object(pinHandle)
        #expect(result1 == objRaw, "first unpin must return the original object raw")

        // Second unpin on the same handle: must be a no-op (not crash or UB).
        let result2 = kk_unpin_object(pinHandle)
        // result2 may be 0 (handle no longer valid) or objRaw (box still accessible).
        // The critical requirement is that it does not crash.
        _ = result2
    }

    /// Calling kk_unpin_object three times on the same handle must not crash.
    @Test func testUnpinObjectThreeTimesDoesNotCrash() {
        let obj = RuntimeObjectBox(length: 0, classID: 101)
        let objRaw = registerRuntimeObject(obj)
        let pinHandle = kk_pin_object(objRaw)

        _ = kk_unpin_object(pinHandle)
        _ = kk_unpin_object(pinHandle) // second — no-op
        _ = kk_unpin_object(pinHandle) // third — no-op
    }

    /// After a valid unpin the returned raw must equal the original pinned object.
    @Test func testUnpinObjectReturnsCorrectRaw() {
        let obj = RuntimeObjectBox(length: 0, classID: 102)
        let objRaw = registerRuntimeObject(obj)
        let pinHandle = kk_pin_object(objRaw)

        let returned = kk_unpin_object(pinHandle)
        #expect(returned == objRaw, "Unpinning must return the pinned object's raw handle")
    }

    /// kk_unpin_object on a zero handle must return 0 and not crash.
    @Test func testUnpinObjectZeroHandleIsNoop() {
        let result = kk_unpin_object(0)
        #expect(result == 0)
    }
}

import Dispatch
import Foundation
@testable import Runtime
import Testing

private final class WeakReadRaceResult: @unchecked Sendable {
    var value: Int = runtimeNullSentinelInt
}

/// KUU-1666: immediate words are live referents, while tracked heap referents
/// still become null after collection and are never rooted by a weak handle.
@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeWeakReferenceTests {
    @Test(arguments: [-1, Int(Int32.min), Int(Int32.max)])
    func immediateIntReferentsRoundTrip(value: Int) {
        let weakRaw = kk_weak_ref_create(value)
        #expect(kk_weak_ref_get(weakRaw) == value)
    }

    @Test
    func zeroImmediateIsLiveUntilExplicitClear() {
        let weakRaw = kk_weak_ref_create(0)
        #expect(kk_weak_ref_get(weakRaw) == 0)

        #expect(kk_weak_ref_clear(weakRaw) == 0)
        #expect(kk_weak_ref_get(weakRaw) == runtimeNullSentinelInt)
    }

    @Test(arguments: [0, 1, 0x7A, 0xD83D, 0xFFFF])
    func immediateBooleanAndCharWordsRoundTrip(value: Int) {
        let weakRaw = kk_weak_ref_create(value)
        #expect(kk_weak_ref_get(weakRaw) == value)
    }

    @Test
    func taggedPrimitiveBoxesRemainLiveReferents() {
        let intRaw = kk_box_int(-2_147_483_648)
        let longMinRaw = kk_box_long_nonnull_static(Int.min)
        let longMaxRaw = kk_box_long_static(Int.max)
        let falseRaw = kk_box_bool(0)
        let charRaw = kk_box_char(0xD83D)

        #expect(kk_unbox_int(kk_weak_ref_get(kk_weak_ref_create(intRaw))) == -2_147_483_648)
        #expect(kk_unbox_long_static(kk_weak_ref_get(kk_weak_ref_create(longMinRaw))) == Int.min)
        #expect(kk_unbox_long_static(kk_weak_ref_get(kk_weak_ref_create(longMaxRaw))) == Int.max)
        #expect(kk_unbox_bool(kk_weak_ref_get(kk_weak_ref_create(falseRaw))) == 0)
        #expect(kk_unbox_char(kk_weak_ref_get(kk_weak_ref_create(charRaw))) == 0xD83D)
    }

    @Test
    func releasedTaggedReferentReturnsNullWithoutDereferencingIt() {
        let referentRaw = kk_box_int(12_345)
        let weakRaw = kk_weak_ref_create(referentRaw)

        #expect(kk_object_release(referentRaw) == 1)
        #expect(kk_weak_ref_get(weakRaw) == runtimeNullSentinelInt)
    }

    @Test
    func collectedHeapReferentReturnsNullSentinel() {
        withWeakReferenceTestTypeInfo { typeInfo in
            let object = kk_alloc(16, typeInfo)
            let weakRaw = kk_weak_ref_create(Int(bitPattern: object))
            #expect(kk_weak_ref_get(weakRaw) != runtimeNullSentinelInt)

            kk_gc_collect()

            #expect(kk_runtime_heap_object_count() == 0)
            #expect(kk_weak_ref_get(weakRaw) == runtimeNullSentinelInt)
        }
    }

    @Test
    func recycledHeapAddressDoesNotReviveOldWeakReference() {
        withWeakReferenceTestTypeInfo { typeInfo in
            let pointer = kk_alloc(16, typeInfo)
            let raw = Int(bitPattern: pointer)
            let oldWeak = kk_weak_ref_create(raw)
            #expect(kk_weak_ref_get(oldWeak) == raw)

            // Deterministically model an allocator reusing the same storage.
            // Removing the old record ends its lifetime in the managed heap;
            // registering the initialized storage again creates a new one.
            runtimeStorage.withGCLock { state in
                _ = state.removeHeapObjectRegistration(forKey: UInt(bitPattern: pointer))
            }
            runtimeRegisterHeapAllocation(pointer, byteCount: 16)
            let newWeak = kk_weak_ref_create(raw)
            #expect(kk_weak_ref_get(oldWeak) == runtimeNullSentinelInt)
            #expect(kk_weak_ref_get(newWeak) == raw)
            kk_gc_collect()
            #expect(kk_weak_ref_get(newWeak) == runtimeNullSentinelInt)
        }
    }

    @Test
    func weakReadsAtomicallyPublishTheirResultSlots() {
        withWeakReferenceTestTypeInfo { typeInfo in
            let first = Int(bitPattern: kk_alloc(16, typeInfo))
            let second = Int(bitPattern: kk_alloc(16, typeInfo))
            let firstWeak = kk_weak_ref_create(first)
            let secondWeak = kk_weak_ref_create(second)
            kk_gc_shadow_push()
            #expect(kk_weak_ref_get_rooted(firstWeak, 0) == first)
            #expect(kk_weak_ref_get_rooted(secondWeak, 1) == second)
            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 2)

            kk_gc_shadow_set(0, 0)
            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 1)
            #expect(kk_weak_ref_get(firstWeak) == runtimeNullSentinelInt)

            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 1)
            kk_gc_shadow_set(1, 0)
            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 0)
            #expect(kk_weak_ref_get(secondWeak) == runtimeNullSentinelInt)
            kk_gc_shadow_pop(0, 0)
        }
    }

    @Test
    func weakReadAndConcurrentCollectionHaveAnAtomicHandoff() {
        withWeakReferenceTestTypeInfo { typeInfo in
            for _ in 0 ..< 64 {
                let raw = Int(bitPattern: kk_alloc(16, typeInfo))
                let weak = kk_weak_ref_create(raw)
                let result = WeakReadRaceResult()
                let ready = DispatchSemaphore(value: 0)
                let start = DispatchSemaphore(value: 0)
                let read = DispatchSemaphore(value: 0)
                let release = DispatchSemaphore(value: 0)
                let finished = DispatchSemaphore(value: 0)
                DispatchQueue.global().async {
                    kk_gc_shadow_push()
                    ready.signal()
                    start.wait()
                    result.value = kk_weak_ref_get_rooted(weak, 0)
                    read.signal()
                    release.wait()
                    kk_gc_shadow_pop(0, 0)
                    finished.signal()
                }
                ready.wait()
                start.signal()
                kk_gc_collect()
                read.wait()
                if result.value == raw {
                    #expect(kk_runtime_heap_object_count() == 1)
                } else {
                    #expect(result.value == runtimeNullSentinelInt)
                    #expect(kk_runtime_heap_object_count() == 0)
                }
                release.signal()
                finished.wait()
                kk_gc_collect()
                #expect(kk_runtime_heap_object_count() == 0)
            }
        }
    }

    @Test
    func repeatedWeakReadsKeepSeparateResultSlots() {
        withWeakReferenceTestTypeInfo { typeInfo in
            let raw = Int(bitPattern: kk_alloc(16, typeInfo))
            let weak = kk_weak_ref_create(raw)
            kk_gc_shadow_push()
            #expect(kk_weak_ref_get_rooted(weak, 0) == raw)
            #expect(kk_weak_ref_get_rooted(weak, 1) == raw)

            kk_gc_shadow_set(0, 0)
            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 1)
            kk_gc_shadow_set(1, 0)
            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 0)
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
            kk_gc_shadow_pop(0, 0)
        }
    }

    @Test
    func unrelatedAliasDoesNotConsumePendingWeakRead() {
        withWeakReferenceTestTypeInfo { typeInfo in
            let raw = Int(bitPattern: kk_alloc(16, typeInfo))
            let weak = kk_weak_ref_create(raw)
            kk_gc_shadow_push()
            #expect(kk_weak_ref_get(weak) == raw)

            // An unrelated alias may have the same value as a pending read.
            kk_gc_shadow_set(3, raw)
            kk_gc_shadow_set(3, 0)
            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 1)

            kk_gc_shadow_pop(0, 0)
            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 0)
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
        }
    }

    @Test
    func immediateReadDoesNotConsumeAnotherWeakReadAtSameAddress() {
        withWeakReferenceTestTypeInfo { typeInfo in
            let pointer = kk_alloc(16, typeInfo)
            let raw = Int(bitPattern: pointer)
            // Create an immediate with the same bits as a later allocation.
            runtimeStorage.withGCLock { state in
                _ = state.removeHeapObjectRegistration(forKey: UInt(bitPattern: pointer))
            }
            let immediateWeak = kk_weak_ref_create(raw)
            runtimeRegisterHeapAllocation(pointer, byteCount: 16)
            let heapWeak = kk_weak_ref_create(raw)
            kk_gc_shadow_push()
            #expect(kk_weak_ref_get(heapWeak) == raw)
            #expect(kk_weak_ref_get_rooted(immediateWeak, 4) == raw)
            kk_gc_shadow_set(4, 0)
            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 1)
            kk_gc_shadow_pop(0, 0)
            kk_gc_collect()
            #expect(kk_runtime_heap_object_count() == 0)
            #expect(kk_weak_ref_get(heapWeak) == runtimeNullSentinelInt)
            #expect(kk_weak_ref_get(immediateWeak) == raw)
        }
    }
}

private func withWeakReferenceTestTypeInfo(_ body: (UnsafeRawPointer) -> Void) {
    let typeName = Array("Test.WeakReference\0".utf8).map(CChar.init)
    let offsetStorage = [UInt32(0)]
    var emptyVtableEntry = UnsafeRawPointer(bitPattern: 0x1)!
    typeName.withUnsafeBufferPointer { nameBuffer in
        offsetStorage.withUnsafeBufferPointer { offsetBuffer in
            withUnsafePointer(to: &emptyVtableEntry) { vtablePointer in
                var typeInfo = KTypeInfo(
                    fqName: nameBuffer.baseAddress!,
                    instanceSize: 0,
                    fieldCount: 0,
                    fieldOffsets: offsetBuffer.baseAddress!,
                    vtableSize: 0,
                    vtable: vtablePointer,
                    itable: nil,
                    gcDescriptor: nil
                )
                withUnsafePointer(to: &typeInfo) { typeInfoPointer in
                    body(UnsafeRawPointer(typeInfoPointer))
                }
            }
        }
    }
}
