@testable import Runtime
import Dispatch
import Testing

extension RuntimeCInteropAliasTests {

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

}
