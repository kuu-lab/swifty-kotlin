import RuntimeABI

func runtimeForEachArgumentValue(
    from raw: Int,
    outThrown: UnsafeMutablePointer<Int>?,
    _ body: (RuntimeValue) -> Bool
) -> Bool {
    var thrown = 0
    func propagate() -> Bool {
        runtimePropagateThrownOrTrap(thrown, outThrown: outThrown, context: "collection argument iteration")
        return false
    }

    let isRuntimeSource = runtimeCollectionValues(from: raw) != nil
        || runtimeIndexingIterableBox(from: raw) != nil
        || runtimeSequenceBox(from: raw) != nil || runtimeHasSourceSequenceIterator(raw)
        || runtimeRangeBox(from: raw) != nil || runtimeArrayBoxExcludingObjects(from: raw) != nil
    if isRuntimeSource {
        guard let values = runtimeCheckedCollectionConversionValues(from: raw, outThrown: &thrown) else {
            if thrown == 0 { invalidContainerPanic(#function, "iterable") }
            return propagate()
        }
        for value in values where !body(value) {
            return false
        }
        return true
    }

    guard let iterator = runtimeSourceIterableIterator(raw, outThrown: &thrown) else {
        if thrown != 0 { return propagate() }
        invalidContainerPanic(#function, "iterable")
    }
    var pins = [RuntimeForeignCallbackPin(root: iterator)]
    defer { withExtendedLifetime(pins) {} }
    while true {
        let hasNext = kk_iterator_hasNext(iterator, &thrown)
        if thrown != 0 { return propagate() }
        if hasNext == 0 { return true }
        let element = kk_iterator_next(iterator, &thrown)
        if thrown != 0 { return propagate() }
        pins.append(RuntimeForeignCallbackPin(root: element))
        if !body(runtimeSourceIteratorValue(element, iteratorRaw: iterator)) { return false }
    }
}

func runtimePinValues(_ values: [RuntimeValue]) -> [RuntimeForeignCallbackPin] {
    values.compactMap(\.childReferenceRawValue).map { RuntimeForeignCallbackPin(root: $0) }
}

func runtimeArgumentValues(from raw: Int, outThrown: UnsafeMutablePointer<Int>?) -> [RuntimeValue]? {
    var values: [RuntimeValue] = []
    let completed = runtimeForEachArgumentValue(from: raw, outThrown: outThrown) {
        values.append($0)
        return true
    }
    return completed ? values : nil
}

// ArrayList-style insertion reads a source Collection's size before
// materializing its iterator. Keep that observable callback/failure boundary
// while using the shared, pinned iterator implementation.
func runtimeListArgumentValues(from raw: Int, outThrown: UnsafeMutablePointer<Int>?) -> [RuntimeValue]? {
    if runtimeCollectionValues(from: raw) == nil,
       runtimeArrayBoxExcludingObjects(from: raw) == nil
    {
        var thrown = 0
        _ = runtimeSourceCollectionSize(raw, outThrown: &thrown)
        if thrown != 0 {
            runtimePropagateThrownOrTrap(thrown, outThrown: outThrown, context: "Collection.size dispatch")
            return nil
        }
    }
    return runtimeArgumentValues(from: raw, outThrown: outThrown)
}

func runtimeRejectionMask(
    by argumentRaw: Int,
    count: Int,
    retain: Bool,
    thrown: inout Int,
    valueAt: (Int) -> RuntimeValue,
    isModified: () -> Bool
) -> [Bool]? {
    let find: (RuntimeValue, UnsafeMutablePointer<Int>) -> Bool
    if let argumentValues = runtimeCollectionValues(from: argumentRaw) {
        let membership = runtimeCollectionMembership(argumentRaw, values: argumentValues)
        find = { element, _ in membership(element.legacyRawValue) }
    } else {
        let fnPtr = kk_itable_lookup_dynamic(
            argumentRaw,
            Int(runtimeStableNominalTypeID(fqName: "kotlin.collections.Collection")),
            RuntimeCollectionInterfaceSlots.Collection.contains
        )
        guard fnPtr != 0 else { invalidContainerPanic(#function, "collection") }
        let contains = unsafeBitCast(
            fnPtr,
            to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self
        )
        find = { element, outThrown in
            let argument = runtimeCollectionABIValue(element)
            let pin = RuntimeForeignCallbackPin(root: argument)
            defer { withExtendedLifetime(pin) {} }
            return kk_unbox_bool(contains(argumentRaw, argument, outThrown)) != 0
        }
    }
    var rejected = [Bool](repeating: false, count: count)
    for index in 0..<count {
        let found = find(valueAt(index), &thrown)
        if isModified() { return nil }
        if thrown != 0 { break }
        rejected[index] = found != retain
    }
    return rejected
}

func runtimeListRejectionMask(
    _ list: RuntimeListBox,
    by argumentRaw: Int,
    retain: Bool,
    thrown: inout Int
) -> [Bool]? {
    let count = list.count
    let modCount = list.modCount
    return runtimeRejectionMask(
        by: argumentRaw, count: count, retain: retain, thrown: &thrown,
        valueAt: list.value(at:),
        isModified: { list.count != count || list.modCount != modCount }
    )
}

func runtimePropagateFilterFailure(
    _ thrown: Int,
    outThrown: UnsafeMutablePointer<Int>?
) {
    runtimePropagateThrownOrTrap(
        thrown != 0 ? thrown : runtimeAllocateConcurrentModificationException(message: nil),
        outThrown: outThrown,
        context: "Collection.contains dispatch"
    )
}

func runtimeFilterList(
    _ list: RuntimeListBox,
    by argumentRaw: Int,
    retain: Bool,
    outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    // Legacy nonthrowing entry points do not run the checked mutation
    // wrapper first. Preserve immutability and fixed-size rejection there.
    guard !list.isEffectivelyReadOnly else { return kk_box_bool(0) }
    if let result = runtimeCheckFixedSizeListFilter(list, argumentRaw, retain: retain, outThrown) {
        return result
    }
    var thrown = 0
    let rejected = runtimeListRejectionMask(list, by: argumentRaw, retain: retain, thrown: &thrown)
    let originalCount = list.count
    if let rejected, rejected.contains(true) {
        list.removeValues(mask: rejected)
    }
    if rejected == nil || thrown != 0 {
        runtimePropagateFilterFailure(thrown, outThrown: outThrown)
        return 0
    }
    return kk_box_bool(list.count != originalCount ? 1 : 0)
}
