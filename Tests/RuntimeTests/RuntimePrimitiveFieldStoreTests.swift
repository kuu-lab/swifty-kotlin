@testable import Runtime
import Dispatch
import Foundation
import RuntimeABI
import Testing

private final class RootSlot: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<UnsafeMutableRawPointer?>

    init(_ value: UnsafeMutableRawPointer?) {
        pointer = .allocate(capacity: 1)
        pointer.initialize(to: value)
    }

    deinit {
        pointer.deinitialize(count: 1)
        pointer.deallocate()
    }
}

private func withDummyTypeInfo(_ body: (UnsafeRawPointer) -> Void) {
    let typeName = Array("Test.Type\0".utf8).map(CChar.init)
    let offsets: [UInt32] = [0]
    var emptyVtableEntry = UnsafeRawPointer(bitPattern: 0x1)!
    typeName.withUnsafeBufferPointer { nameBuffer in
        offsets.withUnsafeBufferPointer { offsetBuffer in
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
                withUnsafePointer(to: &typeInfo) { body(UnsafeRawPointer($0)) }
            }
        }
    }
}

// The pointer-set bounds are process-global and only widen, and other suites
// insert synthetic low keys, so scalar fast-path expectations are conditioned
// on the scalar lying outside the current bounds.
@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimePrimitiveFieldStoreTests {
    @Test func managedAllocationAddressesAreOutsideThePrimitiveStoreFastPath() {
        withDummyTypeInfo { typeInfo in
            let child = kk_alloc(16, typeInfo)
            let object = kk_object_new(1, 12345)
            #expect(runtimeRawMayBeManagedReference(Int(bitPattern: child)))
            #expect(runtimeRawMayBeManagedReference(object))
            #expect(!runtimeRawMayBeManagedReference(0))
            #expect(runtimeReleaseObject(object))
        }
    }

    @Test func primitiveStoreTakesTheUntrackedPathOnlyForScalarSlots() {
        withDummyTypeInfo { typeInfo in
            let child = Int(bitPattern: kk_alloc(16, typeInfo))
            let array = kk_array_new(2)
            guard let box = resolveRuntimeHandle(array, as: RuntimeArrayBox.self) else {
                Issue.record("Array handle must resolve")
                return
            }
            guard case .outOfBounds(count: 2) = box.storePrimitiveIfUntracked(1, at: 2) else {
                Issue.record("Out-of-range index must report the array length")
                return
            }
            guard case .needsTrackedStore = box.storePrimitiveIfUntracked(child, at: 0) else {
                Issue.record("A managed reference must take the tracked store")
                return
            }
            box[0] = child
            let scalar = 5
            if !runtimeRawMayBeManagedReference(scalar) {
                guard case .needsTrackedStore = box.storePrimitiveIfUntracked(scalar, at: 0) else {
                    Issue.record("Overwriting a managed reference must take the tracked store")
                    return
                }
                _ = kk_array_set_typed(array, 1, 3, 9)
                guard case .stored = box.storePrimitiveIfUntracked(scalar, at: 1) else {
                    Issue.record("Scalar over scalar must take the untracked store")
                    return
                }
                #expect(box.value(at: 1).legacyRawValue == scalar)
                #expect(box.value(at: 1).anyFallbackTag == 9)
            }
            _ = box.nativeByteAddress(at: 0)
            guard case .needsTrackedStore = box.storePrimitiveIfUntracked(scalar, at: 1) else {
                Issue.record("Native byte storage must take the tracked store")
                return
            }
            #expect(kk_object_release(array) == 1)
        }
    }

    @Test func scalarStoreOverManagedFieldReleasesItsRoot() {
        withDummyTypeInfo { typeInfo in
            let owner = kk_object_new(1, 12345)
            let ownerRoot = RootSlot(UnsafeMutableRawPointer(bitPattern: owner))
            kk_register_global_root(ownerRoot.pointer)
            defer { kk_unregister_global_root(ownerRoot.pointer) }
            let child = kk_alloc(16, typeInfo)
            let weak = kk_weak_ref_create(Int(bitPattern: child))
            var thrown = 0
            _ = kk_array_set(owner, 0, 5, &thrown)
            _ = kk_array_set(owner, 0, Int(bitPattern: child), &thrown)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) != runtimeNullSentinelInt)
            _ = kk_array_set(owner, 0, 7, &thrown)
            #expect(thrown == 0)
            #expect(kk_array_get_inbounds(owner, 0) == 7)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
            #expect(runtimeReleaseObject(owner))
        }
    }

    @Test func scalarStoresBesideManagedFieldKeepItRooted() {
        withDummyTypeInfo { typeInfo in
            let owner = kk_object_new(2, 12345)
            let ownerRoot = RootSlot(UnsafeMutableRawPointer(bitPattern: owner))
            kk_register_global_root(ownerRoot.pointer)
            defer { kk_unregister_global_root(ownerRoot.pointer) }
            let child = kk_alloc(16, typeInfo)
            let weak = kk_weak_ref_create(Int(bitPattern: child))
            var thrown = 0
            _ = kk_array_set(owner, 0, Int(bitPattern: child), &thrown)
            for value in 0 ..< 2_000 {
                _ = kk_array_set(owner, 1, value, &thrown)
                if value.isMultiple(of: 500) { kk_gc_collect() }
            }
            #expect(thrown == 0)
            #expect(kk_array_get_inbounds(owner, 1) == 1_999)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) != runtimeNullSentinelInt)
            _ = kk_array_set(owner, 0, 0, &thrown)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
            #expect(runtimeReleaseObject(owner))
        }
    }

    @Test func concurrentScalarStoresAndCollectionPreserveNeighbouringReference() {
        withDummyTypeInfo { typeInfo in
            let owner = kk_object_new(2, 12345)
            let ownerRoot = RootSlot(UnsafeMutableRawPointer(bitPattern: owner))
            kk_register_global_root(ownerRoot.pointer)
            defer { kk_unregister_global_root(ownerRoot.pointer) }
            let child = kk_alloc(16, typeInfo)
            let weak = kk_weak_ref_create(Int(bitPattern: child))
            var thrown = 0
            _ = kk_array_set(owner, 0, Int(bitPattern: child), &thrown)
            let started = DispatchSemaphore(value: 0)
            let finished = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                started.signal()
                for value in 0 ..< 20_000 {
                    _ = kk_array_set(owner, 1, value, nil)
                }
                finished.signal()
            }
            started.wait()
            for _ in 0 ..< 50 { kk_gc_collect() }
            finished.wait()
            kk_gc_collect()
            #expect(kk_array_get_inbounds(owner, 1) == 19_999)
            #expect(kk_weak_ref_get(weak) != runtimeNullSentinelInt)
            _ = kk_array_set(owner, 0, 0, &thrown)
            kk_gc_collect()
            #expect(kk_weak_ref_get(weak) == runtimeNullSentinelInt)
            #expect(runtimeReleaseObject(owner))
        }
    }

    @Test func scalarStoreUpdatesNativeByteStorage() {
        let array = kk_array_new(2)
        guard let box = resolveRuntimeHandle(array, as: RuntimeArrayBox.self),
              let address = box.nativeByteAddress(at: 0)
        else {
            Issue.record("Array handle must resolve to byte storage")
            return
        }
        var thrown = 0
        _ = kk_array_set(array, 1, 42, &thrown)
        #expect(thrown == 0)
        #expect(address.advanced(by: 1).pointee == 42)
        #expect(kk_array_get_inbounds(array, 1) == 42)
        #expect(kk_object_release(array) == 1)
    }

    @Test func scalarStorePreservesAnyFallbackTagAndBoundsChecks() {
        let array = kk_array_new(1)
        _ = kk_array_set_typed(array, 0, 3, 9)
        _ = kk_array_set(array, 0, 4, nil)
        guard let box = resolveRuntimeHandle(array, as: RuntimeArrayBox.self) else {
            Issue.record("Array handle must resolve")
            return
        }
        #expect(box.value(at: 0).anyFallbackTag == 9)
        #expect(box.value(at: 0).legacyRawValue == 4)
        var thrown = 0
        _ = kk_array_set(array, 1, 4, &thrown)
        #expect(thrown != 0)
        #expect(kk_object_release(array) == 1)
    }
}
