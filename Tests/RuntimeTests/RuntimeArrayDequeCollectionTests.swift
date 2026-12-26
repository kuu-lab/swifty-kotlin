import Testing
@testable import Runtime

@Suite(.serialized, .runtimeIsolation(.gcAndMetadata))
struct RuntimeArrayDequeCollectionTests {
    private func makeDeque(_ values: [Int]) -> Int {
        let raw = __kk_arraydeque_new()
        for value in values {
            _ = __kk_arraydeque_addLast(raw, value)
        }
        return raw
    }

    @Test
    func capacityConstructorRejectsNegativeCapacity() throws {
        var thrown = 0
        let raw = __kk_arraydeque_new_with_capacity(4, &thrown)
        #expect(thrown == 0)
        #expect(raw != 0)
        #expect(__kk_arraydeque_size(raw) == 0)

        var negativeThrown = 0
        let negative = __kk_arraydeque_new_with_capacity(-1, &negativeThrown)
        #expect(negative == 0)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: negativeThrown))
        let exception = try #require(tryCast(pointer, to: RuntimeThrowableBox.self))
        #expect(exception.exceptionFQName == "kotlin.IllegalArgumentException")
    }

    @Test
    func nominalIdentityAndIterableDispatch() throws {
        let raw = makeDeque([1, 2])
        #expect(runtimeObjectTypeID(rawValue: raw) == arrayDequeRuntimeTypeID)
        for name in ["ArrayDeque", "AbstractMutableList", "MutableList", "List", "MutableCollection", "Collection", "Iterable"] {
            let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.\(name)")
            #expect(kk_op_is(raw, Int(6 | (id << 9))) == 1)
        }
        let setID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Set")
        #expect(kk_op_is(raw, Int(6 | (setID << 9))) == 0)
        let iterableID = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterable")
        let pointer = kk_itable_lookup_dynamic(raw, Int(iterableID), 0)
        try #require(pointer != 0)
        let iterator = unsafeBitCast(pointer, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        let iter = iterator(raw, &thrown)
        #expect(thrown == 0)
        #expect(kk_list_iterator_next(iter, &thrown) == 1)
        #expect(kk_list_iterator_next(iter, &thrown) == 2)
        #expect(thrown == 0)
        #expect(kk_list_iterator_hasNext(iter) == 0)
    }

    @Test
    func wrappedDequeGrowthPreservesOrderAndModificationCount() {
        func fullWrappedDeque() -> RuntimeArrayDequeBox {
            let box = RuntimeArrayDequeBox(capacity: 1)
            for value in 0..<8 {
                box.pushLast(RuntimeValue(raw: value))
            }
            for expected in 0..<3 {
                #expect(box.popFirst()?.legacyRawValue == expected)
            }
            for value in 8..<11 {
                box.pushLast(RuntimeValue(raw: value))
            }
            #expect(box.count == 8)
            #expect(box.values.map(\.legacyRawValue) == Array(3..<11))
            return box
        }

        let back = fullWrappedDeque()
        let beforeBackGrowth = back.modCount
        back.pushLast(RuntimeValue(raw: 11))
        #expect(back.count == 9)
        #expect(back.values.map(\.legacyRawValue) == Array(3..<12))
        #expect(back.modCount == beforeBackGrowth + 1)

        let front = fullWrappedDeque()
        let beforeFrontGrowth = front.modCount
        front.pushFirst(RuntimeValue(raw: 2))
        #expect(front.count == 9)
        #expect(front.values.map(\.legacyRawValue) == Array(2..<11))
        #expect(front.modCount == beforeFrontGrowth + 1)

        let beforeReplacement = front.modCount
        front.values = Array(20..<29).map { RuntimeValue(raw: $0) }
        #expect(front.values.map(\.legacyRawValue) == Array(20..<29))
        #expect(front.modCount == beforeReplacement)
        front.values = []
        #expect(front.count == 0)
        #expect(front.values.isEmpty)
        #expect(front.modCount == beforeReplacement + 1)
        front.pushFirst(RuntimeValue(raw: 42))
        #expect(front.values.map(\.legacyRawValue) == [42])
        #expect(front.modCount == beforeReplacement + 2)
    }

    @Test
    func listViewsShareRingStorageAndMutationCounter() throws {
        let raw = makeDeque(Array(0..<12))
        for _ in 0..<9 {
            _ = __kk_arraydeque_removeFirst(raw)
        }
        for value in 100..<112 {
            _ = __kk_arraydeque_addLast(raw, value)
        }
        let list = try #require(runtimeListBox(from: raw))
        #expect(list.elements == [9, 10, 11] + Array(100..<112))
        var thrown = 0
        let sub = kk_list_subList(raw, 1, 3, &thrown)
        #expect(thrown == 0)
        #expect(kk_mutable_list_set(sub, 0, 40, &thrown) == 10)
        #expect(__kk_arraydeque_get(raw, 1) == 40)
        _ = kk_mutable_list_add(sub, 50, &thrown)
        #expect(thrown == 0)
        #expect(list.elements == [9, 40, 11, 50] + Array(100..<112))
        #expect(__kk_arraydeque_size(raw) == 16)
        _ = __kk_arraydeque_addFirst(raw, 7)
        #expect(list[0] == 7)
        #expect(list.count == 17)
    }

    @Test
    func iteratorsSeeReplacementsAndDetectDequeStructuralChanges() {
        let raw = makeDeque([1, 2, 3])
        let iter = kk_list_iterator(raw)
        var thrown = 0
        _ = kk_mutable_list_set(raw, 0, 7, &thrown)
        #expect(kk_list_iterator_next(iter, &thrown) == 7)
        #expect(thrown == 0)
        _ = runtimeListIteratorRemove(iter, &thrown)
        #expect(runtimeListBox(from: raw)?.elements == [2, 3])
        #expect(kk_list_iterator_next(iter, &thrown) == 2)
        #expect(thrown == 0)
        _ = __kk_arraydeque_addLast(raw, 4)
        _ = kk_list_iterator_next(iter, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func dequeEqualityHashAndRenderingMatchLists() {
        let raw = makeDeque([1, 2, 3])
        let list = registerRuntimeObject(RuntimeListBox(elements: [1, 2, 3]))
        #expect(runtimeValuesEqual(raw, list))
        #expect(runtimeValuesEqual(list, raw))
        #expect(runtimeValueHash(raw) == runtimeValueHash(list))
        #expect(RuntimeElementKey(value: raw) == RuntimeElementKey(value: list))
        #expect(runtimeElementToString(raw) == "[1, 2, 3]")
    }

    @Test
    func subListValidityTracksDequeStructuralChanges() throws {
        let raw = makeDeque([1, 2, 3])
        var thrown = 0
        let subRaw = kk_list_subList(raw, 0, 2, &thrown)
        let sub = try #require(runtimeListBox(from: subRaw))
        #expect(sub.isValidView)
        _ = kk_mutable_list_set(raw, 0, 9, &thrown)
        #expect(thrown == 0)
        #expect(sub.isValidView)
        #expect(sub.elements == [9, 2])
        _ = kk_mutable_list_add(subRaw, 4, &thrown)
        #expect(thrown == 0)
        #expect(sub.isValidView)
        #expect(sub.elements == [9, 2, 4])
        _ = __kk_arraydeque_addLast(raw, 5)
        #expect(!sub.isValidView)
        _ = kk_list_check_modification(subRaw, &thrown)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        let exception = try #require(tryCast(pointer, to: RuntimeThrowableBox.self))
        #expect(exception.exceptionFQName == "kotlin.ConcurrentModificationException")
    }

    @Test
    func subListRejectsReversedRangesWithIllegalArgumentException() throws {
        let raw = makeDeque([1, 2, 3])
        var thrown = 0
        #expect(kk_list_subList(raw, 2, 1, &thrown) == 0)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        let exception = try #require(tryCast(pointer, to: RuntimeThrowableBox.self))
        #expect(exception.exceptionFQName == "kotlin.IllegalArgumentException")
    }
}
