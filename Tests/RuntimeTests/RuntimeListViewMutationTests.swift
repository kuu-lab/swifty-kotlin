import Testing
@testable import Runtime

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeListViewConformanceTests {
    private func isType(_ raw: Int, _ name: String) -> Bool {
        let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.\(name)")
        return kk_op_is(raw, Int(6 | (id << 9))) == 1
    }

    @Test
    func subListsPreserveMutableAndRandomAccessInterfaces() {
        let raw = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3]), typeID: arrayListRuntimeTypeID)
        let sub = kk_list_subList(raw, 0, 2, nil)
        let nested = kk_list_subList(sub, 0, 1, nil)
        for view in [sub, nested] {
            for name in ["MutableList", "MutableCollection", "List", "Collection", "Iterable", "RandomAccess"] {
                #expect(isType(view, name))
            }
            #expect(!isType(view, "ArrayList"))
            #expect(!isType(view, "Set"))
        }
        let deque = __kk_arraydeque_new()
        _ = __kk_arraydeque_addLast(deque, 1)
        let dequeSub = kk_list_subList(deque, 0, 1, nil)
        #expect(isType(dequeSub, "MutableList"))
        #expect(!isType(dequeSub, "RandomAccess"))
    }

    @Test
    func reversedOverloadsHaveDistinctMutabilityWithoutRandomAccess() {
        let raw = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3]), typeID: arrayListRuntimeTypeID)
        let mutable = kk_mutable_list_as_reversed(raw)
        let readOnly = kk_list_as_reversed(raw)
        for view in [mutable, readOnly] {
            #expect(isType(view, "List"))
            #expect(!isType(view, "RandomAccess"))
            #expect(!isType(view, "ArrayList"))
        }
        #expect(isType(mutable, "MutableList"))
        #expect(!isType(readOnly, "MutableList"))
        #expect(isType(kk_list_subList(mutable, 0, 1, nil), "MutableList"))
        #expect(!isType(kk_list_subList(readOnly, 0, 1, nil), "MutableList"))
        var thrown = 0
        _ = kk_mutable_list_set(mutable, 0, 9, &thrown)
        #expect(thrown == 0)
        #expect(runtimeListBox(from: raw)?.elements == [1, 2, 9])
    }
}

import Testing
@testable import Runtime

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeFrozenListMutationTests {
    @Test
    func checkedAndThrowingBridgesRejectFrozenRootsAndViews() throws {
        let mutations: [(Int, UnsafeMutablePointer<Int>?) -> Int] = [
            { kk_mutable_collection_add_checked($0, 3, $1) },
            { kk_mutable_collection_add_throwing($0, 3, $1) },
            { kk_mutable_collection_remove_checked($0, 1, $1) },
            { kk_mutable_collection_remove_throwing($0, 1, $1) },
            kk_mutable_collection_clear_checked,
            kk_mutable_collection_clear_throwing,
            { kk_mutable_collection_addAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_collection_addAll_throwing($0, kk_emptyList(), $1) },
            { kk_mutable_collection_removeAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_collection_removeAll_throwing($0, kk_emptyList(), $1) },
            { kk_mutable_collection_retainAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_collection_retainAll_throwing($0, kk_emptyList(), $1) },
            { kk_mutable_list_add($0, 3, $1) },
            { kk_mutable_list_remove_checked($0, 99, $1) },
            kk_mutable_list_clear_checked,
            { kk_mutable_list_addAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_list_removeAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_list_retainAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_list_set($0, 0, 3, $1) },
            { kk_mutable_list_add_at($0, 0, 3, $1) },
            { kk_mutable_list_removeAt($0, 0, $1) },
            { kk_mutable_list_addAll_at($0, 0, kk_emptyList(), $1) },
        ]
        for mutation in mutations {
            let raw = __kk_builder_list_new(2)
            _ = kk_mutable_list_add(raw, 1, nil)
            _ = kk_mutable_list_add(raw, 2, nil)
            let sub = kk_list_subList(raw, 0, 1, nil)
            let reversed = kk_list_as_reversed(sub)
            let nested = kk_list_subList(reversed, 0, 1, nil)
            let viewsWithExpectedCounts: [(handle: Int, expectedCount: Int)] = [
                (raw, 2),
                (sub, 1),
                (reversed, 1),
                (nested, 1),
            ]
            _ = __kk_builder_list_freeze(raw)
            for (view, expectedCount) in viewsWithExpectedCounts {
                var thrown = 123
                _ = mutation(view, &thrown)
                let exception = try #require(runtimeThrowableBox(from: thrown))
                #expect(runtimeThrowableBoxHasExactType(exception, RuntimeUnsupportedOperationExceptionBox.self))
                #expect(runtimeListBox(from: raw)?.elements == [1, 2])
                #expect(runtimeListBox(from: view)?.count == expectedCount)
            }
        }
    }

    @Test
    func frozenIteratorRejectionPreservesCursorAndSnapshot() throws {
        for mutation in [
            runtimeListIteratorRemove,
            { runtimeListIteratorSet($0, 3, $1) },
            { runtimeListIteratorAdd($0, 3, $1) },
        ] as [(Int, UnsafeMutablePointer<Int>?) -> Int] {
            let raw = __kk_builder_list_new(2)
            _ = kk_mutable_list_add(raw, 1, nil)
            _ = kk_mutable_list_add(raw, 2, nil)
            let iterators = [raw, kk_list_subList(raw, 0, 2, nil), kk_list_as_reversed(raw)].map { view in
                let iterator = kk_list_iterator_at(view, 0, nil)
                _ = kk_list_iterator_next(iterator, nil)
                return iterator
            }
            _ = __kk_builder_list_freeze(raw)
            for iterator in iterators {
                let box = try #require(runtimeListIteratorBox(from: iterator))
                let before = box.elements
                let index = box.index
                var thrown = 0
                _ = mutation(iterator, &thrown)
                let exception = try #require(runtimeThrowableBox(from: thrown))
                #expect(runtimeThrowableBoxHasExactType(exception, RuntimeUnsupportedOperationExceptionBox.self))
                #expect(box.elements == before)
                #expect(box.index == index)
                #expect(box.lastReturnedIndex == 0)
                #expect(runtimeListBox(from: raw)?.elements == [1, 2])
            }
        }
    }

    @Test
    func mutableViewsAndLegacySignaturesRemainUsable() {
        let raw = __kk_builder_list_new(2)
        let legacyAdd: (Int, Int) -> Int = kk_mutable_collection_add
        let legacyRemove: (Int, Int) -> Int = kk_mutable_list_remove
        let legacyClear: (Int) -> Int = kk_mutable_collection_clear
        _ = legacyAdd(raw, 1)
        _ = legacyAdd(raw, 2)
        let sub = kk_list_subList(raw, 0, 1, nil)
        var thrown = 123
        _ = kk_mutable_list_set(sub, 0, 3, &thrown)
        #expect(thrown == 0)
        #expect(runtimeListBox(from: raw)?.elements == [3, 2])
        _ = kk_mutable_collection_add_checked(raw, 4, &thrown)
        #expect(thrown == 0)
        #expect(runtimeListBox(from: raw)?.elements == [3, 2, 4])
        _ = legacyRemove(raw, 4)
        let freshSub = kk_list_subList(raw, 0, 1, nil)
        _ = kk_mutable_list_clear_checked(freshSub, &thrown)
        #expect(thrown == 0)
        #expect(runtimeListBox(from: raw)?.elements == [2])
        _ = legacyClear(raw)
        #expect(kk_list_size(raw) == 0)
    }

    @Test
    func checkedAndThrowingBridgesRejectStructurallyInvalidViews() throws {
        let mutations: [(Int, UnsafeMutablePointer<Int>?) -> Int] = [
            { kk_mutable_collection_add_checked($0, 3, $1) },
            { kk_mutable_collection_add_throwing($0, 3, $1) },
            { kk_mutable_collection_remove_checked($0, 1, $1) },
            { kk_mutable_collection_remove_throwing($0, 1, $1) },
            kk_mutable_collection_clear_checked,
            kk_mutable_collection_clear_throwing,
            { kk_mutable_collection_addAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_collection_addAll_throwing($0, kk_emptyList(), $1) },
            { kk_mutable_collection_removeAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_collection_removeAll_throwing($0, kk_emptyList(), $1) },
            { kk_mutable_collection_retainAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_collection_retainAll_throwing($0, kk_emptyList(), $1) },
            { kk_mutable_list_remove_checked($0, 1, $1) },
            kk_mutable_list_clear_checked,
            { kk_mutable_list_addAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_list_removeAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_list_retainAll_checked($0, kk_emptyList(), $1) },
            { kk_mutable_list_remove_dispatch($0, 1, $1) },
        ]
        for mutation in mutations {
            let raw = __kk_builder_list_new(2)
            _ = kk_mutable_list_add(raw, 1, nil)
            _ = kk_mutable_list_add(raw, 2, nil)
            let sub = kk_list_subList(raw, 0, 1, nil)
            let reversed = kk_list_as_reversed(sub)
            let nested = kk_list_subList(reversed, 0, 1, nil)
            _ = kk_mutable_list_removeAt(raw, 0, nil)
            _ = kk_mutable_list_removeAt(raw, 0, nil)
            for view in [sub, reversed, nested] {
                var thrown = 123
                _ = mutation(view, &thrown)
                let exception = try #require(runtimeThrowableBox(from: thrown))
                #expect(runtimeThrowableBoxHasExactType(exception, RuntimeConcurrentModificationExceptionBox.self))
                #expect(runtimeListBox(from: raw)?.elements == [])
            }
        }
    }
}

@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeMutableListMixedElementTests {
    @Test(arguments: ["set", "iterator-set"], ["Int", "Char", "null"])
    func replacingFirstRetainsInsertedTypeAfterCharElements(operation: String, elementType: String) throws {
        let listRaw = kk_array_list_of(0, 0)
        var thrown = 0
        _ = kk_mutable_list_add(listRaw, kk_box_char(55), &thrown)
        #expect(thrown == 0)
        let element: Int = switch elementType {
        case "Int": kk_box_int(6)
        case "Char": kk_box_char(54)
        default: runtimeNullSentinelInt
        }
        switch operation {
        case "set":
            _ = kk_mutable_list_set(listRaw, 0, element, &thrown)
        default:
            let iterator = kk_list_iterator(listRaw)
            _ = kk_list_iterator_next(iterator, &thrown)
            _ = runtimeListIteratorSet(iterator, element, &thrown)
        }
        #expect(thrown == 0)
        let list = try #require(runtimeListBox(from: listRaw))
        #expect(list.count == 1)
        assertInsertedElement(list.values[0], matches: elementType)
    }

    @Test(arguments: ["add", "collection-add", "add-at", "iterator-add"], ["Int", "Char", "null"])
    func appendingOrInsertingRetainsInsertedTypeAfterCharElements(operation: String, elementType: String) throws {
        let listRaw = kk_array_list_of(0, 0)
        var thrown = 0
        _ = kk_mutable_list_add(listRaw, kk_box_char(55), &thrown)
        #expect(thrown == 0)
        let element: Int = switch elementType {
        case "Int": kk_box_int(6)
        case "Char": kk_box_char(54)
        default: runtimeNullSentinelInt
        }
        switch operation {
        case "add":
            _ = kk_mutable_list_add(listRaw, element, &thrown)
        case "collection-add":
            _ = kk_mutable_collection_add_throwing(listRaw, element, &thrown)
        case "add-at":
            _ = kk_mutable_list_add_at(listRaw, 1, element, &thrown)
        default:
            let iterator = kk_list_iterator(listRaw)
            _ = kk_list_iterator_next(iterator, &thrown)
            _ = runtimeListIteratorAdd(iterator, element, &thrown)
        }
        #expect(thrown == 0)
        let list = try #require(runtimeListBox(from: listRaw))
        #expect(list.count == 2)
        #expect(list.values[0].tag == RuntimeValue.charTag)
        #expect(list.values[0].payload0 == 55)
        assertInsertedElement(list.values[1], matches: elementType)
    }

    private func assertInsertedElement(_ inserted: RuntimeValue, matches elementType: String) {
        switch elementType {
        case "Int":
            #expect(inserted.tag != RuntimeValue.charTag)
            #expect(kk_unbox_int(inserted.legacyRawValue) == 6)
        case "Char":
            #expect(inserted.tag == RuntimeValue.charTag)
            #expect(inserted.payload0 == 54)
        default:
            #expect(inserted.legacyRawValue == runtimeNullSentinelInt)
            #expect(inserted.tag != RuntimeValue.charTag)
        }
    }
}
