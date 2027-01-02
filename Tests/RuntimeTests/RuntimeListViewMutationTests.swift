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
    func subListsPreserveJvmErasedMutabilityWithoutBecomingMutableStorage() throws {
        let array = kk_array_new(2)
        _ = kk_array_set(array, 0, 1, nil)
        _ = kk_array_set(array, 1, 2, nil)
        let mutableToken = Int(6 | (mutableListRuntimeTypeID << 9))
        let serializableToken = Int(6 | (runtimeStableNominalTypeID(fqName: "java.io.Serializable") << 9))
        for root in [kk_singleton_list_of(1), kk_list_of(array, 2)] {
            let view = kk_list_subList(root, 0, 1, nil)
            let nested = kk_list_subList(view, 0, 1, nil)
            let empty = kk_list_subList(root, 0, 0, nil)
            for handle in [view, nested, empty] {
                for name in ["MutableList", "MutableCollection", "List", "Collection", "Iterable", "RandomAccess"] {
                    #expect(isType(handle, name))
                }
                #expect(kk_op_safe_cast(handle, mutableToken) == handle)
                #expect(kk_op_is(handle, serializableToken) == 0)
                #expect(kk_op_safe_cast(handle, serializableToken) == runtimeNullSentinelInt)
                #expect(!isType(handle, "ArrayList"))
                #expect(!isType(handle, "Set"))
                var thrown = 0
                _ = kk_mutable_list_add(handle, 9, &thrown)
                let exception = try #require(runtimeThrowableBox(from: thrown))
                #expect(runtimeThrowableBoxHasExactType(exception, RuntimeUnsupportedOperationExceptionBox.self))
            }
            #expect(runtimeListBox(from: view)?.elements == [1])
            #expect(runtimeListBox(from: nested)?.elements == [1])
            #expect(runtimeListBox(from: empty)?.count == 0)
            #expect(!isType(kk_list_subList(kk_list_as_reversed(root), 0, 1, nil), "MutableList"))
        }

        let customID = runtimeStableNominalTypeID(fqName: "test.CustomReadOnlyList")
        runtimeRegisterTypeEdge(childTypeID: customID, parentTypeID: listRuntimeTypeID)
        runtimeRegisterTypeEdge(
            childTypeID: customID,
            parentTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.RandomAccess")
        )
        let customList = RuntimeListBox(elements: [1, 2])
        customList.freeze()
        let custom = registerRuntimeObject(customList, typeID: customID)
        let customView = kk_list_subList(custom, 0, 1, nil)
        let empty = kk_emptyList()
        for handle in [customView, kk_list_subList(customView, 0, 0, nil), kk_list_subList(empty, 0, 0, nil)] {
            #expect(isType(handle, "List"))
            #expect(!isType(handle, "MutableList"))
            #expect(kk_op_safe_cast(handle, mutableToken) == runtimeNullSentinelInt)
        }
        #expect(isType(customView, "RandomAccess"))
        #expect(kk_list_subList(empty, 0, 0, nil) == empty)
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

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeArrayListConstructorTests {
    @Test
    func rejectsNegativeCapacityBeforeAllocation() {
        for capacity in [-1, Int(Int32.min)] {
            var thrown = 0
            #expect(kk_array_list_new_checked(capacity, &thrown) == 0)
            #expect(thrown != 0)
        }
    }

    @Test
    func returnsFreshNominalArrayListsAndClearsThrownSlot() {
        for capacity in [0, 4, Int(Int32.max)] {
            var thrown = 123
            let list = kk_array_list_new_checked(capacity, &thrown)
            #expect(thrown == 0)
            #expect(runtimeObjectTypeID(rawValue: list) == arrayListRuntimeTypeID)
            #expect(kk_list_size(list) == 0)
            #expect(list != kk_array_list_new_checked(capacity, nil))
            _ = kk_mutable_list_add(list, 7, &thrown)
            #expect(thrown == 0)
            #expect(kk_list_size(list) == 1)
        }
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeArrayListMutabilityTests {
    @Test
    func queryTracksFreezeWithoutChangingListContents() {
        let list = kk_array_list_of(0, 0)
        var thrown = 0
        _ = kk_mutable_list_add(list, kk_box_int(42), &thrown)
        #expect(thrown == 0)
        #expect(kk_unbox_bool(kk_array_list_is_read_only(list)) == 0)

        let built = __kk_builder_list_freeze(list)
        #expect(kk_unbox_bool(kk_array_list_is_read_only(list)) == 1)
        #expect(kk_unbox_bool(kk_array_list_is_read_only(built)) == 1)
        #expect(kk_list_size(list) == 1)
        #expect(kk_unbox_int(kk_list_get(built, 0, &thrown)) == 42)
        #expect(thrown == 0)
    }

    @Test
    func emptyListStartsMutableAndFreezeIsObservable() {
        let list = kk_array_list_of(0, 0)
        #expect(kk_unbox_bool(kk_array_list_is_read_only(list)) == 0)
        _ = __kk_builder_list_freeze(list)
        #expect(kk_unbox_bool(kk_array_list_is_read_only(list)) == 1)
        #expect(kk_list_size(list) == 0)
    }
}

extension RuntimeTypesTests {
    @Test(arguments: [(3, 2), (6, 4)])
    func subListReversedBoundsThrowIllegalArgumentException(bounds: (Int, Int)) throws {
        let raw = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3, 4, 5]), typeID: listRuntimeTypeID)
        var thrown = 0
        _ = kk_list_subList(raw, bounds.0, bounds.1, &thrown)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        #expect(tryCast(pointer, to: RuntimeIllegalArgumentExceptionBox.self) != nil)
    }

    @Test(arguments: ["add", "remove", "same-size"])
    func subListDetectsBackingStructuralChanges(mutation: String) throws {
        let base = RuntimeListBox(elements: [1, 2, 3, 4])
        let view = RuntimeListBox(subListOf: base, fromIndex: 1, toIndex: 3)
        let raw = registerRuntimeObject(view, typeID: listRuntimeTypeID)
        #expect(view.isValidView)
        base.withMutableValues {
            if mutation != "add" { $0.removeLast() }
        }
        if mutation != "remove" { base.withMutableValues { $0.append(RuntimeValue(raw: 5)) } }
        #expect(!view.isValidView)

        var thrown = 0
        _ = kk_list_check_modification(raw, &thrown)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        #expect(tryCast(pointer, to: RuntimeConcurrentModificationExceptionBox.self) != nil)
    }

    @Test(arguments: ["get", "set", "add", "add-at", "removeAt", "iterator"])
    func subListThrowingBridgesRejectInvalidViews(operation: String) throws {
        let base = RuntimeListBox(elements: [1, 2, 3, 4])
        let view = RuntimeListBox(subListOf: base, fromIndex: 1, toIndex: 3)
        let raw = registerRuntimeObject(view, typeID: listRuntimeTypeID)
        base.withMutableValues { $0.removeAll() }
        var thrown = 0
        switch operation {
        case "get": _ = kk_list_get(raw, 0, &thrown)
        case "set": _ = kk_mutable_list_set(raw, 0, 99, &thrown)
        case "add": _ = kk_mutable_list_add(raw, 99, &thrown)
        case "add-at": _ = kk_mutable_list_add_at(raw, 0, 99, &thrown)
        case "removeAt": _ = kk_mutable_list_removeAt(raw, 0, &thrown)
        default: _ = kk_list_iterator_at(raw, 0, &thrown)
        }
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        #expect(tryCast(pointer, to: RuntimeConcurrentModificationExceptionBox.self) != nil)
        #expect(base.count == 0)
    }

    @Test
    func subListCreatedFromInvalidViewRemainsInvalid() {
        let base = RuntimeListBox(elements: [1, 2, 3])
        let view = RuntimeListBox(subListOf: base, fromIndex: 0, toIndex: 2)
        let raw = registerRuntimeObject(view, typeID: listRuntimeTypeID)
        base.withMutableValues { $0.append(RuntimeValue(raw: 4)) }
        var thrown = 0
        let child = kk_list_subList(raw, 0, 1, &thrown)
        #expect(thrown == 0)
        #expect(runtimeListBox(from: child)?.isValidView == false)
        _ = kk_list_check_modification(child, &thrown)
        #expect(thrown != 0)
    }

    @Test(arguments: ["get", "set", "add-at", "removeAt"])
    func subListIndexBoundsChecksPrecedeModificationChecks(operation: String) throws {
        let base = RuntimeListBox(elements: [1, 2, 3])
        let view = RuntimeListBox(subListOf: base, fromIndex: 0, toIndex: 1)
        let raw = registerRuntimeObject(view, typeID: listRuntimeTypeID)
        base.withMutableValues { $0.append(RuntimeValue(raw: 4)) }
        var thrown = 0
        switch operation {
        case "get": _ = kk_list_get(raw, 99, &thrown)
        case "set": _ = kk_mutable_list_set(raw, 99, 1, &thrown)
        case "add-at": _ = kk_mutable_list_add_at(raw, 99, 1, &thrown)
        default: _ = kk_mutable_list_removeAt(raw, 99, &thrown)
        }
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        #expect(tryCast(pointer, to: RuntimeIndexOutOfBoundsExceptionBox.self) != nil)
    }

    @Test
    func subListOwnMutationsRefreshExpectedCount() {
        let base = RuntimeListBox(elements: [1, 2, 3, 4])
        let view = RuntimeListBox(subListOf: base, fromIndex: 1, toIndex: 3)
        let sibling = RuntimeListBox(subListOf: base, fromIndex: 0, toIndex: 1)
        let raw = registerRuntimeObject(view, typeID: listRuntimeTypeID)
        var thrown = 0
        base.setValue(RuntimeValue(raw: 20), at: 1)
        _ = kk_mutable_list_set(raw, 1, 30, &thrown)
        #expect(thrown == 0)
        #expect(view.isValidView && sibling.isValidView)

        _ = kk_mutable_list_add(raw, 40, &thrown)
        #expect(thrown == 0)
        #expect(view.isValidView && !sibling.isValidView)
        #expect(base.elements == [1, 20, 30, 40, 4])
        _ = kk_mutable_list_removeAt(raw, 0, &thrown)
        #expect(thrown == 0)
        #expect(view.isValidView)
        #expect(view.elements == [30, 40])
        _ = kk_mutable_list_clear(raw)
        #expect(view.isValidView && view.count == 0)
        #expect(base.elements == [1, 4])
    }

    @Test
    func nestedSubListMutationsRefreshAncestorsButInvalidateOtherViews() {
        let base = RuntimeListBox(elements: [1, 2, 3, 4, 5])
        let parent = RuntimeListBox(subListOf: base, fromIndex: 1, toIndex: 4)
        let child = RuntimeListBox(subListOf: parent, fromIndex: 1, toIndex: 2)
        let sibling = RuntimeListBox(subListOf: parent, fromIndex: 0, toIndex: 1)
        child.withMutableValues { $0.append(RuntimeValue(raw: 99)) }
        #expect(child.isValidView && parent.isValidView && !sibling.isValidView)
        #expect(base.elements == [1, 2, 3, 99, 4, 5])
        #expect(parent.elements == [2, 3, 99, 4])
        parent.withMutableValues { $0.append(RuntimeValue(raw: 100)) }
        #expect(parent.isValidView && !child.isValidView)
    }

    @Test
    func subListIteratorDetectsBackingMutation() {
        let base = RuntimeListBox(elements: [1, 2, 3, 4])
        let view = RuntimeListBox(subListOf: base, fromIndex: 1, toIndex: 3)
        let raw = registerRuntimeObject(view, typeID: listRuntimeTypeID)
        let iterator = kk_list_iterator(raw)
        base.withMutableValues { $0.append(RuntimeValue(raw: 5)) }
        var thrown = 0
        _ = kk_list_iterator_next(iterator, &thrown)
        #expect(thrown != 0)
    }
}
