@testable import Runtime
import Dispatch
import Testing

extension RuntimeCInteropAliasTests {

    @Test
    func pointerStoresPreserveAddressKindAndZeroFallback() {
        let words = UnsafeMutablePointer<UInt>.allocate(capacity: 3)
        words.initialize(repeating: 0, count: 3)
        defer {
            words.deinitialize(count: 3)
            words.deallocate()
        }
        let base = UInt(bitPattern: words)
        let address = UInt(bitPattern: words.advanced(by: 2))
        let typeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.CPointerVar")
        let variable = registerRuntimeObject(RuntimeCInteropVarBox(
            address: base, pointeeTypeID: typeID, owner: nil
        ))
        let array = registerRuntimeCPointer(RuntimeCPointerBox(address: base, pointeeTypeID: typeID))
        let typed = registerRuntimeCPointer(RuntimeCPointerBox(address: address))
        let opaque = registerRuntimeObject(RuntimeCOpaquePointerBox(address: address))
        let typedZero = registerRuntimeCPointer(RuntimeCPointerBox(address: 0))
        let opaqueZero = registerRuntimeObject(RuntimeCOpaquePointerBox(address: 0))
        let wrong = runtimeMakeStringRaw("not a pointer")
        defer {
            for handle in [variable, array, typed, opaque, typedZero, opaqueZero, wrong] {
                _ = runtimeReleaseObject(handle)
            }
        }
        for (value, expected) in [
            (typed, address), (opaque, address), (typedZero, 0), (opaqueZero, 0),
            (wrong, 0), (runtimeNullSentinelInt, 0), (0, 0),
        ] {
            words[0] = 71
            words[1] = 72
            words[2] = 73
            #expect(kk_cvar_cpointer_store(variable, value) == 0)
            #expect(words[0] == expected)
            #expect(words[1] == 72)
            #expect(kk_cpointer_set_cpointer(array, 1, value) == 0)
            #expect(words[0] == expected)
            #expect(words[1] == expected)
            #expect(words[2] == 73)
        }
    }

    @Test
    func cInteropVarKindAlignmentMatchesEverySize() {
        let cases: [(RuntimeCInteropVarKind, Int)] = [
            (.boolean, 1), (.int8, 1), (.uint8, 1), (.int16, 2), (.uint16, 2),
            (.int32, 4), (.uint32, 4), (.int64, 8), (.uint64, 8), (.float32, 4),
            (.float64, 8), (.char16, 2), (.pointer, 8), (.aggregate, 8), (.vector128, 16),
        ]
        for (kind, expected) in cases {
            #expect(kind.size == expected)
            #expect(kind.align == expected)
        }
    }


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

}
