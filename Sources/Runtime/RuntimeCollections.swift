
/// Hashable wrapper around an opaque runtime value (`Int`) that uses
/// `runtimeElementKeyHash` / `runtimeValuesEqual` so value-equal objects (e.g.
/// two distinct String handles with the same content) are treated as
/// equal keys while feeding actual content directly into Swift's randomized
/// `Hasher` to protect against hash-collision denial-of-service (KUU-812).
internal struct RuntimeElementKey: Hashable {
    let value: Int
    /// True when `value` is the bare code of a char-tagged `RuntimeValue`.
    /// The bare number is otherwise indistinguishable from an `Int`/`Long` of
    /// the same code, so equality must keep the type tag (KUU: Char vs Int keys).
    var isCharScalar: Bool = false

    init(value: Int) {
        self.value = value
    }

    init(runtimeValue: RuntimeValue) {
        self.value = runtimeValue.legacyRawValue
        self.isCharScalar = runtimeValue.tag == RuntimeValue.charTag
    }

    func hash(into hasher: inout Hasher) {
        runtimeElementKeyHash(value, into: &hasher)
    }

    static func == (lhs: RuntimeElementKey, rhs: RuntimeElementKey) -> Bool {
        if lhs.isCharScalar || rhs.isCharScalar {
            return runtimeCharScalarKeyEqual(lhs, rhs)
        }
        // Probing equality, not `==`: an enum argument may reach this key
        // unboxed (a bare ordinal) while the stored element is the canonical
        // enum-tagged box (KUU-3027).
        return runtimeLookupValuesEqual(lhs.value, rhs.value)
    }
}

/// Equality when at least one side is a bare char scalar. The other side is
/// equal only if it is a `Char` too: another char scalar, a boxed `Char`, or a
/// bare (non-object) number from an unboxed statically-typed `Char` lookup. A
/// boxed `Int`/`Long`/... of the same numeric code is a different key.
private func runtimeCharScalarKeyEqual(_ lhs: RuntimeElementKey, _ rhs: RuntimeElementKey) -> Bool {
    let (scalar, other) = lhs.isCharScalar ? (lhs, rhs) : (rhs, lhs)
    if other.isCharScalar {
        return scalar.value == other.value
    }
    if let pointer = UnsafeMutableRawPointer(bitPattern: other.value),
       runtimeStorage.withGCLock({ state in state.objectPointers.contains(UInt(bitPattern: pointer)) })
    {
        guard let charBox = tryCast(pointer, to: RuntimeCharBox.self) else {
            return false
        }
        return charBox.value == scalar.value
    }
    return scalar.value == other.value
}

/// Unlike public `kk_any_hashCode` (which produces a deterministic 32-bit
/// polynomial hash matching Kotlin/JVM), this feeds actual UTF-16 code units
/// and composite elements into Swift's SipHash to ensure linear-time operations
/// even when given an attacker-crafted hash collision corpus (KUU-812).
func runtimeElementKeyHash(_ value: Int, into hasher: inout Hasher, depth: Int = 0) {
    if depth >= 32 {
        hasher.combine(value)
        return
    }
    if value == runtimeNullSentinelInt {
        hasher.combine(0)
        return
    }
    guard let pointer = UnsafeMutableRawPointer(bitPattern: value) else {
        hasher.combine(1)
        hasher.combine(value)
        return
    }
    let isObjectPointer = runtimeStorage.withGCLock { state in
        state.objectPointers.contains(UInt(bitPattern: pointer))
    }
    guard isObjectPointer else {
        hasher.combine(1)
        hasher.combine(value)
        return
    }
    // `runtimeValuesEqual` consults callable-reference identity before any
    // box-type checks, so two distinct-but-equal references (e.g. `::x`
    // evaluated twice) must hash identically. Without this branch they fell
    // through to the identity hash below and corrupted hashed collections
    // (KUU-3691: nondeterministic "Duplicate keys" fatal in Set/Dictionary).
    if let callableHash = runtimeCallableReferenceHashCode(value) {
        hasher.combine(17)
        hasher.combine(callableHash)
        return
    }
    if let parameterBox = tryCast(pointer, to: RuntimeKParameterBox.self) {
        hasher.combine(18)
        hasher.combine(parameterBox.callableOwner)
        if parameterBox.callableOwnerDiscriminator != RuntimeKParameterCallableOwnerDiscriminator.property {
            hasher.combine(parameterBox.callableOwnerDiscriminator)
        }
        for argument in parameterBox.boundArguments {
            runtimeElementKeyHash(argument, into: &hasher, depth: depth + 1)
        }
        hasher.combine(parameterBox.index)
        return
    }
    if let range = tryCast(pointer, to: RuntimeRangeBox.self) {
        hasher.combine(10)
        hasher.combine(range.kind.rawValue)
        if runtimeRangeIsEmpty(range) {
            hasher.combine(true)
        } else {
            hasher.combine(false)
            hasher.combine(range.first)
            hasher.combine(range.last)
            if range.kind.isProgression {
                hasher.combine(range.step)
            }
        }
        return
    }
    // Must agree with `runtimeNonNullValuesEqual`'s BigDecimal branch (KUU-4630).
    if let bigNumber = tryCast(pointer, to: RuntimeBigNumberBox.self) {
        hasher.combine(19)
        hasher.combine(bigNumber.value)
        return
    }
    // Must stay in sync with `runtimeNonNullValuesEqual`'s Result branch: the
    // success/failure discriminator plus the wrapped value or exception.
    if let resultBox = tryCast(pointer, to: RuntimeResultBox.self) {
        hasher.combine(20)
        hasher.combine(resultBox.isSuccess)
        runtimeElementKeyHash(
            resultBox.isSuccess ? resultBox.value : resultBox.exception,
            into: &hasher,
            depth: depth + 1
        )
        return
    }
    if runtimeIsUnitBox(value) {
        hasher.combine(13)
        return
    }
    if let stringBox = tryCast(pointer, to: RuntimeStringBox.self) {
        hasher.combine(3)
        hasher.combine(stringBox.utf16Length)
        for codeUnit in stringBox.utf16CodeUnits {
            hasher.combine(codeUnit)
        }
        return
    }
    if let intBox = tryCast(pointer, to: RuntimeIntBox.self) {
        // Enum ordinals cross call sites as both `RuntimeIntBox` (optionally
        // carrying `enumClassID`) and raw unboxed `Int`s. The probing equality
        // (`runtimeLookupValuesEqual`, KUU-3027) still reports such pairs
        // equal, so the internal hash must be keyed by value only — hashing
        // `enumClassID` here would send equal keys to different buckets and
        // break `Set.contains`.
        hasher.combine(1)
        hasher.combine(intBox.value)
        return
    }
    if let boolBox = tryCast(pointer, to: RuntimeBoolBox.self) {
        hasher.combine(1)
        hasher.combine(boolBox.value ? 1 : 0)
        return
    }
    if let longBox = tryCast(pointer, to: RuntimeLongBox.self) {
        hasher.combine(1)
        hasher.combine(longBox.value)
        return
    }
    if let ulongBox = tryCast(pointer, to: RuntimeULongBox.self) {
        hasher.combine(1)
        hasher.combine(ulongBox.value)
        return
    }
    // Boxed equality treats all NaN payloads as equal and distinguishes signed zeros.
    if let floatBox = tryCast(pointer, to: RuntimeFloatBox.self) {
        hasher.combine(1)
        hasher.combine(kk_float_to_bits(floatBox.value.isNaN ? .nan : floatBox.value))
        return
    }
    if let doubleBox = tryCast(pointer, to: RuntimeDoubleBox.self) {
        hasher.combine(1)
        hasher.combine(kk_double_to_bits(doubleBox.value.isNaN ? .nan : doubleBox.value))
        return
    }
    if let charBox = tryCast(pointer, to: RuntimeCharBox.self) {
        hasher.combine(1)
        hasher.combine(charBox.value)
        return
    }
    if let durationBox = tryCast(pointer, to: RuntimeDurationBox.self) {
        hasher.combine(11)
        hasher.combine(durationBox.rawValue)
        return
    }
    if let instantBox = tryCast(pointer, to: RuntimeInstantBox.self) {
        hasher.combine(12)
        hasher.combine(instantBox.epochSeconds)
        hasher.combine(instantBox.nanoOfSecond)
        return
    }
    if let listBox = runtimeListBox(from: value) {
        hasher.combine(4)
        let elements = listBox.elements
        hasher.combine(elements.count)
        for elem in elements {
            runtimeElementKeyHash(elem, into: &hasher, depth: depth + 1)
        }
        return
    }
    if let setBox = tryCast(pointer, to: RuntimeSetBox.self) {
        hasher.combine(5)
        let elements = setBox.elements
        hasher.combine(elements.count)
        var sum: UInt64 = 0
        for elem in elements {
            var subHasher = Hasher()
            runtimeElementKeyHash(elem, into: &subHasher, depth: depth + 1)
            sum = sum &+ UInt64(bitPattern: Int64(subHasher.finalize()))
        }
        hasher.combine(sum)
        return
    }
    if let mapBox = tryCast(pointer, to: RuntimeMapBox.self) {
        hasher.combine(6)
        hasher.combine(mapBox.keys.count)
        var sum: UInt64 = 0
        for (key, value) in zip(mapBox.keys, mapBox.values) {
            var subHasher = Hasher()
            runtimeElementKeyHash(key, into: &subHasher, depth: depth + 1)
            runtimeElementKeyHash(value, into: &subHasher, depth: depth + 1)
            sum = sum &+ UInt64(bitPattern: Int64(subHasher.finalize()))
        }
        hasher.combine(sum)
        return
    }
    if runtimeObjectTypeID(rawValue: value) == runtimePairNominalTypeID,
       let pairBox = tryCast(pointer, to: RuntimePairBox.self)
    {
        hasher.combine(7)
        runtimeElementKeyHash(pairBox.firstValue.legacyRawValue, into: &hasher, depth: depth + 1)
        runtimeElementKeyHash(pairBox.secondValue.legacyRawValue, into: &hasher, depth: depth + 1)
        return
    }
    if runtimeObjectTypeID(rawValue: value) == runtimeTripleNominalTypeID,
       let tripleBox = tryCast(pointer, to: RuntimeTripleBox.self)
    {
        hasher.combine(8)
        runtimeElementKeyHash(tripleBox.firstValue.legacyRawValue, into: &hasher, depth: depth + 1)
        runtimeElementKeyHash(tripleBox.secondValue.legacyRawValue, into: &hasher, depth: depth + 1)
        runtimeElementKeyHash(tripleBox.thirdValue.legacyRawValue, into: &hasher, depth: depth + 1)
        return
    }
    if let entry = runtimeMapEntryValues(rawValue: value) {
        hasher.combine(14)
        runtimeElementKeyHash(entry.key, into: &hasher, depth: depth + 1)
        runtimeElementKeyHash(entry.value, into: &hasher, depth: depth + 1)
        return
    }
    if let localeBox = tryCast(pointer, to: RuntimeLocaleBox.self) {
        hasher.combine(9)
        hasher.combine(localeBox.language)
        hasher.combine(localeBox.country)
        hasher.combine(localeBox.variant)
        return
    }
    if let objBox = tryCast(pointer, to: RuntimeObjectBox.self) {
        if objBox.backingSetBox == nil {
            if let overridden = runtimeObjectHashCodeOverride(value) {
                if let entry = runtimeSourceMapEntryValues(value) {
                    let structuralHash = Int(Int32(truncatingIfNeeded: kk_any_hashCode(entry.key, 0))
                        ^ Int32(truncatingIfNeeded: kk_any_hashCode(entry.value, 0)))
                    let identityHash = Int(Int32(truncatingIfNeeded: kk_native_identityHashCode(entry.key))
                        ^ Int32(truncatingIfNeeded: kk_native_identityHashCode(entry.value)))
                    if overridden == structuralHash || overridden == identityHash {
                        hasher.combine(14)
                        runtimeElementKeyHash(entry.key, into: &hasher, depth: depth + 1)
                        runtimeElementKeyHash(entry.value, into: &hasher, depth: depth + 1)
                        return
                    }
                }
                hasher.combine(16)
                hasher.combine(overridden)
                return
            }
            if !runtimeIsDataClass(classID: objBox.classID) {
                hasher.combine(15)
                hasher.combine(Int(bitPattern: pointer))
                return
            }
        }
        hasher.combine(14)
        hasher.combine(objBox.classID)
        let elements = objBox.elements
        hasher.combine(elements.count)
        let fieldMask = runtimeDataClassFieldMask(classID: objBox.classID)
        for (index, elem) in elements.enumerated() {
            // Must stay in sync with the slot filter in `runtimeValuesEqual`.
            if let fieldMask, index < 63, fieldMask & (1 << Int64(index)) == 0 { continue }
            runtimeElementKeyHash(elem, into: &hasher, depth: depth + 1)
        }
        return
    }
    hasher.combine(15)
    hasher.combine(Int(bitPattern: pointer))
}

func runtimeDeduplicatePreservingOrder(_ elements: [Int]) -> [Int] {
    var seen = Set<RuntimeElementKey>()
    seen.reserveCapacity(elements.count)
    var unique: [Int] = []
    unique.reserveCapacity(elements.count)
    for element in elements {
        // swiftlint:disable:next for_where
        if seen.insert(RuntimeElementKey(value: element)).inserted {
            unique.append(element)
        }
    }
    return unique
}

func runtimeDeduplicatePreservingOrder(_ values: [RuntimeValue]) -> [RuntimeValue] {
    var seen = Set<RuntimeElementKey>()
    seen.reserveCapacity(values.count)
    var unique: [RuntimeValue] = []
    unique.reserveCapacity(values.count)
    for value in values {
        if seen.insert(RuntimeElementKey(value: value.legacyRawValue)).inserted {
            unique.append(value)
        }
    }
    return unique
}

func runtimeNormalizeMapEntries(keys: [Int], values: [Int]) -> ([Int], [Int]) {
    var normalizedKeys: [Int] = []
    var normalizedValues: [Int] = []
    var keyIndex: [RuntimeElementKey: Int] = [:]
    let count = min(keys.count, values.count)
    keyIndex.reserveCapacity(count)
    for index in 0 ..< count {
        let key = keys[index]
        let value = values[index]
        let runtimeKey = RuntimeElementKey(value: key)
        if let existing = keyIndex[runtimeKey] {
            normalizedValues[existing] = value
        } else {
            keyIndex[runtimeKey] = normalizedKeys.count
            normalizedKeys.append(key)
            normalizedValues.append(value)
        }
    }
    return (normalizedKeys, normalizedValues)
}


@_cdecl("__kk_list_of")
public func kk_list_of(_ arrayRaw: Int, _ count: Int) -> Int {
    var elements: [Int] = []
    if count > 0, let array = runtimeArrayBox(from: arrayRaw) {
        elements = Array(array.elements.prefix(count))
    }
    // JVM factories map to distinct implementations: `listOf()` is the shared
    // EmptyList, `listOf(e)` a SingletonList, and `listOf(e1, e2, ...)` a
    // java.util.Arrays$ArrayList. Their bounds-check failures produce
    // different exception types/messages, so keep the nominal tags distinct.
    if elements.isEmpty {
        return emptyListSingletonRaw
    }
    let list = RuntimeListBox(elements: elements)
    list.freeze()
    return registerRuntimeObject(
        list,
        typeID: elements.count == 1 ? singletonListRuntimeTypeID : arraysBackedListRuntimeTypeID
    )
}

@_cdecl("__kk_singleton_list_of")
public func kk_singleton_list_of(_ element: Int) -> Int {
    let list = RuntimeListBox(elements: [element])
    list.freeze()
    return registerRuntimeObject(list, typeID: singletonListRuntimeTypeID)
}

@_cdecl("__kk_array_list_of")
public func kk_array_list_of(_ arrayRaw: Int, _ count: Int) -> Int {
    let elements: [Int]
    if count > 0, let array = runtimeArrayBox(from: arrayRaw) {
        elements = Array(array.elements.prefix(count))
    } else {
        elements = []
    }
    return registerRuntimeObject(RuntimeListBox(elements: elements), typeID: arrayListRuntimeTypeID)
}

@_cdecl("__kk_array_list_new_checked")
public func kk_array_list_new_checked(
    _ initialCapacity: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard initialCapacity >= 0 else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Illegal Capacity: \(initialCapacity)"))
        }
        return kk_array_list_of(0, 0)
    }
}

@_cdecl("__kk_array_list_init")
public func kk_array_list_init(_ listRaw: Int) -> Int {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: listRaw),
          let objectBox = tryCast(ptr, to: RuntimeObjectBox.self)
    else {
        return 0
    }
    objectBox.backingListBox = RuntimeListBox(elements: [])
    runtimeRegisterObjectType(rawValue: listRaw, classID: arrayListRuntimeTypeID)
    return 0
}

@_cdecl("__kk_array_list_is_read_only")
public func kk_array_list_is_read_only(_ listRaw: Int) -> Int {
    kk_box_bool(runtimeListBox(from: listRaw)?.isReadOnly == true ? 1 : 0)
}

let emptyListSingletonRaw: Int = {
    let raw = registerRuntimeObject(RuntimeListBox(elements: []), typeID: listRuntimeTypeID)
    runtimeListBox(from: raw)?.freeze()
    return raw
}()

@_cdecl("__kk_emptyList")
public func kk_emptyList() -> Int {
    return emptyListSingletonRaw
}

@_cdecl("__kk_list_size")
public func kk_list_size(_ listRaw: Int) -> Int {
    if let list = runtimeListBox(from: listRaw) {
        return list.count
    }
    return runtimeSourceCollectionSize(listRaw) ?? 0
}

@_cdecl("__kk_list_check_modification")
public func kk_list_check_modification(_ listRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        if let list = runtimeListBox(from: listRaw), !list.isValidView {
            throw RuntimeThrownHandle(runtimeAllocateConcurrentModificationException(message: nil))
        }
        return 0
    }
}

func runtimeCheckListView(_ list: RuntimeListBox, outThrown: UnsafeMutablePointer<Int>?) -> Bool {
    guard list.isValidView else {
        runtimeSetThrown(outThrown, runtimeAllocateConcurrentModificationException(message: nil))
        return false
    }
    return true
}

@_cdecl("__kk_list_get")
public func kk_list_get(
    _ listRaw: Int,
    _ index: Int,
    _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw) else {
            if let sourceValue = runtimeSourceListGet(listRaw, index, outThrown: outThrown) {
                return sourceValue
            }
            throw RuntimeThrownHandle(runtimeAllocateThrowable(message: "List reference is null."))
        }
        guard list.indices.contains(index) else {
            throw RuntimeThrownHandle(runtimeListGetOutOfBounds(listRaw: listRaw, list: list, index: index))
        }
        guard runtimeCheckListView(list, outThrown: outThrown) else { return 0 }
        return list[index]
    }
}

/// JVM `List.get` failures depend on the concrete implementation class:
/// `EmptyList` reports "Empty list doesn't contain element at index i.",
/// `SingletonList` the `AbstractList` checkIndex text, `Arrays$ArrayList` (the
/// `listOf(e1, e2)` and `asList` implementations) a raw
/// `ArrayIndexOutOfBoundsException`, `ArrayDeque` its own lowercase format,
/// and everything else the `Objects.checkIndex` message.
func runtimeListGetOutOfBounds(listRaw: Int, list: RuntimeListBox, index: Int) -> Int {
    if listRaw == emptyListSingletonRaw {
        return runtimeAllocateIndexOutOfBoundsException(
            message: "Empty list doesn't contain element at index \(index).")
    }
    if list.isDequeStorageView {
        return runtimeAllocateIndexOutOfBoundsException(
            message: "index: \(index), size: \(list.count)")
    }
    if list.isReversedStorageView {
        return runtimeAllocateIndexOutOfBoundsException(
            message: "Element index \(index) must be in range [0..\(list.count - 1)].")
    }
    let objectTypeID = runtimeObjectTypeID(rawValue: listRaw)
    if objectTypeID == singletonListRuntimeTypeID {
        return runtimeAllocateIndexOutOfBoundsException(
            message: "Index: \(index), Size: \(list.count)")
    }
    if objectTypeID == arraysBackedListRuntimeTypeID || list.isArrayStorageView {
        return runtimeAllocateArrayIndexOutOfBoundsException(
            message: "Index \(index) out of bounds for length \(list.count)")
    }
    return runtimeAllocateIndexOutOfBoundsException(
        message: "Index \(index) out of bounds for length \(list.count)")
}

/// `EnumEntries.get` checks bounds and reports Kotlin's
/// `IndexOutOfBoundsException` instead of using the forgiving generic List
/// bridge, whose zero fallback is reserved for unchecked collection paths.
@_cdecl("__kk_enum_entries_get")
public func kk_enum_entries_get(
    _ listRaw: Int,
    _ index: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw), list.indices.contains(index) else {
            let size = runtimeListBox(from: listRaw)?.count ?? 0
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(
                message: "Index: \(index), size: \(size)"
            ))
        }
        return list[index]
    }
}

@_cdecl("kk_list_is_empty")
public func kk_list_is_empty(_ listRaw: Int) -> Int {
    if let list = runtimeListBox(from: listRaw) {
        return kk_box_bool(list.count == 0 ? 1 : 0)
    }
    if let isEmpty = runtimeSourceCollectionIsEmpty(listRaw) {
        return kk_box_bool(isEmpty != 0 ? 1 : 0)
    }
    return kk_box_bool(1)
}

/// `kk_list_iterator` is shared by `iterator()` and the zero-argument
/// `listIterator()` bridges; JVM `ListItr`-family names only apply to the
/// latter, so listIterator bridges re-resolve the reflected identity.
@inline(__always)
private func runtimeRelabelListIteratorClass(raw: Int, listRaw: Int) {
    guard let iterator = runtimeListIteratorBox(from: raw),
          iterator.reflectedClassID != 0,
          let list = runtimeListBox(from: listRaw)
    else { return }
    (iterator.reflectedClassID, iterator.reflectedClassName) =
        runtimeReflectedListIteratorClass(sourceRaw: listRaw, list: list, listIterator: true)
}

@_cdecl("__kk_list_listIterator")
public func kk_list_listIterator(_ listRaw: Int) -> Int {
    let raw = kk_list_iterator(listRaw)
    runtimeRelabelListIteratorClass(raw: raw, listRaw: listRaw)
    return raw
}

@_cdecl("__kk_mutable_list_listIterator")
public func kk_mutable_list_listIterator(_ listRaw: Int) -> Int {
    if runtimeListBox(from: listRaw) == nil,
       let result = runtimeSourceInterfaceCall0(
           listRaw,
           interfaceTypeID: runtimeMutableListInterfaceTypeID,
           methodSlot: 11,
           context: "MutableList.listIterator dispatch"
       )
    {
        return result
    }
    let raw = kk_list_iterator(listRaw)
    runtimeRelabelListIteratorClass(raw: raw, listRaw: listRaw)
    return raw
}

@_cdecl("kk_list_iterator")
public func kk_list_iterator(_ listRaw: Int) -> Int {
    if let list = runtimeListBox(from: listRaw) {
        // KUU-3962: `emptyList()`/`emptyMap().values` produce the shared
        // `EmptyIterator` on the JVM, a Kotlin-marked object that fails
        // `as MutableIterator`/`as MutableListIterator` with
        // `ClassCastException`. Leaving the mutation actions unset keeps the
        // box on the plain `Iterator`/`ListIterator` conformance so the cast
        // fails the same way. Other read-only boxes (singletons, frozen
        // views) keep java-style mutable iterators that throw
        // `UnsupportedOperationException` from `remove()`.
        let isCanonicalEmptyIterator =
            listRaw == emptyListSingletonRaw
            || list.mapValuesViewBackingRaw == emptyMapSingletonRaw
        let iterator = RuntimeListIteratorBox(
            values: list.values,
            removeAction: isCanonicalEmptyIterator ? nil : { index in
                guard list.indices.contains(index) else { return }
                if list.isMapValuesView {
                    _ = list.removeMapBackedValue(at: index)
                    return
                }
                list.withMutableValues { $0.remove(at: index) }
            },
            setAction: isCanonicalEmptyIterator ? nil : { index, value in
                guard list.indices.contains(index) else { return }
                list.setValue(value, at: index)
            },
            addAction: isCanonicalEmptyIterator ? nil : { index, value in
                guard (0...list.count).contains(index) else { return }
                list.withMutableValues { $0.insert(value, at: index) }
            },
            isBackingReadOnly: { list.isEffectivelyReadOnly },
            isBackingFixedSize: { list.isEffectivelyFixedSize },
            isBackingDirectArrayView: list.isArrayStorageView,
            currentModCount: { list.modCount },
            currentValue: { list.value(at: $0) }
        )
        (iterator.reflectedClassID, iterator.reflectedClassName) =
            runtimeReflectedListIteratorClass(sourceRaw: listRaw, list: list, listIterator: false)
        let raw = registerRuntimeObject(iterator)
        registerListIteratorItable(raw: raw)
        if !isCanonicalEmptyIterator {
            registerMutableListIteratorItable(raw: raw)
        }
        return raw
    }
    if let set = runtimeSetBox(from: listRaw) {
        // `Set`/`MutableSet` have no `listIterator()`, so this box is only ever
        // exposed through `Iterator`/`MutableIterator` — no `setAction`/`addAction`
        // needed here, unlike the `list` branch above.
        // KUU-3962: `emptySet()` and `emptyMap().keys`/`.entries` share the
        // JVM `EmptyIterator` identity — no `MutableIterator` conformance, so
        // `as MutableIterator` throws `ClassCastException` like the JVM.
        let isCanonicalEmptyIterator =
            listRaw == emptySetSingletonRaw
            || set.mapViewBacking?.mapRaw == emptyMapSingletonRaw
        let iterator = RuntimeListIteratorBox(
            values: set.values,
            removeAction: isCanonicalEmptyIterator ? nil : { index in
                guard set.indices.contains(index) else { return }
                _ = set.remove(rawValue: set[index])
            },
            isBackingReadOnly: { set.isEffectivelyReadOnly },
            currentModCount: { set.modCount }
        )
        (iterator.reflectedClassID, iterator.reflectedClassName) =
            runtimeReflectedSetIteratorClass(setRaw: listRaw, set: set)
        let raw = registerRuntimeObject(iterator)
        registerListIteratorItable(raw: raw)
        return raw
    }
    if let array = runtimeArrayBox(from: listRaw), type(of: array) == RuntimeArrayBox.self {
        let iterator = RuntimeListIteratorBox(values: array.values)
        let name = "kotlin.jvm.internal.ArrayIterator"
        iterator.reflectedClassID = runtimeStableNominalTypeID(fqName: name)
        iterator.reflectedClassName = name
        let raw = registerRuntimeObject(iterator)
        registerListIteratorItable(raw: raw)
        return raw
    }
    // BUG-231: `listRaw` is none of the native runtime boxes above when it is
    // a hand-written class implementing List/Set/MutableList/MutableSet
    // directly (Sema resolves their `iterator()` to this fast-path bridge —
    // see ControlFlowLowerer.concreteListIteratorFastPath's doc comment —
    // since List/Set are deliberately excluded from the generic dynamic-
    // dispatch iterator path). Without this fallback the object's own
    // `iterator()` override is silently skipped in favor of an iterator over
    // zero elements.
    if let sourceIterator = runtimeSourceIterableIterator(listRaw) {
        return sourceIterator
    }
    let raw = registerRuntimeObject(RuntimeListIteratorBox(elements: []))
    registerListIteratorItable(raw: raw)
    return raw
}

@_cdecl("kk_list_iterator_at")
public func kk_list_iterator_at(_ listRaw: Int, _ index: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw) else {
            if let result = runtimeSourceListIteratorAt(listRaw, index: index, outThrown: outThrown) {
                return result
            }
            let raw = registerRuntimeObject(RuntimeListIteratorBox(elements: []))
            registerListIteratorItable(raw: raw)
            return raw
        }
        guard runtimeCheckListView(list, outThrown: outThrown) else { return 0 }
        guard (0...list.count).contains(index) else {
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(
                message: "Index: \(index), Size: \(list.count)"
            ))
        }
        let isCanonicalEmptyIterator = listRaw == emptyListSingletonRaw
        let iter = RuntimeListIteratorBox(
            values: list.values,
            removeAction: isCanonicalEmptyIterator ? nil : { removedIndex in
                guard list.indices.contains(removedIndex) else { return }
                list.withMutableValues { $0.remove(at: removedIndex) }
            },
            setAction: isCanonicalEmptyIterator ? nil : { setIndex, value in
                guard list.indices.contains(setIndex) else { return }
                list.setValue(value, at: setIndex)
            },
            addAction: isCanonicalEmptyIterator ? nil : { addIndex, value in
                guard (0...list.count).contains(addIndex) else { return }
                list.withMutableValues { $0.insert(value, at: addIndex) }
            },
            isBackingReadOnly: { list.isEffectivelyReadOnly },
            isBackingFixedSize: { list.isEffectivelyFixedSize },
            isBackingDirectArrayView: list.isArrayStorageView,
            currentModCount: { list.modCount },
            currentValue: { list.value(at: $0) }
        )
        iter.index = index
        (iter.reflectedClassID, iter.reflectedClassName) =
            runtimeReflectedListIteratorClass(sourceRaw: listRaw, list: list, listIterator: true)
        let raw = registerRuntimeObject(iter)
        registerListIteratorItable(raw: raw)
        if !isCanonicalEmptyIterator {
            registerMutableListIteratorItable(raw: raw)
        }
        return raw
    }
}

/// ArrayList constructors are lowered to RuntimeListBox values, so ArrayList
/// must bypass AbstractMutableList's field-backed default `subList`
/// implementation.
@_cdecl("kk_list_subList")
public func kk_list_subList(
    _ listRaw: Int,
    _ fromIndex: Int,
    _ toIndex: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw) else {
            if let result = runtimeSourceMutableListSubList(
                listRaw,
                fromIndex: fromIndex,
                toIndex: toIndex,
                outThrown: outThrown
            ) {
                return result
            }
            if let result = runtimeSourceListSubList(
                listRaw,
                fromIndex: fromIndex,
                toIndex: toIndex,
                outThrown: outThrown
            ) {
                return result
            }
            throw RuntimeThrownHandle(runtimeAllocateThrowable(message: "List reference is null."))
        }
        // `EmptyList.subList` has its own bounds contract: only (0, 0) is legal
        // and returns the same shared instance; anything else reports both
        // indices without a size field.
        if listRaw == emptyListSingletonRaw {
            if fromIndex == 0 && toIndex == 0 {
                return emptyListSingletonRaw
            }
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(
                message: "fromIndex: \(fromIndex), toIndex: \(toIndex)"
            ))
        }
        // JDK `AbstractList`/`ArrayList` subList range checks run in this order
        // and use per-bound messages.
        guard fromIndex >= 0 else {
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(message: "fromIndex = \(fromIndex)"))
        }
        guard toIndex <= list.count else {
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(message: "toIndex = \(toIndex)"))
        }
        guard fromIndex <= toIndex else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "fromIndex(\(fromIndex)) > toIndex(\(toIndex))"))
        }
        return registerRuntimeObject(
            RuntimeListBox(subListOf: list, fromIndex: fromIndex, toIndex: toIndex),
            typeID: runtimeSubListTypeID(listRaw)
        )
    }
}

@_cdecl("kk_list_iterator_hasNext")
public func kk_list_iterator_hasNext(_ iterRaw: Int) -> Int {
    guard let iter = runtimeListIteratorBox(from: iterRaw) else {
        // BUG-231: `iterRaw` came from the source-iterator fallback in
        // `kk_list_iterator` above rather than a native `RuntimeListIteratorBox`
        // (e.g. the user's `iterator()` returned its own Iterator object, not
        // one backed by a native list/set). Fall back to the generic
        // kk_iterator_* dispatcher, which knows how to drive it via itable.
        return kk_iterator_hasNext(iterRaw)
    }
    return iter.index < iter.values.count ? 1 : 0
}

@_cdecl("kk_list_iterator_next")
public func kk_list_iterator_next(
    _ iterRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeExceptionCaughtSentinel) {
        guard let iter = runtimeListIteratorBox(from: iterRaw) else {
            return kk_iterator_next(iterRaw, outThrown)
        }
        guard iter.isInSyncWithBackingCollection() else {
            runtimeSetThrown(outThrown, runtimeAllocateConcurrentModificationException(message: nil))
            return runtimeExceptionCaughtSentinel
        }
        guard iter.index < iter.values.count else {
            return runtimeThrowIteratorExhausted(outThrown)
        }
        let value = iter.currentValue?(iter.index) ?? iter.values[iter.index]
        iter.lastReturnedIndex = iter.index
        iter.index += 1
        return runtimeCollectionABIValue(value)
    }
}

func runtimeListIteratorRemove(_ iterRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeExceptionCaughtSentinel) {
        guard let iter = runtimeListIteratorBox(from: iterRaw) else {
            return 0
        }
        // Arrays.asList itself rejects remove unconditionally; derived list
        // iterators validate their last returned position before delegating.
        if iter.isBackingFixedSize?() == true, !iter.isBackingDirectArrayView,
           !(iter.values.indices.contains(iter.lastReturnedIndex)) {
            throw RuntimeThrownHandle(runtimeAllocateIllegalStateException(message: nil))
        }
        guard iter.isBackingReadOnly?() != true, iter.isBackingFixedSize?() != true else {
            throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
        }
        guard try iter.removeLastReturnedChecked() else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalStateException(message: nil))
        }
        return 0
    }
}

func runtimeListIteratorSet(_ iterRaw: Int, _ elem: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeExceptionCaughtSentinel) {
        guard let iter = runtimeListIteratorBox(from: iterRaw) else {
            return 0
        }
        guard iter.isBackingReadOnly?() != true else {
            throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
        }
        guard iter.setLastReturned(runtimeValueFromCollectionABI(elem)) else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalStateException(message: nil))
        }
        return 0
    }
}

func runtimeListIteratorAdd(_ iterRaw: Int, _ elem: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeExceptionCaughtSentinel) {
        guard let iter = runtimeListIteratorBox(from: iterRaw) else {
            return 0
        }
        guard iter.isBackingReadOnly?() != true, iter.isBackingFixedSize?() != true else {
            throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
        }
        iter.addBeforeNext(runtimeValueFromCollectionABI(elem))
        return 0
    }
}

func listIteratorCanGoBack(_ iter: RuntimeListIteratorBox) -> Bool {
    iter.index > 0 && iter.index <= iter.values.count
}

@_cdecl("kk_list_iterator_hasPrevious")
public func kk_list_iterator_hasPrevious(_ iterRaw: Int) -> Int {
    guard let iter = runtimeListIteratorBox(from: iterRaw) else {
        return 0
    }
    return listIteratorCanGoBack(iter) ? 1 : 0
}

@_cdecl("kk_list_iterator_previous")
public func kk_list_iterator_previous(
    _ iterRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeExceptionCaughtSentinel) {
        guard let iter = runtimeListIteratorBox(from: iterRaw) else {
            return runtimeThrowIteratorExhausted(outThrown)
        }
        guard iter.isInSyncWithBackingCollection() else {
            runtimeSetThrown(outThrown, runtimeAllocateConcurrentModificationException(message: nil))
            return runtimeExceptionCaughtSentinel
        }
        guard listIteratorCanGoBack(iter) else {
            return runtimeThrowIteratorExhausted(outThrown)
        }
        iter.index -= 1
        iter.lastReturnedIndex = iter.index
        return runtimeCollectionABIValue(iter.currentValue?(iter.index) ?? iter.values[iter.index])
    }
}

@_cdecl("kk_list_iterator_nextIndex")
public func kk_list_iterator_nextIndex(_ iterRaw: Int) -> Int {
    guard let iter = runtimeListIteratorBox(from: iterRaw) else {
        return 0
    }
    return iter.index
}

@_cdecl("kk_list_iterator_previousIndex")
public func kk_list_iterator_previousIndex(_ iterRaw: Int) -> Int {
    guard let iter = runtimeListIteratorBox(from: iterRaw) else {
        return -1
    }
    return iter.index - 1
}

@_cdecl("kk_list_to_string")
public func kk_list_to_string(_ listRaw: Int) -> UnsafeMutableRawPointer {
    guard let list = runtimeListBox(from: listRaw) else {
        let str = "[]"
        let utf8 = Array(str.utf8)
        return utf8.withUnsafeBufferPointer { buf in
            kk_string_from_utf8(buf.baseAddress!, Int32(buf.count))
        }
    }
    let parts = list.values.map { elem -> String in
        runtimeElementToString(elem)
    }
    let str = "[" + parts.joined(separator: ", ") + "]"
    return runtimeMakeStringPointer(str)
}


@inline(__always)
func runtimeMutableCollectionExists(_ destRaw: Int) -> Bool {
    if runtimeListBox(from: destRaw) != nil || runtimeSetBox(from: destRaw) != nil {
        return true
    }
    return kk_itable_lookup_dynamic(
        destRaw,
        Int(runtimeMutableCollectionInterfaceTypeID),
        0
    ) != 0
}

@inline(__always)
func runtimeAppendToMutableCollection(_ destRaw: Int, _ element: Int) {
    runtimeAppendToMutableCollection(destRaw, RuntimeValue(raw: element))
}

@inline(__always)
func runtimeAppendToMutableCollection(_ destRaw: Int, _ element: RuntimeValue) {
    if let list = runtimeListBox(from: destRaw) {
        list.withMutableValues { $0.append(element) }
        return
    }
    if let set = runtimeSetBox(from: destRaw) {
        _ = set.insert(value: element)
        return
    }
    if runtimeSourceMutableCollectionAdd(destRaw, element.legacyRawValue) != nil {
        return
    }
    invalidContainerPanic(#function, "mutable collection")
}

@_cdecl("__kk_mutable_collection_add")
public func kk_mutable_collection_add(_ collectionRaw: Int, _ elem: Int) -> Int {
    kk_mutable_collection_add_throwing(collectionRaw, elem, nil)
}

@_cdecl("__kk_mutable_collection_add_throwing")
public func kk_mutable_collection_add_throwing(
    _ collectionRaw: Int, _ elem: Int, _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard runtimeCheckMutableCollection(collectionRaw, outThrown) else { return 0 }
        if let list = runtimeListBox(from: collectionRaw) {
            guard !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
            list.withMutableValues { values in
                values.append(runtimeValueFromCollectionABI(elem))
            }
            return kk_box_bool(1)
        }
        if let set = runtimeSetBox(from: collectionRaw) {
            let value = runtimeValueFromCollectionABI(elem)
            if set.sorted, outThrown != nil {
                return kk_box_bool(try set.insertSortedChecked(value: value) ? 1 : 0)
            }
            return kk_box_bool(set.insert(value: value) ? 1 : 0)
        }
        if let sourceResult = runtimeSourceMutableCollectionAdd(collectionRaw, elem, outThrown: outThrown) {
            return sourceResult
        }
        return kk_box_bool(0)
    }
}

public func kk_mutable_collection_remove(_ collectionRaw: Int, _ elem: Int) -> Int {
    kk_mutable_collection_remove_throwing(collectionRaw, elem, nil)
}

@_cdecl("__kk_mutable_collection_remove_throwing")
public func kk_mutable_collection_remove_throwing(
    _ collectionRaw: Int, _ elem: Int, _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard runtimeCheckMutableCollection(collectionRaw, outThrown) else { return 0 }
        if let list = runtimeListBox(from: collectionRaw) {
            guard let index = list.values.firstIndex(where: { list.elementsEqual($0.legacyRawValue, elem) }) else {
                return kk_box_bool(0)
            }
            if list.isMapValuesView {
                return kk_box_bool(list.removeMapBackedValue(at: index) ? 1 : 0)
            }
            guard !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
            list.withMutableValues { $0.remove(at: index) }
            return kk_box_bool(1)
        }
        if let set = runtimeSetBox(from: collectionRaw) {
            return kk_box_bool(set.remove(rawValue: elem) ? 1 : 0)
        }
        if let result = runtimeSourceInterfaceCall1(
            collectionRaw, elem,
            interfaceTypeID: runtimeMutableCollectionInterfaceTypeID,
            methodSlot: 3,
            context: "MutableCollection.remove dispatch",
            outThrown: outThrown
        ) {
            return result
        }
        return kk_box_bool(0)
    }
}

public func kk_mutable_collection_clear(_ collectionRaw: Int) -> Int {
    kk_mutable_collection_clear_throwing(collectionRaw, nil)
}

@_cdecl("__kk_mutable_collection_clear_throwing")
public func kk_mutable_collection_clear_throwing(
    _ collectionRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard runtimeCheckMutableCollection(collectionRaw, outThrown) else { return 0 }
        if let list = runtimeListBox(from: collectionRaw) {
            guard list.count == 0 || !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
            list.values = []
            return 0
        }
        if let set = runtimeSetBox(from: collectionRaw) {
            _ = set.removeAll()
            return 0
        }
        if let result = runtimeSourceInterfaceCall0(
            collectionRaw,
            interfaceTypeID: runtimeMutableCollectionInterfaceTypeID,
            methodSlot: 2,
            context: "MutableCollection.clear dispatch",
            outThrown: outThrown
        ) {
            return result
        }
        return 0
    }
}

public func kk_mutable_collection_removeAll(_ collectionRaw: Int, _ elementsRaw: Int) -> Int {
    kk_mutable_collection_removeAll_throwing(collectionRaw, elementsRaw, nil)
}

@_cdecl("__kk_mutable_collection_removeAll_throwing")
public func kk_mutable_collection_removeAll_throwing(
    _ collectionRaw: Int, _ elementsRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard runtimeCheckMutableCollection(collectionRaw, outThrown) else { return 0 }
        if let list = runtimeListBox(from: collectionRaw) {
            if let result = runtimeCheckFixedSizeListFilter(list, elementsRaw, retain: false, outThrown) {
                return result
            }
            return try runtimeMutableListFilter(list, collectionRaw: elementsRaw, removeMatches: true)
        }
        if runtimeSetBox(from: collectionRaw) != nil {
            return kk_mutable_set_removeAll(collectionRaw, elementsRaw, outThrown)
        }
        if let result = runtimeSourceInterfaceCall1(
            collectionRaw, elementsRaw,
            interfaceTypeID: runtimeMutableCollectionInterfaceTypeID,
            methodSlot: 4,
            context: "MutableCollection.removeAll dispatch",
            outThrown: outThrown
        ) {
            return result
        }
        return kk_box_bool(0)
    }
}

public func kk_mutable_collection_retainAll(_ collectionRaw: Int, _ elementsRaw: Int) -> Int {
    kk_mutable_collection_retainAll_throwing(collectionRaw, elementsRaw, nil)
}

@_cdecl("__kk_mutable_collection_retainAll_throwing")
public func kk_mutable_collection_retainAll_throwing(
    _ collectionRaw: Int, _ elementsRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard runtimeCheckMutableCollection(collectionRaw, outThrown) else { return 0 }
        if let list = runtimeListBox(from: collectionRaw) {
            if let result = runtimeCheckFixedSizeListFilter(list, elementsRaw, retain: true, outThrown) {
                return result
            }
            return try runtimeMutableListFilter(list, collectionRaw: elementsRaw, removeMatches: false)
        }
        if runtimeSetBox(from: collectionRaw) != nil {
            return kk_mutable_set_retainAll(collectionRaw, elementsRaw, outThrown)
        }
        if let result = runtimeSourceInterfaceCall1(
            collectionRaw, elementsRaw,
            interfaceTypeID: runtimeMutableCollectionInterfaceTypeID,
            methodSlot: 5,
            context: "MutableCollection.retainAll dispatch",
            outThrown: outThrown
        ) {
            return result
        }
        return kk_box_bool(0)
    }
}

@_cdecl("__kk_mutable_collection_addAll")
public func kk_mutable_collection_addAll(_ collectionRaw: Int, _ elementsRaw: Int) -> Int {
    kk_mutable_collection_addAll_throwing(collectionRaw, elementsRaw, nil)
}

@_cdecl("__kk_mutable_collection_addAll_throwing")
public func kk_mutable_collection_addAll_throwing(
    _ collectionRaw: Int, _ elementsRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard runtimeCheckMutableCollection(collectionRaw, outThrown) else { return 0 }
        if runtimeListBox(from: collectionRaw) == nil, runtimeSetBox(from: collectionRaw) == nil,
           let result = runtimeSourceInterfaceCall1(
               collectionRaw, elementsRaw,
               interfaceTypeID: runtimeMutableCollectionInterfaceTypeID,
               methodSlot: 1,
               context: "MutableCollection.addAll dispatch",
               outThrown: outThrown
           )
        {
            return result
        }
        if outThrown != nil, let set = runtimeSetBox(from: collectionRaw), set.sorted {
            return kk_box_bool(try set.insertAllSortedChecked(from: elementsRaw) ? 1 : 0)
        }
        let values: [RuntimeValue]
        if let materialized = runtimeCollectionOrArrayValues(from: elementsRaw) {
            values = materialized
        } else if runtimeListBox(from: collectionRaw) != nil,
                  let sourceValues = try runtimeSourceListBulkValues(from: elementsRaw) {
            values = sourceValues
        } else if let set = runtimeSetBox(from: collectionRaw) {
            var modified = false
            _ = try runtimeVisitSourceIterableValues(from: elementsRaw) { value in
                guard set.acceptsInsertion(rawValue: value.legacyRawValue) else {
                    throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "Element outside range view"))
                }
                if set.insert(value: value) { modified = true }
            }
            return kk_box_bool(modified ? 1 : 0)
        } else {
            return kk_box_bool(0)
        }
        if let list = runtimeListBox(from: collectionRaw) {
            guard runtimeCheckListView(list, outThrown: outThrown) else { return 0 }
            if values.isEmpty {
                return kk_box_bool(0)
            }
            guard !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
            list.withMutableValues { $0.append(contentsOf: values) }
            return kk_box_bool(1)
        }
        if let set = runtimeSetBox(from: collectionRaw) {
            for value in values where !set.acceptsInsertion(rawValue: value.legacyRawValue) {
                runtimeSetThrown(outThrown, runtimeAllocateIllegalArgumentException(message: "Element outside range view"))
                return kk_box_bool(0)
            }
            var modified = false
            for value in values {
                if set.insert(value: value) {
                    modified = true
                }
            }
            return kk_box_bool(modified ? 1 : 0)
        }
        return kk_box_bool(0)
    }
}

@_cdecl("__kk_collection_toCollection")
public func kk_collection_toCollection(_ collRaw: Int, _ destRaw: Int) -> Int {
    guard let values = runtimeCollectionValues(from: collRaw) else {
        invalidContainerPanic(#function, "collection")
    }
    guard runtimeMutableCollectionExists(destRaw) else {
        invalidContainerPanic(#function, "mutable collection")
    }
    for value in values {
        runtimeAppendToMutableCollection(destRaw, value)
    }
    return destRaw
}

@_cdecl("__kk_mutable_list_add")
public func kk_mutable_list_add(
    _ listRaw: Int,
    _ elem: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw) else {
            if let sourceResult = runtimeSourceInterfaceCall1(
                listRaw, elem,
                interfaceTypeID: runtimeMutableListInterfaceTypeID,
                methodSlot: 2,
                context: "MutableList.add dispatch",
                outThrown: outThrown
            ) {
                return sourceResult
            }
            return kk_box_bool(0)
        }
        guard runtimeCheckListView(list, outThrown: outThrown) else { return kk_box_bool(0) }
        guard !runtimeThrowIfReadOnlyList(list, outThrown) else { return kk_box_bool(0) }
        guard !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
        list.withMutableValues { values in
            values.append(runtimeValueFromCollectionABI(elem))
        }
        return kk_box_bool(1)
    }
}

@_cdecl("__kk_mutable_list_remove")
public func kk_mutable_list_remove(_ listRaw: Int, _ elem: Int) -> Int {
    kk_mutable_list_remove_dispatch(listRaw, elem, nil)
}

/// Erased `List<T>.indexOf` behind the special-builtins contract: list boxes
/// search their storage directly, while source-defined List implementations
/// dispatch through the List itable so an override's type-safe barrier still
/// applies before the element reaches a narrowed parameter.
@_cdecl("__kk_list_index_of")
public func kk_list_index_of(
    _ listRaw: Int,
    _ element: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        if let list = runtimeListBox(from: listRaw) {
            return list.values.firstIndex(where: { list.elementsEqual($0.legacyRawValue, element) }) ?? -1
        }
        return runtimeSourceListIndexOf(listRaw, element: element, outThrown: outThrown) ?? -1
    }
}

@_cdecl("__kk_list_lastIndexOf")
public func kk_list_lastIndexOf(
    _ listRaw: Int,
    _ element: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        if let list = runtimeListBox(from: listRaw) {
            return list.values.lastIndex(where: { list.elementsEqual($0.legacyRawValue, element) }) ?? -1
        }
        return runtimeSourceListLastIndexOf(listRaw, element: element, outThrown: outThrown) ?? -1
    }
}

@_cdecl("__kk_mutable_list_remove_dispatch")
public func kk_mutable_list_remove_dispatch(
    _ listRaw: Int,
    _ elem: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        if runtimeListBox(from: listRaw) == nil,
           let result = runtimeSourceInterfaceCall1(
               listRaw, elem,
               interfaceTypeID: runtimeMutableListInterfaceTypeID,
               methodSlot: 7,
               context: "MutableList.remove dispatch",
               outThrown: outThrown
           )
        {
            return result
        }
        guard let list = runtimeListBox(from: listRaw) else {
            return kk_box_bool(0)
        }
        guard !runtimeThrowIfReadOnlyList(list, outThrown) else { return kk_box_bool(0) }
        guard runtimeCheckListView(list, outThrown: outThrown) else { return kk_box_bool(0) }
        guard let index = list.values.firstIndex(where: { list.elementsEqual($0.legacyRawValue, elem) }) else {
            return kk_box_bool(0)
        }
        guard !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
        list.withMutableValues { $0.remove(at: index) }
        return kk_box_bool(1)
    }
}

@_cdecl("__kk_mutable_list_removeAt")
public func kk_mutable_list_removeAt(
    _ listRaw: Int,
    _ index: Int,
    _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw) else {
            if let result = runtimeSourceInterfaceCall1(
                listRaw, index,
                interfaceTypeID: runtimeMutableListInterfaceTypeID,
                methodSlot: 6,
                context: "MutableList.removeAt dispatch",
                outThrown: outThrown
            ) {
                return result
            }
            runtimeSetThrown(outThrown, runtimeAllocateThrowable(message: "MutableList reference is null."))
            return outThrown == nil ? runtimeNullSentinelInt : 0
        }
        guard !runtimeThrowIfReadOnlyList(list, outThrown) else { return 0 }
        if list.isArrayStorageView, runtimeThrowIfFixedSizeList(list, outThrown) { return 0 }
        guard list.indices.contains(index) else {
            runtimeSetThrown(
                outThrown,
                runtimeAllocateIndexOutOfBoundsException(message: "Index \(index) out of bounds for length \(list.count)")
            )
            return outThrown == nil ? runtimeNullSentinelInt : 0
        }
        guard runtimeCheckListView(list, outThrown: outThrown) else { return 0 }
        guard !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
        return list.withMutableValues { $0.remove(at: index).legacyRawValue }
    }
}

@_cdecl("__kk_mutable_list_removeFirst")
public func kk_mutable_list_removeFirst(_ listRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw),
              list.count > 0
        else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: nil))
        }
        guard !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
        return list.withMutableValues { $0.removeFirst().legacyRawValue }
    }
}

@_cdecl("__kk_mutable_list_removeFirstOrNull")
public func kk_mutable_list_removeFirstOrNull(_ listRaw: Int) -> Int {
    guard let list = runtimeListBox(from: listRaw),
          list.count > 0,
          !list.isEffectivelyFixedSize
    else {
        return runtimeNullSentinelInt
    }
    return list.withMutableValues { $0.removeFirst().legacyRawValue }
}

@_cdecl("__kk_mutable_list_removeLast")
public func kk_mutable_list_removeLast(_ listRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw),
              list.count > 0
        else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: nil))
        }
        guard !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
        return list.withMutableValues { $0.removeLast().legacyRawValue }
    }
}

@_cdecl("__kk_mutable_list_removeLastOrNull")
public func kk_mutable_list_removeLastOrNull(_ listRaw: Int) -> Int {
    guard let list = runtimeListBox(from: listRaw),
          list.count > 0,
          !list.isEffectivelyFixedSize
    else {
        return runtimeNullSentinelInt
    }
    return list.withMutableValues { $0.removeLast().legacyRawValue }
}

@_cdecl("__kk_mutable_list_clear")
public func kk_mutable_list_clear(_ listRaw: Int) -> Int {
    guard let list = runtimeListBox(from: listRaw) else {
        return runtimeSourceInterfaceCall0(
            listRaw,
            interfaceTypeID: runtimeMutableListInterfaceTypeID,
            methodSlot: 8,
            context: "MutableList.clear dispatch"
        ) ?? 0
    }
    list.values = []
    return 0
}


@_cdecl("__kk_mutable_list_add_at")
public func kk_mutable_list_add_at(_ listRaw: Int, _ index: Int, _ element: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw) else {
            if let result = runtimeSourceInterfaceCall2(
                listRaw, index, element,
                interfaceTypeID: runtimeMutableListInterfaceTypeID,
                methodSlot: 3,
                context: "MutableList.add(index, element) dispatch",
                outThrown: outThrown
            ) {
                return result
            }
            throw RuntimeThrownHandle(runtimeAllocateThrowable(message: "MutableList reference is null."))
        }
        guard !runtimeThrowIfReadOnlyList(list, outThrown) else { return 0 }
        if list.isArrayStorageView, runtimeThrowIfFixedSizeList(list, outThrown) { return 0 }
        guard (0...list.count).contains(index) else {
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(
                message: "Index: \(index), Size: \(list.count)"
            ))
        }
        guard runtimeCheckListView(list, outThrown: outThrown) else { return 0 }
        guard !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
        list.withMutableValues { values in
            values.insert(runtimeValueFromCollectionABI(element), at: index)
        }
        return 0
    }
}

@_cdecl("__kk_mutable_list_addAll_at")
public func kk_mutable_list_addAll_at(
    _ listRaw: Int,
    _ index: Int,
    _ collectionRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw) else {
            if let result = runtimeSourceInterfaceCall2(
                listRaw, index, collectionRaw,
                interfaceTypeID: runtimeMutableListInterfaceTypeID,
                methodSlot: 5,
                context: "MutableList.addAll(index, elements) dispatch",
                outThrown: outThrown
            ) {
                return result
            }
            throw RuntimeThrownHandle(runtimeAllocateThrowable(message: "MutableList reference is null."))
        }
        guard !runtimeThrowIfReadOnlyList(list, outThrown) else { return 0 }
        guard (0...list.count).contains(index) else {
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(
                message: "MutableList index \(index) out of bounds for length \(list.count)."
            ))
        }
        guard runtimeCheckListView(list, outThrown: outThrown) else { return 0 }
        if let collection = runtimeListBox(from: collectionRaw),
           !runtimeCheckListView(collection, outThrown: outThrown)
        {
            return 0
        }
        let expectedModCount = list.modCount
        guard let newValues = try runtimeCollectionOrArrayValues(from: collectionRaw) ?? runtimeSourceListBulkValues(from: collectionRaw), !newValues.isEmpty else {
            return kk_box_bool(0)
        }
        guard list.modCount == expectedModCount else {
            throw RuntimeThrownHandle(runtimeAllocateConcurrentModificationException(message: nil))
        }
        guard runtimeCheckListView(list, outThrown: outThrown) else { return 0 }
        guard !runtimeThrowIfFixedSizeList(list, outThrown) else { return 0 }
        list.withMutableValues { $0.insert(contentsOf: newValues, at: index) }
        return kk_box_bool(1)
    }
}

@_cdecl("__kk_mutable_list_set")
public func kk_mutable_list_set(_ listRaw: Int, _ index: Int, _ element: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let list = runtimeListBox(from: listRaw) else {
            if let result = runtimeSourceMutableListSet(
                listRaw,
                index: index,
                element: element,
                outThrown: outThrown
            ) {
                return result
            }
            throw RuntimeThrownHandle(runtimeAllocateThrowable(message: "MutableList reference is null."))
        }
        guard !runtimeThrowIfReadOnlyList(list, outThrown) else { return 0 }
        guard list.indices.contains(index) else {
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(
                message: "Index \(index) out of bounds for length \(list.count)"
            ))
        }
        guard runtimeCheckListView(list, outThrown: outThrown) else { return 0 }
        let values = list.values
        let old = values[index]
        let replacement = runtimeValueFromCollectionABI(element)
        list.setValue(replacement, at: index)
        return old.legacyRawValue
    }
}


@_cdecl("__kk_mutable_list_addAll")
public func kk_mutable_list_addAll(_ listRaw: Int, _ collectionRaw: Int) -> Int {
    if runtimeListBox(from: listRaw) == nil,
       let result = runtimeSourceInterfaceCall1(
           listRaw, collectionRaw,
           interfaceTypeID: runtimeMutableListInterfaceTypeID,
           methodSlot: 4,
           context: "MutableList.addAll dispatch"
       )
    {
        return result
    }
    return kk_mutable_collection_addAll(listRaw, collectionRaw)
}

private func runtimeMutableSetAddAllSequence(set: RuntimeSetBox, sequenceRaw: Int) -> Int {
    guard let values = runtimeSequenceSourceValues(from: sequenceRaw) else {
        return kk_box_bool(0)
    }
    var modified = false
    for value in values {
        if set.insert(value: value) {
            modified = true
        }
    }
    return kk_box_bool(modified ? 1 : 0)
}

func runtimeMutableSetAddAllSequence(setRaw: Int, sequenceRaw: Int) -> Int {
    guard let set = runtimeSetBox(from: setRaw) else {
        return kk_box_bool(0)
    }
    return runtimeMutableSetAddAllSequence(set: set, sequenceRaw: sequenceRaw)
}

private func runtimeMutableListFilter(
    _ list: RuntimeListBox,
    collectionRaw: Int,
    removeMatches: Bool
) throws -> Int {
    guard !list.isEffectivelyReadOnly else { return kk_box_bool(0) }
    let originalCount = list.count
    if let collectionValues = runtimeCollectionValues(from: collectionRaw) {
        let contains = runtimeCollectionMembership(collectionRaw, values: collectionValues)
        list.removeValues { contains($0.legacyRawValue) == removeMatches }
    } else {
        var thrown = 0
        let expectedModCount = list.modCount
        var removedIndices: [Int] = []
        defer {
            if list.modCount == expectedModCount, !removedIndices.isEmpty {
                if list.isMapValuesView {
                    for index in removedIndices.reversed() { _ = list.removeMapBackedValue(at: index) }
                } else {
                    let removes = Set(removedIndices)
                    var index = 0
                    list.withMutableValues { values in
                        values.removeAll { _ in
                            defer { index += 1 }
                            return removes.contains(index)
                        }
                    }
                }
            }
        }
        for (index, value) in list.values.enumerated() {
            guard let contains = runtimeSourceCollectionContains(collectionRaw, value: value, outThrown: &thrown) else {
                return kk_box_bool(0)
            }
            if thrown != 0 { throw RuntimeThrownHandle(thrown) }
            guard list.modCount == expectedModCount else {
                throw RuntimeThrownHandle(runtimeAllocateConcurrentModificationException(message: nil))
            }
            if contains == removeMatches {
                if list.isEffectivelyFixedSize {
                    throw RuntimeThrownHandle(runtimeAllocateUnsupportedOperationException(message: nil))
                }
                removedIndices.append(index)
            }
        }
        return kk_box_bool(removedIndices.isEmpty ? 0 : 1)
    }
    return kk_box_bool(list.count != originalCount ? 1 : 0)
}

private func runtimeLegacyMutableListFilter(
    _ list: RuntimeListBox, collectionRaw: Int, removeMatches: Bool
) -> Int {
    do {
        return try runtimeMutableListFilter(list, collectionRaw: collectionRaw, removeMatches: removeMatches)
    } catch {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: Collection membership threw through a legacy nonthrowing ABI")
    }
}

@_cdecl("__kk_mutable_list_removeAll")
public func kk_mutable_list_removeAll(_ listRaw: Int, _ collectionRaw: Int) -> Int {
    guard let list = runtimeListBox(from: listRaw) else {
        return runtimeSourceInterfaceCall1(
            listRaw, collectionRaw,
            interfaceTypeID: runtimeMutableListInterfaceTypeID,
            methodSlot: 9,
            context: "MutableList.removeAll dispatch"
        ) ?? kk_box_bool(0)
    }
    return runtimeLegacyMutableListFilter(list, collectionRaw: collectionRaw, removeMatches: true)
}

@_cdecl("__kk_mutable_list_retainAll")
public func kk_mutable_list_retainAll(_ listRaw: Int, _ collectionRaw: Int) -> Int {
    guard let list = runtimeListBox(from: listRaw) else {
        return runtimeSourceInterfaceCall1(
            listRaw, collectionRaw,
            interfaceTypeID: runtimeMutableListInterfaceTypeID,
            methodSlot: 10,
            context: "MutableList.retainAll dispatch"
        ) ?? kk_box_bool(0)
    }
    return runtimeLegacyMutableListFilter(list, collectionRaw: collectionRaw, removeMatches: false)
}
// KSP-428: Keep asReversed lazy so mutations of a MutableList are visible
// through the returned view.
@_cdecl("__kk_list_as_reversed")
public func kk_list_as_reversed(_ listRaw: Int) -> Int {
    guard let list = runtimeListBox(from: listRaw) else {
        invalidContainerPanic(#function, "list")
    }
    return registerRuntimeObject(
        RuntimeListBox(reversedViewOf: list),
        typeID: runtimeListViewTypeID(mutable: false, randomAccess: false)
    )
}

@_cdecl("__kk_mutable_list_as_reversed")
public func kk_mutable_list_as_reversed(_ listRaw: Int) -> Int {
    guard let list = runtimeListBox(from: listRaw) else {
        invalidContainerPanic(#function, "list")
    }
    return registerRuntimeObject(
        RuntimeListBox(reversedViewOf: list),
        typeID: runtimeListViewTypeID(mutable: true, randomAccess: false)
    )
}


@_cdecl("kk_list_asSequence")
public func kk_list_asSequence(_ listRaw: Int) -> Int {
    guard let list = runtimeListBox(from: listRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: invalid list handle in kk_list_asSequence")
    }
    // KNOWN DEVIATION: Kotlin's `Iterable.asSequence()` is lazy and delegates
    // to `iterator()` at iteration time, so mutations between the call and
    // iteration are observable.  Our implementation captures a COW snapshot of
    // `list.values` (a Swift Array value) at the point of call, so later
    // mutations to the original list are NOT reflected in the sequence.
    // This is an intentional simplification for the current runtime; a future
    // version may store the list reference and obtain an iterator lazily.
    let seq = RuntimeSequenceBox(steps: [.valueSource(values: list.values)])
    return registerRuntimeObject(seq)
}

@_cdecl("kk_array_asSequence")
public func kk_array_asSequence(_ arrayRaw: Int) -> Int {
    guard let array = runtimeArrayBox(from: arrayRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: invalid array handle in kk_array_asSequence")
    }
    let seq = RuntimeSequenceBox(steps: [.valueSource(values: array.values)])
    return registerRuntimeObject(seq)
}


@_cdecl("__kk_iterable_toMutableSet")
public func kk_iterable_toMutableSet(_ iterableRaw: Int) -> Int {
    if let values = runtimeIterableValues(from: iterableRaw) {
        return registerRuntimeObject(
            RuntimeSetBox(values: runtimeDeduplicatePreservingOrder(values)),
            typeID: linkedHashSetRuntimeTypeID
        )
    }
    return registerRuntimeObject(RuntimeSetBox(elements: []), typeID: linkedHashSetRuntimeTypeID)
}

@_cdecl("__kk_iterable_toHashSet")
public func kk_iterable_toHashSet(_ iterableRaw: Int) -> Int {
    let values = runtimeIterableValues(from: iterableRaw) ?? []
    return registerRuntimeObject(
        RuntimeSetBox(values: runtimeDeduplicatePreservingOrder(values)),
        typeID: hashSetRuntimeTypeID
    )
}

@_cdecl("__kk_iterable_last")
public func kk_iterable_last(_ iterableRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        let values = runtimeIterableValues(from: iterableRaw) ?? []
        guard let last = values.last else {
            throw RuntimeThrownHandle(runtimeAllocateNoSuchElementException(message: "Collection is empty."))
        }
        return last.legacyRawValue
    }
}

@_cdecl("__kk_collection_toMutableList")
public func kk_collection_toMutableList(_ collRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil) -> Int {
    if let outThrown {
        guard let values = runtimeCheckedCollectionConversionValues(from: collRaw, outThrown: outThrown) else {
            return runtimeNullSentinelInt
        }
        return registerRuntimeObject(RuntimeListBox(values: values))
    }
    if let values = runtimeCollectionOrArrayValues(from: collRaw) ?? runtimeIterableValues(from: collRaw) {
        return registerRuntimeObject(RuntimeListBox(values: values))
    }
    return registerRuntimeObject(RuntimeListBox(elements: []))
}

@_cdecl("__kk_collection_toArrayList")
public func kk_collection_toArrayList(_ collRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil) -> Int {
    let values: [RuntimeValue]
    if let outThrown {
        guard let checked = runtimeCheckedCollectionConversionValues(from: collRaw, outThrown: outThrown) else {
            return runtimeNullSentinelInt
        }
        values = checked
    } else {
        values = runtimeCollectionOrArrayValues(from: collRaw) ?? runtimeIterableValues(from: collRaw) ?? []
    }
    return registerRuntimeObject(RuntimeListBox(values: values), typeID: arrayListRuntimeTypeID)
}

@_cdecl("__kk_collection_toTypedArray")
public func kk_collection_toTypedArray(_ collRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil) -> Int {
    let values: [RuntimeValue]
    if let outThrown {
        guard let checked = runtimeCheckedCollectionConversionValues(from: collRaw, outThrown: outThrown) else {
            return runtimeNullSentinelInt
        }
        values = checked
    } else {
        values = runtimeCollectionOrArrayValues(from: collRaw) ?? runtimeIterableValues(from: collRaw) ?? []
    }
    let box = RuntimeArrayBox(length: values.count)
    box.values = values
    return registerRuntimeObject(box)
}
