import Foundation

final class RuntimeMapBox {
    private var keyStorage: [RuntimeValue]
    private var valueStorage: [RuntimeValue]
    private let backingMap: RuntimeMapBox?
    private let rangeView: RuntimeSortedRange?
    private let rangeBounds: RuntimeSortedBounds?
    private let isDescendingView: Bool
    private enum Key: Hashable {
        case structural(RuntimeElementKey)
        case identity(Int)
    }

    private var keyIndex: [Key: Int]
    let usesReferenceEquality: Bool

    private func indexKey(_ value: RuntimeValue) -> Key {
        usesReferenceEquality ? .identity(value.legacyRawValue) : .structural(RuntimeElementKey(runtimeValue: value))
    }

    func valuesEqual(_ lhs: Int, _ rhs: Int) -> Bool {
        usesReferenceEquality ? lhs == rhs : runtimeLookupValuesEqual(lhs, rhs)
    }
    let defaultValueFnPtr: Int
    let defaultValueClosureRaw: Int
    private(set) var sorted: Bool
    private(set) var comparatorRaw: Int
    private(set) var invertCompare: Bool
    private var cachedReverseComparatorRaw: Int?
    private(set) var isReadOnly = false
    private(set) var accessOrder = false
    private var directModCount: Int = 0

    func enableAccessOrder() {
        accessOrder = true
    }

    func recordAccess(at index: Int) {
        if let backingMap {
            backingMap.recordAccess(at: index)
            return
        }
        guard accessOrder, !sorted,
              keyStorage.indices.contains(index),
              valueStorage.indices.contains(index)
        else { return }
        keyStorage.append(keyStorage.remove(at: index))
        valueStorage.append(valueStorage.remove(at: index))
        rebuildKeyIndex()
    }

    func enableSorted(comparatorRaw: Int, invertCompare: Bool = false) {
        sorted = true
        self.comparatorRaw = comparatorRaw == runtimeNullSentinelInt ? 0 : comparatorRaw
        self.invertCompare = invertCompare
        cachedReverseComparatorRaw = nil
    }

    /// Comparator for this map's iteration order. A same-order range view
    /// shares its originating descending view's lazily created handle.
    func exposedComparatorRaw() -> Int {
        guard invertCompare else { return comparatorRaw }
        var owner = self
        while let parent = owner.backingMap,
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

    private func sortedKeySearch(for rawKey: Int) -> (found: Bool, index: Int) {
        var low = 0
        var high = keyStorage.count - 1
        while low <= high {
            let mid = low + (high - low) / 2
            let comparison = sortedCompare(keyStorage[mid].legacyRawValue, rawKey)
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

    var isEffectivelyReadOnly: Bool {
        backingMap?.isEffectivelyReadOnly ?? isReadOnly
    }

    var modCount: Int {
        backingMap?.modCount ?? directModCount
    }

    var keyValues: [RuntimeValue] {
        get {
            if backingMap != nil {
                if let context = orderedWindowContext {
                    return orderedSlice(context.root.keyStorage, window: context.window)
                }
                return orderedEntries.map { $0.0 }
            }
            return keyStorage
        }
        set {
            if let backingMap {
                backingMap.keyValues = newValue
            } else {
                guard !isReadOnly else { return }
                keyStorage = newValue
                if sorted {
                    let pairs = zip(keyStorage, valueStorage)
                        .sorted { sortedCompare($0.0.legacyRawValue, $1.0.legacyRawValue) < 0 }
                    keyStorage = pairs.map(\.0)
                    valueStorage = pairs.map(\.1)
                }
                rebuildKeyIndex()
            }
        }
    }

    var entryValues: [RuntimeValue] {
        get {
            if backingMap != nil {
                if let context = orderedWindowContext {
                    return orderedSlice(context.root.valueStorage, window: context.window)
                }
                return orderedEntries.map { $0.1 }
            }
            return valueStorage
        }
        set {
            if let backingMap {
                backingMap.entryValues = newValue
            } else {
                guard !isReadOnly else { return }
                valueStorage = newValue
            }
        }
    }

    var keys: [Int] {
        get {
            keyValues.map(\.legacyRawValue)
        }
        set {
            keyValues = newValue.map { RuntimeValue(raw: $0) }
        }
    }

    var values: [Int] {
        get {
            entryValues.map(\.legacyRawValue)
        }
        set {
            entryValues = newValue.map { RuntimeValue(raw: $0) }
        }
    }

    init(
        keys: [Int],
        values: [Int],
        defaultValueFnPtr: Int = 0,
        defaultValueClosureRaw: Int = 0,
        backingMap: RuntimeMapBox? = nil,
        usesReferenceEquality: Bool = false
    ) {
        self.keyStorage = keys.map { RuntimeValue(raw: $0) }
        self.valueStorage = values.map { RuntimeValue(raw: $0) }
        self.backingMap = backingMap
        self.rangeView = nil
        self.rangeBounds = nil
        self.isDescendingView = false
        self.usesReferenceEquality = backingMap?.usesReferenceEquality ?? usesReferenceEquality
        self.keyIndex = [:]
        self.defaultValueFnPtr = defaultValueFnPtr
        self.defaultValueClosureRaw = defaultValueClosureRaw
        self.sorted = false
        self.comparatorRaw = 0
        self.invertCompare = false
        rebuildKeyIndex()
    }

    init(descendingViewOf parent: RuntimeMapBox) {
        self.keyStorage = []
        self.valueStorage = []
        self.backingMap = parent
        self.rangeView = nil
        self.rangeBounds = parent.rangeBounds?.reversed()
        self.isDescendingView = true
        self.usesReferenceEquality = parent.usesReferenceEquality
        self.keyIndex = [:]
        self.defaultValueFnPtr = 0
        self.defaultValueClosureRaw = 0
        self.sorted = true
        self.comparatorRaw = parent.comparatorRaw
        self.invertCompare = !parent.invertCompare
    }

    init(rangeViewOf parent: RuntimeMapBox, range: RuntimeSortedRange, validatedBounds: RuntimeSortedBounds? = nil) {
        self.keyStorage = []
        self.valueStorage = []
        self.backingMap = parent
        self.rangeView = range
        self.rangeBounds = validatedBounds ?? parent.rangeBounds?.intersecting(range, using: parent.sortedCompare)
            ?? RuntimeSortedBounds(range)
        self.isDescendingView = false
        self.usesReferenceEquality = parent.usesReferenceEquality
        self.keyIndex = [:]
        self.defaultValueFnPtr = 0
        self.defaultValueClosureRaw = 0
        self.sorted = true
        self.comparatorRaw = parent.comparatorRaw
        self.invertCompare = parent.invertCompare
    }

    private struct OrderedWindow {
        var lowerBound: Int
        var upperBound: Int
        var isReversed: Bool

        var count: Int {
            upperBound - lowerBound
        }

        func selectingPositions(_ positions: Range<Int>) -> OrderedWindow {
            if isReversed {
                return OrderedWindow(
                    lowerBound: upperBound - positions.upperBound,
                    upperBound: upperBound - positions.lowerBound,
                    isReversed: true
                )
            }
            return OrderedWindow(
                lowerBound: lowerBound + positions.lowerBound,
                upperBound: lowerBound + positions.upperBound,
                isReversed: false
            )
        }
    }

    private var storageRoot: RuntimeMapBox {
        var root = self
        while let backingMap = root.backingMap {
            root = backingMap
        }
        return root
    }

    private var hasSortedViewChain: Bool {
        if let backingMap {
            return sorted && backingMap.hasSortedViewChain
        }
        return sorted
    }

    private var orderedWindowContext: (root: RuntimeMapBox, window: OrderedWindow)? {
        guard hasSortedViewChain else { return nil }
        let root = storageRoot
        return (root, orderedWindow(root: root, compare: { $0.sortedCompare($1, $2) }))
    }

    private func orderedWindow(
        root: RuntimeMapBox,
        compare: (RuntimeMapBox, Int, Int) throws -> Int
    ) rethrows -> OrderedWindow {
        guard let backingMap else {
            return OrderedWindow(
                lowerBound: 0,
                upperBound: min(root.keyStorage.count, root.valueStorage.count),
                isReversed: false
            )
        }
        var window = try backingMap.orderedWindow(root: root, compare: compare)
        if isDescendingView {
            window.isReversed.toggle()
        }
        if let rangeView {
            window = try narrowOrderedWindow(window, range: rangeView, root: root, compare: compare)
        }
        return window
    }

    private func narrowOrderedWindow(
        _ window: OrderedWindow,
        range: RuntimeSortedRange,
        root: RuntimeMapBox,
        compare: (RuntimeMapBox, Int, Int) throws -> Int
    ) rethrows -> OrderedWindow {
        var start = 0
        var end = window.count
        if let lowerBoundRaw = range.lowerBoundRaw {
            start = try firstOrderedPosition(in: window, root: root, bound: lowerBoundRaw, compare: compare)
        }
        if let upperBoundRaw = range.upperBoundRaw {
            end = try firstOrderedPosition(in: window, root: root, bound: upperBoundRaw, compare: compare)
        }
        if end < start {
            end = start
        }
        return window.selectingPositions(start..<end)
    }

    private func firstOrderedPosition(
        in window: OrderedWindow, root: RuntimeMapBox, bound: Int,
        compare: (RuntimeMapBox, Int, Int) throws -> Int
    ) rethrows -> Int {
        var low = 0
        var high = window.count
        while low < high {
            let mid = low + (high - low) / 2
            let rootIndex = window.isReversed ? window.upperBound - 1 - mid : window.lowerBound + mid
            if try compare(self, root.keyStorage[rootIndex].legacyRawValue, bound) < 0 {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    private func orderedSlice(_ storage: [RuntimeValue], window: OrderedWindow) -> [RuntimeValue] {
        let slice = storage[window.lowerBound..<window.upperBound]
        return window.isReversed ? Array(slice.reversed()) : Array(slice)
    }

    func navigationKeyValues() throws -> [RuntimeValue] {
        guard let backingMap else { return keyStorage }
        if hasSortedViewChain {
            let root = storageRoot
            let window = try orderedWindow(root: root, compare: { try $0.sortedCompareChecked($1, $2) })
            return orderedSlice(root.keyStorage, window: window)
        }
        var keys = try backingMap.navigationKeyValues()
        if isDescendingView { keys.reverse() }
        guard let rangeView else { return keys }
        return try keys.filter {
            try rangeView.contains($0.legacyRawValue, using: sortedCompareChecked)
        }
    }

    func navigationEntries() throws -> [(RuntimeValue, RuntimeValue)] {
        guard let backingMap else { return Array(zip(keyStorage, valueStorage)) }
        if hasSortedViewChain {
            let root = storageRoot
            let window = try orderedWindow(root: root, compare: { try $0.sortedCompareChecked($1, $2) })
            return Array(zip(orderedSlice(root.keyStorage, window: window),
                             orderedSlice(root.valueStorage, window: window)))
        }
        var entries = try backingMap.navigationEntries()
        if isDescendingView { entries.reverse() }
        guard let rangeView else { return entries }
        return try entries.filter {
            try rangeView.contains($0.0.legacyRawValue, using: sortedCompareChecked)
        }
    }

    /// Populate an empty sorted root from already ordered key/value pairs.
    /// Return true when handled, including an empty matching source. Taking a
    /// single typed snapshot preserves alignment and avoids key re-comparison.
    func copyMatchingSortedSource(_ source: RuntimeMapBox) throws -> Bool {
        guard sorted, source.sorted, keyStorage.isEmpty, valueStorage.isEmpty,
              backingMap == nil, !isReadOnly, !usesReferenceEquality, !source.usesReferenceEquality,
              exposedComparatorRaw() == source.exposedComparatorRaw() else { return false }
        let entries = try source.navigationEntries()
        if !entries.isEmpty {
            keyStorage = entries.map { $0.0 }
            valueStorage = entries.map { $0.1 }
            directModCount += 1
        }
        return true
    }

    /// Poll a sorted endpoint by its already-resolved storage index. Searching
    /// again by key would call user comparators unnecessarily after selection.
    func pollNavigationEntry(first: Bool) throws -> (RuntimeValue, RuntimeValue)? {
        guard hasSortedViewChain else { return nil }
        let root = storageRoot
        guard !root.isReadOnly else {
            throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
        }
        let window = try orderedWindow(root: root, compare: { try $0.sortedCompareChecked($1, $2) })
        guard window.count > 0 else { return nil }
        let atLower = first != window.isReversed
        let index = atLower ? window.lowerBound : window.upperBound - 1
        return try removeNavigationEntry(atRootIndex: index)
    }

    /// Carry the original key-storage index through live sorted key views;
    /// do not convert a typed value to a raw handle and search for it again.
    func navigationIndexedKeys() throws -> [(Int, RuntimeValue)] {
        guard hasSortedViewChain else { return [] }
        let root = storageRoot
        let window = try orderedWindow(root: root, compare: { try $0.sortedCompareChecked($1, $2) })
        let positions = window.lowerBound..<window.upperBound
        let indices = window.isReversed ? Array(positions.reversed()) : Array(positions)
        return indices.map { ($0, root.keyStorage[$0]) }
    }

    func removeNavigationEntry(atRootIndex index: Int) throws -> (RuntimeValue, RuntimeValue)? {
        guard hasSortedViewChain else { return nil }
        let root = storageRoot
        guard !root.isReadOnly else {
            throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
        }
        guard root.keyStorage.indices.contains(index), root.valueStorage.indices.contains(index) else { return nil }
        // Both storages are aligned by orderedWindow; sorted storage has no
        // structural hash index to rebuild. Preserve the root's mutation count.
        let key = root.keyStorage.remove(at: index)
        let value = root.valueStorage.remove(at: index)
        root.directModCount += 1
        return (key, value)
    }

    private var orderedEntries: [(RuntimeValue, RuntimeValue)] {
        guard let backingMap else {
            return Array(zip(keyStorage, valueStorage))
        }
        var entries = Array(zip(backingMap.keyValues, backingMap.entryValues))
        if isDescendingView { entries.reverse() }
        guard let rangeView else { return entries }
        return entries.filter {
            rangeView.contains($0.0.legacyRawValue, using: sortedCompare)
        }
    }

    var count: Int {
        guard let backingMap else { return keyStorage.count }
        if rangeView != nil, let context = orderedWindowContext {
            return context.window.count
        }
        return rangeView == nil ? backingMap.count : orderedEntries.count
    }

    var isEmpty: Bool {
        guard let backingMap else { return keyStorage.isEmpty }
        if rangeView != nil, let context = orderedWindowContext {
            return context.window.count == 0
        }
        return rangeView == nil ? backingMap.isEmpty : orderedEntries.isEmpty
    }

    func index(ofRawKey key: Int) -> Int? {
        if let backingMap {
            if let rangeView, !rangeView.contains(key, using: sortedCompare) {
                return nil
            }
            return backingMap.index(ofRawKey: key)
        }
        if sorted {
            let position = sortedKeySearch(for: key)
            return position.found ? position.index : nil
        }
        return keyIndex[indexKey(RuntimeValue(raw: key))]
    }

    func rawValue(at index: Int) -> Int? {
        if let backingMap {
            return backingMap.rawValue(at: index)
        }
        guard valueStorage.indices.contains(index) else {
            return nil
        }
        return valueStorage[index].legacyRawValue
    }

    func runtimeValue(at index: Int) -> RuntimeValue? {
        if let backingMap {
            return backingMap.runtimeValue(at: index)
        }
        guard valueStorage.indices.contains(index) else {
            return nil
        }
        return valueStorage[index]
    }

    func updateValue(at index: Int, rawValue: Int) {
        updateValue(at: index, value: RuntimeValue(raw: rawValue))
    }

    func updateValue(at index: Int, value: RuntimeValue, countAsAccess: Bool = true) {
        if let backingMap {
            backingMap.updateValue(at: index, value: value, countAsAccess: countAsAccess)
            return
        }
        guard !isReadOnly else { return }
        guard valueStorage.indices.contains(index) else {
            valueStorage.append(value)
            return
        }
        valueStorage[index] = value
        if countAsAccess {
            recordAccess(at: index)
        }
    }

    func appendEntry(key: Int, value: Int) {
        appendEntry(key: RuntimeValue(raw: key), value: RuntimeValue(raw: value))
    }

    func appendEntry(key: RuntimeValue, value: RuntimeValue) {
        if let backingMap {
            guard acceptsInsertion(rawKey: key.legacyRawValue) else { return }
            backingMap.appendEntry(key: key, value: value)
            return
        }
        guard !isReadOnly else { return }
        if sorted {
            let position = sortedKeySearch(for: key.legacyRawValue)
            if position.found {
                updateValue(at: position.index, value: value)
                return
            }
            keyStorage.insert(key, at: position.index)
            valueStorage.insert(value, at: position.index)
            directModCount += 1
            return
        }
        let newIndex = keyStorage.count
        keyStorage.append(key)
        valueStorage.append(value)
        let runtimeKey = indexKey(key)
        if keyIndex[runtimeKey] == nil {
            keyIndex[runtimeKey] = newIndex
        }
        directModCount += 1
    }

    /// Checked sorted insertion resolves all range and ordering comparisons
    /// before mutating either aligned storage array.
    func putSortedChecked(key: RuntimeValue, value: RuntimeValue, countAsAccess: Bool = true) throws -> RuntimeValue? {
        guard !isEffectivelyReadOnly else {
            throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
        }
        let raw = key.legacyRawValue
        if let rangeView, try !rangeView.contains(raw, using: sortedCompareChecked) {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Key outside range view"))
        }
        if let backingMap {
            return try backingMap.putSortedChecked(key: key, value: value, countAsAccess: countAsAccess)
        }
        // Preserve legacy handling for non-sorted roots of anomalous views.
        guard sorted else { return put(key: key, value: value, countAsAccess: countAsAccess) }
        if keyStorage.isEmpty {
            // Java TreeMap validates the first key by comparing it to itself.
            _ = try sortedCompareChecked(raw, raw)
        }
        var low = 0
        var high = keyStorage.count - 1
        while low <= high {
            let mid = low + (high - low) / 2
            let comparison = try sortedCompareChecked(raw, keyStorage[mid].legacyRawValue)
            if comparison < 0 {
                high = mid - 1
            } else if comparison > 0 {
                low = mid + 1
            } else {
                let previous = valueStorage[mid]
                valueStorage[mid] = value
                return previous
            }
        }
        keyStorage.insert(key, at: low)
        valueStorage.insert(value, at: low)
        directModCount += 1
        return nil
    }

    @discardableResult
    func put(key: Int, value: Int) -> Int? {
        put(key: RuntimeValue(raw: key), value: RuntimeValue(raw: value))?.legacyRawValue
    }

    @discardableResult
    func put(key: RuntimeValue, value: RuntimeValue, countAsAccess: Bool = true) -> RuntimeValue? {
        if let backingMap {
            guard acceptsInsertion(rawKey: key.legacyRawValue) else { return nil }
            return backingMap.put(key: key, value: value, countAsAccess: countAsAccess)
        }
        guard !isReadOnly else { return nil }
        if sorted {
            let position = sortedKeySearch(for: key.legacyRawValue)
            if position.found {
                let previous = runtimeValue(at: position.index)
                updateValue(at: position.index, value: value, countAsAccess: countAsAccess)
                return previous
            }
            keyStorage.insert(key, at: position.index)
            valueStorage.insert(value, at: position.index)
            directModCount += 1
            return nil
        }
        let runtimeKey = indexKey(key)
        if let index = keyIndex[runtimeKey] {
            let previous = runtimeValue(at: index)
            updateValue(at: index, value: value, countAsAccess: countAsAccess)
            return previous
        }
        appendEntry(key: key, value: value)
        return nil
    }

    @discardableResult
    func remove(key: Int) -> Int? {
        if let backingMap {
            guard rangeView?.contains(key, using: sortedCompare) ?? true else { return nil }
            return backingMap.remove(key: key)
        }
        guard !isReadOnly, let index = index(ofRawKey: key) else {
            return nil
        }
        keyStorage.remove(at: index)
        let removedValue = valueStorage.indices.contains(index) ? valueStorage.remove(at: index).legacyRawValue : nil
        rebuildKeyIndex()
        directModCount += 1
        return removedValue
    }

    func removeAll() {
        if let backingMap {
            for key in keyValues {
                _ = backingMap.remove(key: key.legacyRawValue)
            }
            return
        }
        guard !isReadOnly else { return }
        keyStorage.removeAll()
        valueStorage.removeAll()
        keyIndex.removeAll()
        directModCount += 1
    }

    func acceptsInsertion(rawKey: Int) -> Bool {
        (rangeView?.contains(rawKey, using: sortedCompare) ?? true)
            && (backingMap?.acceptsInsertion(rawKey: rawKey) ?? true)
    }

    func checkedRangeView(_ range: RuntimeSortedRange) throws -> RuntimeMapBox? {
        guard let bounds = try RuntimeSortedBounds.validating(
            range, within: rangeBounds, using: sortedCompareChecked
        ) else { return nil }
        return RuntimeMapBox(rangeViewOf: self, range: range, validatedBounds: bounds)
    }

    func acceptsRangeView(_ range: RuntimeSortedRange) -> Bool {
        if let lower = range.lowerBoundRaw, let upper = range.upperBoundRaw,
           sortedCompare(lower, upper) > 0 {
            return false
        }
        return rangeBounds?.acceptsRange(range, using: sortedCompare) ?? true
    }

    private func rebuildKeyIndex() {
        guard !sorted else { return }
        keyIndex.removeAll(keepingCapacity: true)
        keyIndex.reserveCapacity(keyStorage.count)
        for (offset, key) in keyStorage.enumerated() {
            let runtimeKey = indexKey(key)
            if keyIndex[runtimeKey] == nil {
                keyIndex[runtimeKey] = offset
            }
        }
    }

    init(capacity: Int, defaultValueFnPtr: Int = 0, defaultValueClosureRaw: Int = 0) {
        self.keyStorage = []
        self.valueStorage = []
        self.backingMap = nil
        self.rangeView = nil
        self.rangeBounds = nil
        self.isDescendingView = false
        self.usesReferenceEquality = false
        self.keyIndex = [:]
        self.keyStorage.reserveCapacity(max(0, capacity))
        self.valueStorage.reserveCapacity(max(0, capacity))
        self.keyIndex.reserveCapacity(max(0, capacity))
        self.defaultValueFnPtr = defaultValueFnPtr
        self.defaultValueClosureRaw = defaultValueClosureRaw
        self.sorted = false
        self.comparatorRaw = 0
        self.invertCompare = false
    }

    func freeze() {
        isReadOnly = true
    }
}

/// Iterator box for `Map` iteration via `for (entry in map)`. Read-only (no
/// `remove()`), but the for-loop lowering resolves `for ((k, _) in map)` to
/// this same iterator even when `map` is a `MutableMap`, so it still needs
/// its own comodification check — mutating the map through a different
/// handle (`map[key] = value`, `map.remove(...)`) while this iterator is
/// live must still throw `ConcurrentModificationException`.
final class RuntimeMapIteratorBox {
    let mapRaw: Int
    let keys: [Int]
    var index: Int
    var expectedModCount: Int

    init(mapRaw: Int, keys: [Int]) {
        self.mapRaw = mapRaw
        self.keys = keys
        index = 0
        expectedModCount = runtimeMapBox(from: mapRaw)?.modCount ?? 0
    }

    func isInSyncWithBackingMap() -> Bool {
        guard let map = runtimeMapBox(from: mapRaw) else { return true }
        return map.modCount == expectedModCount
    }
}

final class RuntimeMutableMapIteratorBox {
    let mapRaw: Int
    let keys: [Int]
    let keyValues: [RuntimeValue]
    var index: Int
    var lastKey: Int?
    var expectedModCount: Int

    init(mapRaw: Int, keys: [Int], keyValues: [RuntimeValue]) {
        self.mapRaw = mapRaw
        self.keys = keys
        self.keyValues = keyValues
        index = 0
        lastKey = nil
        expectedModCount = runtimeMapBox(from: mapRaw)?.modCount ?? 0
    }

    func isInSyncWithBackingMap() -> Bool {
        guard let map = runtimeMapBox(from: mapRaw) else { return true }
        return map.modCount == expectedModCount
    }
}

extension RuntimeMapBox: RuntimeChildReferenceProviding {
    var childRefs: [Int] {
        var references: [Int] = []
        var current = self
        while true {
            let metadata: [Int?] = [
                current.comparatorRaw, current.cachedReverseComparatorRaw, current.defaultValueFnPtr, current.defaultValueClosureRaw,
                current.rangeView?.lowerBoundRaw, current.rangeView?.upperBoundRaw,
                current.rangeBounds?.lowerBoundRaw, current.rangeBounds?.upperBoundRaw,
            ]
            references.append(contentsOf: metadata.compactMap { $0 }.filter { $0 != 0 && $0 != runtimeNullSentinelInt })
            if let backingMap = current.backingMap {
                references.append(Int(bitPattern: Unmanaged.passUnretained(backingMap).toOpaque()))
                current = backingMap
            } else {
                references.append(contentsOf: current.keyStorage.compactMap(\.childReferenceRawValue))
                references.append(contentsOf: current.valueStorage.compactMap(\.childReferenceRawValue))
                return references
            }
        }
    }
}

extension RuntimeMutableMapIteratorBox: RuntimeChildReferenceProviding {
    var childRefs: [Int] { mapRaw == 0 ? [] : [mapRaw] }
}
