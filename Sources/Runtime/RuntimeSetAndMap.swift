import Foundation

@_cdecl("__kk_identity_hash_map_init")
public func kk_identity_hash_map_init(_ mapRaw: Int) -> Int {
    guard let objectBox = resolveRuntimeHandle(mapRaw, as: RuntimeObjectBox.self) else { return 0 }
    objectBox.backingMapBox = RuntimeMapBox(keys: [], values: [], usesReferenceEquality: true)
    return 0
}


/// HashMap's inherited source bodies operate on this native storage handle.
/// Keeping it separate from the Kotlin receiver lets interface bridges dispatch
/// to user overrides without re-entering those bridges from the base body.
@_cdecl("__kk_hash_map_storage")
public func kk_hash_map_storage(_ mapRaw: Int) -> Int {
    guard let objectBox = runtimeHashMapObject(from: mapRaw) else {
        return mapRaw
    }
    if objectBox.backingMapRaw != 0 {
        return objectBox.backingMapRaw
    }
    let backing = objectBox.backingMapBox ?? RuntimeMapBox(keys: [], values: [])
    objectBox.backingMapBox = backing
    let storageRaw = registerRuntimeObject(backing, typeID: hashMapRuntimeTypeID)
    objectBox.backingMapRaw = storageRaw
    return storageRaw
}

private func runtimeSetVarargElements(
    _ arrayRaw: Int, _ count: Int, excludingNull: Bool = false
) -> [Int] {
    guard count > 0, let array = runtimeArrayBox(from: arrayRaw) else { return [] }
    let prefix = array.elements.prefix(count)
    if excludingNull {
        return prefix.filter { $0 != runtimeNullSentinelInt }
    }
    return Array(prefix)
}

@_cdecl("__kk_set_of")
public func kk_set_of(_ arrayRaw: Int, _ count: Int) -> Int {
    let elements = runtimeSetVarargElements(arrayRaw, count)
    // JVM `setOf` family: 0 elements is the shared immutable `EmptySet`,
    // exactly 1 supplied element is the unmodifiable `Collections.singleton`,
    // and 2+ is a `LinkedHashSet` (mutable under the read-only `Set` type).
    // The singleton keeps the read-only `Set` tag + freeze; the erased-check
    // helper in `kk_op_is` still answers `is MutableSet` true for it, the way
    // `Collections$SingletonSet` does on the JVM. KUU-3962, KUU-4144.
    if count == 0 {
        return emptySetSingletonRaw
    }
    let set = RuntimeSetBox(elements: runtimeDeduplicatePreservingOrder(elements))
    if count == 1 {
        set.freeze()
        return registerRuntimeObject(set)
    }
    return registerRuntimeObject(set, typeID: linkedHashSetRuntimeTypeID)
}

@_cdecl("__kk_hash_set_of")
public func kk_hash_set_of(_ arrayRaw: Int, _ count: Int) -> Int {
    let elements = runtimeSetVarargElements(arrayRaw, count)
    return registerRuntimeObject(
        RuntimeSetBox(elements: runtimeDeduplicatePreservingOrder(elements)),
        typeID: hashSetRuntimeTypeID
    )
}

@_cdecl("__kk_hash_set_new_checked")
public func kk_hash_set_new_checked(
    _ capacity: Int,
    _ loadFactorBits: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    let loadFactor = Float(bitPattern: UInt32(truncatingIfNeeded: loadFactorBits))
    return runtimeThrowingBridge(outThrown) {
        guard capacity >= 0 else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Illegal Capacity: \(capacity)"))
        }
        guard loadFactor > 0, !loadFactor.isNaN else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Illegal Load: \(loadFactor)"))
        }
        return kk_hash_set_of(0, 0)
    }
}

@_cdecl("__kk_linked_hash_set_of")
public func kk_linked_hash_set_of(_ arrayRaw: Int, _ count: Int) -> Int {
    let elements = runtimeSetVarargElements(arrayRaw, count)
    return registerRuntimeObject(
        RuntimeSetBox(elements: runtimeDeduplicatePreservingOrder(elements)),
        typeID: linkedHashSetRuntimeTypeID
    )
}

@_cdecl("__kk_set_of_not_null")
public func kk_set_of_not_null(_ arrayRaw: Int, _ count: Int) -> Int {
    let elements = runtimeSetVarargElements(arrayRaw, count, excludingNull: true)
    return registerRuntimeObject(
        RuntimeSetBox(elements: runtimeDeduplicatePreservingOrder(elements)),
        typeID: linkedHashSetRuntimeTypeID
    )
}

@_cdecl("__kk_set_of_not_null_single")
public func kk_set_of_not_null_single(_ arrayRaw: Int, _ count: Int) -> Int {
    let elements = runtimeSetVarargElements(arrayRaw, count, excludingNull: true)
    guard !elements.isEmpty else {
        return emptySetSingletonRaw
    }
    let set = RuntimeSetBox(elements: runtimeDeduplicatePreservingOrder(elements))
    set.freeze()
    return registerRuntimeObject(set)
}

let emptySetSingletonRaw: Int = {
    let raw = registerRuntimeObject(RuntimeSetBox(elements: []))
    runtimeSetBox(from: raw)?.freeze()
    return raw
}()

@_cdecl("__kk_emptySet")
public func kk_emptySet() -> Int {
    return emptySetSingletonRaw
}

@_cdecl("__kk_linked_hash_set_init")
public func kk_linked_hash_set_init(_ setRaw: Int) -> Int {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: setRaw),
          let objectBox = tryCast(ptr, to: RuntimeObjectBox.self)
    else {
        return 0
    }
    objectBox.backingSetBox = RuntimeSetBox(elements: [])
    return 0
}

@_cdecl("__kk_set_size")
public func kk_set_size(_ setRaw: Int) -> Int {
    if let pointer = UnsafeMutableRawPointer(bitPattern: setRaw),
       runtimeIsObjectPointer(pointer),
       let set = tryCast(pointer, to: RuntimeSetBox.self)
    {
        return set.count
    }

    // Source-allocated HashSet subclasses keep their elements in a backing
    // RuntimeSetBox, but their Set.size itable getter must remain observable.
    // The inherited HashSet getter re-enters this bridge; on that recursive
    // call, use the backing storage as the base implementation.
    let threadDictionary = Thread.current.threadDictionary
    let dispatchKey = "KSwiftK.RuntimeSetSizeDispatch.\(setRaw)"
    if threadDictionary[dispatchKey] != nil {
        return runtimeSetBox(from: setRaw)?.count ?? 0
    }
    threadDictionary[dispatchKey] = true
    defer { threadDictionary.removeObject(forKey: dispatchKey) }

    return runtimeSourceSetSize(setRaw)
        ?? runtimeSourceCollectionSize(setRaw)
        ?? runtimeSetBox(from: setRaw)?.count
        ?? 0
}

// A Set-typed receiver may be source-defined. Dispatch its ordinary Iterable
// iterator contract before using a native set backing implementation.
@_cdecl("__kk_set_iterator_checked")
public func kk_set_iterator_checked(_ setRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeCheckedCollectionRead(
        outThrown: outThrown,
        source: { runtimeSourceIterableIterator(setRaw, outThrown: $0) },
        native: { runtimeSetBox(from: setRaw) == nil ? nil : kk_list_iterator(setRaw) },
        missingMessage: "Set.iterator is unavailable"
    )
}

@_cdecl("__kk_set_contains")
public func kk_set_contains(_ setRaw: Int, _ element: Int) -> Int {
    guard let set = runtimeSetBox(from: setRaw) else {
        return runtimeSourceInterfaceCall1(
            setRaw,
            element,
            interfaceTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.Set"),
            methodSlot: 1,
            context: "Set.contains dispatch"
        ) ?? 0
    }
    return set.contains(rawValue: element) ? 1 : 0
}

@_cdecl("__kk_set_is_empty")
public func kk_set_is_empty(_ setRaw: Int) -> Int {
    guard let set = runtimeSetBox(from: setRaw) else {
        if let result = runtimeSourceInterfaceCall0(
            setRaw,
            interfaceTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.Set"),
            methodSlot: 0,
            context: "Set.isEmpty dispatch"
        ) {
            return result
        }
        return (runtimeSourceCollectionSize(setRaw) ?? 0) == 0 ? 1 : 0
    }
    return set.isEmpty ? 1 : 0
}

@_cdecl("__kk_set_to_string")
public func kk_set_to_string(_ setRaw: Int) -> UnsafeMutableRawPointer {
    guard let set = runtimeSetBox(from: setRaw) else {
        let str = "[]"
        let utf8 = Array(str.utf8)
        return utf8.withUnsafeBufferPointer { buf in
            kk_string_from_utf8(buf.baseAddress!, Int32(buf.count))
        }
    }
    let parts = set.values.map(runtimeElementToString)
    let str = "[" + parts.joined(separator: ", ") + "]"
    return runtimeMakeStringPointer(str)
}

@_cdecl("__kk_collection_toList")
public func kk_collection_toList(_ collRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil) -> Int {
    if let outThrown {
        guard let values = runtimeCheckedCollectionConversionValues(from: collRaw, outThrown: outThrown) else {
            return runtimeNullSentinelInt
        }
        return registerRuntimeObject(RuntimeListBox(values: values))
    }
    if let list = runtimeListBox(from: collRaw) {
        return registerRuntimeObject(RuntimeListBox(values: list.values))
    }
    if let set = runtimeSetBox(from: collRaw) {
        return registerRuntimeObject(RuntimeListBox(values: set.values))
    }
    if let array = runtimeArrayBoxExcludingObjects(from: collRaw) {
        return registerRuntimeObject(RuntimeListBox(values: Array(array.values)))
    }
    if let elements = runtimeSequenceSourceElements(from: collRaw) {
        return registerRuntimeObject(RuntimeListBox(elements: elements))
    }
    return registerRuntimeObject(RuntimeListBox(elements: []))
}

@_cdecl("__kk_collection_size")
public func kk_collection_size(_ collRaw: Int) -> Int {
    runtimeCollectionSize(collRaw, outThrown: nil)
}

@_cdecl("__kk_collection_size_checked")
public func kk_collection_size_checked(_ collRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    return runtimeCollectionSize(collRaw, outThrown: outThrown)
}

private func runtimeCollectionSize(_ collRaw: Int, outThrown: UnsafeMutablePointer<Int>?) -> Int {
    if let list = runtimeListBox(from: collRaw) {
        return list.count
    }
    if let set = runtimeSetBox(from: collRaw) {
        return set.count
    }
    return runtimeSourceCollectionSize(collRaw, outThrown: outThrown) ?? 0
}

@_cdecl("__kk_collection_isEmpty")
public func kk_collection_isEmpty(_ collRaw: Int) -> Int {
    kk_collection_isEmpty_checked(collRaw, nil)
}

@_cdecl("__kk_collection_isEmpty_checked")
public func kk_collection_isEmpty_checked(_ collRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    if let list = runtimeListBox(from: collRaw) {
        return list.count == 0 ? 1 : 0
    }
    if let set = runtimeSetBox(from: collRaw) {
        return set.isEmpty ? 1 : 0
    }
    if let sourceResult = runtimeSourceCollectionIsEmpty(collRaw, outThrown: outThrown) {
        return (outThrown?.pointee ?? 0) == 0 && sourceResult != 0 ? 1 : 0
    }
    if let sourceSize = runtimeSourceCollectionSize(collRaw, outThrown: outThrown) {
        return (outThrown?.pointee ?? 0) == 0 && sourceSize == 0 ? 1 : 0
    }
    return 1
}

@_cdecl("__kk_collection_containsAll")
public func kk_collection_containsAll(_ collRaw: Int, _ elementsRaw: Int) -> Int {
    kk_collection_containsAll_checked(collRaw, elementsRaw, nil)
}

@_cdecl("__kk_collection_containsAll_checked")
public func kk_collection_containsAll_checked(
    _ collRaw: Int,
    _ elementsRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    var pins: [RuntimeForeignCallbackPin] = []
    defer { withExtendedLifetime(pins) {} }
    let argumentRunsUserCode = runtimeCollectionValues(from: elementsRaw) == nil
    let contains: (Int) -> Int
    if let range = runtimeRangeBox(from: collRaw) {
        contains = { runtimeRangeContains(range, $0) }
    } else if let list = runtimeListBox(from: collRaw) {
        let values = list.values
        if argumentRunsUserCode { pins = runtimePinValues(values) }
        let membership = runtimeCollectionMembership(collRaw, values: values)
        contains = { membership($0) ? 1 : 0 }
    } else if let set = runtimeSetBox(from: collRaw) {
        contains = { set.contains(rawValue: $0) ? 1 : 0 }
    } else if let array = runtimeArrayBox(from: collRaw) {
        if argumentRunsUserCode { pins = runtimePinValues(array.values) }
        let elementSet = Set(array.values.lazy.map { RuntimeElementKey(value: $0.legacyRawValue) })
        contains = { elementSet.contains(RuntimeElementKey(value: $0)) ? 1 : 0 }
    } else {
        contains = { _ in 0 }
    }
    let containsEvery = runtimeForEachArgumentValue(from: elementsRaw, outThrown: outThrown) {
        contains($0.legacyRawValue) != 0
    }
    return containsEvery ? 1 : 0
}


@_cdecl("__kk_mutable_set_add")
public func kk_mutable_set_add(
    _ setRaw: Int,
    _ elem: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let set = runtimeSetBox(from: setRaw) else {
            if let sourceResult = runtimeSourceMutableSetAdd(setRaw, elem, outThrown: outThrown) {
                return sourceResult
            }
            return 0
        }
        if runtimeThrowIfReadOnlySet(set, outThrown) {
            return 0
        }
        let value = runtimeValueFromCollectionABI(elem)
        if set.sorted, outThrown != nil {
            return try set.insertSortedChecked(value: value) ? 1 : 0
        }
        guard set.acceptsInsertion(rawValue: value.legacyRawValue) else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Element outside range view"))
        }
        return set.insert(value: value) ? 1 : 0
    }
}

@_cdecl("__kk_mutable_set_remove")
public func kk_mutable_set_remove(
    _ setRaw: Int,
    _ elem: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let set = runtimeSetBox(from: setRaw) else {
            if let sourceResult = runtimeSourceInterfaceCall1(
                setRaw,
                elem,
                interfaceTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableSet"),
                methodSlot: 1,
                context: "MutableSet.remove dispatch",
                outThrown: outThrown
            ) {
                return sourceResult
            }
            return 0
        }
        if runtimeThrowIfReadOnlySet(set, outThrown) {
            return 0
        }
        return set.remove(rawValue: elem) ? 1 : 0
    }
}

@_cdecl("__kk_mutable_set_clear")
public func kk_mutable_set_clear(
    _ setRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let set = runtimeSetBox(from: setRaw) else {
            if let sourceResult = runtimeSourceInterfaceCall0(
                setRaw,
                interfaceTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableSet"),
                methodSlot: 2,
                context: "MutableSet.clear dispatch",
                outThrown: outThrown
            ) {
                return sourceResult
            }
            return 0
        }
        if runtimeThrowIfReadOnlySet(set, outThrown) {
            return 0
        }
        _ = set.removeAll(keepingCapacity: false)
        return 0
    }
}

@_cdecl("__kk_mutable_set_addAll")
public func kk_mutable_set_addAll(_ setRaw: Int, _ collectionRaw: Int) -> Int {
    kk_mutable_collection_addAll(setRaw, collectionRaw)
}

@_cdecl("__kk_mutable_set_addAll_sequence")
public func kk_mutable_set_addAll_sequence(_ setRaw: Int, _ sequenceRaw: Int) -> Int {
    guard let set = runtimeSetBox(from: setRaw) else {
        return kk_box_bool(0)
    }
    guard let values = runtimeSequenceSourceValues(from: sequenceRaw) else {
        return kk_box_bool(0)
    }
    var modified = false
    for value in values {
        if set.insert(value: value) {
            modified = true
        }
    }
    return kk_box_bool(modified ? 1 : 0)
}

private func runtimeMutableSetFilter(
    _ setRaw: Int,
    _ collectionRaw: Int,
    removeMatches: Bool,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let set = runtimeSetBox(from: setRaw) else {
            return runtimeSourceInterfaceCall1(
                setRaw, collectionRaw,
                interfaceTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableSet"),
                methodSlot: removeMatches ? 4 : 5,
                context: removeMatches ? "MutableSet.removeAll dispatch" : "MutableSet.retainAll dispatch",
                outThrown: outThrown
            ) ?? 0
        }
        if runtimeThrowIfReadOnlySet(set, outThrown) {
            return 0
        }
        // Preserve the legacy ABI's missing-collection no-op. A real source
        // Collection still reaches its checked callback path below.
        guard collectionRaw != 0 else { return 0 }
        // Sorted views compute count by invoking the user comparator for
        // every visible element. Use the backing root's structural version
        // for their fail-fast checks, including mutations during the snapshot.
        let sortedModCount = set.sorted ? set.modCount : nil
        let originalCount = set.count
        if removeMatches, !set.sorted, runtimeCollectionValues(from: collectionRaw) == nil,
           let argumentSize = runtimeSourceCollectionSize(collectionRaw, outThrown: outThrown),
           outThrown?.pointee ?? 0 == 0, originalCount > argumentSize
        {
            let completed = runtimeForEachArgumentValue(from: collectionRaw, outThrown: outThrown) { value in
                _ = set.remove(rawValue: value.legacyRawValue)
                return true
            }
            guard completed else { return 0 }
            return set.count != originalCount ? 1 : 0
        }
        guard outThrown?.pointee ?? 0 == 0 else { return 0 }
        var thrown = 0
        let values = set.values
        let modCount = sortedModCount ?? set.modCount
        let mask = runtimeRejectionMask(
            by: collectionRaw, count: values.count, retain: !removeMatches, thrown: &thrown,
            valueAt: { values[$0] },
            isModified: { (!set.sorted && set.count != originalCount) || set.modCount != modCount }
        )
        if let mask, mask.contains(true) {
            set.removeElements(values, mask: mask)
        }
        if mask == nil || thrown != 0 {
            runtimePropagateFilterFailure(thrown, outThrown: outThrown)
            return 0
        }
        return set.count != originalCount ? 1 : 0
    }
}

@_cdecl("__kk_mutable_set_removeAll")
public func kk_mutable_set_removeAll(
    _ setRaw: Int,
    _ collectionRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeMutableSetFilter(setRaw, collectionRaw, removeMatches: true, outThrown)
}

@_cdecl("__kk_mutable_set_retainAll")
public func kk_mutable_set_retainAll(
    _ setRaw: Int,
    _ collectionRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeMutableSetFilter(setRaw, collectionRaw, removeMatches: false, outThrown)
}


private func runtimeMapOf(
    keysArrayRaw: Int,
    valuesArrayRaw: Int,
    count: Int,
    typeID: Int64
) -> Int {
    var keys: [Int] = []
    var values: [Int] = []
    if count > 0, let arrays = runtimeMapArrayPair(keysRaw: keysArrayRaw, valuesRaw: valuesArrayRaw) {
        let effectiveCount = min(count, arrays.keys.count, arrays.values.count)
        keys = Array(arrays.keys.prefix(effectiveCount))
        values = Array(arrays.values.prefix(effectiveCount))
    }
    (keys, values) = runtimeNormalizeMapEntries(keys: keys, values: values)
    return registerRuntimeObject(RuntimeMapBox(keys: keys, values: values), typeID: typeID)
}

private func runtimeMapOfPairs(pairsArrayRaw: Int, count: Int, typeID: Int64) -> Int {
    var keys: [Int] = []
    var values: [Int] = []
    if count > 0, let pairs = runtimeArrayBox(from: pairsArrayRaw) {
        for pairRaw in pairs.elements.prefix(count) {
            guard let pointer = UnsafeMutableRawPointer(bitPattern: pairRaw),
                  let pairBox = tryCast(pointer, to: RuntimePairBox.self)
            else {
                fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: invalid Pair handle in map-of-pairs factory")
            }
            keys.append(pairBox.first)
            values.append(pairBox.second)
        }
    }
    (keys, values) = runtimeNormalizeMapEntries(keys: keys, values: values)
    return registerRuntimeObject(RuntimeMapBox(keys: keys, values: values), typeID: typeID)
}

@inline(__always)
private func runtimeThrowIfReadOnlySet(
    _ set: RuntimeSetBox,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Bool {
    guard set.isEffectivelyReadOnly else { return false }
    runtimeSetThrown(outThrown, runtimeAllocateUnsupportedOperationException(message: nil))
    return true
}

@inline(__always)
private func runtimeThrowIfReadOnlyMap(
    _ map: RuntimeMapBox,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Bool {
    guard map.isEffectivelyReadOnly else { return false }
    runtimeSetThrown(outThrown, runtimeAllocateUnsupportedOperationException(message: nil))
    return true
}

@_cdecl("__kk_map_of")
public func kk_map_of(_ keysArrayRaw: Int, _ valuesArrayRaw: Int, _ count: Int) -> Int {
    // JVM `mapOf`: 0 pairs is the shared `EmptyMap`, 1 is the unmodifiable
    // `Collections.singletonMap`, and 2+ is a `LinkedHashMap` (mutable under
    // the read-only `Map` type). The singleton keeps the read-only `Map` tag
    // + freeze; `kk_op_is`'s erased check answers `is MutableMap` true for it
    // the way `Collections$SingletonMap` does on the JVM. KUU-3962, KUU-4144.
    if count == 0 {
        return emptyMapSingletonRaw
    }
    let raw = runtimeMapOf(
        keysArrayRaw: keysArrayRaw,
        valuesArrayRaw: valuesArrayRaw,
        count: count,
        typeID: count == 1 ? mapRuntimeTypeID : linkedHashMapRuntimeTypeID
    )
    if count == 1 {
        runtimeMapBox(from: raw)?.freeze()
    }
    return raw
}

@_cdecl("__kk_hash_map_of")
public func kk_hash_map_of(_ keysArrayRaw: Int, _ valuesArrayRaw: Int, _ count: Int) -> Int {
    runtimeMapOf(
        keysArrayRaw: keysArrayRaw,
        valuesArrayRaw: valuesArrayRaw,
        count: count,
        typeID: hashMapRuntimeTypeID
    )
}

@_cdecl("__kk_linked_hash_map_of")
public func kk_linked_hash_map_of(_ keysArrayRaw: Int, _ valuesArrayRaw: Int, _ count: Int) -> Int {
    runtimeMapOf(
        keysArrayRaw: keysArrayRaw,
        valuesArrayRaw: valuesArrayRaw,
        count: count,
        typeID: linkedHashMapRuntimeTypeID
    )
}

@_cdecl("__kk_map_of_pairs")
public func kk_map_of_pairs(_ pairsArrayRaw: Int, _ count: Int) -> Int {
    // JVM `mapOf(vararg pairs)` is a `LinkedHashMap` for every non-empty
    // spread — including a single pair, unlike the fixed `mapOf(pair)`
    // overload's `Collections.singletonMap`. No freeze: the box stays
    // mutable under the read-only `Map` type, so `is MutableMap` and
    // post-cast writes match the JVM. KUU-4144.
    if count == 0 {
        return emptyMapSingletonRaw
    }
    return runtimeMapOfPairs(pairsArrayRaw: pairsArrayRaw, count: count, typeID: linkedHashMapRuntimeTypeID)
}

@_cdecl("__kk_hash_map_of_pairs")
public func kk_hash_map_of_pairs(_ pairsArrayRaw: Int, _ count: Int) -> Int {
    runtimeMapOfPairs(pairsArrayRaw: pairsArrayRaw, count: count, typeID: hashMapRuntimeTypeID)
}

@_cdecl("__kk_linked_hash_map_of_pairs")
public func kk_linked_hash_map_of_pairs(_ pairsArrayRaw: Int, _ count: Int) -> Int {
    runtimeMapOfPairs(pairsArrayRaw: pairsArrayRaw, count: count, typeID: linkedHashMapRuntimeTypeID)
}

let emptyMapSingletonRaw: Int = {
    let raw = registerRuntimeObject(RuntimeMapBox(keys: [], values: []), typeID: mapRuntimeTypeID)
    runtimeMapBox(from: raw)?.freeze()
    return raw
}()

@_cdecl("__kk_emptyMap")
public func kk_emptyMap() -> Int {
    return emptyMapSingletonRaw
}

@_cdecl("__kk_mutable_map_put")
public func kk_mutable_map_put(
    _ mapRaw: Int,
    _ key: Int,
    _ value: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeMutableMapPut(mapRaw: mapRaw, key: key, value: value,
                         countAsAccess: true, outThrown: outThrown)
}

/// Shared put body. `MutableEntry.setValue` passes `countAsAccess: false`:
/// the JDK writes `HashMap.Node.value` directly and never triggers
/// `LinkedHashMap.afterNodeAccess` for it, even in access-order mode.
private func runtimeMutableMapPut(
    mapRaw: Int,
    key: Int,
    value: Int,
    countAsAccess: Bool,
    outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard let map = runtimeMapBox(from: mapRaw) else {
            return runtimeSourceMutableMapPut(mapRaw, key: key, value: value, outThrown: outThrown)
                ?? runtimeNullSentinelInt
        }
        if runtimeThrowIfReadOnlyMap(map, outThrown) {
            return runtimeNullSentinelInt
        }
        let runtimeKey = map.usesReferenceEquality ? RuntimeValue(raw: key) : runtimeValueFromCollectionABI(key)
        let runtimeValue = map.usesReferenceEquality ? RuntimeValue(raw: value) : runtimeValueFromCollectionABI(value)
        if map.sorted, outThrown != nil {
            return try map.putSortedChecked(key: runtimeKey, value: runtimeValue, countAsAccess: countAsAccess)
                .map(runtimeCollectionABIValue) ?? runtimeNullSentinelInt
        }
        guard map.acceptsInsertion(rawKey: runtimeKey.legacyRawValue) else {
            runtimeSetThrown(outThrown, runtimeAllocateIllegalArgumentException(message: "Key outside range view"))
            return runtimeNullSentinelInt
        }
        return map.put(key: runtimeKey, value: runtimeValue, countAsAccess: countAsAccess)
            .map(runtimeCollectionABIValue)
            ?? runtimeNullSentinelInt
    }
}

@_cdecl("__kk_mutable_map_remove")
public func kk_mutable_map_remove(
    _ mapRaw: Int,
    _ key: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let map = runtimeMapBox(from: mapRaw) else {
            return runtimeSourceMutableMapRemove(mapRaw, key: key, outThrown: outThrown)
                ?? runtimeNullSentinelInt
        }
        if runtimeThrowIfReadOnlyMap(map, outThrown) {
            return runtimeNullSentinelInt
        }
        return map.remove(key: key) ?? runtimeNullSentinelInt
    }
}

@_cdecl("__kk_mutable_map_clear")
public func kk_mutable_map_clear(
    _ mapRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let map = runtimeMapBox(from: mapRaw) else {
            return runtimeSourceMutableMapClear(mapRaw, outThrown: outThrown) ?? 0
        }
        if runtimeThrowIfReadOnlyMap(map, outThrown) {
            return 0
        }
        map.removeAll()
        return 0
    }
}

@_cdecl("__kk_mutable_map_putAll")
public func kk_mutable_map_putAll(
    _ mapRaw: Int,
    _ otherMapRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let map = runtimeMapBox(from: mapRaw) else {
            return runtimeSourceMutableMapPutAll(mapRaw, otherMapRaw: otherMapRaw, outThrown: outThrown) ?? 0
        }
        if runtimeThrowIfReadOnlyMap(map, outThrown) {
            return 0
        }
        if map.sorted, outThrown != nil {
            try runtimePutAllSortedMapChecked(map, from: otherMapRaw)
            return 0
        }
        guard let other = runtimeMapBox(from: otherMapRaw) else {
            runtimeCopySourceMapEntries(map, from: otherMapRaw, outThrown: outThrown)
            return 0
        }
        let otherKeys = other.keyValues
        let otherValues = other.entryValues
        for key in otherKeys where !map.acceptsInsertion(rawKey: key.legacyRawValue) {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Key outside range view"))
        }
        for (key, value) in zip(otherKeys, otherValues) {
            _ = map.put(key: key, value: value)
        }
        return 0
    }
}

/// Shared checked route for sorted Map constructors and ordinary putAll.
/// A matching empty sorted root copies an ordered snapshot; otherwise every
/// key is inserted with checked comparison and only completed entries remain.
func runtimePutAllSortedMapChecked(_ map: RuntimeMapBox, from raw: Int) throws {
    if let source = runtimeMapBox(from: raw) {
        if try map.copyMatchingSortedSource(source) { return }
        for (key, value) in try source.navigationEntries() {
            _ = try map.putSortedChecked(key: key, value: value)
        }
        return
    }
    var thrown = 0
    runtimeCopySourceMapEntries(map, from: raw, outThrown: &thrown)
    if thrown != 0 { throw RuntimeThrownHandle(thrown) }
}

private func runtimeCopySourceMapEntries(
    _ map: RuntimeMapBox,
    from source: Int,
    outThrown: UnsafeMutablePointer<Int>?
) {
    var thrown = 0
    defer {
        if thrown != 0 {
            runtimePropagateThrownOrTrap(thrown, outThrown: outThrown, context: "MutableMap.putAll dispatch")
        }
    }
    guard let entries = runtimeSourceInterfaceCall0(
        source,
        interfaceTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.Map"),
        methodSlot: runtimeMapEntriesGetterSlot,
        context: "Map.entries dispatch",
        outThrown: &thrown
    ) else {
        if thrown == 0 { invalidContainerPanic(#function, "map") }
        return
    }
    guard thrown == 0 else { return }
    let entriesPin = RuntimeForeignCallbackPin(root: entries)
    defer { entriesPin.finish() }
    let entryTypeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map.Entry")
    var iterationThrown = 0
    defer { if iterationThrown != 0 { thrown = iterationThrown } }
    _ = runtimeForEachArgumentValue(from: entries, outThrown: &iterationThrown) { element in
        let entry = element.legacyRawValue
        let nativeEntry = runtimeMapEntryValues(rawValue: entry)
        guard let key = nativeEntry?.key ?? runtimeSourceInterfaceCall0(
            entry, interfaceTypeID: entryTypeID, methodSlot: 0,
            context: "Map.Entry.key dispatch", outThrown: &thrown
        ) else {
            if thrown == 0 { invalidContainerPanic(#function, "map entry") }
            return false
        }
        guard thrown == 0 else { return false }
        let keyPin = RuntimeForeignCallbackPin(root: key)
        defer { keyPin.finish() }
        guard let value = nativeEntry?.value ?? runtimeSourceInterfaceCall0(
            entry, interfaceTypeID: entryTypeID, methodSlot: 1,
            context: "Map.Entry.value dispatch", outThrown: &thrown
        ) else {
            if thrown == 0 { invalidContainerPanic(#function, "map entry") }
            return false
        }
        guard thrown == 0 else { return false }
        let valuePin = RuntimeForeignCallbackPin(root: value)
        defer { valuePin.finish() }
        if map.sorted, outThrown != nil {
            do {
                _ = try map.putSortedChecked(key: runtimeValueFromCollectionABI(key),
                                             value: runtimeValueFromCollectionABI(value))
            } catch let failure as RuntimeThrownHandle {
                thrown = failure.handle
                return false
            } catch {
                thrown = runtimeAllocateException(message: String(describing: error))
                return false
            }
        } else {
            if !map.acceptsInsertion(rawKey: key) {
                thrown = runtimeAllocateIllegalArgumentException(message: "Key outside range view")
                return false
            }
            _ = map.put(key: key, value: value)
        }
        return true
    }
}

@_cdecl("__kk_mutable_map_plusAssign_pair")
public func kk_mutable_map_plusAssign_pair(_ mapRaw: Int, _ pairRaw: Int) -> Int {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: pairRaw),
          let pairBox = tryCast(pointer, to: RuntimePairBox.self)
    else {
        return 0
    }
    _ = kk_mutable_map_put(
        mapRaw,
        runtimeCollectionABIValue(pairBox.firstValue),
        runtimeCollectionABIValue(pairBox.secondValue),
        nil
    )
    return 0
}

@_cdecl("__kk_map_size")
public func kk_map_size(_ mapRaw: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        return runtimeSourceMapSize(mapRaw) ?? 0
    }
    return map.count
}

@_cdecl("__kk_map_size_checked")
public func kk_map_size_checked(_ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    // A source Map can have attached native backing storage. Its virtual
    // size getter still owns the property read (including thrown exceptions).
    if let sourceSize = runtimeSourceMapSize(mapRaw, outThrown: outThrown) {
        return sourceSize
    }
    return runtimeMapBox(from: mapRaw)?.count ?? 0
}

@_cdecl("__kk_map_get")
public func kk_map_get(_ mapRaw: Int, _ key: Int) -> Int {
    runtimeMapGet(mapRaw, key: key)
}

@_cdecl("__kk_map_get_checked")
public func kk_map_get_checked(_ mapRaw: Int, _ key: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    // A source Map can have an attached native backing store (e.g. a
    // TreeMap subclass). Its registered getter still owns virtual lookup.
    if let sourceValue = runtimeSourceMapGet(mapRaw, key: key, outThrown: outThrown) {
        return sourceValue
    }
    return runtimeMapGet(mapRaw, key: key)
}

private func runtimeMapGet(_ mapRaw: Int, key: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        return runtimeSourceMapGet(mapRaw, key: key) ?? runtimeNullSentinelInt
    }
    guard let index = map.index(ofRawKey: key),
          let value = map.runtimeValue(at: index)
    else {
        return runtimeNullSentinelInt
    }
    map.recordAccess(at: index)
    return runtimeCollectionABIValue(value)
}

@_cdecl("__kk_map_set_access_order")
public func kk_map_set_access_order(_ mapRaw: Int, _ accessOrder: Int) -> Int {
    if accessOrder != 0 {
        runtimeMapBox(from: mapRaw)?.enableAccessOrder()
    }
    return 0
}

@_cdecl("__kk_map_contains_key")
public func kk_map_contains_key(_ mapRaw: Int, _ key: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        return runtimeSourceMapContainsKey(mapRaw, key: key)
            ?? kk_op_contains(kk_map_keys(mapRaw), key)
    }
    return map.index(ofRawKey: key) != nil ? 1 : 0
}

@_cdecl("__kk_map_contains_value")
public func kk_map_contains_value(_ mapRaw: Int, _ value: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        return runtimeSourceMapContainsValue(mapRaw, value: value)
            ?? kk_op_contains(kk_map_values(mapRaw), value)
    }
    return map.values.contains(where: { map.valuesEqual(value, $0) }) ? 1 : 0
}

@inline(__always)
private func runtimeMapDefaultValue(_ map: RuntimeMapBox, key: Int, outThrown: UnsafeMutablePointer<Int>?) -> Int? {
    guard map.defaultValueFnPtr != 0 else {
        return nil
    }
    var thrown = 0
    let result = runtimeInvokeCollectionLambda1MaybeWrapped(
        fnPtr: map.defaultValueFnPtr,
        closureRaw: map.defaultValueClosureRaw,
        value: key,
        outThrown: &thrown
    )
    if thrown != 0 {
        return handleCollectionLambdaThrow(thrown, outThrown)
    }
    return result
}

@_cdecl("__kk_map_implicit_default")
public func kk_map_implicit_default(_ mapRaw: Int, _ key: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let map = runtimeMapBox(from: mapRaw),
              let defaultValue = runtimeMapDefaultValue(map, key: key, outThrown: outThrown)
        else {
            return runtimeNullSentinelInt
        }
        return defaultValue
    }
}

@_cdecl("__kk_map_has_default")
public func kk_map_has_default(_ mapRaw: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        return 0
    }
    return map.defaultValueFnPtr == 0 ? 0 : 1
}
private func runtimeMapBoxWithDefault(_ mapRaw: Int, _ fnPtr: Int, _ closureRaw: Int) -> RuntimeMapBox {
    let map = runtimeMapBox(from: mapRaw)
    return RuntimeMapBox(
        keys: map?.keys ?? [],
        values: map?.values ?? [],
        defaultValueFnPtr: fnPtr,
        defaultValueClosureRaw: closureRaw,
        backingMap: map
    )
}

@_cdecl("__kk_map_withDefault")
public func kk_map_withDefault(_ mapRaw: Int, _ fnPtr: Int, _ closureRaw: Int) -> Int {
    registerRuntimeObject(runtimeMapBoxWithDefault(mapRaw, fnPtr, closureRaw))
}

@_cdecl("__kk_mutable_map_withDefault")
public func kk_mutable_map_withDefault(_ mapRaw: Int, _ fnPtr: Int, _ closureRaw: Int) -> Int {
    registerRuntimeObject(
        runtimeMapBoxWithDefault(mapRaw, fnPtr, closureRaw),
        typeID: mutableMapRuntimeTypeID
    )
}

@_cdecl("__kk_map_is_empty")
public func kk_map_is_empty(_ mapRaw: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        if let sourceResult = runtimeSourceMapIsEmpty(mapRaw) {
            return sourceResult
        }
        if let sourceSize = runtimeSourceMapSize(mapRaw) {
            return sourceSize == 0 ? 1 : 0
        }
        return 1
    }
    return map.isEmpty ? 1 : 0
}

@_cdecl("__kk_map_entries")
public func kk_map_entries(_ mapRaw: Int) -> Int {
    guard runtimeMapBox(from: mapRaw) != nil else {
        return runtimeSourceMapEntries(mapRaw)
            ?? registerRuntimeObject(RuntimeSetBox(elements: []))
    }
    return runtimeMapEntriesView(mapRaw)
}

@_cdecl("__kk_map_entries_checked")
public func kk_map_entries_checked(_ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    // A source Map may also own a native backing box. The source getter
    // still owns the property read and its exception result.
    if let sourceEntries = runtimeSourceMapEntries(mapRaw, outThrown: outThrown) {
        return sourceEntries
    }
    guard runtimeMapBox(from: mapRaw) != nil else {
        return registerRuntimeObject(RuntimeSetBox(elements: []))
    }
    return runtimeMapEntriesView(mapRaw)
}

private func runtimeMapEntriesView(_ mapRaw: Int) -> Int {
    // MutableMap.entries is a mutable view. Keep this set handle connected to
    // the map so MutableIterable.removeAll/retainAll can remove through its
    // iterator rather than mutating a detached entry snapshot.
    // JVM entry-set impls (`java.util.*Map$EntrySet`, `Collections$SingletonSet`)
    // all answer `is MutableSet` true — except `emptyMap()`'s `EmptySet` view,
    // which keeps the read-only `Set` tag (KUU-4144).
    return registerRuntimeObject(
        RuntimeSetBox(mapEntriesOf: mapRaw),
        typeID: mapRaw == emptyMapSingletonRaw ? setRuntimeTypeID : mutableMapViewSetRuntimeTypeID
    )
}

@_cdecl("__kk_map_keys")
public func kk_map_keys(_ mapRaw: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        return runtimeSourceMapKeys(mapRaw)
            ?? registerRuntimeObject(RuntimeSetBox(elements: []))
    }
    return runtimeMapKeysView(mapRaw, map: map)
}

@_cdecl("__kk_map_keys_checked")
public func kk_map_keys_checked(_ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    if let sourceKeys = runtimeSourceMapKeys(mapRaw, outThrown: outThrown) {
        return sourceKeys
    }
    guard let map = runtimeMapBox(from: mapRaw) else {
        return registerRuntimeObject(RuntimeSetBox(elements: []))
    }
    return runtimeMapKeysView(mapRaw, map: map)
}

private func runtimeMapKeysView(_ mapRaw: Int, map: RuntimeMapBox) -> Int {
    let view = RuntimeSetBox(mapKeysOf: mapRaw)
    if map.sorted {
        view.enableSorted(comparatorRaw: map.exposedComparatorRaw())
        return registerRuntimeObject(view, typeID: navigableSetRuntimeTypeID)
    }
    return registerRuntimeObject(
        view,
        typeID: mapRaw == emptyMapSingletonRaw ? setRuntimeTypeID : mutableMapViewSetRuntimeTypeID
    )
}

@_cdecl("__kk_map_values")
public func kk_map_values(_ mapRaw: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        return runtimeSourceMapValues(mapRaw)
            ?? registerRuntimeObject(RuntimeListBox(elements: []))
    }
    return runtimeMapValuesView(mapRaw, map: map)
}

@_cdecl("__kk_map_values_checked")
public func kk_map_values_checked(_ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    outThrown?.pointee = 0
    if let sourceValues = runtimeSourceMapValues(mapRaw, outThrown: outThrown) {
        return sourceValues
    }
    guard let map = runtimeMapBox(from: mapRaw) else {
        return registerRuntimeObject(RuntimeListBox(elements: []))
    }
    return runtimeMapValuesView(mapRaw, map: map)
}

private func runtimeMapValuesView(_ mapRaw: Int, map: RuntimeMapBox) -> Int {
    if map.count == 1,
       runtimeObjectTypeID(rawValue: mapRaw) == mapRuntimeTypeID,
       map.isEffectivelyReadOnly,
       let value = map.values.first
    {
        let view = RuntimeSetBox(elements: [value])
        view.freeze()
        return registerRuntimeObject(view)
    }
    return registerRuntimeObject(
        RuntimeListBox(mapValuesOf: mapRaw),
        typeID: mapRaw == emptyMapSingletonRaw ? listRuntimeTypeID : mutableMapViewCollectionRuntimeTypeID
    )
}

@_cdecl("__kk_map_iterator")
public func kk_map_iterator(_ mapRaw: Int) -> Int {
    let keys = runtimeMapBox(from: mapRaw)?.keys ?? []
    return registerRuntimeObject(RuntimeMapIteratorBox(mapRaw: mapRaw, keys: keys))
}

@_cdecl("__kk_map_iterator_hasNext")
public func kk_map_iterator_hasNext(_ iterRaw: Int) -> Int {
    guard let iter = runtimeMapIteratorBox(from: iterRaw) else {
        return 0
    }
    return iter.index < iter.keys.count ? 1 : 0
}

@_cdecl("__kk_map_iterator_next")
public func kk_map_iterator_next(
    _ iterRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let iter = runtimeMapIteratorBox(from: iterRaw),
              iter.index < iter.keys.count
        else {
            return runtimeThrowIteratorExhausted(outThrown)
        }
        guard iter.isInSyncWithBackingMap() else {
            runtimeSetThrown(outThrown, runtimeAllocateConcurrentModificationException(message: nil))
            return runtimeExceptionCaughtSentinel
        }
        let key = iter.keys[iter.index]
        iter.index += 1
        return key
    }
}

@_cdecl("__kk_mutable_map_iterator")
public func kk_mutable_map_iterator(_ mapRaw: Int) -> Int {
    let mapBox = runtimeMapBox(from: mapRaw)
    let keyValues = mapBox?.keyValues ?? []
    let keys = keyValues.map(\.legacyRawValue)
    return registerRuntimeObject(RuntimeMutableMapIteratorBox(mapRaw: mapRaw, keys: keys, keyValues: keyValues))
}

@_cdecl("__kk_mutable_map_iterator_hasNext")
public func kk_mutable_map_iterator_hasNext(_ iterRaw: Int) -> Int {
    guard let iter = runtimeMutableMapIteratorBox(from: iterRaw) else {
        return 0
    }
    return iter.index < iter.keys.count ? 1 : 0
}

@_cdecl("__kk_mutable_map_iterator_next")
public func kk_mutable_map_iterator_next(
    _ iterRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let iter = runtimeMutableMapIteratorBox(from: iterRaw),
              iter.index < iter.keys.count
        else {
            return runtimeThrowIteratorExhausted(outThrown)
        }
        guard iter.isInSyncWithBackingMap() else {
            runtimeSetThrown(outThrown, runtimeAllocateConcurrentModificationException(message: nil))
            return runtimeExceptionCaughtSentinel
        }
        let key = iter.keys[iter.index]
        iter.index += 1
        iter.lastKey = key
        guard let map = runtimeMapBox(from: iter.mapRaw),
              let storageIndex = map.index(ofRawKey: key),
              let value = map.runtimeValue(at: storageIndex)
        else {
            return runtimeMutableMapEntryNew(
                mapRaw: iter.mapRaw,
                key: RuntimeValue(raw: key),
                value: RuntimeValue(raw: kk_map_get(iter.mapRaw, key))
            )
        }
        return runtimeMutableMapEntryNew(
            mapRaw: iter.mapRaw,
            key: iter.keyValues[iter.index - 1],
            value: value
        )
    }
}

@_cdecl("__kk_mutable_map_iterator_remove")
public func kk_mutable_map_iterator_remove(
    _ iterRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let iter = runtimeMutableMapIteratorBox(from: iterRaw),
              let key = iter.lastKey
        else {
            runtimeSetThrown(outThrown, runtimeAllocateIllegalStateException(message: nil))
            return runtimeExceptionCaughtSentinel
        }
        _ = kk_mutable_map_remove(iter.mapRaw, key, outThrown)
        if outThrown?.pointee != 0 {
            return runtimeExceptionCaughtSentinel
        }
        iter.lastKey = nil
        // The removal above just bumped the backing map's modCount through this
        // same iterator — resync so the next `next()` call does not see this
        // iterator's own change as a concurrent modification.
        iter.expectedModCount = runtimeMapBox(from: iter.mapRaw)?.modCount ?? iter.expectedModCount
        return 0
    }
}

@_cdecl("__kk_mutable_map_entry_setValue")
public func kk_mutable_map_entry_setValue(
    _ entryRaw: Int,
    _ value: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: entryRaw),
              let pairBox = tryCast(pointer, to: RuntimePairBox.self),
              pairBox.mutableMapRaw != 0
        else {
            return runtimeNullSentinelInt
        }
        var thrown = 0
        let previous = runtimeMutableMapPut(mapRaw: pairBox.mutableMapRaw, key: pairBox.mutableMapKey,
                                            value: value, countAsAccess: false, outThrown: &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            return runtimeNullSentinelInt
        }
        pairBox.setSecondValue(runtimeValueFromCollectionABI(value), returning: previous)
        return previous
    }
}
