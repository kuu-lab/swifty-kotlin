@testable import Runtime
import Testing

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
}
