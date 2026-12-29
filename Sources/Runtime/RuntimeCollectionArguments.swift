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
    while true {
        let hasNext = kk_iterator_hasNext(iterator, &thrown)
        if thrown != 0 { return propagate() }
        if hasNext == 0 { return true }
        let element = kk_iterator_next(iterator, &thrown)
        if thrown != 0 { return propagate() }
        if !body(runtimeSourceIteratorValue(element, iteratorRaw: iterator)) { return false }
    }
}

func runtimeArgumentValues(from raw: Int, outThrown: UnsafeMutablePointer<Int>?) -> [RuntimeValue]? {
    var values: [RuntimeValue] = []
    let completed = runtimeForEachArgumentValue(from: raw, outThrown: outThrown) {
        values.append($0)
        return true
    }
    return completed ? values : nil
}

func runtimeRejectionMask(
    by argumentRaw: Int,
    among values: [RuntimeValue],
    retain: Bool,
    thrown: inout Int
) -> [Bool] {
    if let argumentValues = runtimeCollectionValues(from: argumentRaw) {
        let contains = runtimeCollectionMembership(argumentRaw, values: argumentValues)
        return values.map { contains($0.legacyRawValue) != retain }
    }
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
    var rejected = [Bool](repeating: false, count: values.count)
    for (index, value) in values.enumerated() {
        let found = contains(argumentRaw, value.legacyRawValue, &thrown)
        if thrown != 0 { break }
        rejected[index] = (kk_unbox_bool(found) != 0) != retain
    }
    return rejected
}

func runtimeFilterList(
    _ list: RuntimeListBox,
    by argumentRaw: Int,
    retain: Bool,
    outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    var thrown = 0
    let rejected = runtimeRejectionMask(by: argumentRaw, among: list.values, retain: retain, thrown: &thrown)
    let originalCount = list.count
    if rejected.contains(true) {
        list.removeValues(mask: rejected)
    }
    if thrown != 0 {
        runtimePropagateThrownOrTrap(thrown, outThrown: outThrown, context: "Collection.contains dispatch")
        return 0
    }
    return kk_box_bool(list.count != originalCount ? 1 : 0)
}
