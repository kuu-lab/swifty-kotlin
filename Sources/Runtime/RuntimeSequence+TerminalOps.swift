
@_cdecl("kk_sequence_first")
public func kk_sequence_first(_ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var found = false
        var result = 0
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                result = elem
                found = true
                return false
            }
        } else {
            _ = runtimeTraverseSourceSequenceObject(seqRaw, outThrown: outThrown) { elem in
                result = elem
                found = true
                return false
            }
        }
        if let outThrown, outThrown.pointee != 0 { return 0 }
        if !found {
            outThrown?.pointee = runtimeAllocateNoSuchElementException(message: kEmptySequenceNoSuchElement)
            return 0
        }
        return result
    }
}

@_cdecl("kk_sequence_firstOrNull")
public func kk_sequence_firstOrNull(_ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var found = false
        var result = 0
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                result = elem
                found = true
                return false
            }
        } else {
            _ = runtimeTraverseSourceSequenceObject(seqRaw, outThrown: outThrown) { elem in
                result = elem
                found = true
                return false
            }
        }
        if let outThrown, outThrown.pointee != 0 { return runtimeNullSentinelInt }
        return found ? result : runtimeNullSentinelInt
    }
}

@_cdecl("kk_sequence_last")
public func kk_sequence_last(_ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var found = false
        var result = 0
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                result = elem
                found = true
                return true
            }
        } else {
            let elements = runtimeSequenceSourceElements(from: seqRaw) ?? []
            if let last = elements.last {
                result = last
                found = true
            }
        }
        if let outThrown, outThrown.pointee != 0 { return 0 }
        if !found {
            outThrown?.pointee = runtimeAllocateNoSuchElementException(message: kEmptySequenceNoSuchElement)
            return 0
        }
        return result
    }
}

@_cdecl("kk_sequence_lastOrNull")
public func kk_sequence_lastOrNull(_ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var found = false
        var result = 0
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                result = elem
                found = true
                return true
            }
        } else {
            let elements = runtimeSequenceSourceElements(from: seqRaw) ?? []
            if let last = elements.last {
                result = last
                found = true
            }
        }
        if let outThrown, outThrown.pointee != 0 { return runtimeNullSentinelInt }
        return found ? result : runtimeNullSentinelInt
    }
}

@_cdecl("kk_sequence_singleOrNull")
public func kk_sequence_singleOrNull(_ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var result = runtimeNullSentinelInt
        var count = 0
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                count += 1
                if count == 1 {
                    result = elem
                    return true
                }
                result = runtimeNullSentinelInt
                return false
            }
        } else {
            let elements = runtimeSequenceSourceElements(from: seqRaw) ?? []
            if elements.count == 1 {
                result = elements[0]
                count = 1
            } else {
                count = elements.count
            }
        }
        if let outThrown, outThrown.pointee != 0 { return runtimeNullSentinelInt }
        return count == 1 ? result : runtimeNullSentinelInt
    }
}

@_cdecl("kk_sequence_single")
public func kk_sequence_single(_ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var result = 0
        var count = 0
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                count += 1
                if count == 1 {
                    result = elem
                    return true
                }
                return false
            }
        } else {
            let elements = runtimeSequenceSourceElements(from: seqRaw) ?? []
            count = elements.count
            if count == 1 {
                result = elements[0]
            }
        }
        if let outThrown, outThrown.pointee != 0 { return 0 }
        guard count == 1 else {
            if count == 0 {
                outThrown?.pointee = runtimeAllocateNoSuchElementException(
                    message: kEmptySequenceNoSuchElement
                )
            } else {
                outThrown?.pointee = runtimeAllocateIllegalArgumentException(
                    message: "Sequence has more than one element."
                )
            }
            return 0
        }
        return result
    }
}

@_cdecl("kk_sequence_count")
public func kk_sequence_count(_ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var count = 0
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { _ in
                count += 1
                return true
            }
        } else {
            let elements = runtimeSequenceSourceElements(from: seqRaw) ?? []
            count = elements.count
        }
        if let outThrown, outThrown.pointee != 0 { return 0 }
        return count
    }
}


@_cdecl("kk_sequence_contains")
public func kk_sequence_contains(_ seqRaw: Int, _ element: Int) -> Int {
    var found = false
    if let seq = runtimeSequenceBox(from: seqRaw) {
        runtimeTraverseSequence(seq, outThrown: nil) { elem in
            if runtimeLookupValuesEqual(elem, element) {
                found = true
                return false
            }
            return true
        }
    } else {
        let elements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function)
        found = elements.contains { runtimeLookupValuesEqual($0, element) }
    }
    return found ? 1 : 0
}

@_cdecl("kk_sequence_indexOf")
public func kk_sequence_indexOf(_ seqRaw: Int, _ element: Int) -> Int {
    var index = -1
    var currentIndex = 0
    if let seq = runtimeSequenceBox(from: seqRaw) {
        runtimeTraverseSequence(seq, outThrown: nil) { elem in
            if runtimeLookupValuesEqual(elem, element) {
                index = currentIndex
                return false
            }
            currentIndex += 1
            return true
        }
    } else {
        for elem in runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function) {
            if runtimeLookupValuesEqual(elem, element) {
                index = currentIndex
                break
            }
            currentIndex += 1
        }
    }
    return index
}

@_cdecl("kk_sequence_indexOfFirst")
public func kk_sequence_indexOfFirst(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var matchIndex = -1
        var currentIndex = 0
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                var thrown = 0
                let result = lambda(closureRaw, elem, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return false
                }
                if maybeUnbox(result) != 0 {
                    matchIndex = currentIndex
                    return false
                }
                currentIndex += 1
                return true
            }
        } else {
            for elem in runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function) {
                var thrown = 0
                let result = lambda(closureRaw, elem, &thrown)
                if thrown != 0 {
                    return handleCollectionLambdaThrow(thrown, outThrown)
                }
                if maybeUnbox(result) != 0 {
                    matchIndex = currentIndex
                    break
                }
                currentIndex += 1
            }
        }
        if let outThrown, outThrown.pointee != 0 {
            return runtimeExceptionCaughtSentinel
        }
        return matchIndex
    }
}

@_cdecl("kk_sequence_lastIndexOf")
public func kk_sequence_lastIndexOf(_ seqRaw: Int, _ element: Int) -> Int {
    var index = -1
    var currentIndex = 0
    if let seq = runtimeSequenceBox(from: seqRaw) {
        runtimeTraverseSequence(seq, outThrown: nil) { elem in
            if runtimeLookupValuesEqual(elem, element) {
                index = currentIndex
            }
            currentIndex += 1
            return true
        }
    } else {
        for elem in runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function) {
            if runtimeLookupValuesEqual(elem, element) {
                index = currentIndex
            }
            currentIndex += 1
        }
    }
    return index
}

@_cdecl("kk_sequence_indexOfLast")
public func kk_sequence_indexOfLast(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var matchIndex = -1
        var currentIndex = 0
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                var thrown = 0
                let result = lambda(closureRaw, elem, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return false
                }
                if maybeUnbox(result) != 0 {
                    matchIndex = currentIndex
                }
                currentIndex += 1
                return true
            }
        } else {
            for elem in runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function) {
                var thrown = 0
                let result = lambda(closureRaw, elem, &thrown)
                if thrown != 0 {
                    return handleCollectionLambdaThrow(thrown, outThrown)
                }
                if maybeUnbox(result) != 0 {
                    matchIndex = currentIndex
                }
                currentIndex += 1
            }
        }
        if let outThrown, outThrown.pointee != 0 {
            return runtimeExceptionCaughtSentinel
        }
        return matchIndex
    }
}

@_cdecl("kk_sequence_elementAtOrNull")
public func kk_sequence_elementAtOrNull(_ seqRaw: Int, _ index: Int) -> Int {
    let elements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function)
    guard elements.indices.contains(index) else {
        return runtimeNullSentinelInt
    }
    return elements[index]
}

/// Use Swift's optional to distinguish an absent index from a present Kotlin null handle.
private func runtimeFindSequenceElement(
    _ seqRaw: Int,
    at index: Int,
    caller: StaticString,
    outThrown: UnsafeMutablePointer<Int>?
) -> Int? {
    guard index >= 0 else { return nil }
    var currentIndex = 0
    var result: Int?
    runtimeTraverseSequenceSource(seqRaw, caller: caller, outThrown: outThrown) { element in
        if currentIndex == index {
            result = element
            return false
        }
        currentIndex += 1
        return true
    }
    return result
}

@_cdecl("kk_sequence_elementAt")
public func kk_sequence_elementAt(_ seqRaw: Int, _ index: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let element = runtimeFindSequenceElement(seqRaw, at: index, caller: #function, outThrown: outThrown)
        if let outThrown, outThrown.pointee != 0 { return runtimeNullSentinelInt }
        if let element { return element }
        outThrown?.pointee = runtimeAllocateIndexOutOfBoundsException(
            message: "Sequence doesn't contain element at index \(index)."
        )
        return runtimeNullSentinelInt
    }
}

@_cdecl("kk_sequence_elementAtOrElse")
public func kk_sequence_elementAtOrElse(
    _ seqRaw: Int,
    _ index: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let element = runtimeFindSequenceElement(seqRaw, at: index, caller: #function, outThrown: outThrown)
        if let outThrown, outThrown.pointee != 0 { return runtimeNullSentinelInt }
        if let element { return element }
        let defaultValue = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        let result = defaultValue(closureRaw, index, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            return runtimeNullSentinelInt
        }
        return result
    }
}

/// The old nil-channel callers retain their existing internal panic contract.
private func runtimeSequenceMaterializeTerminalValues(
    _ seqRaw: Int, caller: StaticString, outThrown: UnsafeMutablePointer<Int>?
) -> [RuntimeValue]? {
    guard let outThrown else {
        return runtimeSequenceSourceValuesOrPanic(from: seqRaw, caller: caller)
    }
    guard let values = runtimeSequenceSourceValuesOrThrow(
        from: seqRaw, caller: caller, outThrown: outThrown
    ), outThrown.pointee == 0 else { return nil }
    return values
}

@_cdecl("kk_sequence_toMutableList")
public func kk_sequence_toMutableList(
    _ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        guard let values = runtimeSequenceMaterializeTerminalValues(seqRaw, caller: #function, outThrown: outThrown) else {
            return runtimeNullSentinelInt
        }
        return registerRuntimeObject(RuntimeListBox(values: values))
    }
}

@_cdecl("kk_sequence_toMutableSet")
public func kk_sequence_toMutableSet(_ seqRaw: Int) -> Int {
    let values = runtimeSequenceSourceValuesOrPanic(from: seqRaw, caller: #function)
    return registerRuntimeObject(
        RuntimeSetBox(values: runtimeDeduplicatePreservingOrder(values)),
        typeID: linkedHashSetRuntimeTypeID
    )
}

@_cdecl("kk_sequence_toHashSet")
public func kk_sequence_toHashSet(_ seqRaw: Int) -> Int {
    let values = runtimeSequenceSourceValuesOrPanic(from: seqRaw, caller: #function)
    return registerRuntimeObject(
        RuntimeSetBox(values: runtimeDeduplicatePreservingOrder(values)),
        typeID: hashSetRuntimeTypeID
    )
}

@_cdecl("kk_sequence_toCollection")
public func kk_sequence_toCollection(_ seqRaw: Int, _ destRaw: Int) -> Int {
    guard runtimeMutableCollectionExists(destRaw) else {
        invalidContainerPanic(#function, "mutable collection")
    }
    let values = runtimeSequenceSourceValuesOrPanic(from: seqRaw, caller: #function)
    for value in values {
        runtimeAppendToMutableCollection(destRaw, value)
    }
    return destRaw
}

@_cdecl("kk_sequence_unzip")
public func kk_sequence_unzip(
    _ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>? = nil
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: runtimeNullSentinelInt) {
        guard let elements = runtimeSequenceMaterializeTerminalValues(seqRaw, caller: #function, outThrown: outThrown) else {
            return runtimeNullSentinelInt
        }
        var firstValues: [RuntimeValue] = []
        var secondValues: [RuntimeValue] = []
        firstValues.reserveCapacity(elements.count)
        secondValues.reserveCapacity(elements.count)
        for pairValue in elements {
            let pairRaw = pairValue.legacyRawValue
            guard let ptr = UnsafeMutableRawPointer(bitPattern: pairRaw),
                  let pairBox = tryCast(ptr, to: RuntimePairBox.self)
            else {
                fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: invalid Pair handle in \(#function)")
            }
            firstValues.append(pairBox.firstValue)
            secondValues.append(pairBox.secondValue)
        }
        let firstList = registerRuntimeObject(RuntimeListBox(values: firstValues))
        let secondList = registerRuntimeObject(RuntimeListBox(values: secondValues))
        return runtimePairNew(
            firstValue: RuntimeValue(raw: firstList),
            secondValue: RuntimeValue(raw: secondList)
        )
    }
}


@_cdecl("kk_sequence_any")
public func kk_sequence_any(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        if fnPtr == 0 {
            let elements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function)
            return kk_box_bool(elements.isEmpty ? 0 : 1)
        }
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var matched = false
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                var thrown = 0
                let result = lambda(closureRaw, elem, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return false
                }
                matched = maybeUnbox(result) != 0
                return !matched
            }
        } else {
            for elem in runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function) {
                var thrown = 0
                let result = lambda(closureRaw, elem, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return kk_box_bool(0)
                }
                if maybeUnbox(result) != 0 {
                    matched = true
                    break
                }
            }
        }
        if let outThrown, outThrown.pointee != 0 {
            return kk_box_bool(0)
        }
        return kk_box_bool(matched ? 1 : 0)
    }
}

@_cdecl("kk_sequence_all")
public func kk_sequence_all(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var allMatched = true
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                var thrown = 0
                let result = lambda(closureRaw, elem, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return false
                }
                if maybeUnbox(result) == 0 {
                    allMatched = false
                    return false
                }
                return true
            }
        } else {
            for elem in runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function) {
                var thrown = 0
                let result = lambda(closureRaw, elem, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return kk_box_bool(0)
                }
                if maybeUnbox(result) == 0 {
                    allMatched = false
                    break
                }
            }
        }
        if let outThrown, outThrown.pointee != 0 {
            return kk_box_bool(0)
        }
        return kk_box_bool(allMatched ? 1 : 0)
    }
}

@_cdecl("kk_sequence_none")
public func kk_sequence_none(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        if fnPtr == 0 {
            let elements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function)
            return kk_box_bool(elements.isEmpty ? 1 : 0)
        }
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var foundMatch = false
        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown) { elem in
                var thrown = 0
                let result = lambda(closureRaw, elem, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return false
                }
                foundMatch = maybeUnbox(result) != 0
                return !foundMatch
            }
        } else {
            for elem in runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function) {
                var thrown = 0
                let result = lambda(closureRaw, elem, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return kk_box_bool(1)
                }
                if maybeUnbox(result) != 0 {
                    foundMatch = true
                    break
                }
            }
        }
        if let outThrown, outThrown.pointee != 0 {
            return kk_box_bool(1)
        }
        return kk_box_bool(foundMatch ? 0 : 1)
    }
}

@_cdecl("kk_sequence_reduce")
public func kk_sequence_reduce(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var hasAccumulator = false
        var acc = 0
        let visit: (Int) -> Bool = { elem in
            if !hasAccumulator {
                hasAccumulator = true
                acc = elem
                return true
            }
            let step = runtimeApplyFoldStep(accumulator: acc, element: elem, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
            if step.thrown != 0 { return false }
            acc = step.accumulator
            return true
        }

        if let seq = runtimeSequenceBox(from: seqRaw) {
            runtimeTraverseSequence(seq, outThrown: outThrown, yield: visit)
        } else {
            for elem in runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function) {
                // swiftlint:disable:next for_where
                if !visit(elem) { break }
            }
        }

        if let outThrown, outThrown.pointee != 0 { return 0 }
        if !hasAccumulator {
            outThrown?.pointee = runtimeAllocateUnsupportedOperationException(message: kEmptySequenceCannotReduce)
            return 0
        }
        return acc
    }
}

@_cdecl("kk_sequence_reduceOrNull")
public func kk_sequence_reduceOrNull(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var hasAccumulator = false
        var acc = 0
        let visit: (Int) -> Bool = { elem in
            if !hasAccumulator {
                hasAccumulator = true
                acc = maybeUnbox(elem)
                return true
            }
            let step = runtimeApplyFoldStep(accumulator: acc, element: elem, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
            if step.thrown != 0 { return false }
            acc = step.accumulator
            return true
        }

        runtimeTraverseSequenceSource(seqRaw, caller: #function, outThrown: outThrown, yield: visit)
        if let outThrown, outThrown.pointee != 0 { return 0 }
        return hasAccumulator ? acc : runtimeNullSentinelInt
    }
}

@_cdecl("kk_sequence_reduceRight")
public func kk_sequence_reduceRight(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var elements: [Int] = []
        runtimeTraverseSequenceSource(seqRaw, caller: #function, outThrown: outThrown) { elem in
            elements.append(elem)
            return true
        }
        if let outThrown, outThrown.pointee != 0 { return 0 }
        return runtimeReduceRightElements(
            elements,
            fnPtr: fnPtr,
            closureRaw: closureRaw,
            emptyResult: 0,
            throwResult: 0,
            emptyMessage: kEmptySequenceCannotReduce,
            outThrown: outThrown
        )
    }
}

@_cdecl("kk_sequence_reduceRightIndexedOrNull")
public func kk_sequence_reduceRightIndexedOrNull(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var elements: [Int] = []
        runtimeTraverseSequenceSource(seqRaw, caller: #function, outThrown: outThrown) { elem in
            elements.append(elem)
            return true
        }
        if let outThrown, outThrown.pointee != 0 { return 0 }
        return runtimeReduceRightIndexedElements(
            elements,
            fnPtr: fnPtr,
            closureRaw: closureRaw,
            emptyResult: runtimeNullSentinelInt,
            throwResult: 0,
            emptyMessage: nil,
            outThrown: outThrown
        )
    }
}

@_cdecl("kk_sequence_reduceRightOrNull")
public func kk_sequence_reduceRightOrNull(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var elements: [Int] = []
        runtimeTraverseSequenceSource(seqRaw, caller: #function, outThrown: outThrown) { elem in
            elements.append(elem)
            return true
        }
        if let outThrown, outThrown.pointee != 0 { return 0 }
        return runtimeReduceRightElements(
            elements,
            fnPtr: fnPtr,
            closureRaw: closureRaw,
            emptyResult: runtimeNullSentinelInt,
            throwResult: 0,
            emptyMessage: nil,
            outThrown: outThrown
        )
    }
}

@_cdecl("kk_sequence_reduceRightIndexed")
public func kk_sequence_reduceRightIndexed(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var elements: [Int] = []
        runtimeTraverseSequenceSource(seqRaw, caller: #function, outThrown: outThrown) { elem in
            elements.append(elem)
            return true
        }
        if let outThrown, outThrown.pointee != 0 { return 0 }
        return runtimeReduceRightIndexedElements(
            elements,
            fnPtr: fnPtr,
            closureRaw: closureRaw,
            emptyResult: 0,
            throwResult: 0,
            emptyMessage: kEmptySequenceCannotReduce,
            outThrown: outThrown
        )
    }
}
