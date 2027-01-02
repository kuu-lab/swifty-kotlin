private func registerCollectionTypeID(fqName: String, parentTypeID: @autoclosure () -> Int64) -> Int64 {
    let id = runtimeStableNominalTypeID(fqName: fqName)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: parentTypeID())
    return id
}

private let collectionRuntimeTypeID = registerCollectionTypeID(
    fqName: "kotlin.collections.Collection",
    parentTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable")
)

private let mutableCollectionRuntimeTypeID: Int64 = {
    let mutableIterable = runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableIterable")
    runtimeRegisterTypeEdge(
        childTypeID: mutableIterable,
        parentTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable")
    )
    let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableCollection")
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: collectionRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: mutableIterable)
    return id
}()

let listRuntimeTypeID = registerCollectionTypeID(
    fqName: "kotlin.collections.List", parentTypeID: collectionRuntimeTypeID
)

// Serializable is a property of the concrete JVM list implementations,
// not the List/MutableList interfaces or every RuntimeListBox storage shape.
let runtimeListSerializableTypeID = runtimeStableNominalTypeID(fqName: "java.io.Serializable")

let mutableListRuntimeTypeID: Int64 = {
    let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableList")
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: listRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: mutableCollectionRuntimeTypeID)
    return id
}()

/// Kotlin/JVM erases `List` and `MutableList` to the same runtime interface.
/// Built-in frozen list boxes therefore pass mutable collection type checks
/// even though source-defined `List` implementations retain their own identity.
/// The shared `EmptyList` singleton (and `emptyMap().values`, which JVM
/// reflects as `EmptyList`) is a Kotlin read-only object instead — its
/// `Collections.EmptyList` impl carries the Kotlin marker, so it stays
/// excluded (KUU-4144).
func runtimeIsJvmErasedListAssignable(
    rawValue: Int,
    sourceTypeID: Int64,
    targetTypeID: Int64
) -> Bool {
    guard sourceTypeID == listRuntimeTypeID
            || sourceTypeID == singletonListRuntimeTypeID
            || sourceTypeID == arraysBackedListRuntimeTypeID,
          rawValue != emptyListSingletonRaw,
          let list = runtimeListBox(from: rawValue),
          list.isEffectivelyReadOnly,
          list.mapValuesViewBackingRaw != emptyMapSingletonRaw
    else { return false }
    return runtimeIsAssignable(sourceTypeID: mutableListRuntimeTypeID, targetTypeID: targetTypeID)
}

private let abstractMutableListRuntimeTypeID = runtimeStableNominalTypeID(
    fqName: "kotlin.collections.AbstractMutableList"
)
private let randomAccessRuntimeTypeID = runtimeStableNominalTypeID(
    fqName: "kotlin.collections.RandomAccess"
)

/// EmptyList shares the generic List tag, but only the canonical singleton
/// implements this marker. Keep the check local to its existing identity.
func runtimeCanonicalEmptyListHasRandomAccess(
    rawValue: Int,
    sourceTypeID: Int64,
    targetTypeID: Int64
) -> Bool {
    sourceTypeID == listRuntimeTypeID
        && targetTypeID == randomAccessRuntimeTypeID
        && rawValue == emptyListSingletonRaw
}

private func registerListViewTypeEdges(id: Int64, flags: Int) {
    let mutable = flags & 1 != 0
    let randomAccess = flags & 2 != 0
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: mutable ? mutableListRuntimeTypeID : listRuntimeTypeID)
    if mutable {
        runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: runtimeMutableCollectionInterfaceTypeID)
    }
    if randomAccess {
        runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: randomAccessRuntimeTypeID)
    }
}

private let listViewRuntimeTypeIDs: [Int64] = (0..<4).map { flags in
    let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.__KSwiftKListView\(flags)")
    registerListViewTypeEdges(id: id, flags: flags)
    return id
}

func runtimeListViewTypeID(mutable: Bool, randomAccess: Bool) -> Int64 {
    listViewRuntimeTypeIDs[(mutable ? 1 : 0) | (randomAccess ? 2 : 0)]
}

func runtimeListViewTypeIDFlags(_ typeID: Int64) -> (mutable: Bool, randomAccess: Bool)? {
    guard let flags = listViewRuntimeTypeIDs.firstIndex(of: typeID) else { return nil }
    return (flags & 1 != 0, flags & 2 != 0)
}

private func runtimeListHasConformance(_ raw: Int, to typeID: Int64) -> Bool {
    guard let sourceTypeID = runtimeObjectTypeID(rawValue: raw) else { return false }
    // Give views the same JVM-erased mutability as their backing list's
    // public type checks, while retaining the shared helper's exclusions.
    return runtimeIsAssignable(sourceTypeID: sourceTypeID, targetTypeID: typeID)
        || runtimeIsJvmErasedListAssignable(rawValue: raw, sourceTypeID: sourceTypeID, targetTypeID: typeID)
}

func runtimeSubListTypeID(_ raw: Int, list: RuntimeListBox) -> Int64 {
    // Kotlin's read-only AbstractList.SubList implements RandomAccess even
    // when the actual reversed parent does not.
    if list.isReadOnlyReversedListFamily {
        return runtimeListViewTypeID(mutable: false, randomAccess: true)
    }
    return runtimeListViewTypeID(
        mutable: runtimeListHasConformance(raw, to: mutableListRuntimeTypeID),
        randomAccess: runtimeListHasConformance(raw, to: randomAccessRuntimeTypeID)
    )
}

let arrayListRuntimeTypeID: Int64 = {
    let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.ArrayList")
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: mutableListRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: abstractMutableListRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: randomAccessRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: runtimeListSerializableTypeID)
    return id
}()

let arrayDequeRuntimeTypeID: Int64 = {
    let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.ArrayDeque")
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: mutableListRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: abstractMutableListRuntimeTypeID)
    runtimeRegisterTypeEdge(
        childTypeID: id,
        parentTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableCollection")
    )
    return id
}()

/// `listOf(element)` maps to `java.util.Collections$SingletonList` on the JVM:
/// its `get` throws `IndexOutOfBoundsException("Index: i, Size: n")` and its
/// `subList`/`listIterator` bounds errors differ from both `ArrayList` and the
/// generic `AbstractList` paths, so it needs its own nominal tag.
let singletonListRuntimeTypeID: Int64 = {
    let id = runtimeStableNominalTypeID(fqName: "java.util.Collections.SingletonList")
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: listRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: randomAccessRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: runtimeListSerializableTypeID)
    return id
}()

/// `listOf(e1, e2, ...)` maps to `java.util.Arrays$ArrayList`: `get` and
/// indexed `slice` fail with `ArrayIndexOutOfBoundsException` instead of the
/// `IndexOutOfBoundsException` a plain `List` produces.
let arraysBackedListRuntimeTypeID: Int64 = {
    let id = runtimeStableNominalTypeID(fqName: "java.util.Arrays.ArrayList")
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: listRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: randomAccessRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: runtimeListSerializableTypeID)
    return id
}()

private let mutableSetRuntimeTypeID = registerCollectionTypeID(
    fqName: "kotlin.collections.MutableSet", parentTypeID: mutableCollectionRuntimeTypeID
)

let setRuntimeTypeID = registerCollectionTypeID(
    fqName: "kotlin.collections.Set", parentTypeID: collectionRuntimeTypeID
)

/// `Map.keys`/`Map.entries` views are write-through `java.util.*Map$*Set`
/// impls on the JVM — every one of them answers `is MutableSet` /
/// `is MutableCollection` true except `emptyMap()`'s `EmptySet` view, which
/// keeps the plain `Set` tag at the call sites. Give the non-canonical views
/// a mutable view identity that also keeps `is Set` true, mirroring
/// `runtimeSetBuilderTypeID`'s dual MutableSet/Set parents (KUU-4144).
let mutableMapViewSetRuntimeTypeID: Int64 = {
    let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.__KSwiftKMutableMapViewSet")
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: mutableSetRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: setRuntimeTypeID)
    return id
}()

/// Same JVM erasure for `Set`/`MutableSet`: the unmodifiable
/// `Collections$SingletonSet` that `setOf(e)` (and the single-element
/// `setOfNotNull` overload) returns answers mutable interface checks true
/// even though mutation throws `UnsupportedOperationException`. The shared
/// `EmptySet` singleton is a Kotlin read-only object instead, and so are
/// `emptyMap().keys`/`.entries` (which reflect as `EmptySet` on the JVM), so
/// both stay excluded by canonical identity (KUU-4144).
func runtimeIsJvmErasedSetAssignable(
    rawValue: Int,
    sourceTypeID: Int64,
    targetTypeID: Int64
) -> Bool {
    guard sourceTypeID == setRuntimeTypeID,
          rawValue != emptySetSingletonRaw,
          let set = runtimeSetBox(from: rawValue),
          set.isEffectivelyReadOnly,
          set.mapViewBacking?.mapRaw != emptyMapSingletonRaw
    else { return false }
    return runtimeIsAssignable(sourceTypeID: mutableSetRuntimeTypeID, targetTypeID: targetTypeID)
}

/// `Map.values` views are `java.util.*Map$*Values` impls on the JVM —
/// `AbstractCollection` subclasses, not lists — that answer
/// `is MutableCollection` true. The box shares the `RuntimeListBox` storage,
/// so its identity comes from this tag: a mutable collection that stays a
/// `Collection`/`Iterable` without claiming `List` (KUU-4144). `emptyMap()`'s
/// values view keeps the `List` tag because `EmptyList` answers `is List`
/// true on the JVM.
let mutableMapViewCollectionRuntimeTypeID = registerCollectionTypeID(
    fqName: "kotlin.collections.__KSwiftKMutableMapViewCollection", parentTypeID: mutableCollectionRuntimeTypeID
)

/// `Map`/`MutableMap` erase to `java.util.Map` the same way: the unmodifiable
/// `Collections$SingletonMap` backing `mapOf(pair)` answers `is MutableMap`
/// true while the shared `EmptyMap` singleton does not (KUU-4144).
func runtimeIsJvmErasedMapAssignable(
    rawValue: Int,
    sourceTypeID: Int64,
    targetTypeID: Int64
) -> Bool {
    guard sourceTypeID == mapRuntimeTypeID,
          rawValue != emptyMapSingletonRaw,
          let map = runtimeMapBox(from: rawValue),
          map.isEffectivelyReadOnly
    else { return false }
    return runtimeIsAssignable(sourceTypeID: mutableMapRuntimeTypeID, targetTypeID: targetTypeID)
}

let hashSetRuntimeTypeID: Int64 = {
    let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.HashSet")
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: mutableSetRuntimeTypeID)
    runtimeRegisterTypeEdge(
        childTypeID: id,
        parentTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.AbstractMutableSet")
    )
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: setRuntimeTypeID)
    return id
}()

/// User-defined subclasses are allocated as RuntimeObjectBox instances.
/// The HashSet parent identity lets runtimeSetBox lazily attach their storage
/// even when library superclass initializers are not emitted.
///
/// BUG-254: the mutable set factories and the LinkedHashSet constructors now tag
/// their box with this ID, so it needs parent edges the way
/// `hashSetRuntimeTypeID` has them -- without them `is MutableSet<*>` and
/// `is Set<*>` would answer false on a box carrying this tag.
/// KUU-1940: the distinct LinkedHashSet identity inherits HashSet's nominal
/// hierarchy, matching `LinkedHashSet.kt` for erased `is` and cast operations.
let linkedHashSetRuntimeTypeID: Int64 = {
    let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.LinkedHashSet")
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: hashSetRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: mutableSetRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: setRuntimeTypeID)
    return id
}()

let sortedSetRuntimeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "java.util.SortedSet")

let navigableSetRuntimeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "java.util.NavigableSet")

let treeSetRuntimeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "java.util.TreeSet")

let sortedMapRuntimeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "java.util.SortedMap")

let navigableMapRuntimeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "java.util.NavigableMap")

let treeMapRuntimeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "java.util.TreeMap")

func registerSortedCollectionTypeEdgesOnce() {
    // Resolve every type-ID global *before* taking the metadata lock: the
    // collection ID initializers (setRuntimeTypeID, mapRuntimeTypeIDs) call
    // runtimeRegisterTypeEdge, which acquires the same non-recursive lock.
    // Referencing them inside the closure deadlocks on first use.
    let sortedSet = sortedSetRuntimeTypeID
    let navigableSet = navigableSetRuntimeTypeID
    let treeSet = treeSetRuntimeTypeID
    let sortedMap = sortedMapRuntimeTypeID
    let navigableMap = navigableMapRuntimeTypeID
    let treeMap = treeMapRuntimeTypeID
    let mutableSet = runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableSet")
    let abstractMutableSet = runtimeStableNominalTypeID(fqName: "kotlin.collections.AbstractMutableSet")
    let abstractMutableMap = runtimeStableNominalTypeID(fqName: "kotlin.collections.AbstractMutableMap")
    let set = setRuntimeTypeID
    let mutableMap = mutableMapRuntimeTypeID
    runtimeStorage.withMetadataLock { state in
        if state.sortedCollectionTypeEdgesRegistered {
            return
        }
        state.typeParents[sortedSet, default: []].insert(mutableSet)
        state.typeParents[sortedSet, default: []].insert(set)
        state.typeParents[navigableSet, default: []].insert(sortedSet)
        state.typeParents[treeSet, default: []].insert(navigableSet)
        state.typeParents[treeSet, default: []].insert(abstractMutableSet)
        state.typeParents[sortedMap, default: []].insert(mutableMap)
        state.typeParents[navigableMap, default: []].insert(sortedMap)
        state.typeParents[treeMap, default: []].insert(navigableMap)
        state.typeParents[treeMap, default: []].insert(abstractMutableMap)
        state.sortedCollectionTypeEdgesRegistered = true
    }
}

private let mapRuntimeTypeIDs: (map: Int64, mutableMap: Int64, hashMap: Int64, linkedHashMap: Int64) = {
    let mapID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map")
    let mutableMapID = runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableMap")
    let hashMapID = runtimeStableNominalTypeID(fqName: "kotlin.collections.HashMap")
    // KUU-556: LinkedHashMap is a real HashMap subclass (`LinkedHashMap.kt`),
    // matching the diff oracle (kotlinc-jvm: java.util.LinkedHashMap extends
    // java.util.HashMap), just as LinkedHashSet inherits HashSet.
    let linkedHashMapID = runtimeStableNominalTypeID(fqName: "kotlin.collections.LinkedHashMap")
    runtimeRegisterTypeEdge(childTypeID: mutableMapID, parentTypeID: mapID)
    runtimeRegisterTypeEdge(childTypeID: hashMapID, parentTypeID: mutableMapID)
    runtimeRegisterTypeEdge(childTypeID: linkedHashMapID, parentTypeID: hashMapID)
    return (mapID, mutableMapID, hashMapID, linkedHashMapID)
}()

let mapRuntimeTypeID: Int64 = mapRuntimeTypeIDs.map
let mutableMapRuntimeTypeID: Int64 = mapRuntimeTypeIDs.mutableMap
let hashMapRuntimeTypeID: Int64 = mapRuntimeTypeIDs.hashMap
let linkedHashMapRuntimeTypeID: Int64 = mapRuntimeTypeIDs.linkedHashMap

func runtimeRegisterCollectionTypeEdges() {
    let iterable = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable")
    let mutableIterable = runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableIterable")
    let mutableCollection = runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableCollection")
    let abstractMutableSet = runtimeStableNominalTypeID(fqName: "kotlin.collections.AbstractMutableSet")
    let abstractMutableList = runtimeStableNominalTypeID(fqName: "kotlin.collections.AbstractMutableList")
    let abstractMutableMap = runtimeStableNominalTypeID(fqName: "kotlin.collections.AbstractMutableMap")

    runtimeRegisterTypeEdge(childTypeID: collectionRuntimeTypeID, parentTypeID: iterable)
    runtimeRegisterTypeEdge(childTypeID: mutableIterable, parentTypeID: iterable)
    runtimeRegisterTypeEdge(childTypeID: mutableCollectionRuntimeTypeID, parentTypeID: collectionRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: mutableCollectionRuntimeTypeID, parentTypeID: mutableIterable)
    runtimeRegisterTypeEdge(childTypeID: listRuntimeTypeID, parentTypeID: collectionRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: mutableListRuntimeTypeID, parentTypeID: listRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: mutableListRuntimeTypeID, parentTypeID: mutableCollectionRuntimeTypeID)

    for (flags, id) in listViewRuntimeTypeIDs.enumerated() {
        registerListViewTypeEdges(id: id, flags: flags)
    }

    runtimeRegisterTypeEdge(childTypeID: arrayListRuntimeTypeID, parentTypeID: mutableListRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: arrayListRuntimeTypeID, parentTypeID: abstractMutableList)
    runtimeRegisterTypeEdge(childTypeID: arrayListRuntimeTypeID, parentTypeID: randomAccessRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: arrayDequeRuntimeTypeID, parentTypeID: mutableListRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: arrayDequeRuntimeTypeID, parentTypeID: abstractMutableList)
    runtimeRegisterTypeEdge(childTypeID: arrayDequeRuntimeTypeID, parentTypeID: mutableCollection)
    runtimeRegisterTypeEdge(childTypeID: singletonListRuntimeTypeID, parentTypeID: listRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: singletonListRuntimeTypeID, parentTypeID: randomAccessRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: arraysBackedListRuntimeTypeID, parentTypeID: listRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: arraysBackedListRuntimeTypeID, parentTypeID: randomAccessRuntimeTypeID)
    for concreteListTypeID in [arrayListRuntimeTypeID, singletonListRuntimeTypeID, arraysBackedListRuntimeTypeID] {
        runtimeRegisterTypeEdge(childTypeID: concreteListTypeID, parentTypeID: runtimeListSerializableTypeID)
    }

    runtimeRegisterTypeEdge(childTypeID: mutableSetRuntimeTypeID, parentTypeID: mutableCollectionRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: setRuntimeTypeID, parentTypeID: collectionRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: mutableMapViewSetRuntimeTypeID, parentTypeID: mutableSetRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: mutableMapViewSetRuntimeTypeID, parentTypeID: setRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: mutableMapViewCollectionRuntimeTypeID, parentTypeID: mutableCollectionRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: hashSetRuntimeTypeID, parentTypeID: mutableSetRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: hashSetRuntimeTypeID, parentTypeID: abstractMutableSet)
    runtimeRegisterTypeEdge(childTypeID: hashSetRuntimeTypeID, parentTypeID: setRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: linkedHashSetRuntimeTypeID, parentTypeID: hashSetRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: linkedHashSetRuntimeTypeID, parentTypeID: mutableSetRuntimeTypeID)
    runtimeRegisterTypeEdge(childTypeID: linkedHashSetRuntimeTypeID, parentTypeID: setRuntimeTypeID)

    runtimeRegisterTypeEdge(childTypeID: mapRuntimeTypeIDs.mutableMap, parentTypeID: mapRuntimeTypeIDs.map)
    runtimeRegisterTypeEdge(childTypeID: mapRuntimeTypeIDs.hashMap, parentTypeID: mapRuntimeTypeIDs.mutableMap)
    runtimeRegisterTypeEdge(childTypeID: mapRuntimeTypeIDs.linkedHashMap, parentTypeID: mapRuntimeTypeIDs.hashMap)
    runtimeRegisterTypeEdge(childTypeID: treeSetRuntimeTypeID, parentTypeID: abstractMutableSet)
    runtimeRegisterTypeEdge(childTypeID: treeMapRuntimeTypeID, parentTypeID: abstractMutableMap)
}
