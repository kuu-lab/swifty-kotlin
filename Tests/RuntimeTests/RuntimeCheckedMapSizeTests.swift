@testable import Runtime
import Testing

private let mapSizeTypeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map")

// Mirrors the compiler ABI for a normal source Map.size property getter.
private let mapSizeGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in 7 }
private let throwingMapSizeGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, outThrown in
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        runtimeSetThrown(outThrown, box.elements[0])
    }
    return 99
}

private func makeSizeMap(
    _ getter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
    exception: Int = 0
) -> Int {
    let receiver = kk_object_new(1, 0)
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        box.elements[0] = exception
    }
    _ = kk_object_register_itable_iface(receiver, Int(mapSizeTypeID), 0)
    _ = kk_object_register_itable_method(receiver, 0, 6, unsafeBitCast(getter, to: Int.self))
    return receiver
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedMapSizeTests {
    @Test
    func checkedSizePreservesBuiltinAndVirtualGetterReads() throws {
        let builtin = registerRuntimeObject(RuntimeMapBox(keys: [7], values: [19]))
        let custom = makeSizeMap(mapSizeGetter)
        var thrown = 99
        #expect(kk_map_size(builtin) == 1)
        #expect(kk_map_size_checked(builtin, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_map_size(custom) == 7)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: custom))
        let box = try #require(tryCast(pointer, to: RuntimeObjectBox.self))
        box.backingMapBox = RuntimeMapBox(keys: [7], values: [19])
        thrown = 99
        #expect(kk_map_size_checked(custom, &thrown) == 7)
        #expect(thrown == 0)
    }

    @Test
    func checkedSizeForwardsOriginalGetterException() throws {
        let exception = runtimeAllocateException(message: "size")
        let receiver = makeSizeMap(throwingMapSizeGetter, exception: exception)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: receiver))
        let box = try #require(tryCast(pointer, to: RuntimeObjectBox.self))
        box.backingMapBox = RuntimeMapBox(keys: [7], values: [19])
        var thrown = 0
        #expect(kk_map_size_checked(receiver, &thrown) == 0)
        #expect(thrown == exception)
    }
}
