let mapEntryRuntimeTypeID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map.Entry")

let mutableMapEntryRuntimeTypeID = runtimeStableNominalTypeID(
    fqName: "kotlin.collections.MutableMap.MutableEntry"
)

func registerMapEntryTypeEdgesOnce() {
    runtimeStorage.withMetadataLock { state in
        guard !state.mapEntryTypeEdgesRegistered else { return }
        state.typeParents[mutableMapEntryRuntimeTypeID, default: []].insert(mapEntryRuntimeTypeID)
        state.mapEntryTypeEdgesRegistered = true
    }
}

@inline(__always)
func runtimeMapEntryNew(key: Int, value: Int) -> Int {
    let raw = kk_pair_new(key, value)
    runtimeRegisterObjectType(rawValue: raw, classID: mapEntryRuntimeTypeID)
    runtimeRegisterMapEntryGetters(raw)
    return raw
}

@inline(__always)
func runtimeMutableMapEntryNew(mapRaw: Int, key: Int, value: Int) -> Int {
    registerMapEntryTypeEdgesOnce()
    let raw = registerRuntimeObject(RuntimePairBox(first: key, second: value))
    if let pointer = UnsafeMutableRawPointer(bitPattern: raw),
       let pairBox = tryCast(pointer, to: RuntimePairBox.self) {
        pairBox.mutableMapRaw = mapRaw
        pairBox.mutableMapKey = key
    }
    runtimeRegisterObjectType(rawValue: raw, classID: mutableMapEntryRuntimeTypeID)
    runtimeRegisterMapEntryGetters(raw)
    runtimeRegisterMutableMapEntryMethods(raw)
    return raw
}

@inline(__always)
func runtimeMutableMapEntryNew(mapRaw: Int, key: RuntimeValue, value: RuntimeValue) -> Int {
    registerMapEntryTypeEdgesOnce()
    let raw = registerRuntimeObject(RuntimePairBox(firstValue: key, secondValue: value))
    if let pointer = UnsafeMutableRawPointer(bitPattern: raw),
       let pairBox = tryCast(pointer, to: RuntimePairBox.self) {
        pairBox.mutableMapRaw = mapRaw
        pairBox.mutableMapKey = key.legacyRawValue
    }
    runtimeRegisterObjectType(rawValue: raw, classID: mutableMapEntryRuntimeTypeID)
    runtimeRegisterMapEntryGetters(raw)
    runtimeRegisterMutableMapEntryMethods(raw)
    return raw
}

// Map.Entry has no methods; its source-declared key/value property getters
// occupy slots 0/1. Runtime-backed entries participate in the same interface
// dispatch as user implementations without changing Pair's public ABI.
private let runtimeMapEntryKeyGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, outThrown in
    runtimeThrowingBridge(outThrown) { kk_pair_first(raw) }
}

private let runtimeMapEntryValueGetter: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, outThrown in
    runtimeThrowingBridge(outThrown) { kk_pair_second(raw) }
}

private func runtimeRegisterMapEntryGetters(_ raw: Int) {
    _ = kk_object_register_itable_iface(raw, Int(mapEntryRuntimeTypeID), 0)
    _ = kk_object_register_itable_method(raw, 0, 0, unsafeBitCast(runtimeMapEntryKeyGetter, to: Int.self))
    _ = kk_object_register_itable_method(raw, 0, 1, unsafeBitCast(runtimeMapEntryValueGetter, to: Int.self))
}

private let runtimeMutableMapEntrySetValue: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, value, outThrown in
    kk_mutable_map_entry_setValue(raw, value, outThrown)
}

private func runtimeRegisterMutableMapEntryMethods(_ raw: Int) {
    // MutableEntry owns setValue (slot 0); inherited getters stay on Map.Entry.
    _ = kk_object_register_itable_iface(raw, Int(mutableMapEntryRuntimeTypeID), 1)
    _ = kk_object_register_itable_method(raw, 1, 0, unsafeBitCast(runtimeMutableMapEntrySetValue, to: Int.self))
}

@inline(__always)
func runtimeIsMapEntry(rawValue: Int) -> Bool {
    guard let typeID = runtimeObjectTypeID(rawValue: rawValue) else { return false }
    return typeID == mapEntryRuntimeTypeID || typeID == mutableMapEntryRuntimeTypeID
}

func runtimeIdentityMapEntryValues(_ raw: Int) -> (key: Int, value: Int)? {
    if let entry = runtimeMapEntryValues(rawValue: raw) { return entry }
    let entryID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map.Entry")
    guard let typeID = runtimeObjectTypeID(rawValue: raw),
          runtimeIsAssignable(sourceTypeID: typeID, targetTypeID: entryID),
          let key = runtimeSourceInterfaceCall0(raw, interfaceTypeID: entryID, methodSlot: 0,
              context: "IdentityHashMap entry key"),
          let value = runtimeSourceInterfaceCall0(raw, interfaceTypeID: entryID, methodSlot: 1,
              context: "IdentityHashMap entry value") else { return nil }
    return (key, value)
}

func runtimeCollectionMembership(_ raw: Int, values: [RuntimeValue]) -> (Int) -> Bool {
    if let set = runtimeSetBox(from: raw), set.usesReferenceEquality {
        return { set.contains(rawValue: $0) }
    }
    if let list = runtimeListBox(from: raw), list.usesReferenceEquality {
        let members = Set(values.map(\.legacyRawValue))
        return { members.contains($0) }
    }
    let members = Set(values.map { RuntimeElementKey(value: $0.legacyRawValue) })
    return { members.contains(RuntimeElementKey(value: $0)) }
}

func runtimeIsIdentityMapEntry(_ raw: Int) -> Bool {
    guard runtimeIsMapEntry(rawValue: raw),
          let pair = resolveRuntimeHandle(raw, as: RuntimePairBox.self) else { return false }
    return runtimeMapBox(from: pair.mutableMapRaw)?.usesReferenceEquality == true
}

@inline(__always)
func runtimeMapEntryValues(rawValue: Int) -> (key: Int, value: Int)? {
    guard runtimeIsMapEntry(rawValue: rawValue),
          let pointer = UnsafeMutableRawPointer(bitPattern: rawValue),
          let pairBox = tryCast(pointer, to: RuntimePairBox.self)
    else {
        return nil
    }
    return (pairBox.first, kk_pair_second(rawValue))
}

func runtimeListBox(from rawValue: Int) -> RuntimeListBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: rawValue), runtimeIsObjectPointer(ptr) else {
        return nil
    }
    if let box = tryCast(ptr, to: RuntimeListBox.self) {
        return box
    }
    if let deque = tryCast(ptr, to: RuntimeArrayDequeBox.self) {
        return RuntimeListBox(dequeViewOf: deque)
    }
    if let objectBox = tryCast(ptr, to: RuntimeObjectBox.self) {
        if let backingListBox = objectBox.backingListBox {
            return backingListBox
        }
        if let objectTypeID = runtimeObjectTypeID(rawValue: rawValue),
           runtimeIsAssignable(
               sourceTypeID: objectTypeID,
               targetTypeID: arrayListRuntimeTypeID
           )
        {
            let backingListBox = RuntimeListBox(elements: [])
            objectBox.backingListBox = backingListBox
            return backingListBox
        }
    }
    return nil
}

func runtimeHashMapObject(from rawValue: Int) -> RuntimeObjectBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: rawValue),
          runtimeIsObjectPointer(ptr),
          let objectBox = tryCast(ptr, to: RuntimeObjectBox.self),
          let typeID = runtimeObjectTypeID(rawValue: rawValue),
          runtimeIsAssignable(sourceTypeID: typeID, targetTypeID: hashMapRuntimeTypeID)
    else { return nil }
    return objectBox
}

func runtimeMapBox(from rawValue: Int) -> RuntimeMapBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: rawValue), runtimeIsObjectPointer(ptr) else {
        return nil
    }
    if let mapBox = tryCast(ptr, to: RuntimeMapBox.self) {
        return mapBox
    }
    if let objectBox = tryCast(ptr, to: RuntimeObjectBox.self) {
        // Generic bridges must honor source overrides even after storage is
        // attached. Only HashMap's base bodies unwrap their native storage.
        if runtimeHashMapObject(from: rawValue) != nil {
            return nil
        }
        if let backingMapBox = objectBox.backingMapBox {
            return backingMapBox
        }
        if let objectTypeID = runtimeObjectTypeID(rawValue: rawValue) {
            registerSortedCollectionTypeEdgesOnce()
            if runtimeIsAssignable(
                sourceTypeID: objectTypeID,
                targetTypeID: treeMapRuntimeTypeID
            ) {
                let backingMapBox = RuntimeMapBox(keys: [], values: [])
                backingMapBox.enableSorted(comparatorRaw: 0)
                objectBox.backingMapBox = backingMapBox
                return backingMapBox
            }
        }
    }
    return nil
}

func runtimeSetBox(from rawValue: Int) -> RuntimeSetBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: rawValue), runtimeIsObjectPointer(ptr) else {
        return nil
    }
    if let setBox = tryCast(ptr, to: RuntimeSetBox.self) {
        return setBox
    }
    if let objectBox = tryCast(ptr, to: RuntimeObjectBox.self) {
        if let backingSetBox = objectBox.backingSetBox {
            return backingSetBox
        }
        if let objectTypeID = runtimeObjectTypeID(rawValue: rawValue) {
            registerSortedCollectionTypeEdgesOnce()
            if runtimeIsAssignable(
                sourceTypeID: objectTypeID,
                targetTypeID: hashSetRuntimeTypeID
            ) {
                let backingSetBox = RuntimeSetBox(elements: [])
                objectBox.backingSetBox = backingSetBox
                return backingSetBox
            }
            if runtimeIsAssignable(
                sourceTypeID: objectTypeID,
                targetTypeID: treeSetRuntimeTypeID
            ) {
                let backingSetBox = RuntimeSetBox(elements: [])
                backingSetBox.enableSorted(comparatorRaw: 0)
                objectBox.backingSetBox = backingSetBox
                return backingSetBox
            }
        }
    }
    return nil
}

func runtimeArrayDequeBox(from rawValue: Int) -> RuntimeArrayDequeBox? {
    resolveRuntimeHandle(rawValue, as: RuntimeArrayDequeBox.self)
}

func runtimeCollectionElements(from rawValue: Int) -> [Int]? {
    if let listBox = runtimeListBox(from: rawValue) {
        return listBox.elements
    }
    if let setBox = runtimeSetBox(from: rawValue) {
        return setBox.elements
    }
    return nil
}

func runtimeCollectionValues(from rawValue: Int) -> [RuntimeValue]? {
    if let listBox = runtimeListBox(from: rawValue) {
        return listBox.values
    }
    if let setBox = runtimeSetBox(from: rawValue) {
        return setBox.values
    }
    return nil
}

func runtimeCollectionOrArrayElements(from rawValue: Int) -> [Int]? {
    if let elements = runtimeCollectionElements(from: rawValue) {
        return elements
    }
    if let elements = runtimeSequenceSourceElements(from: rawValue) {
        return elements
    }
    return nil
}

func runtimeCollectionOrArrayValues(from rawValue: Int) -> [RuntimeValue]? {
    if let values = runtimeCollectionValues(from: rawValue) {
        return values
    }
    if let values = runtimeSequenceSourceValues(from: rawValue) {
        return values
    }
    return nil
}

func runtimeCheckedCollectionConversionValues(
    from rawValue: Int,
    outThrown: UnsafeMutablePointer<Int>
) -> [RuntimeValue]? {
    outThrown.pointee = 0
    if let values = runtimeCollectionValues(from: rawValue) {
        return values
    }
    if let indexingIterable = runtimeIndexingIterableBox(from: rawValue),
       let list = runtimeListBox(from: indexingIterable.listRaw)
    {
        return list.values.enumerated().map { index, element in
            RuntimeValue(raw: runtimeIndexedValueNew(index: index, value: element))
        }
    }
    if runtimeSequenceBox(from: rawValue) != nil || runtimeHasSourceSequenceIterator(rawValue)
        || runtimeRangeBox(from: rawValue) != nil || runtimeArrayBoxExcludingObjects(from: rawValue) != nil
    {
        let values = runtimeSequenceSourceValuesOrThrow(from: rawValue, caller: #function, outThrown: outThrown)
        return outThrown.pointee == 0 ? values : nil
    }
    guard let iterator = runtimeSourceIterableIterator(rawValue, outThrown: outThrown) else {
        return outThrown.pointee == 0 ? [] : nil
    }
    var values: [RuntimeValue] = []
    while true {
        let hasNext = kk_iterator_hasNext(iterator, outThrown)
        guard outThrown.pointee == 0 else { return nil }
        if hasNext == 0 { return values }
        let element = kk_iterator_next(iterator, outThrown)
        guard outThrown.pointee == 0 else { return nil }
        values.append(runtimeSourceIteratorValue(element, iteratorRaw: iterator))
    }
}

func runtimeVisitSourceIterableValues(
    from rawValue: Int, visit: (RuntimeValue) throws -> Void
) throws -> Bool {
    var thrown = 0
    let iterator = runtimeSourceIterableIterator(rawValue, outThrown: &thrown)
    if thrown != 0 { throw RuntimeThrownHandle(thrown) }
    guard let iterator else { return false }
    while true {
        let hasNext = kk_iterator_hasNext(iterator, &thrown)
        if thrown != 0 { throw RuntimeThrownHandle(thrown) }
        if hasNext == 0 { return true }
        let element = kk_iterator_next(iterator, &thrown)
        if thrown != 0 { throw RuntimeThrownHandle(thrown) }
        try visit(runtimeSourceIteratorValue(element, iteratorRaw: iterator))
    }
}

func runtimeSourceListBulkValues(from rawValue: Int) throws -> [RuntimeValue]? {
    var thrown = 0
    guard runtimeSourceCollectionSize(rawValue, outThrown: &thrown) != nil else { return nil }
    if thrown != 0 { throw RuntimeThrownHandle(thrown) }
    var values: [RuntimeValue] = []
    guard try runtimeVisitSourceIterableValues(from: rawValue, visit: { values.append($0) }) else {
        return nil
    }
    return values
}

func runtimeIterableValues(from rawValue: Int) -> [RuntimeValue]? {
    if let values = runtimeCollectionValues(from: rawValue) {
        return values
    }
    if let indexingIterable = runtimeIndexingIterableBox(from: rawValue),
       let list = runtimeListBox(from: indexingIterable.listRaw)
    {
        return list.values.enumerated().map { index, element in
            RuntimeValue(raw: runtimeIndexedValueNew(index: index, value: element))
        }
    }
    if let values = runtimeSequenceSourceValues(from: rawValue) {
        return values
    }
    // Kotlin source implementations of Iterable (for example
    // `String.asIterable()`) are ordinary objects with an Iterable itable, not
    // runtime collection boxes or Sequence objects. Drive their iterator
    // through the same dynamic interface used by generic for-loops.
    if let iteratorRaw = runtimeSourceIterableIterator(rawValue) {
        var values: [RuntimeValue] = []
        while kk_iterator_hasNext(iteratorRaw, nil) != 0 {
            let element = kk_iterator_next(iteratorRaw, nil)
            values.append(runtimeSourceIteratorValue(element, iteratorRaw: iteratorRaw))
        }
        return values
    }
    return nil
}
