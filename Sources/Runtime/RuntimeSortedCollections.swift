
struct RuntimeSortedRange {
    let lowerBoundRaw: Int?
    let upperBoundRaw: Int?

    func contains(_ rawValue: Int, using compare: (Int, Int) throws -> Int) rethrows -> Bool {
        if let lowerBoundRaw, try compare(rawValue, lowerBoundRaw) < 0 { return false }
        if let upperBoundRaw, try compare(rawValue, upperBoundRaw) >= 0 { return false }
        return true
    }
}

struct RuntimeSortedBounds {
    let lowerBoundRaw: Int?
    let lowerBoundInclusive: Bool
    let upperBoundRaw: Int?
    let upperBoundInclusive: Bool

    init(_ range: RuntimeSortedRange) {
        self.lowerBoundRaw = range.lowerBoundRaw
        self.lowerBoundInclusive = range.lowerBoundRaw != nil
        self.upperBoundRaw = range.upperBoundRaw
        self.upperBoundInclusive = false
    }

    func reversed() -> RuntimeSortedBounds {
        RuntimeSortedBounds(
            lowerBoundRaw: upperBoundRaw,
            lowerBoundInclusive: upperBoundInclusive,
            upperBoundRaw: lowerBoundRaw,
            upperBoundInclusive: lowerBoundInclusive
        )
    }

    func intersecting(
        _ range: RuntimeSortedRange,
        using compare: (Int, Int) -> Int
    ) -> RuntimeSortedBounds {
        let lower: (raw: Int?, inclusive: Bool)
        switch (lowerBoundRaw, range.lowerBoundRaw) {
        case (nil, .some(let requested)):
            lower = (requested, true)
        case (.some(let existing), nil):
            lower = (existing, lowerBoundInclusive)
        case (.some(let existing), .some(let requested)):
            let ordering = compare(existing, requested)
            if ordering < 0 {
                lower = (requested, true)
            } else if ordering > 0 {
                lower = (existing, lowerBoundInclusive)
            } else {
                lower = (existing, lowerBoundInclusive)
            }
        case (nil, nil):
            lower = (nil, false)
        }

        let upper: (raw: Int?, inclusive: Bool)
        switch (upperBoundRaw, range.upperBoundRaw) {
        case (nil, .some(let requested)):
            upper = (requested, false)
        case (.some(let existing), nil):
            upper = (existing, upperBoundInclusive)
        case (.some(let existing), .some(let requested)):
            let ordering = compare(existing, requested)
            if ordering < 0 {
                upper = (existing, upperBoundInclusive)
            } else if ordering > 0 {
                upper = (requested, false)
            } else {
                upper = (existing, false)
            }
        case (nil, nil):
            upper = (nil, false)
        }
        return RuntimeSortedBounds(
            lowerBoundRaw: lower.raw,
            lowerBoundInclusive: lower.inclusive,
            upperBoundRaw: upper.raw,
            upperBoundInclusive: upper.inclusive
        )
    }

    func acceptsRange(_ range: RuntimeSortedRange, using compare: (Int, Int) -> Int) -> Bool {
        if let lower = range.lowerBoundRaw, let upper = range.upperBoundRaw,
           compare(lower, upper) > 0 {
            return false
        }
        return (range.lowerBoundRaw.map { acceptsEndpoint($0, inclusive: true, using: compare) } ?? true)
            && (range.upperBoundRaw.map { acceptsEndpoint($0, inclusive: false, using: compare) } ?? true)
    }

    private func acceptsEndpoint(
        _ endpoint: Int,
        inclusive: Bool,
        using compare: (Int, Int) throws -> Int
    ) rethrows -> Bool {
        if let lowerBoundRaw {
            let ordering = try compare(endpoint, lowerBoundRaw)
            if ordering < 0 || (ordering == 0 && inclusive && !lowerBoundInclusive) {
                return false
            }
        }
        if let upperBoundRaw {
            let ordering = try compare(endpoint, upperBoundRaw)
            if ordering > 0 || (ordering == 0 && inclusive && !upperBoundInclusive) {
                return false
            }
        }
        return true
    }

    /// Validate requested endpoints before constructing the new effective
    /// subrange. Requested endpoints already lie within the parent bounds,
    /// so composing them with inherited bounds needs no extra comparison.
    static func validating(
        _ range: RuntimeSortedRange,
        within existing: RuntimeSortedBounds?,
        using compare: (Int, Int) throws -> Int
    ) rethrows -> RuntimeSortedBounds? {
        let bounds: RuntimeSortedBounds
        if let existing {
            if let lower = range.lowerBoundRaw,
               try !existing.acceptsEndpoint(lower, inclusive: true, using: compare) {
                return nil
            }
            if let upper = range.upperBoundRaw,
               try !existing.acceptsEndpoint(upper, inclusive: false, using: compare) {
                return nil
            }
            bounds = RuntimeSortedBounds(
                lowerBoundRaw: range.lowerBoundRaw ?? existing.lowerBoundRaw,
                lowerBoundInclusive: range.lowerBoundRaw != nil || existing.lowerBoundInclusive,
                upperBoundRaw: range.upperBoundRaw ?? existing.upperBoundRaw,
                upperBoundInclusive: range.upperBoundRaw == nil && existing.upperBoundInclusive
            )
        } else {
            bounds = RuntimeSortedBounds(range)
        }
        if let lower = bounds.lowerBoundRaw, let upper = bounds.upperBoundRaw {
            guard try compare(lower, upper) <= 0 else { return nil }
        } else if let endpoint = bounds.lowerBoundRaw ?? bounds.upperBoundRaw {
            // Java validates single-bound views even on an empty sorted root.
            _ = try compare(endpoint, endpoint)
        }
        return bounds
    }

    private init(
        lowerBoundRaw: Int?,
        lowerBoundInclusive: Bool,
        upperBoundRaw: Int?,
        upperBoundInclusive: Bool
    ) {
        self.lowerBoundRaw = lowerBoundRaw
        self.lowerBoundInclusive = lowerBoundInclusive
        self.upperBoundRaw = upperBoundRaw
        self.upperBoundInclusive = upperBoundInclusive
    }
}

private func runtimeSortedSetBoxCreate(comparatorRaw: Int) -> RuntimeSetBox {
    let box = RuntimeSetBox(elements: [])
    box.enableSorted(comparatorRaw: comparatorRaw)
    return box
}



/// Binary-search a navigable bound over `set`'s iteration order. The values
/// array and `sortedCompare` are already reversed on descending views, so a
/// single scan covers plain boxes and views uniformly. `lowerSide` selects
/// the greatest element below `element` (lower/floor); the false arm selects
/// the least element above it (ceiling/higher). `strict` excludes an exact
/// match — lower is `lowerSide:true, strict:true`, floor is
/// `lowerSide:true, strict:false`, ceiling is `lowerSide:false,
/// strict:false`, higher is `lowerSide:false, strict:true`.
private func runtimeSortedBound(
    elems: [RuntimeValue],
    element: Int,
    lowerSide: Bool,
    strict: Bool,
    compare: (Int, Int) throws -> Int
) rethrows -> Int? {
    var low = 0
    var high = elems.count - 1
    var result: Int?
    while low <= high {
        let mid = low + (high - low) / 2
        let comparison = try compare(elems[mid].legacyRawValue, element)
        if lowerSide {
            if comparison < 0 || (!strict && comparison == 0) {
                result = elems[mid].legacyRawValue
                low = mid + 1
            } else {
                high = mid - 1
            }
        } else {
            if comparison > 0 || (!strict && comparison == 0) {
                result = elems[mid].legacyRawValue
                high = mid - 1
            } else {
                low = mid + 1
            }
        }
    }
    return result
}


@_cdecl("__kk_tree_set_new")
public func kk_tree_set_new(_ comparatorRaw: Int) -> Int {
    registerRuntimeObject(runtimeSortedSetBoxCreate(comparatorRaw: comparatorRaw), typeID: treeSetRuntimeTypeID)
}

@_cdecl("__kk_tree_set_new_collection")
public func kk_tree_set_new_collection(
    _ collectionRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        let box = runtimeSortedSetBoxCreate(comparatorRaw: 0)
        if outThrown != nil {
            _ = try box.insertAllSortedChecked(from: collectionRaw)
        } else if let values = runtimeIterableValues(from: collectionRaw) {
            for value in values {
                box.insert(value: value)
            }
        }
        return registerRuntimeObject(box, typeID: treeSetRuntimeTypeID)
    }
}

@_cdecl("__kk_tree_set_new_sorted_set")
public func kk_tree_set_new_sorted_set(
    _ setRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        if let source = runtimeSetBox(from: setRaw), source.sorted {
            let box = runtimeSortedSetBoxCreate(comparatorRaw: source.exposedComparatorRaw())
            _ = try box.insertAllSortedChecked(from: setRaw)
            return registerRuntimeObject(box, typeID: treeSetRuntimeTypeID)
        }
        let box = runtimeSortedSetBoxCreate(comparatorRaw: 0)
        if outThrown != nil {
            _ = try box.insertAllSortedChecked(from: setRaw)
        } else if let values = runtimeIterableValues(from: setRaw) {
            for value in values {
                box.insert(value: value)
            }
        }
        return registerRuntimeObject(box, typeID: treeSetRuntimeTypeID)
    }
}

@_cdecl("__kk_tree_set_init")
public func kk_tree_set_init(_ setRaw: Int, _ comparatorRaw: Int) -> Int {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: setRaw),
          let objectBox = tryCast(pointer, to: RuntimeObjectBox.self) else {
        return 0
    }
    objectBox.backingSetBox = runtimeSortedSetBoxCreate(comparatorRaw: comparatorRaw)
    return 0
}


@_cdecl("__kk_sorted_set_comparator")
public func kk_sorted_set_comparator(_ setRaw: Int) -> Int {
    guard let set = runtimeSetBox(from: setRaw), set.sorted else {
        return runtimeNullSentinelInt
    }
    let comparator = set.exposedComparatorRaw()
    return comparator == 0 ? runtimeNullSentinelInt : comparator
}

@_cdecl("__kk_sorted_set_first")
public func kk_sorted_set_first(_ setRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        guard let set = runtimeSetBox(from: setRaw) else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: nil))
        }
        let values = if outThrown == nil { set.values } else { try set.navigationValues() }
        guard let first = values.first else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: nil))
        }
        return first.legacyRawValue
    }
}

@_cdecl("__kk_sorted_set_last")
public func kk_sorted_set_last(_ setRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        guard let set = runtimeSetBox(from: setRaw) else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: nil))
        }
        let values = if outThrown == nil { set.values } else { try set.navigationValues() }
        guard let last = values.last else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: nil))
        }
        return last.legacyRawValue
    }
}

private func runtimeSortedSetRangeView(
    setRaw: Int,
    range: RuntimeSortedRange,
    checked: Bool,
    invalidMessage: String
) throws -> Int {
    guard let set = runtimeSetBox(from: setRaw) else {
        return registerRuntimeObject(
            runtimeSortedSetBoxCreate(comparatorRaw: 0),
            typeID: navigableSetRuntimeTypeID
        )
    }
    let view: RuntimeSetBox
    if checked {
        guard let validated = try set.checkedRangeView(range) else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: invalidMessage))
        }
        view = validated
    } else {
        guard set.acceptsRangeView(range) else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: invalidMessage))
        }
        view = RuntimeSetBox(rangeViewOf: set, range: range)
    }
    return registerRuntimeObject(view, typeID: navigableSetRuntimeTypeID)
}

@_cdecl("__kk_sorted_set_head_set")
public func kk_sorted_set_head_set(
    _ setRaw: Int,
    _ toElement: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        let range = RuntimeSortedRange(lowerBoundRaw: nil, upperBoundRaw: toElement)
        return try runtimeSortedSetRangeView(
            setRaw: setRaw,
            range: range,
            checked: outThrown != nil,
            invalidMessage: "Range endpoint outside existing view"
        )
    }
}

@_cdecl("__kk_sorted_set_tail_set")
public func kk_sorted_set_tail_set(
    _ setRaw: Int,
    _ fromElement: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        let range = RuntimeSortedRange(lowerBoundRaw: fromElement, upperBoundRaw: nil)
        return try runtimeSortedSetRangeView(
            setRaw: setRaw,
            range: range,
            checked: outThrown != nil,
            invalidMessage: "Range endpoint outside existing view"
        )
    }
}

@_cdecl("__kk_sorted_set_sub_set")
public func kk_sorted_set_sub_set(
    _ setRaw: Int,
    _ fromElement: Int,
    _ toElement: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        let range = RuntimeSortedRange(lowerBoundRaw: fromElement, upperBoundRaw: toElement)
        return try runtimeSortedSetRangeView(
            setRaw: setRaw,
            range: range,
            checked: outThrown != nil,
            invalidMessage: "Range endpoints outside existing view"
        )
    }
}

private func runtimeSortedSetNavigation(
    _ setRaw: Int, _ element: Int, lowerSide: Bool, strict: Bool, outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        guard let box = runtimeSetBox(from: setRaw) else { return runtimeNullSentinelInt }
        if outThrown == nil {
            return runtimeSortedBound(
                elems: box.values, element: element, lowerSide: lowerSide, strict: strict,
                compare: box.sortedCompare
            ) ?? runtimeNullSentinelInt
        }
        return try runtimeSortedBound(
            elems: box.navigationValues(), element: element, lowerSide: lowerSide, strict: strict,
            compare: box.sortedCompareChecked
        ) ?? runtimeNullSentinelInt
    }
}

@_cdecl("__kk_sorted_set_lower")
public func kk_sorted_set_lower(
    _ setRaw: Int, _ element: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeSortedSetNavigation(setRaw, element, lowerSide: true, strict: true, outThrown: outThrown)
}

@_cdecl("__kk_sorted_set_floor")
public func kk_sorted_set_floor(
    _ setRaw: Int, _ element: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeSortedSetNavigation(setRaw, element, lowerSide: true, strict: false, outThrown: outThrown)
}

@_cdecl("__kk_sorted_set_ceiling")
public func kk_sorted_set_ceiling(
    _ setRaw: Int, _ element: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeSortedSetNavigation(setRaw, element, lowerSide: false, strict: false, outThrown: outThrown)
}

@_cdecl("__kk_sorted_set_higher")
public func kk_sorted_set_higher(
    _ setRaw: Int, _ element: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeSortedSetNavigation(setRaw, element, lowerSide: false, strict: true, outThrown: outThrown)
}

@_cdecl("__kk_sorted_set_poll_first")
public func kk_sorted_set_poll_first(
    _ setRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    if let outThrown {
        return runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
            guard let set = runtimeSetBox(from: setRaw),
                  let value = try set.pollNavigationValue(first: true) else {
                return runtimeNullSentinelInt
            }
            return value.legacyRawValue
        }
    }
    guard let set = runtimeSetBox(from: setRaw), let first = set.values.first else {
        return runtimeNullSentinelInt
    }
    _ = set.remove(rawValue: first.legacyRawValue)
    return first.legacyRawValue
}

@_cdecl("__kk_sorted_set_poll_last")
public func kk_sorted_set_poll_last(
    _ setRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    if let outThrown {
        return runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
            guard let set = runtimeSetBox(from: setRaw),
                  let value = try set.pollNavigationValue(first: false) else {
                return runtimeNullSentinelInt
            }
            return value.legacyRawValue
        }
    }
    guard let set = runtimeSetBox(from: setRaw), let last = set.values.last else {
        return runtimeNullSentinelInt
    }
    _ = set.remove(rawValue: last.legacyRawValue)
    return last.legacyRawValue
}

@_cdecl("__kk_sorted_set_descending")
public func kk_sorted_set_descending(_ setRaw: Int) -> Int {
    runtimeRegisterViewOrEmpty(
        from: setRaw,
        resolve: runtimeSetBox,
        makeEmpty: { RuntimeSetBox(elements: []) },
        makeView: { RuntimeSetBox(descendingViewOf: $0) },
        typeID: navigableSetRuntimeTypeID
    )
}

@_cdecl("__kk_sorted_set_descending_iterator")
public func kk_sorted_set_descending_iterator(
    _ setRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    if let outThrown {
        return runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
            guard let set = runtimeSetBox(from: setRaw) else {
                return runtimeRegisterSortedDescendingIterator(RuntimeListIteratorBox(values: []))
            }
            let descending = try Array(set.navigationIndexedValues().reversed())
            var remainingIndices = descending.map { $0.0 }
            let iterator = RuntimeListIteratorBox(
                values: descending.map { $0.1 },
                checkedRemoveAction: { position in
                    guard remainingIndices.indices.contains(position) else {
                        throw RuntimeThrownHandle(runtimeAllocateConcurrentModificationException(message: nil))
                    }
                    let index = remainingIndices[position]
                    guard try set.removeNavigationValue(atRootIndex: index) != nil else {
                        throw RuntimeThrownHandle(runtimeAllocateConcurrentModificationException(message: nil))
                    }
                    remainingIndices.remove(at: position)
                    for i in remainingIndices.indices where remainingIndices[i] > index {
                        remainingIndices[i] -= 1
                    }
                },
                isBackingReadOnly: { set.isEffectivelyReadOnly },
                currentModCount: { set.modCount }
            )
            return runtimeRegisterSortedDescendingIterator(iterator)
        }
    }
    let descending = runtimeSetBox(from: setRaw).map { Array($0.elements.reversed()) } ?? []
    let iteratorBox = RuntimeListIteratorBox(elements: descending) { index in
        guard descending.indices.contains(index),
              let set = runtimeSetBox(from: setRaw) else { return }
        _ = set.remove(rawValue: descending[index])
    }
    return runtimeRegisterSortedDescendingIterator(iteratorBox)
}

private func runtimeRegisterSortedDescendingIterator(_ iteratorBox: RuntimeListIteratorBox) -> Int {
    let reflectedName = "java.util.TreeMap.NavigableSubMap.DescendingSubMapKeyIterator"
    iteratorBox.reflectedClassID = runtimeStableNominalTypeID(fqName: reflectedName)
    iteratorBox.reflectedClassName = reflectedName
    let raw = registerRuntimeObject(iteratorBox)
    registerListIteratorItable(raw: raw)
    return raw
}


private func runtimeSortedMapBoxCreate(comparatorRaw: Int) -> RuntimeMapBox {
    let box = RuntimeMapBox(keys: [], values: [])
    box.enableSorted(comparatorRaw: comparatorRaw)
    return box
}

private func runtimeSortedMapCopyEntries(from mapRaw: Int, into box: RuntimeMapBox) {
    if let source = runtimeMapBox(from: mapRaw) {
        let keys = source.keys
        let values = source.values
        for (index, key) in keys.enumerated() where index < values.count {
            box.put(key: key, value: values[index])
        }
        return
    }
    guard let keysRaw = runtimeSourceMapKeys(mapRaw),
          let keys = runtimeIterableValues(from: keysRaw) else {
        return
    }
    for key in keys {
        box.put(
            key: key.legacyRawValue,
            value: runtimeSourceMapGet(mapRaw, key: key.legacyRawValue) ?? runtimeNullSentinelInt
        )
    }
}

private func runtimeSortedMapRangeView(
    mapRaw: Int,
    range: RuntimeSortedRange,
    checked: Bool,
    invalidMessage: String
) throws -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        return registerRuntimeObject(
            RuntimeMapBox(keys: [], values: []),
            typeID: navigableMapRuntimeTypeID
        )
    }
    let view: RuntimeMapBox
    if checked {
        guard let validated = try map.checkedRangeView(range) else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: invalidMessage))
        }
        view = validated
    } else {
        guard map.acceptsRangeView(range) else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: invalidMessage))
        }
        view = RuntimeMapBox(rangeViewOf: map, range: range)
    }
    return registerRuntimeObject(view, typeID: navigableMapRuntimeTypeID)
}

@_cdecl("__kk_sorted_map_sub_map")
public func kk_sorted_map_sub_map(
    _ mapRaw: Int,
    _ fromKey: Int,
    _ toKey: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        let range = RuntimeSortedRange(lowerBoundRaw: fromKey, upperBoundRaw: toKey)
        return try runtimeSortedMapRangeView(
            mapRaw: mapRaw,
            range: range,
            checked: outThrown != nil,
            invalidMessage: "Range endpoints outside existing view"
        )
    }
}

@_cdecl("__kk_sorted_map_head_map")
public func kk_sorted_map_head_map(
    _ mapRaw: Int,
    _ toKey: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        let range = RuntimeSortedRange(lowerBoundRaw: nil, upperBoundRaw: toKey)
        return try runtimeSortedMapRangeView(
            mapRaw: mapRaw,
            range: range,
            checked: outThrown != nil,
            invalidMessage: "Range endpoint outside existing view"
        )
    }
}

@_cdecl("__kk_sorted_map_tail_map")
public func kk_sorted_map_tail_map(
    _ mapRaw: Int,
    _ fromKey: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        let range = RuntimeSortedRange(lowerBoundRaw: fromKey, upperBoundRaw: nil)
        return try runtimeSortedMapRangeView(
            mapRaw: mapRaw,
            range: range,
            checked: outThrown != nil,
            invalidMessage: "Range endpoint outside existing view"
        )
    }
}



@_cdecl("__kk_tree_map_new")
public func kk_tree_map_new(_ comparatorRaw: Int) -> Int {
    registerRuntimeObject(runtimeSortedMapBoxCreate(comparatorRaw: comparatorRaw), typeID: treeMapRuntimeTypeID)
}

@_cdecl("__kk_tree_map_new_map")
public func kk_tree_map_new_map(
    _ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        let box = runtimeSortedMapBoxCreate(comparatorRaw: 0)
        if outThrown != nil {
            try runtimePutAllSortedMapChecked(box, from: mapRaw)
        } else {
            runtimeSortedMapCopyEntries(from: mapRaw, into: box)
        }
        return registerRuntimeObject(box, typeID: treeMapRuntimeTypeID)
    }
}

@_cdecl("__kk_tree_map_new_sorted_map")
public func kk_tree_map_new_sorted_map(
    _ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        if let source = runtimeMapBox(from: mapRaw), source.sorted {
            let box = runtimeSortedMapBoxCreate(comparatorRaw: source.exposedComparatorRaw())
            if try !box.copyMatchingSortedSource(source) {
                if outThrown != nil {
                    try runtimePutAllSortedMapChecked(box, from: mapRaw)
                } else {
                    runtimeSortedMapCopyEntries(from: mapRaw, into: box)
                }
            }
            return registerRuntimeObject(box, typeID: treeMapRuntimeTypeID)
        }
        // Legacy compatibility for non-runtime sorted-map representations.
        // Their comparator identity is not available to this runtime bridge.
        let box = runtimeSortedMapBoxCreate(comparatorRaw: 0)
        if outThrown != nil {
            try runtimePutAllSortedMapChecked(box, from: mapRaw)
        } else {
            runtimeSortedMapCopyEntries(from: mapRaw, into: box)
        }
        return registerRuntimeObject(box, typeID: treeMapRuntimeTypeID)
    }
}

@_cdecl("__kk_tree_map_init")
public func kk_tree_map_init(_ mapRaw: Int, _ comparatorRaw: Int) -> Int {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: mapRaw),
          let objectBox = tryCast(pointer, to: RuntimeObjectBox.self) else {
        return 0
    }
    objectBox.backingMapBox = runtimeSortedMapBoxCreate(comparatorRaw: comparatorRaw)
    return 0
}


@_cdecl("__kk_sorted_map_comparator")
public func kk_sorted_map_comparator(_ mapRaw: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw), map.sorted else {
        return runtimeNullSentinelInt
    }
    let comparator = map.exposedComparatorRaw()
    return comparator == 0 ? runtimeNullSentinelInt : comparator
}

@_cdecl("__kk_sorted_map_first_key")
public func kk_sorted_map_first_key(_ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        guard let map = runtimeMapBox(from: mapRaw) else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: nil))
        }
        let keys = if outThrown == nil { map.keys } else { try map.navigationKeyValues().map(\.legacyRawValue) }
        guard let first = keys.first else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: nil))
        }
        return first
    }
}

@_cdecl("__kk_sorted_map_last_key")
public func kk_sorted_map_last_key(_ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        guard let map = runtimeMapBox(from: mapRaw) else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: nil))
        }
        let keys = if outThrown == nil { map.keys } else { try map.navigationKeyValues().map(\.legacyRawValue) }
        guard let last = keys.last else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: nil))
        }
        return last
    }
}

private func runtimeSortedMapNavigation(
    _ mapRaw: Int, _ key: Int, lowerSide: Bool, strict: Bool, outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        guard let box = runtimeMapBox(from: mapRaw) else { return runtimeNullSentinelInt }
        if outThrown == nil {
            return runtimeSortedBound(
                elems: box.keyValues, element: key, lowerSide: lowerSide, strict: strict,
                compare: box.sortedCompare
            ) ?? runtimeNullSentinelInt
        }
        return try runtimeSortedBound(
            elems: box.navigationKeyValues(), element: key, lowerSide: lowerSide, strict: strict,
            compare: box.sortedCompareChecked
        ) ?? runtimeNullSentinelInt
    }
}

@_cdecl("__kk_sorted_map_lower_key")
public func kk_sorted_map_lower_key(
    _ mapRaw: Int, _ key: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeSortedMapNavigation(mapRaw, key, lowerSide: true, strict: true, outThrown: outThrown)
}

@_cdecl("__kk_sorted_map_floor_key")
public func kk_sorted_map_floor_key(
    _ mapRaw: Int, _ key: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeSortedMapNavigation(mapRaw, key, lowerSide: true, strict: false, outThrown: outThrown)
}

@_cdecl("__kk_sorted_map_ceiling_key")
public func kk_sorted_map_ceiling_key(
    _ mapRaw: Int, _ key: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeSortedMapNavigation(mapRaw, key, lowerSide: false, strict: false, outThrown: outThrown)
}

@_cdecl("__kk_sorted_map_higher_key")
public func kk_sorted_map_higher_key(
    _ mapRaw: Int, _ key: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeSortedMapNavigation(mapRaw, key, lowerSide: false, strict: true, outThrown: outThrown)
}

@_cdecl("__kk_sorted_map_first_entry")
public func kk_sorted_map_first_entry(
    _ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    if let outThrown {
        return runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
            guard let map = runtimeMapBox(from: mapRaw), let entry = try map.navigationEntries().first else {
                return runtimeNullSentinelInt
            }
            return runtimeMapEntryNew(key: entry.0.legacyRawValue, value: entry.1.legacyRawValue)
        }
    }
    guard let map = runtimeMapBox(from: mapRaw),
          let key = map.keys.first,
          let index = map.index(ofRawKey: key),
          let value = map.rawValue(at: index) else {
        return runtimeNullSentinelInt
    }
    return runtimeMapEntryNew(key: key, value: value)
}

@_cdecl("__kk_sorted_map_last_entry")
public func kk_sorted_map_last_entry(
    _ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    if let outThrown {
        return runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
            guard let map = runtimeMapBox(from: mapRaw), let entry = try map.navigationEntries().last else {
                return runtimeNullSentinelInt
            }
            return runtimeMapEntryNew(key: entry.0.legacyRawValue, value: entry.1.legacyRawValue)
        }
    }
    guard let map = runtimeMapBox(from: mapRaw),
          let key = map.keys.last,
          let index = map.index(ofRawKey: key),
          let value = map.rawValue(at: index) else {
        return runtimeNullSentinelInt
    }
    return runtimeMapEntryNew(key: key, value: value)
}

@_cdecl("__kk_sorted_map_poll_first_entry")
public func kk_sorted_map_poll_first_entry(
    _ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    if let outThrown {
        return runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
            guard let map = runtimeMapBox(from: mapRaw),
                  let entry = try map.pollNavigationEntry(first: true) else {
                return runtimeNullSentinelInt
            }
            return runtimeMapEntryNew(key: entry.0.legacyRawValue, value: entry.1.legacyRawValue)
        }
    }
    guard let map = runtimeMapBox(from: mapRaw),
          let key = map.keys.first,
          let index = map.index(ofRawKey: key),
          let value = map.rawValue(at: index) else {
        return runtimeNullSentinelInt
    }
    _ = map.remove(key: key)
    return runtimeMapEntryNew(key: key, value: value)
}

@_cdecl("__kk_sorted_map_poll_last_entry")
public func kk_sorted_map_poll_last_entry(
    _ mapRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    if let outThrown {
        return runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
            guard let map = runtimeMapBox(from: mapRaw),
                  let entry = try map.pollNavigationEntry(first: false) else {
                return runtimeNullSentinelInt
            }
            return runtimeMapEntryNew(key: entry.0.legacyRawValue, value: entry.1.legacyRawValue)
        }
    }
    guard let map = runtimeMapBox(from: mapRaw),
          let key = map.keys.last,
          let index = map.index(ofRawKey: key),
          let value = map.rawValue(at: index) else {
        return runtimeNullSentinelInt
    }
    _ = map.remove(key: key)
    return runtimeMapEntryNew(key: key, value: value)
}

@_cdecl("__kk_sorted_map_descending")
public func kk_sorted_map_descending(_ mapRaw: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        return registerRuntimeObject(RuntimeMapBox(keys: [], values: []), typeID: navigableMapRuntimeTypeID)
    }
    return registerRuntimeObject(RuntimeMapBox(descendingViewOf: map), typeID: navigableMapRuntimeTypeID)
}

@_cdecl("__kk_sorted_map_descending_key_set")
public func kk_sorted_map_descending_key_set(_ mapRaw: Int) -> Int {
    guard let map = runtimeMapBox(from: mapRaw) else {
        return registerRuntimeObject(RuntimeSetBox(elements: []), typeID: navigableSetRuntimeTypeID)
    }
    let keysView = RuntimeSetBox(mapKeysOf: mapRaw)
    keysView.enableSorted(comparatorRaw: map.exposedComparatorRaw())
    return registerRuntimeObject(RuntimeSetBox(descendingViewOf: keysView), typeID: navigableSetRuntimeTypeID)
}
