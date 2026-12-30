import Foundation
@testable import Runtime
import Testing

// KUU-1361: sorted collection boxes — ordering, navigation, descending
// views, and comparator dispatch.

private let comparatorInterfaceTypeID = runtimeStableNominalTypeID(fqName: "kotlin.Comparator")

private let reverseIntCompare: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    _, lhs, rhs, outThrown in
    outThrown?.pointee = 0
    if lhs == rhs { return kk_box_int(0) }
    return kk_box_int(lhs < rhs ? 1 : -1)
}

private let checkedBoundCompare: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    receiver, lhs, rhs, outThrown in
    let exception = kk_array_get(receiver, 0, nil)
    if exception != 0 {
        outThrown?.pointee = exception
        return kk_box_int(0)
    }
    outThrown?.pointee = 0
    return kk_box_int(lhs == rhs ? 0 : (lhs < rhs ? -1 : 1))
}

private func makeCheckedBoundComparator() -> Int {
    let object = kk_object_new(1, 0)
    _ = kk_array_set(object, 0, 0, nil)
    runtimeRegisterObjectType(rawValue: object, classID: comparatorInterfaceTypeID)
    _ = kk_object_register_itable_iface(object, Int(comparatorInterfaceTypeID), 0)
    _ = kk_object_register_itable_method(object, 0, 0, unsafeBitCast(checkedBoundCompare, to: Int.self))
    return object
}

private let checkedSortedComparableID = runtimeStableNominalTypeID(fqName: "kotlin.Comparable")
private let failingSortedComparable: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    receiver, _, outThrown in
    outThrown?.pointee = kk_array_get(receiver, 0, nil)
    return kk_box_int(0)
}

private let sortedCollectionIterableID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable")
private let sortedCollectionIteratorID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterator")
private let sortedCollectionIterator: KKFunctionEntryPoint1 = { receiver, outThrown in
    outThrown?.pointee = 0
    return kk_array_get(receiver, 0, nil)
}
private let sortedCollectionHasNext: KKFunctionEntryPoint1 = { receiver, outThrown in
    let count = kk_array_get(receiver, 1, nil)
    outThrown?.pointee = count == 1 ? kk_array_get(receiver, 2, nil) : 0
    return count < 2 ? 1 : 0
}
private let sortedCollectionNext: KKFunctionEntryPoint1 = { receiver, outThrown in
    let count = kk_array_get(receiver, 1, nil)
    _ = kk_array_set(receiver, 1, count + 1, nil)
    outThrown?.pointee = 0
    return kk_array_get(receiver, 0, nil)
}
private func sortedCollectionIterable(value: Int, iterationFailure: Int = 0) -> (Int, Int) {
    let iterator = kk_object_new(3, 0)
    _ = kk_array_set(iterator, 0, value, nil)
    _ = kk_array_set(iterator, 1, 0, nil)
    _ = kk_array_set(iterator, 2, iterationFailure, nil)
    runtimeRegisterObjectType(rawValue: iterator, classID: sortedCollectionIteratorID)
    _ = kk_object_register_itable_iface(iterator, Int(sortedCollectionIteratorID), 0)
    _ = kk_object_register_itable_method(iterator, 0, 0, unsafeBitCast(sortedCollectionHasNext, to: Int.self))
    _ = kk_object_register_itable_method(iterator, 0, 1, unsafeBitCast(sortedCollectionNext, to: Int.self))
    let iterable = kk_object_new(1, 0)
    _ = kk_array_set(iterable, 0, iterator, nil)
    runtimeRegisterObjectType(rawValue: iterable, classID: sortedCollectionIterableID)
    _ = kk_object_register_itable_iface(iterable, Int(sortedCollectionIterableID), 0)
    _ = kk_object_register_itable_method(iterable, 0, 0, unsafeBitCast(sortedCollectionIterator, to: Int.self))
    return (iterable, iterator)
}

private let sortedMapSourceEntryID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map.Entry")
private let sortedMapSourceID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map")
private let sortedMapEntryValue: KKFunctionEntryPoint1 = { receiver, outThrown in
    outThrown?.pointee = 0
    return kk_array_get(receiver, 1, nil)
}
private func checkedSortedSourceMap(key: Int, value: Int, iterationFailure: Int = 0) -> (Int, Int) {
    let entry = kk_object_new(2, 0)
    _ = kk_array_set(entry, 0, key, nil)
    _ = kk_array_set(entry, 1, value, nil)
    runtimeRegisterObjectType(rawValue: entry, classID: sortedMapSourceEntryID)
    _ = kk_object_register_itable_iface(entry, Int(sortedMapSourceEntryID), 0)
    _ = kk_object_register_itable_method(entry, 0, 0, unsafeBitCast(sortedCollectionIterator, to: Int.self))
    _ = kk_object_register_itable_method(entry, 0, 1, unsafeBitCast(sortedMapEntryValue, to: Int.self))
    let (entries, iterator) = sortedCollectionIterable(value: entry, iterationFailure: iterationFailure)
    let map = kk_object_new(1, 0)
    _ = kk_array_set(map, 0, entries, nil)
    runtimeRegisterObjectType(rawValue: map, classID: sortedMapSourceID)
    _ = kk_object_register_itable_iface(map, Int(sortedMapSourceID), 0)
    _ = kk_object_register_itable_method(map, 0, runtimeMapEntriesGetterSlot, unsafeBitCast(sortedCollectionIterator, to: Int.self))
    return (map, iterator)
}

private let positionCheckedCompare: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    receiver, lhs, rhs, outThrown in
    let count = kk_array_get(receiver, 1, nil) + 1
    _ = kk_array_set(receiver, 1, count, nil)
    if count == kk_array_get(receiver, 0, nil) {
        outThrown?.pointee = kk_array_get(receiver, 2, nil)
        return kk_box_int(0)
    }
    outThrown?.pointee = 0
    return kk_box_int(lhs == rhs ? 0 : (lhs < rhs ? -1 : 1))
}
private func makePositionCheckedComparator() -> Int {
    let comparator = kk_object_new(3, 0)
    _ = kk_array_set(comparator, 0, 0, nil)
    _ = kk_array_set(comparator, 1, 0, nil)
    _ = kk_array_set(comparator, 2, kk_illegal_state_exception_new(), nil)
    runtimeRegisterObjectType(rawValue: comparator, classID: comparatorInterfaceTypeID)
    _ = kk_object_register_itable_iface(comparator, Int(comparatorInterfaceTypeID), 0)
    _ = kk_object_register_itable_method(comparator, 0, 0, unsafeBitCast(positionCheckedCompare, to: Int.self))
    return comparator
}

private func makeReverseComparator() -> Int {
    let object = kk_object_new(0, 0)
    runtimeRegisterObjectType(rawValue: object, classID: comparatorInterfaceTypeID)
    _ = kk_object_register_itable_iface(object, Int(comparatorInterfaceTypeID), 0)
    _ = kk_object_register_itable_method(
        object,
        0,
        0,
        unsafeBitCast(reverseIntCompare, to: Int.self)
    )
    return object
}

private func makeTreeSet(_ elements: [Int], comparatorRaw: Int = 0) -> Int {
    let raw = kk_tree_set_new(comparatorRaw)
    for element in elements {
        _ = kk_mutable_collection_add(raw, element)
    }
    return raw
}

private func setElements(_ raw: Int) -> [Int] {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw),
          let box = tryCast(ptr, to: RuntimeSetBox.self)
    else {
        return []
    }
    return box.elements
}

private func makeTreeMap(_ pairs: [(Int, Int)], comparatorRaw: Int = 0) -> Int {
    let raw = kk_tree_map_new(comparatorRaw)
    var thrown = 0
    for (key, value) in pairs {
        _ = kk_mutable_map_put(raw, key, value, &thrown)
    }
    return raw
}

private func makeTreeMap(_ pairs: [(String, Int)]) -> Int {
    let raw = kk_tree_map_new(0)
    var thrown = 0
    for (key, value) in pairs {
        _ = kk_mutable_map_put(raw, runtimeString(key), value, &thrown)
    }
    return raw
}

private func mapKeys(_ raw: Int) -> [Int] {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw),
          let box = tryCast(ptr, to: RuntimeMapBox.self)
    else {
        return []
    }
    return box.keys
}

private func mapStringKeys(_ raw: Int) -> [String] {
    mapKeys(raw).map { runtimeString($0) }
}

@Suite(.runtimeIsolation(.all))
struct RuntimeSortedCollectionTests {
    @Test
    func checkedSortedInsertionPropagatesComparatorWithoutMutation() throws {
        let comparator = makeCheckedBoundComparator()
        let empty = makeTreeSet([], comparatorRaw: comparator)
        let populated = makeTreeSet([1, 3, 5], comparatorRaw: comparator)
        let box = try #require(runtimeSetBox(from: populated))
        let before = box.modCount
        var thrown = 0
        let view = kk_sorted_set_sub_set(populated, 1, 5, &thrown)
        #expect(thrown == 0)
        let exception = kk_illegal_state_exception_new()
        _ = kk_array_set(comparator, 0, exception, nil)
        _ = kk_mutable_set_add(empty, 2, &thrown)
        #expect(thrown == exception)
        #expect(setElements(empty).isEmpty)
        _ = kk_mutable_set_add(populated, 2, &thrown)
        #expect(thrown == exception)
        _ = kk_mutable_collection_add_throwing(view, 2, &thrown)
        #expect(thrown == exception)
        #expect(setElements(populated) == [1, 3, 5])
        #expect(box.modCount == before)
        _ = kk_array_set(comparator, 0, 0, nil)
        #expect(kk_mutable_set_add(view, 2, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_mutable_set_add(view, 2, &thrown) == 0)
        #expect(thrown == 0)
        _ = kk_mutable_collection_add_throwing(view, 6, &thrown)
        #expect(thrown != 0)
        #expect(setElements(populated) == [1, 2, 3, 5])
        #expect(box.modCount == before + 1)

        let map = makeTreeMap([(1, 10)], comparatorRaw: comparator)
        let keys = kk_sorted_map_descending_key_set(map)
        _ = kk_mutable_set_add(keys, 2, &thrown)
        #expect(thrown != 0)
        #expect(mapKeys(map) == [1])
        box.freeze()
        _ = kk_mutable_set_add(populated, 4, &thrown)
        #expect(thrown != 0)
        #expect(setElements(populated) == [1, 2, 3, 5])
    }

    @Test
    func checkedTreeSetCollectionConstructorPropagatesComparableFailure() throws {
        let failure = kk_illegal_state_exception_new()
        let comparable = kk_object_new(1, 0)
        _ = kk_array_set(comparable, 0, failure, nil)
        runtimeRegisterObjectType(rawValue: comparable, classID: checkedSortedComparableID)
        _ = kk_object_register_itable_iface(comparable, Int(checkedSortedComparableID), 0)
        _ = kk_object_register_itable_method(comparable, 0, 0, unsafeBitCast(failingSortedComparable, to: Int.self))
        let collection = registerRuntimeObject(RuntimeListBox(elements: [comparable]))
        var thrown = 0
        #expect(kk_tree_set_new_collection(collection, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == failure)
        let (iterable, iterator) = sortedCollectionIterable(value: comparable)
        #expect(kk_tree_set_new_collection(iterable, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == failure)
        #expect(kk_array_get(iterator, 1, nil) == 1)
        let (failingIterable, failingIterator) = sortedCollectionIterable(value: 7, iterationFailure: failure)
        #expect(kk_tree_set_new_collection(failingIterable, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == failure)
        #expect(kk_array_get(failingIterator, 1, nil) == 1)
        let normal = registerRuntimeObject(RuntimeListBox(elements: [3, 1, 2, 1]))
        let copied = kk_tree_set_new_collection(normal, &thrown)
        #expect(thrown == 0)
        #expect(setElements(copied) == [1, 2, 3])
        // A direct sorted source with the same comparator is copied without
        // comparing the elements again.
        let legacySorted = kk_tree_set_new_collection(collection)
        let sortedCopy = kk_tree_set_new_collection(legacySorted, &thrown)
        #expect(thrown == 0)
        #expect(setElements(sortedCopy) == [comparable])
    }

    @Test
    func checkedSortedBulkInsertionKeepsOnlyCompletedPrefix() throws {
        let comparator = makeCheckedBoundComparator()
        let base = makeTreeSet([1, 3, 5], comparatorRaw: comparator)
        var thrown = 0
        let view = kk_sorted_set_sub_set(base, 1, 5, &thrown)
        #expect(thrown == 0)
        let source = registerRuntimeObject(RuntimeListBox(elements: [2, 6, 4]))
        _ = kk_mutable_collection_addAll_throwing(view, source, &thrown)
        #expect(thrown != 0)
        #expect(setElements(base) == [1, 2, 3, 5])
        let failure = kk_illegal_state_exception_new()
        _ = kk_array_set(comparator, 0, failure, nil)
        let source2 = registerRuntimeObject(RuntimeListBox(elements: [4, 2]))
        _ = kk_mutable_collection_addAll_throwing(base, source2, &thrown)
        #expect(thrown == failure)
        #expect(setElements(base) == [1, 2, 3, 5])
    }

    @Test
    func sortedCopyRetainsEffectiveComparatorAndDoesNotCompareElements() throws {
        let comparator = makeCheckedBoundComparator()
        let original = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        let descending = kk_sorted_set_descending(original)
        let reversed = kk_sorted_set_comparator(descending)
        #expect(reversed != comparator)
        #expect(reversed != runtimeNullSentinelInt)
        #expect(kk_sorted_set_comparator(descending) == reversed)
        let reverseBox = try #require(UnsafeMutableRawPointer(bitPattern: reversed).flatMap {
            tryCast($0, to: RuntimeReverseComparatorBox.self)
        })
        #expect(reverseBox.childRefs == [comparator])
        #expect(runtimeObjectTypeID(rawValue: reversed) == comparatorInterfaceTypeID)
        let descendingBox = try #require(runtimeSetBox(from: descending))
        #expect(descendingBox.childRefs.contains(reversed))
        #expect(kk_sorted_set_comparator(kk_sorted_set_descending(descending)) == comparator)
        #expect(kk_sorted_set_comparator(original) == comparator)
        var thrown = 0
        let bounded = kk_sorted_set_sub_set(original, 2, 5, &thrown)
        #expect(thrown == 0)
        let failure = kk_illegal_state_exception_new()
        _ = kk_array_set(comparator, 0, failure, nil)
        let rootCopy = kk_tree_set_new_sorted_set(original, &thrown)
        #expect(thrown == 0)
        #expect(setElements(rootCopy) == [1, 2, 3, 4, 5])
        #expect(kk_sorted_set_comparator(rootCopy) == comparator)
        let descendingCopy = kk_tree_set_new_sorted_set(descending, &thrown)
        #expect(thrown == 0)
        #expect(setElements(descendingCopy) == [5, 4, 3, 2, 1])
        #expect(kk_sorted_set_comparator(descendingCopy) == reversed)
        let copyBox = try #require(runtimeSetBox(from: descendingCopy))
        #expect(copyBox.childRefs.contains(reversed))
        // The ordinary source constructor delegates to checked addAll after
        // obtaining the comparator; it must take the same no-recompare path.
        let sourceConstructorCopy = kk_tree_set_new(reversed)
        _ = kk_mutable_collection_addAll_throwing(sourceConstructorCopy, descending, &thrown)
        #expect(thrown == 0)
        #expect(setElements(sourceConstructorCopy) == [5, 4, 3, 2, 1])
        _ = runtimeInvokeComparator(reversed, 2, 1, outThrown: &thrown)
        #expect(thrown == failure)
        #expect(kk_tree_set_new_sorted_set(bounded, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == failure)
        #expect(kk_tree_set_new_sorted_set(bounded) == runtimeNullSentinelInt)
        _ = kk_array_set(comparator, 0, 0, nil)
        let rangeCopy = kk_tree_set_new_sorted_set(bounded, &thrown)
        #expect(thrown == 0)
        #expect(setElements(rangeCopy) == [2, 3, 4])
        #expect(kk_sorted_set_comparator(rangeCopy) == comparator)
        #expect(kk_mutable_set_add(descendingCopy, 6, &thrown) == 1)
        #expect(thrown == 0)
        #expect(setElements(descendingCopy) == [6, 5, 4, 3, 2, 1])
        #expect(setElements(original) == [1, 2, 3, 4, 5])
        #expect(runtimeInvokeComparator(reversed, 2, 1, outThrown: &thrown) < 0)
        #expect(thrown == 0)

        let natural = makeTreeSet([1, 2, 3])
        let naturalReverse = kk_sorted_set_descending(natural)
        let naturalComparator = kk_sorted_set_comparator(naturalReverse)
        #expect(naturalComparator != runtimeNullSentinelInt)
        let naturalCopy = kk_tree_set_new_sorted_set(naturalReverse, &thrown)
        #expect(thrown == 0)
        #expect(setElements(naturalCopy) == [3, 2, 1])
        #expect(kk_sorted_set_comparator(naturalCopy) == naturalComparator)
        #expect(kk_sorted_set_comparator(kk_sorted_set_descending(naturalReverse)) == runtimeNullSentinelInt)

        // Internal freeze traversal uses the same RuntimeChildReferenceProviding
        // ownership graph as retained object tracing.
        _ = runtimeFreezeObject(descendingCopy)
        #expect(kk_is_frozen(reversed) == 1)
        #expect(kk_is_frozen(comparator) == 1)
    }

    @Test
    func checkedRangeViewsPropagateComparatorFailuresAndRespectEndpoints() throws {
        let comparator = makePositionCheckedComparator()
        let failure = kk_array_get(comparator, 2, nil)
        let set = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        let map = makeTreeMap([(1, 10), (2, 20), (3, 30), (4, 40), (5, 50)], comparatorRaw: comparator)
        let setBox = try #require(runtimeSetBox(from: set))
        let mapBox = try #require(runtimeMapBox(from: map))
        let initialModCounts = (setBox.modCount, mapBox.modCount)
        var thrown = 0
        let setRange = kk_sorted_set_sub_set(set, 2, 5, &thrown)
        #expect(thrown == 0)
        let mapRange = kk_sorted_map_sub_map(map, 2, 5, &thrown)
        #expect(thrown == 0)
        let descendingSet = kk_sorted_set_descending(set)
        let descendingMap = kk_sorted_map_descending(map)

        func configure(_ position: Int) {
            _ = kk_array_set(comparator, 1, 0, nil)
            _ = kk_array_set(comparator, 0, position, nil)
        }
        func assertFailed(at position: Int = 1, _ makeView: () -> Int) {
            configure(position)
            #expect(makeView() == runtimeNullSentinelInt)
            #expect(thrown == failure)
            #expect(kk_array_get(comparator, 1, nil) == position)
        }
        assertFailed { kk_sorted_set_head_set(set, 4, &thrown) }
        assertFailed { kk_sorted_set_tail_set(set, 2, &thrown) }
        assertFailed { kk_sorted_set_sub_set(set, 2, 4, &thrown) }
        assertFailed { kk_sorted_map_head_map(map, 4, &thrown) }
        assertFailed { kk_sorted_map_tail_map(map, 2, &thrown) }
        assertFailed { kk_sorted_map_sub_map(map, 2, 4, &thrown) }
        assertFailed(at: 2) { kk_sorted_set_head_set(setRange, 4, &thrown) }
        assertFailed(at: 2) { kk_sorted_map_tail_map(mapRange, 3, &thrown) }
        assertFailed { kk_sorted_set_head_set(descendingSet, 3, &thrown) }
        assertFailed { kk_sorted_map_head_map(descendingMap, 3, &thrown) }

        configure(0)
        let head = kk_sorted_set_head_set(set, 4, &thrown)
        #expect(thrown == 0)
        #expect(kk_array_get(comparator, 1, nil) == 1)
        #expect(setElements(head) == [1, 2, 3])
        configure(0)
        let tail = kk_sorted_map_tail_map(map, 3, &thrown)
        #expect(thrown == 0)
        #expect(kk_array_get(comparator, 1, nil) == 1)
        #expect(mapKeys(tail) == [3, 4, 5])
        func assertInvalid(_ result: Int) {
            #expect(result == runtimeNullSentinelInt)
            #expect(UnsafeMutableRawPointer(bitPattern: thrown).flatMap {
                tryCast($0, to: RuntimeIllegalArgumentExceptionBox.self)
            } != nil)
        }
        assertInvalid(kk_sorted_set_tail_set(setRange, 5, &thrown))
        assertInvalid(kk_sorted_map_tail_map(mapRange, 5, &thrown))
        #expect(setElements(kk_sorted_set_head_set(setRange, 5, &thrown)) == [2, 3, 4])
        #expect(thrown == 0)
        #expect(setElements(kk_sorted_set_head_set(setRange, 2, &thrown)).isEmpty)
        #expect(thrown == 0)
        #expect(mapKeys(kk_sorted_map_head_map(mapRange, 5, &thrown)) == [2, 3, 4])
        #expect(thrown == 0)
        #expect(mapKeys(kk_sorted_map_head_map(mapRange, 2, &thrown)).isEmpty)
        #expect(thrown == 0)
        let ds = kk_sorted_set_sub_set(descendingSet, 5, 2, &thrown)
        #expect(thrown == 0)
        #expect(setElements(ds) == [5, 4, 3])
        let dm = kk_sorted_map_sub_map(descendingMap, 5, 2, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(dm) == [5, 4, 3])
        let setComparator = kk_sorted_set_comparator(ds)
        let mapComparator = kk_sorted_map_comparator(dm)
        #expect(runtimeInvokeComparator(setComparator, 5, 3, outThrown: &thrown) < 0)
        #expect(thrown == 0)
        #expect(runtimeInvokeComparator(mapComparator, 5, 3, outThrown: &thrown) < 0)
        #expect(thrown == 0)
        let descendingSetRange = kk_sorted_set_descending(setRange)
        let descendingMapRange = kk_sorted_map_descending(mapRange)
        assertInvalid(kk_sorted_set_tail_set(descendingSetRange, 5, &thrown))
        assertInvalid(kk_sorted_map_tail_map(descendingMapRange, 5, &thrown))
        #expect(setElements(kk_sorted_set_head_set(descendingSetRange, 5, &thrown)).isEmpty)
        #expect(thrown == 0)
        #expect(mapKeys(kk_sorted_map_head_map(descendingMapRange, 5, &thrown)).isEmpty)
        #expect(thrown == 0)
        #expect(setElements(set) == [1, 2, 3, 4, 5])
        #expect(mapKeys(map) == [1, 2, 3, 4, 5])
        #expect(setBox.modCount == initialModCounts.0)
        #expect(mapBox.modCount == initialModCounts.1)
    }

    @Test
    func treeSetSortsAndDedupesOnInsert() {
        let set = makeTreeSet([3, 1, 2, 1, 3])
        #expect(setElements(set) == [1, 2, 3])
    }

    @Test
    func treeSetNavigationBoundsAndNulls() {
        let set = makeTreeSet([1, 3, 5, 7])
        #expect(kk_sorted_set_lower(set, 5) == 3)
        #expect(kk_sorted_set_floor(set, 5) == 5)
        #expect(kk_sorted_set_floor(set, 4) == 3)
        #expect(kk_sorted_set_ceiling(set, 4) == 5)
        #expect(kk_sorted_set_higher(set, 5) == 7)
        #expect(kk_sorted_set_lower(set, 1) == runtimeNullSentinelInt)
        #expect(kk_sorted_set_higher(set, 7) == runtimeNullSentinelInt)
    }

    @Test
    func checkedNavigationBoundsPropagateComparatorForRootAndViews() {
        let comparator = makeCheckedBoundComparator()
        let set = makeTreeSet([1, 3, 5], comparatorRaw: comparator)
        let map = makeTreeMap([(1, 10), (3, 30), (5, 50)], comparatorRaw: comparator)
        var thrown = 123
        let setView = kk_sorted_set_descending(kk_sorted_set_sub_set(set, 1, 5, &thrown))
        #expect(thrown == 0)
        let mapRange = kk_sorted_map_sub_map(map, 1, 5, &thrown)
        #expect(thrown == 0)
        let mapView = kk_sorted_map_descending(mapRange)
        let mapKeys = kk_sorted_map_descending_key_set(mapRange)
        #expect(kk_sorted_set_lower(set, 3, &thrown) == 1)
        #expect(kk_sorted_map_higher_key(map, 3, &thrown) == 5)
        #expect(kk_sorted_set_higher(setView, 3, &thrown) == 1)
        #expect(kk_sorted_map_lower_key(mapView, 3, &thrown) == runtimeNullSentinelInt)
        #expect(kk_sorted_set_floor(mapKeys, 3, &thrown) == 3)
        #expect(thrown == 0)
        let exception = kk_illegal_state_exception_new()
        _ = kk_array_set(comparator, 0, exception, nil)
        for raw in [set, setView, mapKeys] {
            #expect(kk_sorted_set_lower(raw, 3, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
            #expect(kk_sorted_set_floor(raw, 3, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
            #expect(kk_sorted_set_ceiling(raw, 3, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
            #expect(kk_sorted_set_higher(raw, 3, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
        }
        for raw in [map, mapView] {
            #expect(kk_sorted_map_lower_key(raw, 3, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
            #expect(kk_sorted_map_floor_key(raw, 3, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
            #expect(kk_sorted_map_ceiling_key(raw, 3, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
            #expect(kk_sorted_map_higher_key(raw, 3, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
        }
    }

    @Test
    func checkedReadOnlyEndpointsDoNotCompareRootsAndPropagateViewFailures() {
        let comparator = makeCheckedBoundComparator()
        let set = makeTreeSet([1, 3, 5], comparatorRaw: comparator)
        let map = makeTreeMap([(1, 10), (3, 30), (5, 50)], comparatorRaw: comparator)
        var thrown = 123
        let setRange = kk_sorted_set_sub_set(set, 1, 5, &thrown)
        #expect(thrown == 0)
        let mapRange = kk_sorted_map_sub_map(map, 1, 5, &thrown)
        #expect(thrown == 0)
        let descending = kk_sorted_map_descending(map)
        let descendingSet = kk_sorted_set_descending(set)
        let exception = kk_illegal_state_exception_new()
        _ = kk_array_set(comparator, 0, exception, nil)
        for (raw, first, last) in [(map, 1, 5), (descending, 5, 1)] {
            let firstEntry = kk_sorted_map_first_entry(raw, &thrown)
            #expect(thrown == 0)
            #expect(kk_pair_first(firstEntry) == first)
            #expect(kk_pair_second(firstEntry) == first * 10)
            let lastEntry = kk_sorted_map_last_entry(raw, &thrown)
            #expect(thrown == 0)
            #expect(kk_pair_first(lastEntry) == last)
            #expect(kk_pair_second(lastEntry) == last * 10)
            #expect(kk_sorted_map_first_key(raw, &thrown) == first)
            #expect(thrown == 0)
            #expect(kk_sorted_map_last_key(raw, &thrown) == last)
            #expect(thrown == 0)
        }
        for (raw, first, last) in [(set, 1, 5), (descendingSet, 5, 1)] {
            #expect(kk_sorted_set_first(raw, &thrown) == first)
            #expect(thrown == 0)
            #expect(kk_sorted_set_last(raw, &thrown) == last)
            #expect(thrown == 0)
        }
        for call in [kk_sorted_map_first_entry, kk_sorted_map_last_entry, kk_sorted_map_first_key, kk_sorted_map_last_key] {
            #expect(call(mapRange, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
        }
        for call in [kk_sorted_set_first, kk_sorted_set_last] {
            #expect(call(setRange, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
        }
        let emptyMap = kk_tree_map_new(comparator)
        #expect(kk_sorted_map_first_entry(emptyMap, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
        #expect(kk_sorted_map_last_entry(emptyMap, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
    }

    @Test
    func treeSetFirstLastAndEmptyThrow() {
        var thrown = 0
        let set = makeTreeSet([4, 2, 6])
        #expect(kk_sorted_set_first(set, &thrown) == 2)
        #expect(thrown == 0)
        #expect(kk_sorted_set_last(set, &thrown) == 6)
        #expect(thrown == 0)
        let empty = kk_tree_set_new(0)
        _ = kk_sorted_set_first(empty, &thrown)
        #expect(thrown != 0)
        thrown = 0
        _ = kk_sorted_set_last(empty, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func checkedSetPollingRetainsRootIndicesThroughLiveKeyViews() throws {
        let comparator = makeCheckedBoundComparator()
        let set = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        let descRoot = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        let desc = kk_sorted_set_descending(descRoot)
        let viewRoot = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        let map = makeTreeMap([(1, 10), (2, 20), (3, 30), (4, 40), (5, 50)], comparatorRaw: comparator)
        let keys = kk_sorted_map_descending_key_set(map)
        let mapRange = makeTreeMap([(1, 10), (2, 20), (3, 30), (4, 40), (5, 50)], comparatorRaw: comparator)
        let keyView = kk_sorted_map_descending_key_set(mapRange)
        let frozen = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        let frozenBox = try #require(runtimeSetBox(from: frozen))
        frozenBox.freeze()
        var thrown = 0
        let view = kk_sorted_set_sub_set(viewRoot, 2, 5, &thrown)
        #expect(thrown == 0)
        let keyRange = kk_sorted_set_sub_set(keyView, 4, 1, &thrown)
        #expect(thrown == 0)
        let viewBox = try #require(runtimeSetBox(from: viewRoot))
        let mapRangeBox = try #require(runtimeMapBox(from: mapRange))
        let setBefore = viewBox.modCount
        let mapBefore = mapRangeBox.modCount
        let exception = kk_illegal_state_exception_new()
        _ = kk_array_set(comparator, 0, exception, nil)
        for (raw, root, first, last) in [(set, set, 1, 5), (desc, descRoot, 5, 1)] {
            let box = try #require(runtimeSetBox(from: root))
            let before = box.modCount
            #expect(kk_sorted_set_poll_first(raw, &thrown) == first)
            #expect(thrown == 0)
            #expect(kk_sorted_set_poll_last(raw, &thrown) == last)
            #expect(thrown == 0)
            #expect(box.elements == [2, 3, 4])
            #expect(box.modCount == before + 2)
        }
        let mapBox = try #require(runtimeMapBox(from: map))
        let before = mapBox.modCount
        #expect(kk_sorted_set_poll_first(keys, &thrown) == 5)
        #expect(thrown == 0)
        #expect(kk_sorted_set_poll_last(keys, &thrown) == 1)
        #expect(thrown == 0)
        #expect(mapBox.keys == [2, 3, 4])
        #expect(mapBox.modCount == before + 2)
        for raw in [view, keyRange] {
            for call in [kk_sorted_set_poll_first, kk_sorted_set_poll_last] {
                #expect(call(raw, &thrown) == runtimeNullSentinelInt)
                #expect(thrown == exception)
            }
        }
        #expect(viewBox.elements == [1, 2, 3, 4, 5])
        #expect(viewBox.modCount == setBefore)
        #expect(mapRangeBox.keys == [1, 2, 3, 4, 5])
        #expect(mapRangeBox.modCount == mapBefore)
        #expect(kk_sorted_set_poll_first(frozen, &thrown) == runtimeNullSentinelInt)
        #expect(UnsafeMutableRawPointer(bitPattern: thrown).flatMap { tryCast($0, to: RuntimeUnsupportedOperationExceptionBox.self) } != nil)
        #expect(frozenBox.elements == [1, 2, 3, 4, 5])
        _ = kk_array_set(comparator, 0, 0, nil)
        #expect(kk_sorted_set_poll_first(view, &thrown) == 2)
        #expect(thrown == 0)
        #expect(kk_sorted_set_poll_last(view, &thrown) == 4)
        #expect(thrown == 0)
        #expect(viewBox.elements == [1, 3, 5])
        #expect(viewBox.modCount == setBefore + 2)
        #expect(kk_sorted_set_poll_first(keyRange, &thrown) == 4)
        #expect(thrown == 0)
        #expect(kk_sorted_set_poll_last(keyRange, &thrown) == 2)
        #expect(thrown == 0)
        #expect(mapRangeBox.keys == [1, 3, 5])
        #expect(mapRangeBox.modCount == mapBefore + 2)
        let empty = kk_tree_set_new(comparator)
        #expect(kk_sorted_set_poll_first(empty, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
        #expect(kk_sorted_set_poll_last(empty, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
    }

    @Test
    func treeSetPollRemovesExtremes() {
        let set = makeTreeSet([1, 3, 5])
        #expect(kk_sorted_set_poll_first(set) == 1)
        #expect(kk_sorted_set_poll_last(set) == 5)
        #expect(setElements(set) == [3])
        #expect(kk_sorted_set_poll_first(makeTreeSet([])) == runtimeNullSentinelInt)
    }

    @Test
    func descendingSetIsLiveReversedView() {
        let set = makeTreeSet([1, 2, 3, 4])
        let descending = kk_sorted_set_descending(set)
        #expect(setElements(descending) == [4, 3, 2, 1])
        _ = kk_mutable_collection_add(descending, 5)
        #expect(setElements(set) == [1, 2, 3, 4, 5])
        #expect(setElements(descending) == [5, 4, 3, 2, 1])
    }

    @Test
    func sortedSetRangeViewsStayLiveAndRejectOutOfRangeAdds() {
        let set = makeTreeSet([1, 2, 4, 6])
        var thrown = 0
        let subset = kk_sorted_set_sub_set(set, 2, 5, &thrown)
        #expect(thrown == 0)
        #expect(setElements(subset) == [2, 4])

        _ = kk_mutable_set_add(set, 3, &thrown)
        #expect(thrown == 0)
        #expect(setElements(subset) == [2, 3, 4])

        _ = kk_mutable_set_remove(subset, 3, &thrown)
        #expect(thrown == 0)
        #expect(setElements(set) == [1, 2, 4, 6])

        _ = kk_mutable_set_add(subset, 5, &thrown)
        #expect(thrown != 0)
        #expect(setElements(set) == [1, 2, 4, 6])

        thrown = 0
        _ = kk_sorted_set_sub_set(set, 5, 2, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func sortedSetNestedRangeViewsValidateParentEndpoints() {
        let set = makeTreeSet([1, 2, 4, 6])
        var thrown = 0
        let subset = kk_sorted_set_sub_set(set, 2, 5, &thrown)
        #expect(thrown == 0)
        #expect(setElements(kk_sorted_set_head_set(subset, 5, &thrown)) == [2, 4])
        #expect(thrown == 0)
        #expect(setElements(kk_sorted_set_tail_set(subset, 2, &thrown)) == [2, 4])
        #expect(thrown == 0)

        _ = kk_sorted_set_head_set(subset, 1, &thrown)
        #expect(thrown != 0)
        _ = kk_sorted_set_tail_set(subset, 6, &thrown)
        #expect(thrown != 0)
        _ = kk_sorted_set_sub_set(subset, 1, 3, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func checkedDescendingIteratorTracksLiveRemovalAndCallbackFailures() throws {
        let comparator = makeCheckedBoundComparator()
        let root = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        let viewRoot = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        let map = makeTreeMap([(1, 10), (2, 20), (3, 30), (4, 40), (5, 50)], comparatorRaw: comparator)
        let keys = kk_sorted_map_descending_key_set(map)
        let frozen = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        let frozenBox = try #require(runtimeSetBox(from: frozen))
        frozenBox.freeze()
        let staleReadRoot = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        let staleRemoveRoot = makeTreeSet([1, 2, 3, 4, 5], comparatorRaw: comparator)
        var thrown = 0
        let view = kk_sorted_set_sub_set(viewRoot, 2, 5, &thrown)
        #expect(thrown == 0)
        let rootIterator = kk_sorted_set_descending_iterator(root, &thrown)
        #expect(thrown == 0)
        let keyIterator = kk_sorted_set_descending_iterator(keys, &thrown)
        #expect(thrown == 0)
        let viewIterator = kk_sorted_set_descending_iterator(view, &thrown)
        #expect(thrown == 0)
        let frozenIterator = kk_sorted_set_descending_iterator(frozen, &thrown)
        #expect(thrown == 0)
        let staleRead = kk_sorted_set_descending_iterator(staleReadRoot, &thrown)
        let staleRemove = kk_sorted_set_descending_iterator(staleRemoveRoot, &thrown)
        #expect(kk_iterator_next(staleRemove, &thrown) == 5)
        _ = kk_mutable_set_add(staleReadRoot, 6, &thrown)
        _ = kk_mutable_set_add(staleRemoveRoot, 6, &thrown)
        #expect(thrown == 0)

        func remove(_ iterator: Int) throws {
            let iface = Int(runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableIterator"))
            let entry = kk_itable_lookup_dynamic(iterator, iface, 0)
            try #require(entry != 0)
            let call = unsafeBitCast(entry, to: KKFunctionEntryPoint1.self)
            _ = call(iterator, &thrown)
        }
        func isConcurrentModification(_ handle: Int) -> Bool {
            UnsafeMutableRawPointer(bitPattern: handle).flatMap {
                tryCast($0, to: RuntimeConcurrentModificationExceptionBox.self)
            } != nil
        }
        _ = kk_iterator_next(staleRead, &thrown)
        #expect(isConcurrentModification(thrown))
        try remove(staleRemove)
        #expect(isConcurrentModification(thrown))
        #expect(setElements(staleRemoveRoot) == [1, 2, 3, 4, 5, 6])

        let exception = kk_illegal_state_exception_new()
        _ = kk_array_set(comparator, 0, exception, nil)
        let newRootIterator = kk_sorted_set_descending_iterator(root, &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_next(newRootIterator, &thrown) == 5)
        #expect(thrown == 0)
        #expect(kk_sorted_set_descending_iterator(view, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == exception)
        for (iterator, first, second) in [(rootIterator, 5, 4), (keyIterator, 1, 2), (viewIterator, 4, 3)] {
            #expect(kk_iterator_next(iterator, &thrown) == first)
            #expect(thrown == 0)
            try remove(iterator)
            #expect(thrown == 0)
            #expect(kk_iterator_next(iterator, &thrown) == second)
            #expect(thrown == 0)
            try remove(iterator)
            #expect(thrown == 0)
        }
        #expect(setElements(root) == [1, 2, 3])
        #expect(mapKeys(map) == [3, 4, 5])
        #expect(setElements(viewRoot) == [1, 2, 5])
        #expect(kk_iterator_next(frozenIterator, &thrown) == 5)
        try remove(frozenIterator)
        #expect(UnsafeMutableRawPointer(bitPattern: thrown).flatMap { tryCast($0, to: RuntimeUnsupportedOperationExceptionBox.self) } != nil)
        #expect(setElements(frozen) == [1, 2, 3, 4, 5])
        _ = kk_array_set(comparator, 0, 0, nil)
        let empty = kk_sorted_set_descending_iterator(kk_tree_set_new(comparator), &thrown)
        #expect(thrown == 0)
        #expect(kk_iterator_hasNext(empty, &thrown) == 0)
        _ = kk_iterator_next(empty, &thrown)
        #expect(UnsafeMutableRawPointer(bitPattern: thrown).flatMap { tryCast($0, to: RuntimeNoSuchElementExceptionBox.self) } != nil)
        let beforeNext = kk_sorted_set_descending_iterator(root, &thrown)
        try remove(beforeNext)
        #expect(UnsafeMutableRawPointer(bitPattern: thrown).flatMap { tryCast($0, to: RuntimeIllegalStateExceptionBox.self) } != nil)
    }

    @Test
    func descendingIteratorWalksBackwards() {
        let set = makeTreeSet([1, 2, 3])
        let iterator = kk_sorted_set_descending_iterator(set)
        var thrown = 0
        var visited: [Int] = []
        while kk_iterator_hasNext(iterator, &thrown) != 0 {
            visited.append(kk_iterator_next(iterator, &thrown))
        }
        #expect(visited == [3, 2, 1])
        #expect(thrown == 0)
    }

    @Test
    func treeSetHonoursComparator() {
        let set = makeTreeSet([1, 2, 3], comparatorRaw: makeReverseComparator())
        #expect(setElements(set) == [3, 2, 1])
        #expect(kk_sorted_set_comparator(set) != runtimeNullSentinelInt)
        #expect(kk_sorted_set_comparator(makeTreeSet([1])) == runtimeNullSentinelInt)
    }

    @Test
    func treeSetCopyConstructors() {
        let list = registerRuntimeObject(RuntimeListBox(elements: [3, 1, 2]))
        let copied = kk_tree_set_new_collection(list)
        #expect(setElements(copied) == [1, 2, 3])
        let source = makeTreeSet([1, 2, 3], comparatorRaw: makeReverseComparator())
        let reordered = kk_tree_set_new_sorted_set(source)
        #expect(setElements(reordered) == [3, 2, 1])
    }

    @Test
    func sortedCopyConstructorsKeepCheckedAndLegacyComparatorPolicy() {
        let comparator = makeReverseComparator()
        let set = makeTreeSet([1, 2, 3], comparatorRaw: comparator)
        let map = makeTreeMap([(1, 10), (2, 20), (3, 30)], comparatorRaw: comparator)
        let list = registerRuntimeObject(RuntimeListBox(elements: [3, 1, 2]))
        let plain = registerRuntimeObject(RuntimeMapBox(keys: [3, 1, 2], values: [30, 10, 20]))
        for checked in [false, true] {
            var thrown = 123
            func invoke(_ call: (Int, UnsafeMutablePointer<Int>?) -> Int, _ raw: Int) -> Int {
                if checked { return call(raw, &thrown) }
                return call(raw, nil)
            }

            let naturalSet = invoke(kk_tree_set_new_collection, set)
            #expect(setElements(naturalSet) == [1, 2, 3])
            #expect(kk_sorted_set_comparator(naturalSet) == runtimeNullSentinelInt)
            let sortedSet = invoke(kk_tree_set_new_sorted_set, set)
            #expect(sortedSet != set)
            #expect(setElements(sortedSet) == [3, 2, 1])
            #expect(kk_sorted_set_comparator(sortedSet) == comparator)
            let fallbackSet = invoke(kk_tree_set_new_sorted_set, list)
            #expect(setElements(fallbackSet) == [1, 2, 3])
            #expect(kk_sorted_set_comparator(fallbackSet) == runtimeNullSentinelInt)

            let naturalMap = invoke(kk_tree_map_new_map, map)
            #expect(mapKeys(naturalMap) == [1, 2, 3])
            #expect(kk_sorted_map_comparator(naturalMap) == runtimeNullSentinelInt)
            let sortedMap = invoke(kk_tree_map_new_sorted_map, map)
            #expect(sortedMap != map)
            #expect(mapKeys(sortedMap) == [3, 2, 1])
            #expect(kk_sorted_map_comparator(sortedMap) == comparator)
            let fallbackMap = invoke(kk_tree_map_new_sorted_map, plain)
            #expect(mapKeys(fallbackMap) == [1, 2, 3])
            #expect(kk_sorted_map_comparator(fallbackMap) == runtimeNullSentinelInt)
            for copy in [naturalMap, sortedMap, fallbackMap] {
                #expect(kk_map_get(copy, 2) == 20)
            }
            #expect(thrown == (checked ? 0 : 123))
        }
    }

    @Test
    func treeMapSortsKeysAndReadsValues() {
        let map = makeTreeMap([(3, 30), (1, 10), (2, 20)])
        #expect(mapKeys(map) == [1, 2, 3])
        #expect(kk_map_get(map, 2) == 20)
    }

    @Test
    func treeMapNavigation() {
        let map = makeTreeMap([(1, 10), (3, 30), (5, 50)])
        #expect(kk_sorted_map_lower_key(map, 3) == 1)
        #expect(kk_sorted_map_floor_key(map, 4) == 3)
        #expect(kk_sorted_map_ceiling_key(map, 4) == 5)
        #expect(kk_sorted_map_higher_key(map, 3) == 5)
        #expect(kk_sorted_map_lower_key(map, 1) == runtimeNullSentinelInt)
        #expect(kk_sorted_map_higher_key(map, 5) == runtimeNullSentinelInt)
        var thrown = 0
        #expect(kk_sorted_map_first_key(map, &thrown) == 1)
        #expect(kk_sorted_map_last_key(map, &thrown) == 5)
        let empty = kk_tree_map_new(0)
        thrown = 0
        _ = kk_sorted_map_first_key(empty, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func checkedMapPollingMutatesOnlyTheResolvedEndpoint() throws {
        let comparator = makeCheckedBoundComparator()
        let pairs = [(1, 10), (2, 20), (3, 30), (4, 40), (5, 50)]
        let map = makeTreeMap(pairs, comparatorRaw: comparator)
        let descendingRoot = makeTreeMap(pairs, comparatorRaw: comparator)
        let descending = kk_sorted_map_descending(descendingRoot)
        let viewRoot = makeTreeMap(pairs, comparatorRaw: comparator)
        let frozen = makeTreeMap(pairs, comparatorRaw: comparator)
        let frozenBox = try #require(runtimeMapBox(from: frozen))
        frozenBox.freeze()
        var thrown = 0
        let view = kk_sorted_map_sub_map(viewRoot, 2, 5, &thrown)
        #expect(thrown == 0)
        let viewRootBox = try #require(runtimeMapBox(from: viewRoot))
        let before = viewRootBox.modCount
        let exception = kk_illegal_state_exception_new()
        _ = kk_array_set(comparator, 0, exception, nil)
        for (raw, root, first, last) in [(map, map, 1, 5), (descending, descendingRoot, 5, 1)] {
            let box = try #require(runtimeMapBox(from: root))
            let before = box.modCount
            let firstEntry = kk_sorted_map_poll_first_entry(raw, &thrown)
            #expect(thrown == 0)
            #expect(kk_pair_first(firstEntry) == first)
            #expect(kk_pair_second(firstEntry) == first * 10)
            let lastEntry = kk_sorted_map_poll_last_entry(raw, &thrown)
            #expect(thrown == 0)
            #expect(kk_pair_first(lastEntry) == last)
            #expect(kk_pair_second(lastEntry) == last * 10)
            #expect(box.keys == [2, 3, 4])
            #expect(box.modCount == before + 2)
        }
        for call in [kk_sorted_map_poll_first_entry, kk_sorted_map_poll_last_entry] {
            #expect(call(view, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == exception)
            #expect(viewRootBox.modCount == before)
            #expect(viewRootBox.keys == [1, 2, 3, 4, 5])
        }
        #expect(kk_sorted_map_poll_first_entry(frozen, &thrown) == runtimeNullSentinelInt)
        #expect(UnsafeMutableRawPointer(bitPattern: thrown).flatMap { tryCast($0, to: RuntimeUnsupportedOperationExceptionBox.self) } != nil)
        #expect(frozenBox.keys == [1, 2, 3, 4, 5])
        _ = kk_array_set(comparator, 0, 0, nil)
        let first = kk_sorted_map_poll_first_entry(view, &thrown)
        #expect(thrown == 0)
        #expect(kk_pair_first(first) == 2)
        let last = kk_sorted_map_poll_last_entry(view, &thrown)
        #expect(thrown == 0)
        #expect(kk_pair_first(last) == 4)
        #expect(viewRootBox.keys == [1, 3, 5])
        #expect(viewRootBox.modCount == before + 2)
        let empty = kk_tree_map_new(comparator)
        #expect(kk_sorted_map_poll_first_entry(empty, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
        #expect(kk_sorted_map_poll_last_entry(empty, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
    }

    @Test
    func treeMapEntryAndPollEntrySnapshots() {
        let map = makeTreeMap([(1, 10), (2, 20), (3, 30)])
        let first = kk_sorted_map_first_entry(map)
        #expect(kk_pair_first(first) == 1)
        #expect(kk_pair_second(first) == 10)
        let last = kk_sorted_map_last_entry(map)
        #expect(kk_pair_first(last) == 3)
        #expect(kk_pair_second(last) == 30)
        let polledFirst = kk_sorted_map_poll_first_entry(map)
        #expect(kk_pair_first(polledFirst) == 1)
        let polledLast = kk_sorted_map_poll_last_entry(map)
        #expect(kk_pair_first(polledLast) == 3)
        #expect(mapKeys(map) == [2])
        #expect(kk_sorted_map_first_entry(kk_tree_map_new(0)) == runtimeNullSentinelInt)
    }

    @Test
    func mapEntryRoutesKeepFreshSnapshotsAndFailureSlots() {
        let wrong = kk_tree_set_new(0)
        for checked in [false, true] {
            for first in [false, true] {
                let get = first ? kk_sorted_map_first_entry : kk_sorted_map_last_entry
                let poll = first ? kk_sorted_map_poll_first_entry : kk_sorted_map_poll_last_entry
                var thrown = 0
                func invoke(_ call: (Int, UnsafeMutablePointer<Int>?) -> Int, _ raw: Int) -> Int {
                    if checked { return call(raw, &thrown) }
                    return call(raw, nil)
                }
                for raw in [0, runtimeNullSentinelInt, wrong, kk_tree_map_new(0)] {
                    thrown = 123
                    #expect(invoke(get, raw) == runtimeNullSentinelInt)
                    #expect(thrown == (checked ? 0 : 123))
                    thrown = 123
                    #expect(invoke(poll, raw) == runtimeNullSentinelInt)
                    #expect(thrown == (checked ? 0 : 123))
                }
                let root = makeTreeMap([(1, 10), (2, 20)])
                let descending = kk_sorted_map_descending(root)
                let key = first ? 2 : 1
                let entry = invoke(get, descending)
                let other = invoke(get, descending)
                #expect(entry != other)
                #expect(kk_pair_first(entry) == key)
                #expect(kk_pair_second(entry) == key * 10)
                #expect(mapKeys(root) == [1, 2])
                let removed = invoke(poll, descending)
                #expect(removed != entry)
                #expect(kk_pair_first(removed) == key)
                #expect(kk_pair_second(removed) == key * 10)
                #expect(mapKeys(root) == [first ? 1 : 2])
                #expect(kk_pair_second(entry) == key * 10)
            }
        }
    }

    @Test
    func descendingMapAndKeySetAreLiveViews() {
        let map = makeTreeMap([(1, 10), (2, 20), (3, 30)])
        let descending = kk_sorted_map_descending(map)
        #expect(mapKeys(descending) == [3, 2, 1])
        let keys = kk_sorted_map_descending_key_set(map)
        #expect(setElements(keys) == [3, 2, 1])
        var thrown = 0
        _ = kk_mutable_map_put(descending, 4, 40, &thrown)
        #expect(mapKeys(map) == [1, 2, 3, 4])
        #expect(mapKeys(descending) == [4, 3, 2, 1])
        #expect(kk_map_get(map, 4) == 40)
    }

    @Test
    func sortedMapRangeViewsStayLiveAndRejectOutOfRangePuts() {
        let map = makeTreeMap([(1, 10), (2, 20), (4, 40), (6, 60)])
        var thrown = 0
        let subMap = kk_sorted_map_sub_map(map, 2, 5, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(subMap) == [2, 4])
        #expect(runtimeValuesEqual(subMap, makeTreeMap([(2, 20), (4, 40)])))

        _ = kk_mutable_map_put(map, 3, 30, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(subMap) == [2, 3, 4])

        _ = kk_mutable_map_remove(subMap, 3, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(map) == [1, 2, 4, 6])

        _ = kk_mutable_map_put(subMap, 5, 50, &thrown)
        #expect(thrown != 0)
        #expect(mapKeys(map) == [1, 2, 4, 6])

        thrown = 0
        _ = kk_sorted_map_sub_map(map, 5, 2, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func sortedMapHeadAndTailRangeViewsStayLive() {
        let map = makeTreeMap([(1, 10), (2, 20), (4, 40), (6, 60)])
        var thrown = 0

        let headMap = kk_sorted_map_head_map(map, 4, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(headMap) == [1, 2])

        let tailMap = kk_sorted_map_tail_map(map, 4, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(tailMap) == [4, 6])

        _ = kk_mutable_map_put(map, 3, 30, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(headMap) == [1, 2, 3])
        #expect(mapKeys(tailMap) == [4, 6])

        _ = kk_mutable_map_put(headMap, 4, 40, &thrown)
        #expect(thrown != 0)
        thrown = 0
        _ = kk_mutable_map_put(tailMap, 3, 30, &thrown)
        #expect(thrown != 0)

        thrown = 0
        let subMap = kk_sorted_map_sub_map(map, 2, 6, &thrown)
        #expect(thrown == 0)
        let nestedHeadMap = kk_sorted_map_head_map(subMap, 6, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(nestedHeadMap) == [2, 3, 4])
        let nestedTailMap = kk_sorted_map_tail_map(subMap, 2, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(nestedTailMap) == [2, 3, 4])

        _ = kk_sorted_map_head_map(subMap, 7, &thrown)
        #expect(thrown != 0)
        thrown = 0
        _ = kk_sorted_map_tail_map(subMap, 1, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func sortedMapNestedRangeViewsValidateParentEndpoints() {
        let map = makeTreeMap([(1, 10), (2, 20), (4, 40), (6, 60)])
        var thrown = 0
        let subMap = kk_sorted_map_sub_map(map, 2, 5, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(kk_sorted_map_sub_map(subMap, 2, 5, &thrown)) == [2, 4])
        #expect(thrown == 0)

        _ = kk_sorted_map_sub_map(subMap, 1, 3, &thrown)
        #expect(thrown != 0)
        _ = kk_sorted_map_sub_map(subMap, 2, 6, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func sortedMapRangeViewsCountIsEmptyAndValuesUseWindow() {
        let map = makeTreeMap([(1, 10), (2, 20), (4, 40), (6, 60), (8, 80), (10, 100)])
        var thrown = 0
        let subMap = kk_sorted_map_sub_map(map, 2, 8, &thrown)
        #expect(thrown == 0)
        #expect(kk_map_size(subMap) == 3)
        #expect(kk_map_is_empty(subMap) == 0)
        #expect(mapKeys(subMap) == [2, 4, 6])
        #expect(runtimeMapBox(from: subMap)?.values == [20, 40, 60])
        #expect(runtimeMapBox(from: subMap)?.entryValues.map(\.legacyRawValue) == [20, 40, 60])

        let empty = kk_sorted_map_sub_map(map, 3, 4, &thrown)
        #expect(thrown == 0)
        #expect(kk_map_size(empty) == 0)
        #expect(kk_map_is_empty(empty) == 1)
        #expect(mapKeys(empty) == [])

        let headMap = kk_sorted_map_head_map(map, 6, &thrown)
        let tailMap = kk_sorted_map_tail_map(map, 6, &thrown)
        #expect(thrown == 0)
        #expect(kk_map_size(headMap) == 3)
        #expect(mapKeys(headMap) == [1, 2, 4])
        #expect(kk_map_size(tailMap) == 3)
        #expect(mapKeys(tailMap) == [6, 8, 10])

        let nested = kk_sorted_map_sub_map(subMap, 4, 8, &thrown)
        #expect(thrown == 0)
        #expect(kk_map_size(nested) == 2)
        #expect(mapKeys(nested) == [4, 6])

        _ = kk_mutable_map_put(map, 5, 50, &thrown)
        #expect(thrown == 0)
        #expect(kk_map_size(subMap) == 4)
        #expect(kk_map_size(nested) == 3)
        _ = kk_mutable_map_remove(map, 4, &thrown)
        #expect(thrown == 0)
        #expect(kk_map_size(nested) == 2)
        #expect(mapKeys(nested) == [5, 6])
    }

    @Test
    func sortedMapDescendingRangeViewKeepsWindowOrder() {
        let map = makeTreeMap([(1, 10), (2, 20), (4, 40), (6, 60), (8, 80), (10, 100)])
        var thrown = 0
        let descending = kk_sorted_map_descending(map)
        #expect(mapKeys(descending) == [10, 8, 6, 4, 2, 1])
        #expect(kk_map_size(descending) == 6)
        #expect(kk_map_is_empty(descending) == 0)

        let ranged = kk_sorted_map_sub_map(descending, 8, 2, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(ranged) == [8, 6, 4])
        #expect(runtimeMapBox(from: ranged)?.values == [80, 60, 40])
        #expect(kk_map_size(ranged) == 3)
        #expect(kk_map_is_empty(ranged) == 0)

        _ = kk_mutable_map_put(map, 5, 50, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(ranged) == [8, 6, 5, 4])
        #expect(kk_map_size(ranged) == 4)
    }

    @Test
    func sortedMapStringKeyRangeViewUsesOrderedWindow() {
        let map = makeTreeMap([("a", 1), ("c", 3), ("e", 5), ("g", 7), ("i", 9)])
        var thrown = 0
        let subMap = kk_sorted_map_sub_map(map, runtimeString("b"), runtimeString("h"), &thrown)
        #expect(thrown == 0)
        #expect(kk_map_size(subMap) == 3)
        #expect(kk_map_is_empty(subMap) == 0)
        #expect(mapStringKeys(subMap) == ["c", "e", "g"])
        #expect(runtimeMapBox(from: subMap)?.values == [3, 5, 7])

        let empty = kk_sorted_map_sub_map(map, runtimeString("b"), runtimeString("c"), &thrown)
        #expect(thrown == 0)
        #expect(kk_map_size(empty) == 0)
        #expect(kk_map_is_empty(empty) == 1)
        #expect(mapStringKeys(empty) == [])
    }

    @Test
    func mutableMapIteratorOverRangeViewRemovesThroughView() {
        let map = makeTreeMap([(1, 10), (2, 20), (4, 40), (6, 60), (8, 80), (10, 100)])
        var thrown = 0
        let subMap = kk_sorted_map_sub_map(map, 2, 8, &thrown)
        #expect(thrown == 0)
        let iterator = kk_mutable_map_iterator(subMap)

        #expect(kk_mutable_map_iterator_hasNext(iterator) == 1)
        var entry = kk_mutable_map_iterator_next(iterator, &thrown)
        #expect(thrown == 0)
        #expect(kk_pair_first(entry) == 2)
        #expect(kk_pair_second(entry) == 20)
        _ = kk_mutable_map_iterator_remove(iterator, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(subMap) == [4, 6])

        entry = kk_mutable_map_iterator_next(iterator, &thrown)
        #expect(thrown == 0)
        #expect(kk_pair_first(entry) == 4)
        #expect(kk_pair_second(entry) == 40)
        _ = kk_mutable_map_iterator_remove(iterator, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(map) == [1, 6, 8, 10])
        #expect(mapKeys(subMap) == [6])

        #expect(kk_mutable_map_iterator_hasNext(iterator) == 1)
        entry = kk_mutable_map_iterator_next(iterator, &thrown)
        #expect(thrown == 0)
        #expect(kk_pair_first(entry) == 6)
        #expect(kk_pair_second(entry) == 60)
        #expect(kk_mutable_map_iterator_hasNext(iterator) == 0)
        _ = kk_mutable_map_iterator_next(iterator, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func sortedMapCopyRetainsEffectiveComparatorAndAlignedValues() throws {
        let comparator = makeCheckedBoundComparator()
        let original = makeTreeMap([(1, 10), (2, runtimeNullSentinelInt), (3, 30),
                                    (4, 40), (5, 50)], comparatorRaw: comparator)
        let descending = kk_sorted_map_descending(original)
        let reversed = kk_sorted_map_comparator(descending)
        #expect(reversed != comparator)
        #expect(reversed != runtimeNullSentinelInt)
        #expect(kk_sorted_map_comparator(descending) == reversed)
        #expect(kk_sorted_map_comparator(kk_sorted_map_descending(descending)) == comparator)
        #expect(kk_sorted_map_comparator(original) == comparator)
        let keys = kk_map_keys(descending)
        #expect(kk_sorted_set_comparator(keys) == reversed)
        let descendingBox = try #require(runtimeMapBox(from: descending))
        #expect(descendingBox.childRefs.contains(reversed))
        let reverseBox = try #require(UnsafeMutableRawPointer(bitPattern: reversed).flatMap {
            tryCast($0, to: RuntimeReverseComparatorBox.self)
        })
        #expect(reverseBox.childRefs == [comparator])
        var thrown = 0
        let bounded = kk_sorted_map_sub_map(original, 2, 5, &thrown)
        #expect(thrown == 0)
        let failure = kk_illegal_state_exception_new()
        _ = kk_array_set(comparator, 0, failure, nil)
        let rootCopy = kk_tree_map_new_sorted_map(original, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(rootCopy) == [1, 2, 3, 4, 5])
        #expect(runtimeMapBox(from: rootCopy)?.values == [10, runtimeNullSentinelInt, 30, 40, 50])
        #expect(kk_sorted_map_comparator(rootCopy) == comparator)
        let descendingCopy = kk_tree_map_new_sorted_map(descending, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(descendingCopy) == [5, 4, 3, 2, 1])
        #expect(runtimeMapBox(from: descendingCopy)?.values == [50, 40, 30, runtimeNullSentinelInt, 10])
        #expect(kk_sorted_map_comparator(descendingCopy) == reversed)
        let copyBox = try #require(runtimeMapBox(from: descendingCopy))
        #expect(copyBox.childRefs.contains(reversed))
        let sourceConstructorCopy = kk_tree_map_new(reversed)
        _ = kk_mutable_map_putAll(sourceConstructorCopy, descending, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(sourceConstructorCopy) == [5, 4, 3, 2, 1])
        #expect(runtimeMapBox(from: sourceConstructorCopy)?.values == [50, 40, 30, runtimeNullSentinelInt, 10])
        _ = runtimeInvokeComparator(reversed, 2, 1, outThrown: &thrown)
        #expect(thrown == failure)
        #expect(kk_tree_map_new_sorted_map(bounded, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == failure)
        #expect(kk_tree_map_new_sorted_map(bounded) == runtimeNullSentinelInt)
        _ = kk_array_set(comparator, 0, 0, nil)
        let freshBounded = kk_sorted_map_sub_map(original, 2, 5, &thrown)
        #expect(thrown == 0)
        let rangeCopy = kk_tree_map_new_sorted_map(freshBounded, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(rangeCopy) == [2, 3, 4])
        #expect(runtimeMapBox(from: rangeCopy)?.values == [runtimeNullSentinelInt, 30, 40])
        #expect(kk_sorted_map_comparator(rangeCopy) == comparator)
        _ = kk_mutable_map_put(descendingCopy, 6, 60, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(descendingCopy) == [6, 5, 4, 3, 2, 1])
        #expect(runtimeMapBox(from: descendingCopy)?.values == [60, 50, 40, 30, runtimeNullSentinelInt, 10])
        #expect(mapKeys(original) == [1, 2, 3, 4, 5])
        #expect(runtimeInvokeComparator(reversed, 2, 1, outThrown: &thrown) < 0)
        #expect(thrown == 0)

        let natural = makeTreeMap([(1, 10), (2, 20)])
        let naturalReverse = kk_sorted_map_descending(natural)
        let naturalComparator = kk_sorted_map_comparator(naturalReverse)
        #expect(naturalComparator != runtimeNullSentinelInt)
        let naturalCopy = kk_tree_map_new_sorted_map(naturalReverse, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(naturalCopy) == [2, 1])
        #expect(runtimeMapBox(from: naturalCopy)?.values == [20, 10])
        #expect(kk_sorted_map_comparator(naturalCopy) == naturalComparator)
        #expect(kk_sorted_map_comparator(kk_sorted_map_descending(naturalReverse)) == runtimeNullSentinelInt)

        _ = runtimeFreezeObject(descendingCopy)
        #expect(kk_is_frozen(reversed) == 1)
        #expect(kk_is_frozen(comparator) == 1)
    }

    @Test
    func checkedSortedMapPutAndPutAllKeepAlignedCompletedPrefix() throws {
        let comparator = makeCheckedBoundComparator()
        let empty = makeTreeMap([], comparatorRaw: comparator)
        let root = makeTreeMap([(1, 10), (3, runtimeNullSentinelInt), (5, 50)], comparatorRaw: comparator)
        let box = try #require(runtimeMapBox(from: root))
        let before = box.modCount
        var thrown = 0
        let view = kk_sorted_map_sub_map(root, 1, 5, &thrown)
        #expect(thrown == 0)
        let failure = kk_illegal_state_exception_new()
        _ = kk_array_set(comparator, 0, failure, nil)
        for map in [empty, root, view] {
            _ = kk_mutable_map_put(map, 2, 20, &thrown)
            #expect(thrown == failure)
        }
        let source = registerRuntimeObject(RuntimeMapBox(keys: [2, 4], values: [20, 40]))
        _ = kk_mutable_map_putAll(root, source, &thrown)
        #expect(thrown == failure)
        #expect(mapKeys(empty).isEmpty)
        #expect(mapKeys(root) == [1, 3, 5])
        #expect(box.values == [10, runtimeNullSentinelInt, 50])
        #expect(box.modCount == before)

        _ = kk_array_set(comparator, 0, 0, nil)
        #expect(kk_mutable_map_put(view, 2, 20, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
        #expect(kk_mutable_map_put(view, 2, 22, &thrown) == 20)
        #expect(thrown == 0)
        #expect(kk_mutable_map_put(view, 3, 30, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == 0)
        #expect(box.modCount == before + 1)
        let partial = registerRuntimeObject(RuntimeMapBox(keys: [4, 6, 1], values: [40, 60, 11]))
        _ = kk_mutable_map_putAll(view, partial, &thrown)
        #expect(thrown != 0)
        #expect(mapKeys(root) == [1, 2, 3, 4, 5])
        #expect(box.values == [10, 22, 30, 40, 50])
        #expect(box.modCount == before + 2)
    }

    @Test
    func checkedTreeMapConstructorStopsSourceAtFirstOrderingOrIteratorFailure() throws {
        let failure = kk_illegal_state_exception_new()
        let comparable = kk_object_new(1, 0)
        _ = kk_array_set(comparable, 0, failure, nil)
        runtimeRegisterObjectType(rawValue: comparable, classID: checkedSortedComparableID)
        _ = kk_object_register_itable_iface(comparable, Int(checkedSortedComparableID), 0)
        _ = kk_object_register_itable_method(comparable, 0, 0, unsafeBitCast(failingSortedComparable, to: Int.self))
        let (map, iterator) = checkedSortedSourceMap(key: comparable, value: 10)
        var thrown = 0
        #expect(kk_tree_map_new_map(map, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == failure)
        #expect(kk_array_get(iterator, 1, nil) == 1)
        let (failingMap, failingIterator) = checkedSortedSourceMap(key: 7, value: 10, iterationFailure: failure)
        #expect(kk_tree_map_new_map(failingMap, &thrown) == runtimeNullSentinelInt)
        #expect(thrown == failure)
        #expect(kk_array_get(failingIterator, 1, nil) == 1)

        let normal = registerRuntimeObject(RuntimeMapBox(keys: [3, 1, 2], values: [30, 10, runtimeNullSentinelInt]))
        let copied = kk_tree_map_new_map(normal, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(copied) == [1, 2, 3])
        #expect(runtimeMapBox(from: copied)?.values == [10, runtimeNullSentinelInt, 30])
        let legacyCopy = kk_tree_map_new_map(normal, nil)
        #expect(mapKeys(legacyCopy) == [1, 2, 3])
        #expect(runtimeMapBox(from: legacyCopy)?.values == [10, runtimeNullSentinelInt, 30])


        // A matching direct sorted source is copied without comparing again.
        _ = kk_array_set(comparable, 0, 0, nil)
        let sorted = kk_tree_map_new(0)
        _ = kk_mutable_map_put(sorted, comparable, 10, &thrown)
        #expect(thrown == 0)
        _ = kk_array_set(comparable, 0, failure, nil)
        let matching = kk_tree_map_new_map(sorted, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(matching) == [comparable])
        #expect(runtimeMapBox(from: matching)?.values == [10])
    }

    @Test
    func treeMapHonoursComparatorAndCopyConstructors() {
        let map = makeTreeMap([(1, 10), (2, 20), (3, 30)], comparatorRaw: makeReverseComparator())
        #expect(mapKeys(map) == [3, 2, 1])
        #expect(kk_sorted_map_comparator(map) != runtimeNullSentinelInt)
        let plain = registerRuntimeObject(RuntimeMapBox(keys: [2, 1], values: [20, 10]))
        let copied = kk_tree_map_new_map(plain)
        #expect(mapKeys(copied) == [1, 2])
        let reordered = kk_tree_map_new_sorted_map(map)
        #expect(mapKeys(reordered) == [3, 2, 1])
    }

    @Test
    func sortedTypeIDsFormTheExpectedHierarchy() {
        registerSortedCollectionTypeEdgesOnce()
        #expect(runtimeIsAssignable(sourceTypeID: treeSetRuntimeTypeID, targetTypeID: navigableSetRuntimeTypeID))
        #expect(runtimeIsAssignable(sourceTypeID: navigableSetRuntimeTypeID, targetTypeID: sortedSetRuntimeTypeID))
        #expect(runtimeIsAssignable(sourceTypeID: treeSetRuntimeTypeID, targetTypeID: sortedSetRuntimeTypeID))
        #expect(runtimeIsAssignable(sourceTypeID: treeMapRuntimeTypeID, targetTypeID: navigableMapRuntimeTypeID))
        #expect(runtimeIsAssignable(sourceTypeID: navigableMapRuntimeTypeID, targetTypeID: sortedMapRuntimeTypeID))
        #expect(runtimeIsAssignable(sourceTypeID: treeMapRuntimeTypeID, targetTypeID: sortedMapRuntimeTypeID))
        #expect(runtimeIsAssignable(sourceTypeID: treeSetRuntimeTypeID, targetTypeID: setRuntimeTypeID))
        #expect(runtimeIsAssignable(sourceTypeID: treeMapRuntimeTypeID, targetTypeID: mutableMapRuntimeTypeID))
    }
}

extension RuntimeSortedCollectionTests {
    @Test(arguments: [false, true])
    func sortedSetNestedViewsRejectInclusiveExcludedEndpoints(reverse: Bool) throws {
        let set = makeTreeSet([1, 2, 4, 5, 6], comparatorRaw: reverse ? makeReverseComparator() : 0)
        let (lower, upper) = reverse ? (5, 2) : (2, 5)
        var thrown = 0
        let subset = kk_sorted_set_sub_set(set, lower, upper, &thrown)
        try #require(thrown == 0)
        let descending = kk_sorted_set_descending(subset)

        func assertRejected(_ result: Int) {
            #expect(result == runtimeNullSentinelInt)
            let exception = UnsafeMutableRawPointer(bitPattern: thrown).flatMap {
                tryCast($0, to: RuntimeIllegalArgumentExceptionBox.self)
            }
            #expect(exception != nil)
        }
        assertRejected(kk_sorted_set_tail_set(subset, upper, &thrown))
        assertRejected(kk_sorted_set_sub_set(subset, upper, upper, &thrown))
        assertRejected(kk_sorted_set_tail_set(descending, upper, &thrown))

        let same = kk_sorted_set_head_set(subset, upper, &thrown)
        #expect(thrown == 0)
        let empty = kk_sorted_set_head_set(descending, upper, &thrown)
        #expect(thrown == 0)
        #expect(setElements(empty).isEmpty)
        #expect(kk_mutable_set_add(set, 3, &thrown) != 0)
        #expect(setElements(same) == (reverse ? [5, 4, 3] : [2, 3, 4]))
    }

    @Test(arguments: [false, true])
    func sortedMapNestedViewsRejectInclusiveExcludedEndpoints(reverse: Bool) throws {
        let map = makeTreeMap([(1, 10), (2, 20), (4, 40), (5, 50), (6, 60)],
                              comparatorRaw: reverse ? makeReverseComparator() : 0)
        let (lower, upper) = reverse ? (5, 2) : (2, 5)
        var thrown = 0
        let submap = kk_sorted_map_sub_map(map, lower, upper, &thrown)
        try #require(thrown == 0)
        let descending = kk_sorted_map_descending(submap)

        func assertRejected(_ result: Int) {
            #expect(result == runtimeNullSentinelInt)
            let exception = UnsafeMutableRawPointer(bitPattern: thrown).flatMap {
                tryCast($0, to: RuntimeIllegalArgumentExceptionBox.self)
            }
            #expect(exception != nil)
        }
        assertRejected(kk_sorted_map_tail_map(submap, upper, &thrown))
        assertRejected(kk_sorted_map_sub_map(submap, upper, upper, &thrown))
        assertRejected(kk_sorted_map_tail_map(descending, upper, &thrown))

        let same = kk_sorted_map_head_map(submap, upper, &thrown)
        #expect(thrown == 0)
        let empty = kk_sorted_map_head_map(descending, upper, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(empty).isEmpty)
        _ = kk_mutable_map_put(map, 3, 30, &thrown)
        #expect(thrown == 0)
        #expect(mapKeys(same) == (reverse ? [5, 4, 3] : [2, 3, 4]))
    }
}
