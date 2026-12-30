@testable import Runtime
import Testing

/// KUU-3963: bound `::class` on stdlib-produced collections/iterators must
/// reflect the JVM implementation class names (`java.util.Arrays.ArrayItr`,
/// `java.util.LinkedHashMap.LinkedKeySet`, JVM-anonymous iterators → null)
/// instead of the erased `List`/`Iterator` interface tags.
@Suite(.runtimeParallelUse)
struct RuntimeReflectedClassNameTests {
    private func kclassNames(ofObjectRaw raw: Int) -> (simple: String?, qualified: String?) {
        // Runtime metadata owns the interned KClass. These lookups borrow
        // the shared handle rather than retaining an independently owned box.
        let simpleClass = __kk_kclass_of(raw, 0, 0)
        let simpleName = __kk_kclass_simple_name(simpleClass)
        let qualifiedClass = __kk_kclass_of(raw, 0, 0)
        let qualifiedName = __kk_kclass_qualified_name(qualifiedClass)

        #expect(simpleClass == qualifiedClass)
        #expect(runtimeKClassBox(from: simpleClass) != nil)

        func decode(_ name: Int) -> String? {
            guard name != runtimeNullSentinelInt else { return nil }
            return extractString(from: UnsafeMutableRawPointer(bitPattern: name))
        }
        return (decode(simpleName), decode(qualifiedName))
    }

    private func makeList(count: Int, typeID: Int64) -> Int {
        let elements = (0..<count).map { kk_box_int($0) }
        return registerRuntimeObject(RuntimeListBox(elements: elements), typeID: typeID)
    }

    private func makeSet(count: Int, readOnly: Bool = false, typeID: Int64 = setRuntimeTypeID) -> Int {
        let elements = (0..<count).map { kk_box_int($0) }
        let raw = registerRuntimeObject(RuntimeSetBox(elements: elements), typeID: typeID)
        if readOnly {
            runtimeSetBox(from: raw)?.freeze()
        }
        return raw
    }

    private func makeMap(count: Int, readOnly: Bool = false, typeID: Int64 = mapRuntimeTypeID) -> Int {
        let keys = (0..<count).map { kk_box_int($0) }
        let values = (0..<count).map { kk_box_int($0) }
        let raw = registerRuntimeObject(RuntimeMapBox(keys: keys, values: values), typeID: typeID)
        if readOnly {
            runtimeMapBox(from: raw)?.freeze()
        }
        return raw
    }

    @Test
    func singletonAndArraysBackedListReflectImplClasses() {
        let singleton = makeList(count: 1, typeID: singletonListRuntimeTypeID)
        #expect(kclassNames(ofObjectRaw: singleton)
            == ("SingletonList", "java.util.Collections.SingletonList"))

        let backed = makeList(count: 2, typeID: arraysBackedListRuntimeTypeID)
        #expect(kclassNames(ofObjectRaw: backed)
            == ("ArrayList", "java.util.Arrays.ArrayList"))
    }

    @Test
    func setAndMapReflectImplClassesByCount() {
        // KUU-3962: `Collections$Singleton*` only applies to the unmodifiable
        // singletons; the same element count under a mutable backing is a
        // `LinkedHash*` like the JVM (`setOf(1, 1)` dedup, `mutableSetOf(1)`).
        #expect(kclassNames(ofObjectRaw: makeSet(count: 1, readOnly: true))
            == ("SingletonSet", "java.util.Collections.SingletonSet"))
        #expect(kclassNames(ofObjectRaw: makeSet(count: 1))
            == ("LinkedHashSet", "java.util.LinkedHashSet"))
        #expect(kclassNames(ofObjectRaw: makeSet(count: 2))
            == ("LinkedHashSet", "java.util.LinkedHashSet"))
        #expect(kclassNames(ofObjectRaw: makeMap(count: 1, readOnly: true))
            == ("SingletonMap", "java.util.Collections.SingletonMap"))
        #expect(kclassNames(ofObjectRaw: makeMap(count: 1))
            == ("LinkedHashMap", "java.util.LinkedHashMap"))
        #expect(kclassNames(ofObjectRaw: makeMap(count: 2))
            == ("LinkedHashMap", "java.util.LinkedHashMap"))
    }

    @Test
    func listIteratorsReflectIteratorImplClasses() {
        let singleton = makeList(count: 1, typeID: singletonListRuntimeTypeID)
        // `Collections$SingletonList.iterator()` is anonymous on the JVM.
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(singleton)) == (nil, nil))
        // ...but its `listIterator()` inherits `AbstractList$ListItr`.
        #expect(kclassNames(ofObjectRaw: kk_list_listIterator(singleton))
            == ("ListItr", "java.util.AbstractList.ListItr"))

        let backed = makeList(count: 2, typeID: arraysBackedListRuntimeTypeID)
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(backed))
            == ("ArrayItr", "java.util.Arrays.ArrayItr"))
        #expect(kclassNames(ofObjectRaw: kk_list_listIterator(backed))
            == ("ListItr", "java.util.AbstractList.ListItr"))
        #expect(kclassNames(ofObjectRaw: kk_list_iterator_at(backed, 1, nil))
            == ("ListItr", "java.util.AbstractList.ListItr"))
    }

    @Test
    func mutableListIteratorsReflectArrayListItrClasses() {
        let arrayList = makeList(count: 2, typeID: arrayListRuntimeTypeID)
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(arrayList))
            == ("Itr", "java.util.ArrayList.Itr"))
        #expect(kclassNames(ofObjectRaw: kk_mutable_list_listIterator(arrayList))
            == ("ListItr", "java.util.ArrayList.ListItr"))
    }

    @Test
    func setIteratorsFollowBackingMapImplClasses() {
        // Read-only `setOf` singletons iterate with an anonymous
        // `Collections` iterator; mutable one-element and larger sets use
        // LinkedHashMap's (KUU-3962).
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(makeSet(count: 1, readOnly: true))) == (nil, nil))
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(makeSet(count: 1)))
            == ("LinkedKeyIterator", "java.util.LinkedHashMap.LinkedKeyIterator"))
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(makeSet(count: 2)))
            == ("LinkedKeyIterator", "java.util.LinkedHashMap.LinkedKeyIterator"))
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(makeSet(count: 2, typeID: hashSetRuntimeTypeID)))
            == ("KeyIterator", "java.util.HashMap.KeyIterator"))
    }

    @Test
    func mapViewsAndIteratorsReflectLinkedHashMapClasses() {
        let map = makeMap(count: 2)
        #expect(kclassNames(ofObjectRaw: kk_map_keys(map))
            == ("LinkedKeySet", "java.util.LinkedHashMap.LinkedKeySet"))
        #expect(kclassNames(ofObjectRaw: kk_map_values(map))
            == ("LinkedValues", "java.util.LinkedHashMap.LinkedValues"))
        #expect(kclassNames(ofObjectRaw: kk_map_entries(map))
            == ("LinkedEntrySet", "java.util.LinkedHashMap.LinkedEntrySet"))
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(kk_map_keys(map)))
            == ("LinkedKeyIterator", "java.util.LinkedHashMap.LinkedKeyIterator"))
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(kk_map_values(map)))
            == ("LinkedValueIterator", "java.util.LinkedHashMap.LinkedValueIterator"))
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(kk_map_entries(map)))
            == ("LinkedEntryIterator", "java.util.LinkedHashMap.LinkedEntryIterator"))
    }

    @Test
    func mapViewClassesAndEntryIteratorsPreserveExactImplementationIdentity() {
        func check(_ raw: Int, _ qualifiedName: String) {
            #expect(kclassNames(ofObjectRaw: raw) == (
                qualifiedName.split(separator: ".").last.map(String.init), qualifiedName
            ))
            let klass = __kk_kclass_of(raw, 0, 0)
            #expect(runtimeKClassBox(from: klass)?.typeToken
                == runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: qualifiedName)))
        }
        func checkViews(_ map: Int, _ names: [String], entryIterator: String?) {
            for (view, name) in zip([kk_map_keys(map), kk_map_values(map), kk_map_entries(map)], names) {
                check(view, name)
            }
            for iterator in [kk_map_iterator(map), kk_mutable_map_iterator(map)] {
                if let entryIterator {
                    check(iterator, entryIterator)
                } else {
                    #expect(kclassNames(ofObjectRaw: iterator) == (nil, nil))
                }
            }
        }
        checkViews(kk_emptyMap(), [
            "kotlin.collections.EmptySet", "kotlin.collections.EmptyList", "kotlin.collections.EmptySet"
        ], entryIterator: "kotlin.collections.EmptyIterator")
        checkViews(makeMap(count: 1, readOnly: true),
            Array(repeating: "java.util.Collections.SingletonSet", count: 3), entryIterator: nil)

        let linkedNames = ["java.util.LinkedHashMap.LinkedKeySet", "java.util.LinkedHashMap.LinkedValues",
                           "java.util.LinkedHashMap.LinkedEntrySet"]
        for count in [0, 1, 2] {
            for typeID in [mapRuntimeTypeID, linkedHashMapRuntimeTypeID] {
                checkViews(makeMap(count: count, typeID: typeID), linkedNames,
                           entryIterator: "java.util.LinkedHashMap.LinkedEntryIterator")
            }
        }
        checkViews(makeMap(count: 2, typeID: hashMapRuntimeTypeID),
            ["java.util.HashMap.KeySet", "java.util.HashMap.Values", "java.util.HashMap.EntrySet"],
            entryIterator: "java.util.HashMap.EntryIterator")
        for typeID in [treeMapRuntimeTypeID, sortedMapRuntimeTypeID, navigableMapRuntimeTypeID] {
            checkViews(makeMap(count: 2, typeID: typeID),
                ["java.util.TreeMap.KeySet", "java.util.TreeMap.Values", "java.util.TreeMap.EntrySet"],
                entryIterator: "java.util.TreeMap.EntryIterator")
        }
        checkViews(makeMap(count: 2, typeID: mutableMapRuntimeTypeID),
            ["kotlin.collections.builders.MapBuilder.KeySet", "kotlin.collections.builders.MapBuilder.Values",
             "kotlin.collections.builders.MapBuilder.EntrySet"],
            entryIterator: "kotlin.collections.builders.MapBuilder.EntriesItr")
    }

    @Test
    func singletonMapIteratorIsAnonymous() {
        // Only the unmodifiable `mapOf(k to v)` singleton iterates
        // anonymously; a mutable one-entry map keeps LinkedHashMap's
        // entry iterator (KUU-3962).
        let map = makeMap(count: 1, readOnly: true)
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(kk_map_entries(map))) == (nil, nil))
        let mutableMap = makeMap(count: 1)
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(kk_map_entries(mutableMap)))
            == ("LinkedEntryIterator", "java.util.LinkedHashMap.LinkedEntryIterator"))
    }
    @Test
    func namedImplementationsKeepNominalIdentitySeparateFromAnonymousIterators() {
        func check(_ raw: Int, _ name: String, explicitTypeID: Int64? = nil) {
            #expect(kclassNames(ofObjectRaw: raw) == (name.split(separator: ".").last.map(String.init), name))
            #expect(runtimeKClassBox(from: __kk_kclass_of(raw, 0, 0))?.typeToken
                == runtimeNominalTypeToken(explicitTypeID ?? runtimeStableNominalTypeID(fqName: name)))
        }
        check(kk_emptyList(), "kotlin.collections.EmptyList")
        check(kk_emptySet(), "kotlin.collections.EmptySet")
        check(kk_emptyMap(), "kotlin.collections.EmptyMap")
        check(kk_list_iterator(kk_emptyList()), "kotlin.collections.EmptyIterator")
        check(kk_list_iterator(kk_emptySet()), "kotlin.collections.EmptyIterator")
        let list = makeList(count: 3, typeID: arrayListRuntimeTypeID)
        let sub = kk_list_subList(list, 0, 2, nil)
        check(sub, "java.util.ArrayList.SubList")
        check(kk_list_as_reversed(list), "kotlin.collections.ReversedListReadOnly")
        check(kk_mutable_list_as_reversed(list), "kotlin.collections.ReversedList")
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(sub)) == (nil, nil))
        #expect(kclassNames(ofObjectRaw: kk_list_iterator(kk_list_as_reversed(list))) == (nil, nil))
        let builder = makeList(count: 2, typeID: runtimeListBuilderTypeID)
        check(builder, "kotlin.collections.builders.ListBuilder", explicitTypeID: runtimeListBuilderTypeID)
        check(kk_list_iterator(builder), "kotlin.collections.builders.ListBuilder.Itr")
        let set = makeSet(count: 2, typeID: runtimeSetBuilderTypeID)
        check(set, "kotlin.collections.builders.SetBuilder", explicitTypeID: runtimeSetBuilderTypeID)
        check(kk_list_iterator(set), "kotlin.collections.builders.MapBuilder.KeysItr")
        check(makeMap(count: 2, typeID: mutableMapRuntimeTypeID), "kotlin.collections.builders.MapBuilder")
        check(runtimeMapEntryNew(key: 1, value: 2), "java.util.AbstractMap.SimpleImmutableEntry")
        for (tag, name) in [(hashMapRuntimeTypeID, "java.util.HashMap.Node"),
                            (treeMapRuntimeTypeID, "java.util.TreeMap.Entry"),
                            (mapRuntimeTypeID, "java.util.LinkedHashMap.Entry")] {
            check(runtimeMutableMapEntryNew(mapRaw: makeMap(count: 2, typeID: tag), key: 0, value: 0), name)
        }
        let singleton = makeMap(count: 1, readOnly: true)
        check(runtimeMutableMapEntryNew(mapRaw: singleton, key: 0, value: 0),
            "java.util.AbstractMap.SimpleImmutableEntry")
    }

}
