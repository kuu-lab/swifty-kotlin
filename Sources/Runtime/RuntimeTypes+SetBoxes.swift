import Foundation

final class RuntimeSetBox {
    enum MapViewKind {
        case entries
        case keys
    }

    private var storage: [RuntimeValue]
    private var index: [RuntimeElementKey: Int]
    private let backingMapRaw: Int?
    private let backingMapViewKind: MapViewKind
    private let viewParent: RuntimeSetBox?
    private let rangeView: RuntimeSortedRange?
    private let rangeBounds: RuntimeSortedBounds?
    private let isDescendingView: Bool
    private(set) var sorted: Bool
    private(set) var comparatorRaw: Int
    private(set) var invertCompare: Bool
    private var cachedReverseComparatorRaw: Int?
    private(set) var isReadOnly = false
    private var directModCount: Int = 0

    var modCount: Int {
        if let viewParent {
            return viewParent.modCount
        }
        if let backingMapRaw, let map = runtimeMapBox(from: backingMapRaw) {
            return map.modCount
        }
        return directModCount
    }

    var mapViewBacking: (mapRaw: Int, kind: MapViewKind)? {
        backingMapRaw.map { ($0, backingMapViewKind) }
    }

    func enableSorted(comparatorRaw: Int, invertCompare: Bool = false) {
        sorted = true
        self.comparatorRaw = comparatorRaw == runtimeNullSentinelInt ? 0 : comparatorRaw
        self.invertCompare = invertCompare
        cachedReverseComparatorRaw = nil
    }

    /// Expose the comparator of the set's iteration order. Range views with
    /// unchanged ordering share the originating view's cached reversed handle.
    func exposedComparatorRaw() -> Int {
        guard invertCompare else { return comparatorRaw }
        var owner = self
        while let parent = owner.viewParent,
              parent.comparatorRaw == comparatorRaw, parent.invertCompare == invertCompare {
            owner = parent
        }
        if let cached = owner.cachedReverseComparatorRaw { return cached }
        let reversed = runtimeReverseComparatorRaw(comparatorRaw)
        owner.cachedReverseComparatorRaw = reversed
        return reversed
    }

    func sortedCompare(_ lhs: Int, _ rhs: Int) -> Int {
        let (first, second) = invertCompare ? (rhs, lhs) : (lhs, rhs)
        return runtimeInvokeComparator(comparatorRaw, first, second)
    }

    func sortedCompareChecked(_ lhs: Int, _ rhs: Int) throws -> Int {
        var thrown = 0
        let (first, second) = invertCompare ? (rhs, lhs) : (lhs, rhs)
        let result = runtimeInvokeComparator(comparatorRaw, first, second, outThrown: &thrown)
        if thrown != 0 { throw RuntimeThrownHandle(thrown) }
        return result
    }

    private func sortedSearch(for rawValue: Int) -> (found: Bool, index: Int) {
        var low = 0
        var high = storage.count - 1
        while low <= high {
            let mid = low + (high - low) / 2
            let comparison = sortedCompare(storage[mid].legacyRawValue, rawValue)
            if comparison < 0 {
                low = mid + 1
            } else if comparison > 0 {
                high = mid - 1
            } else {
                return (true, mid)
            }
        }
        return (false, low)
    }

    private func readValues(
        compare: (RuntimeSetBox, Int, Int) throws -> Int,
        mapKeys: (RuntimeMapBox) throws -> [RuntimeValue],
        mapEntries: (RuntimeMapBox, Int) throws -> [RuntimeValue]
    ) rethrows -> [RuntimeValue] {
        if let viewParent {
            var viewValues = try viewParent.readValues(compare: compare, mapKeys: mapKeys, mapEntries: mapEntries)
            if isDescendingView { viewValues.reverse() }
            guard let rangeView else { return viewValues }
            return try viewValues.filter { value in
                try rangeView.contains(value.legacyRawValue, using: { try compare(self, $0, $1) })
            }
        }
        if let backingMapRaw, let map = runtimeMapBox(from: backingMapRaw) {
            switch backingMapViewKind {
            case .entries:
                return try mapEntries(map, backingMapRaw)
            case .keys:
                return try mapKeys(map)
            }
        }
        return storage
    }

    func navigationValues() throws -> [RuntimeValue] {
        try readValues(
            compare: { try $0.sortedCompareChecked($1, $2) },
            mapKeys: { try $0.navigationKeyValues() },
            mapEntries: { map, raw in
                try map.navigationEntries().map { key, value in
                    RuntimeValue(raw: runtimeMutableMapEntryNew(mapRaw: raw, key: key, value: value))
                }
            }
        )
    }

    /// The root index survives reversal and range filtering, including a
    /// sorted map's key projection. Values remain in their typed storage form.
    func navigationIndexedValues() throws -> [(Int, RuntimeValue)] {
        if let viewParent {
            var values = try viewParent.navigationIndexedValues()
            if isDescendingView { values.reverse() }
            guard let rangeView else { return values }
            return try values.filter { entry in
                try rangeView.contains(entry.1.legacyRawValue, using: sortedCompareChecked)
            }
        }
        if let backingMapRaw {
            guard backingMapViewKind == .keys, let map = runtimeMapBox(from: backingMapRaw) else { return [] }
            return try map.navigationIndexedKeys()
        }
        return storage.enumerated().map { ($0.offset, $0.element) }
    }

    func pollNavigationValue(first: Bool) throws -> RuntimeValue? {
        guard sorted else { return nil }
        guard !isEffectivelyReadOnly else {
            throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
        }
        let values = try navigationIndexedValues()
        guard let selected = first ? values.first : values.last else { return nil }
        return try removeNavigationValue(atRootIndex: selected.0)
    }

    func removeNavigationValue(atRootIndex index: Int) throws -> RuntimeValue? {
        guard sorted else { return nil }
        guard !isEffectivelyReadOnly else {
            throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
        }
        var root = self
        while let parent = root.viewParent { root = parent }
        if let raw = root.backingMapRaw, let map = runtimeMapBox(from: raw) {
            return try map.removeNavigationEntry(atRootIndex: index)?.0
        }
        guard root.sorted, root.storage.indices.contains(index) else { return nil }
        let value = root.storage.remove(at: index)
        root.directModCount += 1
        return value
    }

    var values: [RuntimeValue] {
        get {
            readValues(
                compare: { $0.sortedCompare($1, $2) },
                mapKeys: { $0.keyValues },
                mapEntries: { map, raw in
                    zip(map.keyValues, map.entryValues).map { key, value in
                        RuntimeValue(raw: runtimeMutableMapEntryNew(mapRaw: raw, key: key, value: value))
                    }
                }
            )
        }
        set {
            guard viewParent == nil, backingMapRaw == nil, !isReadOnly else { return }
            storage = newValue
            if sorted {
                storage.sort { sortedCompare($0.legacyRawValue, $1.legacyRawValue) < 0 }
            }
            rebuildIndex()
        }
    }

    var elements: [Int] {
        get {
            values.map(\.legacyRawValue)
        }
        set {
            guard viewParent == nil, backingMapRaw == nil, !isReadOnly else { return }
            storage = newValue.map { RuntimeValue(raw: $0) }
            if sorted {
                storage.sort { sortedCompare($0.legacyRawValue, $1.legacyRawValue) < 0 }
            }
            rebuildIndex()
        }
    }

    init(elements: [Int]) {
        self.storage = elements.map { RuntimeValue(raw: $0) }
        self.index = [:]
        self.backingMapRaw = nil
        self.backingMapViewKind = .entries
        self.viewParent = nil
        self.rangeView = nil
        self.rangeBounds = nil
        self.isDescendingView = false
        self.sorted = false
        self.comparatorRaw = 0
        self.invertCompare = false
        rebuildIndex()
    }

    init(values: [RuntimeValue]) {
        self.storage = values
        self.index = [:]
        self.backingMapRaw = nil
        self.backingMapViewKind = .entries
        self.viewParent = nil
        self.rangeView = nil
        self.rangeBounds = nil
        self.isDescendingView = false
        self.sorted = false
        self.comparatorRaw = 0
        self.invertCompare = false
        rebuildIndex()
    }

    init(mapEntriesOf mapRaw: Int) {
        self.storage = []
        self.index = [:]
        self.backingMapRaw = mapRaw
        self.backingMapViewKind = .entries
        self.viewParent = nil
        self.rangeView = nil
        self.rangeBounds = nil
        self.isDescendingView = false
        self.sorted = false
        self.comparatorRaw = 0
        self.invertCompare = false
    }

    init(mapKeysOf mapRaw: Int) {
        self.storage = []
        self.index = [:]
        self.backingMapRaw = mapRaw
        self.backingMapViewKind = .keys
        self.viewParent = nil
        self.rangeView = nil
        self.rangeBounds = nil
        self.isDescendingView = false
        self.sorted = false
        self.comparatorRaw = 0
        self.invertCompare = false
    }

    init(descendingViewOf parent: RuntimeSetBox) {
        self.storage = []
        self.index = [:]
        self.backingMapRaw = nil
        self.backingMapViewKind = .entries
        self.viewParent = parent
        self.rangeView = nil
        self.rangeBounds = parent.rangeBounds?.reversed()
        self.isDescendingView = true
        self.sorted = true
        self.comparatorRaw = parent.comparatorRaw
        self.invertCompare = !parent.invertCompare
    }

    init(rangeViewOf parent: RuntimeSetBox, range: RuntimeSortedRange, validatedBounds: RuntimeSortedBounds? = nil) {
        self.storage = []
        self.index = [:]
        self.backingMapRaw = nil
        self.backingMapViewKind = .entries
        self.viewParent = parent
        self.rangeView = range
        self.rangeBounds = validatedBounds ?? parent.rangeBounds?.intersecting(range, using: parent.sortedCompare)
            ?? RuntimeSortedBounds(range)
        self.isDescendingView = false
        self.sorted = true
        self.comparatorRaw = parent.comparatorRaw
        self.invertCompare = parent.invertCompare
    }

    var count: Int {
        if viewParent != nil {
            return values.count
        }
        if let backingMapRaw,
           let map = runtimeMapBox(from: backingMapRaw) {
            return map.count
        }
        return storage.count
    }

    var isEmpty: Bool {
        if viewParent != nil {
            return values.isEmpty
        }
        if let backingMapRaw,
           let map = runtimeMapBox(from: backingMapRaw) {
            return map.isEmpty
        }
        return storage.isEmpty
    }

    var indices: Range<Int> {
        0..<count
    }

    subscript(index: Int) -> Int {
        guard let value = rawValue(at: index) else {
            preconditionFailure("RuntimeSetBox index out of bounds: \(index)")
        }
        return value
    }

    func rawValue(at index: Int) -> Int? {
        if viewParent != nil {
            guard values.indices.contains(index) else { return nil }
            return values[index].legacyRawValue
        }
        if let backingMapRaw,
           let map = runtimeMapBox(from: backingMapRaw) {
            switch backingMapViewKind {
            case .entries:
                guard map.keys.indices.contains(index), map.values.indices.contains(index) else {
                    return nil
                }
                return runtimeMutableMapEntryNew(
                    mapRaw: backingMapRaw,
                    key: map.keys[index],
                    value: map.values[index]
                )
            case .keys:
                guard map.keys.indices.contains(index) else {
                    return nil
                }
                return map.keys[index]
            }
        }
        guard storage.indices.contains(index) else {
            return nil
        }
        return storage[index].legacyRawValue
    }

    func contains(rawValue: Int) -> Bool {
        if let viewParent {
            return isWithinView(rawValue) && viewParent.contains(rawValue: rawValue)
        }
        if let backingMapRaw,
           let map = runtimeMapBox(from: backingMapRaw) {
            switch backingMapViewKind {
            case .entries:
                if map.usesReferenceEquality {
                    guard let entry = runtimeIdentityMapEntryValues(rawValue),
                          let index = map.index(ofRawKey: entry.key),
                          let value = map.rawValue(at: index) else { return false }
                    return value == entry.value
                }
                guard let entry = runtimeMapEntryValues(rawValue: rawValue) ?? runtimeSourceMapEntryValues(rawValue),
                      let index = map.index(ofRawKey: entry.key),
                      let currentValue = map.rawValue(at: index)
                else {
                    return false
                }
                return runtimeLookupValuesEqual(entry.value, currentValue)
            case .keys:
                return map.index(ofRawKey: rawValue) != nil
            }
        }
        if sorted {
            return sortedSearch(for: rawValue).found
        }
        return index[RuntimeElementKey(value: rawValue)] != nil
    }

    var usesReferenceEquality: Bool {
        if let viewParent { return viewParent.usesReferenceEquality }
        return backingMapRaw.flatMap { runtimeMapBox(from: $0) }?.usesReferenceEquality == true
    }

    func elementHash(_ raw: Int) -> Int {
        if usesReferenceEquality, backingMapViewKind == .keys {
            return kk_native_identityHashCode(raw)
        }
        return runtimeValueHash(raw)
    }

    var isEffectivelyReadOnly: Bool {
        if let viewParent {
            return viewParent.isEffectivelyReadOnly
        }
        if let backingMapRaw,
           let map = runtimeMapBox(from: backingMapRaw) {
            return map.isEffectivelyReadOnly
        }
        return isReadOnly
    }

    /// Copy the already ordered typed values without re-inserting them.
    /// Range navigation may compare bounds, but loading the copy must not
    /// compare each element again or change the source comparator/order.
    private func copyMatchingSortedSource(_ source: RuntimeSetBox) throws -> Bool? {
        guard sorted, source.sorted, storage.isEmpty, viewParent == nil, backingMapRaw == nil,
              exposedComparatorRaw() == source.exposedComparatorRaw(),
              !isReadOnly else { return nil }
        let values = try source.navigationValues()
        guard !values.isEmpty else { return false }
        storage = values
        directModCount += 1
        return true
    }

    /// Iterate source-backed collections one element at a time so a failed
    /// comparison cannot trigger subsequent iterator callbacks. For addAll
    /// on a live set, completed preceding insertions remain visible.
    func insertAllSortedChecked(from raw: Int) throws -> Bool {
        var modified = false
        if let source = runtimeSetBox(from: raw), source.sorted {
            if let copied = try copyMatchingSortedSource(source) { return copied }
            for value in try source.navigationValues() {
                if try insertSortedChecked(value: value) { modified = true }
            }
            return modified
        }
        if let values = runtimeCollectionValues(from: raw) {
            for value in values {
                if try insertSortedChecked(value: value) { modified = true }
            }
            return modified
        }
        if let indexing = runtimeIndexingIterableBox(from: raw), let list = runtimeListBox(from: indexing.listRaw) {
            for (index, value) in list.values.enumerated() {
                let indexed = RuntimeValue(raw: runtimeIndexedValueNew(index: index, value: value))
                if try insertSortedChecked(value: indexed) { modified = true }
            }
            return modified
        }
        var thrown = 0
        let iterator = runtimeSourceIterableIterator(raw, outThrown: &thrown)
        if thrown != 0 { throw RuntimeThrownHandle(thrown) }
        guard let iterator else {
            // Preserve existing runtime-only array/sequence representations.
            guard runtimeSequenceBox(from: raw) != nil || runtimeHasSourceSequenceIterator(raw)
                || runtimeRangeBox(from: raw) != nil || runtimeArrayBoxExcludingObjects(from: raw) != nil
            else { invalidContainerPanic(#function, "iterable") }
            let values = runtimeSequenceSourceValuesOrThrow(from: raw, caller: #function, outThrown: &thrown)
            if thrown != 0 { throw RuntimeThrownHandle(thrown) }
            for value in values ?? [] {
                if try insertSortedChecked(value: value) { modified = true }
            }
            return modified
        }
        let iteratorPin = RuntimeForeignCallbackPin(root: iterator)
        defer { iteratorPin.finish() }
        while true {
            let hasNext = kk_iterator_hasNext(iterator, &thrown)
            if thrown != 0 { throw RuntimeThrownHandle(thrown) }
            if hasNext == 0 { return modified }
            let element = kk_iterator_next(iterator, &thrown)
            if thrown != 0 { throw RuntimeThrownHandle(thrown) }
            let elementPin = RuntimeForeignCallbackPin(root: element)
            defer { elementPin.finish() }
            if try insertSortedChecked(value: runtimeSourceIteratorValue(element, iteratorRaw: iterator)) {
                modified = true
            }
        }
    }

    /// Checked sorted insertion leaves storage untouched until every range
    /// and ordering comparison has succeeded.
    func insertSortedChecked(value: RuntimeValue) throws -> Bool {
        guard !isEffectivelyReadOnly else {
            throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
        }
        let raw = value.legacyRawValue
        if let rangeView, try !rangeView.contains(raw, using: sortedCompareChecked) {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Element outside range view"))
        }
        if let viewParent {
            return try viewParent.insertSortedChecked(value: value)
        }
        guard backingMapRaw == nil else {
            throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
        }
        if storage.isEmpty {
            // TreeSet delegates to TreeMap, which compares the first key to itself.
            _ = try sortedCompareChecked(raw, raw)
        }
        var low = 0
        var high = storage.count - 1
        while low <= high {
            let mid = low + (high - low) / 2
            let comparison = try sortedCompareChecked(raw, storage[mid].legacyRawValue)
            if comparison < 0 {
                high = mid - 1
            } else if comparison > 0 {
                low = mid + 1
            } else {
                return false
            }
        }
        storage.insert(value, at: low)
        directModCount += 1
        return true
    }

    @discardableResult
    func insert(rawValue: Int) -> Bool {
        insert(value: RuntimeValue(raw: rawValue))
    }

    @discardableResult
    func insert(value: RuntimeValue) -> Bool {
        if let viewParent {
            guard isWithinView(value.legacyRawValue) else { return false }
            return viewParent.insert(value: value)
        }
        guard backingMapRaw == nil, !isReadOnly else { return false }
        if sorted {
            let position = sortedSearch(for: value.legacyRawValue)
            guard !position.found else {
                return false
            }
            storage.insert(value, at: position.index)
            directModCount += 1
            return true
        }
        let key = RuntimeElementKey(runtimeValue: value)
        guard index[key] == nil else {
            return false
        }
        let newIndex = storage.count
        storage.append(value)
        index[key] = newIndex
        directModCount += 1
        return true
    }

    @discardableResult
    func remove(rawValue: Int) -> Bool {
        if let viewParent {
            guard isWithinView(rawValue) else { return false }
            return viewParent.remove(rawValue: rawValue)
        }
        if let backingMapRaw {
            guard !isEffectivelyReadOnly, let map = runtimeMapBox(from: backingMapRaw) else {
                return false
            }
            switch backingMapViewKind {
            case .entries:
                if map.usesReferenceEquality {
                    guard let entry = runtimeIdentityMapEntryValues(rawValue),
                          let index = map.index(ofRawKey: entry.key),
                          let value = map.rawValue(at: index),
                          value == entry.value else { return false }
                    _ = map.remove(key: entry.key)
                    return true
                }
                // Match contains(): accept runtime pair entries from any map
                // and source Map.Entry implementations, and require the
                // entry's key *and* value to equal the map's current pair
                // (JVM EntrySet.remove uses matchValue=true).
                guard let entry = runtimeMapEntryValues(rawValue: rawValue)
                    ?? runtimeSourceMapEntryValues(rawValue),
                      let index = map.index(ofRawKey: entry.key),
                      let currentValue = map.rawValue(at: index),
                      runtimeLookupValuesEqual(entry.value, currentValue)
                else {
                    return false
                }
                _ = map.remove(key: entry.key)
                return true
            case .keys:
                guard map.index(ofRawKey: rawValue) != nil else {
                    return false
                }
                _ = map.remove(key: rawValue)
                return true
            }
        }
        if sorted {
            guard !isReadOnly else { return false }
            let position = sortedSearch(for: rawValue)
            guard position.found else {
                return false
            }
            storage.remove(at: position.index)
            directModCount += 1
            return true
        }
        guard !isReadOnly, let index = index[RuntimeElementKey(value: rawValue)] else {
            return false
        }
        storage.remove(at: index)
        rebuildIndex()
        directModCount += 1
        return true
    }

    @discardableResult
    func removeAll(keepingCapacity: Bool = false) -> Bool {
        if let viewParent {
            var removed = false
            for value in values {
                removed = viewParent.remove(rawValue: value.legacyRawValue) || removed
            }
            return removed
        }
        if let backingMapRaw,
           let map = runtimeMapBox(from: backingMapRaw) {
            guard !map.isEffectivelyReadOnly else {
                return false
            }
            let hadElements = !map.isEmpty
            map.removeAll()
            return hadElements
        }
        guard !isReadOnly, !storage.isEmpty else {
            return false
        }
        storage.removeAll(keepingCapacity: keepingCapacity)
        index.removeAll(keepingCapacity: keepingCapacity)
        directModCount += 1
        return true
    }

    @discardableResult
    func removeAll(where shouldRemove: (RuntimeValue) throws -> Bool) rethrows -> Bool {
        guard !isEffectivelyReadOnly else {
            return false
        }
        if viewParent != nil {
            var removed = false
            for entry in values where try shouldRemove(entry) {
                removed = remove(rawValue: entry.legacyRawValue) || removed
            }
            return removed
        }
        if backingMapRaw != nil {
            var removed = false
            for entry in values where try shouldRemove(entry) {
                removed = remove(rawValue: entry.legacyRawValue) || removed
            }
            return removed
        }
        let originalCount = storage.count
        try storage.removeAll(where: shouldRemove)
        guard storage.count != originalCount else {
            return false
        }
        rebuildIndex()
        directModCount += 1
        return true
    }

    func removeElements(_ snapshot: [RuntimeValue], mask: [Bool]) {
        if viewParent != nil || backingMapRaw != nil {
            for (value, rejected) in zip(snapshot, mask) where rejected {
                _ = remove(rawValue: value.legacyRawValue)
            }
        } else {
            var offset = 0
            _ = removeAll { _ in
                defer { offset += 1 }
                return mask[offset]
            }
        }
    }

    func acceptsInsertion(rawValue: Int) -> Bool {
        isWithinView(rawValue) && (viewParent?.acceptsInsertion(rawValue: rawValue) ?? true)
    }

    func checkedRangeView(_ range: RuntimeSortedRange) throws -> RuntimeSetBox? {
        guard let bounds = try RuntimeSortedBounds.validating(
            range, within: rangeBounds, using: sortedCompareChecked
        ) else { return nil }
        return RuntimeSetBox(rangeViewOf: self, range: range, validatedBounds: bounds)
    }

    func acceptsRangeView(_ range: RuntimeSortedRange) -> Bool {
        if let lower = range.lowerBoundRaw, let upper = range.upperBoundRaw,
           sortedCompare(lower, upper) > 0 {
            return false
        }
        return rangeBounds?.acceptsRange(range, using: sortedCompare) ?? true
    }

    private func isWithinView(_ rawValue: Int) -> Bool {
        rangeView?.contains(rawValue, using: sortedCompare) ?? true
    }

    private func rebuildIndex() {
        guard !sorted else { return }
        index.removeAll(keepingCapacity: true)
        index.reserveCapacity(storage.count)
        for (offset, value) in storage.enumerated() {
            let key = RuntimeElementKey(runtimeValue: value)
            if index[key] == nil {
                index[key] = offset
            }
        }
    }

    init(capacity: Int) {
        self.storage = []
        self.index = [:]
        self.backingMapRaw = nil
        self.backingMapViewKind = .entries
        self.viewParent = nil
        self.rangeView = nil
        self.rangeBounds = nil
        self.isDescendingView = false
        self.sorted = false
        self.comparatorRaw = 0
        self.invertCompare = false
        self.storage.reserveCapacity(max(0, capacity))
        self.index.reserveCapacity(max(0, capacity))
    }

    func freeze() {
        isReadOnly = true
    }
}

extension RuntimeSetBox: RuntimeChildReferenceProviding {
    var childRefs: [Int] {
        var references: [Int] = []
        var current = self
        while true {
            let metadata: [Int?] = [
                current.comparatorRaw, current.cachedReverseComparatorRaw, current.rangeView?.lowerBoundRaw, current.rangeView?.upperBoundRaw,
                current.rangeBounds?.lowerBoundRaw, current.rangeBounds?.upperBoundRaw,
            ]
            references.append(contentsOf: metadata.compactMap { $0 }.filter { $0 != 0 && $0 != runtimeNullSentinelInt })
            if let viewParent = current.viewParent {
                references.append(Int(bitPattern: Unmanaged.passUnretained(viewParent).toOpaque()))
                current = viewParent
            } else if let backingMapRaw = current.backingMapRaw {
                references.append(backingMapRaw)
                return references
            } else {
                references.append(contentsOf: current.storage.compactMap(\.childReferenceRawValue))
                return references
            }
        }
    }
}
