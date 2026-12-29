@testable import Runtime
import Dispatch
import Testing

@Suite(.runtimeIsolation(.all))
struct RuntimeCInteropAliasTests {

    @Test
    func arenaArrayAllocationRejectsOverflowAndPreservesSmallCounts() throws {
        let heap = kk_native_heap_get()
        let arena = kk_arena_new()
        defer {
            var thrown = 0
            _ = kk_arena_clear(arena, &thrown)
            #expect(thrown == 0)
            _ = runtimeReleaseObject(arena)
            _ = runtimeReleaseObject(heap)
        }
        let type = nominalTypeToken(for: "kotlinx.cinterop.IntVar")
        for scope in [arena, heap] {
            #expect(kk_arena_alloc_array(scope, Int.max, type) == 0)
            let boxedOverflow = kk_box_long(Int.max / 4 + 1)
            defer { _ = runtimeReleaseObject(boxedOverflow) }
            #expect(kk_arena_alloc_array(scope, boxedOverflow, type) == 0)
            #expect(kk_arena_alloc_array(scope, -1, type) == 0)
            for count in [0, 2] {
                let array = kk_arena_alloc_array(scope, kk_box_long(count), type)
                defer {
                    _ = kk_native_placement_free(scope, array)
                    _ = runtimeReleaseObject(array)
                }
                let address = try #require(resolveCPointerBox(from: array)).address
                #expect(address != 0)
                let element = kk_cpointer_get(array, kk_box_int(max(0, count - 1)))
                defer { _ = runtimeReleaseObject(element) }
                #expect(kk_cvar_int_load(element) == 0)
                _ = kk_cvar_int_store(element, 42)
                #expect(kk_cvar_int_load(element) == 42)
            }
        }
    }

    @Test
    func cPointerGetAcceptsNegativeAndWrappingOffsets() throws {
        let values = UnsafeMutablePointer<Int32>.allocate(capacity: 3)
        values.initialize(from: [17, 31, 59], count: 3)
        defer {
            values.deinitialize(count: 3)
            values.deallocate()
        }
        let pointeeTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.IntVar")
        let middle = registerRuntimeObject(RuntimeCPointerBox(
            address: UInt(bitPattern: values.advanced(by: 1)), pointeeTypeID: pointeeTypeID))
        defer { _ = runtimeReleaseObject(middle) }
        for (index, expected) in [(-1, 17), (0, 31), (1, 59)] {
            let indexed = kk_cpointer_get(middle, kk_box_int(index))
            let shifted = kk_cpointer_plus(middle, kk_box_int(index))
            defer {
                _ = runtimeReleaseObject(indexed)
                _ = runtimeReleaseObject(shifted)
            }
            let indexedAddress = try #require(resolveCInteropVarBox(from: indexed)).address
            let shiftedAddress = try #require(resolveCPointerBox(from: shifted)).address
            #expect(indexedAddress == shiftedAddress)
            #expect(kk_cvar_int_load(indexed) == expected)
        }

        // Synthetic addresses exercise machine-word wrap without dereferencing them.
        let edge = registerRuntimeObject(RuntimeCPointerBox(address: UInt.max - 1, pointeeTypeID: pointeeTypeID))
        defer { _ = runtimeReleaseObject(edge) }
        for (index, expected) in [(1, UInt(2)), (Int.max, UInt.max - 5)] {
            let indexed = kk_cpointer_get(edge, index)
            defer { _ = runtimeReleaseObject(indexed) }
            #expect(try #require(resolveCInteropVarBox(from: indexed)).address == expected)
        }
    }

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
    func cInteropAliasesRetainArenaAfterOriginalHandleRelease() throws {
        let arena = kk_arena_new()
        weak var owner = resolveCInteropArenaBox(from: arena)
        var releasedArena = false
        defer { if !releasedArena { _ = runtimeReleaseObject(arena) } }
        #expect(owner != nil)
        let type = nominalTypeToken(for: "kotlinx.cinterop.IntVar")
        let array = kk_arena_alloc_array(arena, kk_box_long(2), type)
        let shifted = kk_cpointer_plus(array, kk_box_int(1))
        let reinterpreted = kk_cpointer_reinterpret(shifted, type)
        let raw = kk_cpointer_raw_ptr(reinterpreted)
        let interpreted = kk_interpret_cpointer(raw, type)
        let fromLong = kk_long_to_cpointer(raw, type)
        let pointed = kk_cpointer_pointed(interpreted)
        let indexed = kk_cpointer_get(array, kk_box_int(1))
        let roundTrip = kk_cvar_ptr(indexed)
        let scalar = kk_arena_alloc_var(arena, type)
        let scalarPointer = kk_cvar_ptr(scalar)
        let scalarRaw = kk_cvar_raw_ptr(scalar)
        let scalarRoundTrip = kk_interpret_cpointer(scalarRaw, type)
        let rawAllocation = kk_arena_alloc_raw(arena, kk_box_long(4), kk_box_int(4))
        let rawAllocationPointer = kk_interpret_cpointer(rawAllocation, type)
        let byteView = kk_cpointer_reinterpret(array, nominalTypeToken(for: "kotlinx.cinterop.ByteVar"))
        var thrown = 0
        let byteShift = __kk_foundation_byte_pointer_add(byteView, 1, &thrown)
        #expect(thrown == 0)
        let arrayHandles = [array, shifted, reinterpreted, interpreted, fromLong, roundTrip, byteView, byteShift]
        let handles = arrayHandles + [raw, pointed, indexed, scalar, scalarPointer, scalarRaw, scalarRoundTrip, rawAllocation, rawAllocationPointer]
        defer {
            var cleanupThrown = 0
            owner?.clear(outThrown: &cleanupThrown)
            #expect(cleanupThrown == 0)
            for handle in handles { _ = runtimeReleaseObject(handle) }
        }
        let allocation = try #require(resolveCPointerBox(from: array)?.allocation)
        for handle in arrayHandles {
            #expect(resolveCPointerBox(from: handle)?.owner === owner)
            #expect(resolveCPointerBox(from: handle)?.allocation === allocation)
        }
        #expect(resolveCInteropNativePtrBox(from: raw)?.allocation === allocation)
        #expect(resolveCInteropVarBox(from: pointed)?.owner === owner)
        #expect(resolveCInteropVarBox(from: pointed)?.allocation === allocation)
        #expect(resolveCInteropVarBox(from: indexed)?.allocation === allocation)
        let scalarAllocation = try #require(resolveCInteropVarBox(from: scalar)?.allocation)
        #expect(resolveCPointerBox(from: scalarPointer)?.allocation === scalarAllocation)
        #expect(resolveCPointerBox(from: scalarRoundTrip)?.allocation === scalarAllocation)
        #expect(resolveCPointerBox(from: scalarRoundTrip)?.owner === owner)
        #expect(allocation !== scalarAllocation)
        let rawToken = try #require(resolveCInteropNativePtrBox(from: rawAllocation)?.allocation)
        #expect(resolveCPointerBox(from: rawAllocationPointer)?.allocation === rawToken)
        #expect(resolveCPointerBox(from: rawAllocationPointer)?.owner === owner)

        releasedArena = runtimeReleaseObject(arena)
        #expect(releasedArena)
        #expect(resolveCInteropArenaBox(from: arena) == nil)
        #expect(owner != nil)
        try #require(allocation.withLive { true } == true)
        _ = kk_cvar_int_store(indexed, 47)
        #expect(kk_cvar_int_load(pointed) == 47)
        try #require(scalarAllocation.withLive { true } == true)
        _ = kk_cpointer_set_int(scalarRoundTrip, 0, 83)
        #expect(kk_cvar_int_load(scalar) == 83)
        try #require(rawToken.withLive { true } == true)
        let rawPointed = kk_cpointer_pointed(rawAllocationPointer)
        defer { _ = runtimeReleaseObject(rawPointed) }
        _ = kk_cvar_int_store(rawPointed, 19)
        #expect(kk_cvar_int_load(rawPointed) == 19)
    }

    @Test
    func clearedArenaTokensRejectTypedAccessWithoutDereferencingFreedMemory() throws {
        let arena = kk_arena_new()
        defer { _ = runtimeReleaseObject(arena) }
        let type = nominalTypeToken(for: "kotlinx.cinterop.IntVar")
        let array = kk_arena_alloc_array(arena, kk_box_long(1), type)
        let indexed = kk_cpointer_get(array, 0)
        defer {
            _ = runtimeReleaseObject(indexed)
            _ = runtimeReleaseObject(array)
        }
        let owner = try #require(resolveCInteropArenaBox(from: arena))
        let allocation = try #require(resolveCPointerBox(from: array)?.allocation)
        #expect(resolveCInteropVarBox(from: indexed)?.allocation === allocation)
        _ = kk_cvar_int_store(indexed, 37)
        #expect(kk_cvar_int_load(indexed) == 37)
        var thrown = 0
        _ = kk_arena_clear(arena, &thrown)
        #expect(thrown == 0)
        #expect(allocation.withLive { true } == nil)

        // Point guarded probes at separately live storage. A missing guard
        // fails the assertions without actually accessing the freed allocation.
        let storage = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        storage.initialize(to: 91)
        defer {
            storage.deinitialize(count: 1)
            storage.deallocate()
        }
        let pointeeTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.IntVar")
        let probe = registerRuntimeObject(RuntimeCPointerBox(address: UInt(bitPattern: storage),
            pointeeTypeID: pointeeTypeID, owner: owner, allocation: allocation))
        let view = kk_cpointer_pointed(probe)
        defer {
            _ = runtimeReleaseObject(view)
            _ = runtimeReleaseObject(probe)
        }
        #expect(kk_cvar_int_load(view) == 0)
        _ = kk_cvar_int_store(view, 11)
        _ = kk_cpointer_set_int(probe, 0, 12)
        #expect(storage.pointee == 91)
    }

    @Test
    func nativeHeapAllocationTokenStaysDeadAfterFree() throws {
        let heap = kk_native_heap_get()
        let owner = try #require(resolveCInteropNativeHeapBox(from: heap))
        let type = nominalTypeToken(for: "kotlinx.cinterop.IntVar")
        let first = kk_arena_alloc_array(heap, kk_box_long(1), type)
        let old = try #require(resolveCPointerBox(from: first)?.allocation)
        defer { _ = runtimeReleaseObject(first) }
        #expect(resolveCPointerBox(from: first)?.owner === owner)
        _ = kk_native_placement_free(heap, first)
        #expect(old.withLive { true } == nil)

        let second = kk_arena_alloc_array(heap, kk_box_long(1), type)
        defer {
            _ = kk_native_placement_free(heap, second)
            _ = runtimeReleaseObject(second)
        }
        let current = try #require(resolveCPointerBox(from: second)?.allocation)
        #expect(old !== current)
        // Simulate an address-reused stale free even if malloc chose a different
        // numerical address on this run. The live allocation must stay tracked.
        #expect(!owner.freeNow(current.address, allocation: old))
        #expect(current.withLive { true } == true)
        #expect(old.withLive { true } == nil)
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
