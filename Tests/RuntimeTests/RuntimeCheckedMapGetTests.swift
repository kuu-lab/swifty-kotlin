@testable import Runtime
import Testing

private let mapGetTypeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map")

private let mapGet: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, key, _ in
    key == 7 ? 19 : runtimeNullSentinelInt
}
private let throwingMapGet: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, _, outThrown in
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        runtimeSetThrown(outThrown, box.elements[0])
    }
    return 99
}

private func makeGetMap(
    _ getter: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int,
    exception: Int = 0
) -> Int {
    let receiver = kk_object_new(1, 0)
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        box.elements[0] = exception
    }
    _ = kk_object_register_itable_iface(receiver, Int(mapGetTypeID), 0)
    _ = kk_object_register_itable_method(receiver, 0, 1, unsafeBitCast(getter, to: Int.self))
    return receiver
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedMapGetTests {
    @Test
    func checkedAndLegacyMapLookupsAgreeOnValuesAndMissingKeys() {
        let map = registerRuntimeObject(RuntimeMapBox(keys: [7], values: [19]))
        for receiver in [map, makeGetMap(mapGet)] {
            var thrown = 99
            #expect(kk_map_get(receiver, 7) == 19)
            #expect(kk_map_get_checked(receiver, 7, &thrown) == 19)
            #expect(thrown == 0)
            thrown = 99
            #expect(kk_map_get_checked(receiver, 8, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
    }

    @Test
    func checkedMapLookupForwardsOriginalException() {
        let exception = runtimeAllocateException(message: "get")
        let map = makeGetMap(throwingMapGet, exception: exception)
        let pointer = UnsafeMutableRawPointer(bitPattern: map)!
        let box = tryCast(pointer, to: RuntimeObjectBox.self)!
        // A native backing store must not bypass a source get override.
        box.backingMapBox = RuntimeMapBox(keys: [7], values: [19])
        var thrown = 0
        #expect(kk_map_get_checked(map, 7, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == exception)
    }
}
