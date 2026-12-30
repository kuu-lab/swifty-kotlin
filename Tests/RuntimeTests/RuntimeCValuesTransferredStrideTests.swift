@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.all))
struct RuntimeCValuesTransferredStrideTests {
    enum Width: String, CaseIterable, Sendable {
        case byte, ubyte, uint, ulong
    }

    @Test(arguments: Width.allCases)
    func arrayCopyKeepsTypedPointerStrideAndIndependentScopedViews(width: Width) throws {
        let row: (first: Int, second: Int, stride: Int, convert: (Int) -> Int,
                  load: (Int) -> Int, store: (Int, Int) -> Int)
        switch width {
        case .byte: row = (-7, 42, 1, kk_byteArray_toCValues, kk_cvar_byte_load, kk_cvar_byte_store)
        case .ubyte: row = (128, 255, 1, kk_uByteArray_toCValues, kk_cvar_ubyte_load, kk_cvar_ubyte_store)
        case .uint: row = (Int(0x87654321 as UInt32), Int(0xFEDCBA98 as UInt32), 4,
                           kk_uIntArray_toCValues, kk_cvar_uint_load, kk_cvar_uint_store)
        case .ulong: row = (Int.min, -1, 8, kk_uLongArray_toCValues, kk_cvar_ulong_load, kk_cvar_ulong_store)
        }
        let array = RuntimeArrayBox(length: 2)
        array[0] = row.first
        array[1] = row.second
        let arrayHandle = registerRuntimeObject(array)
        let values = row.convert(arrayHandle)
        array[0] = 0
        let scope = kk_arena_new()
        var scopeCleared = false
        defer {
            if !scopeCleared { _ = kk_arena_clear(scope, nil) }
        }
        let pointer = kk_cvalues_get_pointer(values, scope)
        let nominalName: String
        switch width {
        case .byte: nominalName = "ByteVar"
        case .ubyte: nominalName = "UByteVar"
        case .uint: nominalName = "UIntVar"
        case .ulong: nominalName = "ULongVar"
        }
        let expectedIdentity = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop." + nominalName)
        #expect(resolveCPointerBox(from: pointer)?.pointeeTypeID == expectedIdentity)
        let first = kk_cpointer_get(pointer, 0)
        let second = kk_cpointer_get(pointer, 1)
        let firstAddress = kk_native_ptr_toLong(kk_cvar_raw_ptr(first))
        let secondAddress = kk_native_ptr_toLong(kk_cvar_raw_ptr(second))
        let stride = secondAddress - firstAddress
        print("CVALUES_TYPED_STRIDE", width.rawValue, stride, "expected", row.stride)
        #expect(stride == row.stride)
        #expect(row.load(first) == row.first, "Array mutation after conversion cannot change owned bytes")
        // A wrong stride may produce a misaligned address. Observe the
        // supported raw pointer values but never dereference the bad view.
        if stride == row.stride {
            #expect(row.load(second) == row.second)
        }
        _ = row.store(first, 1)
        let freshScope = kk_arena_new()
        defer { _ = kk_arena_clear(freshScope, nil) }
        let freshPointer = kk_cvalues_get_pointer(values, freshScope)
        let freshFirst = kk_cpointer_get(freshPointer, 0)
        #expect(row.load(freshFirst) == row.first, "A scoped pointer mutation cannot change the CValues snapshot")
        #expect(kk_cpointer_address(freshPointer) != kk_cpointer_address(pointer))
        _ = kk_arena_clear(scope, nil)
        scopeCleared = true
        #expect(row.load(freshFirst) == row.first, "Releasing the original scope cannot invalidate a fresh copy")

        let heap = kk_native_heap_get()
        let heapPointer = kk_cvalues_get_pointer(values, heap)
        #expect(resolveCPointerBox(from: heapPointer)?.pointeeTypeID == expectedIdentity)
        defer { _ = kk_native_placement_free(heap, heapPointer) }
        let heapFirst = kk_cpointer_get(heapPointer, 0)
        let heapSecond = kk_cpointer_get(heapPointer, 1)
        let heapStride = kk_native_ptr_toLong(kk_cvar_raw_ptr(heapSecond))
            - kk_native_ptr_toLong(kk_cvar_raw_ptr(heapFirst))
        #expect(heapStride == row.stride)
        #expect(row.load(heapFirst) == row.first)
        if heapStride == row.stride { #expect(row.load(heapSecond) == row.second) }
    }
}
