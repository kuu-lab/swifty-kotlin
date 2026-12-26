@testable import Runtime
import RuntimeABI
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
    func mapContainsOnlyFallsBackWhenSourceMethodIsAbsent() throws {
        let receiver = kk_object_new(3, 0)
        let box = try #require(tryCast(UnsafeMutableRawPointer(bitPattern: receiver)!, to: RuntimeObjectBox.self))
        box.elements[0] = registerRuntimeObject(RuntimeSetBox(elements: [7]))
        box.elements[1] = registerRuntimeObject(RuntimeListBox(elements: [19]))
        box.elements[2] = 0
        let keysGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
            thrown?.pointee = 0
            let box = tryCast(UnsafeMutableRawPointer(bitPattern: raw)!, to: RuntimeObjectBox.self)!
            box.elements[2] += 1
            return box.elements[0]
        }
        let valuesGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
            thrown?.pointee = 0
            let box = tryCast(UnsafeMutableRawPointer(bitPattern: raw)!, to: RuntimeObjectBox.self)!
            box.elements[2] += 1
            return box.elements[1]
        }
        let contains: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, query, thrown in
            thrown?.pointee = 0
            return query == 8 || query == 20 ? 1 : 0
        }
        _ = kk_object_register_itable_iface(receiver, Int(mapGetTypeID), 0)
        _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Map.keys, unsafeBitCast(keysGetter, to: Int.self))
        _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Map.values, unsafeBitCast(valuesGetter, to: Int.self))
        #expect(kk_map_contains_key(receiver, 7) == 1)
        #expect(kk_map_contains_value(receiver, 19) == 1)
        #expect(box.elements[2] == 2)

        _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Map.containsKey, unsafeBitCast(contains, to: Int.self))
        _ = kk_object_register_itable_method(receiver, 0, RuntimeCollectionInterfaceSlots.Map.containsValue, unsafeBitCast(contains, to: Int.self))
        #expect(kk_map_contains_key(receiver, 7) == 0)
        #expect(kk_map_contains_value(receiver, 19) == 0)
        #expect(kk_map_contains_key(receiver, 8) == 1)
        #expect(kk_map_contains_value(receiver, 20) == 1)
        #expect(box.elements[2] == 2)
    }

    @Test
    func mapGetKeepsAccessOrderForPresentNullButNotMissingKey() {
        let box = RuntimeMapBox(keys: [1, 2], values: [runtimeNullSentinelInt, 20])
        let map = registerRuntimeObject(box)
        _ = kk_map_set_access_order(map, 1)
        #expect(kk_map_get(map, 3) == runtimeNullSentinelInt)
        #expect(box.keys == [1, 2])
        #expect(kk_map_get(map, 1) == runtimeNullSentinelInt)
        #expect(box.keys == [2, 1])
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

private let collectionSizeTypeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Collection")

// Mirrors the compiler's C ABI for an ordinary Collection<Int>.size getter.
private let collectionSizeGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, _ in 7 }
private let collectionSizeThrowingGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, outThrown in
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        runtimeSetThrown(outThrown, box.elements[0])
    }
    return 99
}

private func makeSizeCollection(
    _ getter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
    exception: Int = 0
) -> Int {
    let receiver = kk_object_new(1, 0)
    if let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
       let box = tryCast(pointer, to: RuntimeObjectBox.self) {
        box.elements[0] = exception
    }
    _ = kk_object_register_itable_iface(receiver, Int(collectionSizeTypeID), 0)
    _ = kk_object_register_itable_method(receiver, 0, 4, unsafeBitCast(getter, to: Int.self))
    return receiver
}

@Suite(.runtimeIsolation(.all))
struct RuntimeCheckedCollectionSizeTests {
    @Test
    func successfulReadsUseSameSizesAndClearThrowChannel() {
        var thrown = 99
        let list = runtimeMakeListRaw([1, 2])
        let custom = makeSizeCollection(collectionSizeGetter)
        #expect(kk_collection_size(list) == 2)
        #expect(kk_collection_size_checked(list, &thrown) == 2)
        #expect(thrown == 0)
        #expect(kk_collection_size(custom) == 7)
        thrown = 99
        #expect(kk_collection_size_checked(custom, &thrown) == 7)
        #expect(thrown == 0)
    }

    @Test
    func checkedSizeForwardsOriginalGetterException() {
        let exception = runtimeAllocateException(message: "size")
        let receiver = makeSizeCollection(collectionSizeThrowingGetter, exception: exception)
        var thrown = 0
        #expect(kk_collection_size_checked(receiver, &thrown) == 0)
        #expect(thrown == exception)
    }
}
