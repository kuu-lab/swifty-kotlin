
private func runtimeSequenceAppending(
    _ step: @autoclosure () -> SequenceStepKind,
    to seqRaw: Int,
    caller: StaticString
) -> Int {
    guard let seq = runtimeSequenceBox(from: seqRaw) else {
        let sourceElements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: caller)
        let newSeq = RuntimeSequenceBox(steps: [
            .source(elements: sourceElements),
            step(),
        ])
        return registerRuntimeObject(newSeq)
    }
    var newSteps = seq.steps
    newSteps.append(step())
    let newSeq = RuntimeSequenceBox(steps: newSteps, constrainOnceState: seq.constrainOnceState)
    return registerRuntimeObject(newSeq)
}

@_cdecl("kk_sequence_map")
public func kk_sequence_map(_ seqRaw: Int, _ fnPtr: Int, _ closureRaw: Int) -> Int {
    guard let seq = runtimeSequenceBox(from: seqRaw) else {
        let sourceElements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function)
        let mapped = applyMapStep(sourceElements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: nil)
        return registerRuntimeObject(RuntimeListBox(elements: mapped))
    }
    var newSteps = seq.steps
    newSteps.append(.mapStep(fnPtr: fnPtr, closureRaw: closureRaw))
    let newSeq = RuntimeSequenceBox(steps: newSteps, constrainOnceState: seq.constrainOnceState)
    return registerRuntimeObject(newSeq)
}

@_cdecl("kk_sequence_filter")
public func kk_sequence_filter(_ seqRaw: Int, _ fnPtr: Int, _ closureRaw: Int) -> Int {
    guard let seq = runtimeSequenceBox(from: seqRaw) else {
        let sourceElements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function)
        let filtered = applyFilterStep(sourceElements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: nil)
        return registerRuntimeObject(RuntimeListBox(elements: filtered))
    }
    var newSteps = seq.steps
    newSteps.append(.filterStep(fnPtr: fnPtr, closureRaw: closureRaw))
    let newSeq = RuntimeSequenceBox(steps: newSteps, constrainOnceState: seq.constrainOnceState)
    return registerRuntimeObject(newSeq)
}

@_cdecl("kk_sequence_take")
public func kk_sequence_take(_ seqRaw: Int, _ count: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        if count < 0 {
            outThrown?.pointee = runtimeAllocateIllegalArgumentException(
                message: "Requested element count \(count) is less than zero."
            )
            return registerRuntimeObject(RuntimeSequenceBox(steps: [.source(elements: [])]))
        }
        if count == 0 {
            return registerRuntimeObject(RuntimeSequenceBox(steps: [.source(elements: [])]))
        }
        return runtimeSequenceAppending(.takeStep(count: count), to: seqRaw, caller: #function)
    }
}

@_cdecl("kk_sequence_drop")
public func kk_sequence_drop(_ seqRaw: Int, _ count: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        if count < 0 {
            outThrown?.pointee = runtimeAllocateIllegalArgumentException(
                message: "Requested element count \(count) is less than zero."
            )
            return registerRuntimeObject(RuntimeSequenceBox(steps: [.source(elements: [])]))
        }
        if count == 0 {
            return seqRaw
        }
        return runtimeSequenceAppending(.dropStep(count: count), to: seqRaw, caller: #function)
    }
}

public func kk_sequence_distinct(_ seqRaw: Int) -> Int {
    guard let seq = runtimeSequenceBox(from: seqRaw) else {
        let sourceElements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function)
        let newSeq = RuntimeSequenceBox(steps: [
            .source(elements: sourceElements),
            .distinctStep,
        ])
        return registerRuntimeObject(newSeq)
    }
    var newSteps = seq.steps
    newSteps.append(.distinctStep)
    let newSeq = RuntimeSequenceBox(steps: newSteps, constrainOnceState: seq.constrainOnceState)
    return registerRuntimeObject(newSeq)
}

public func kk_sequence_distinctBy(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ : UnsafeMutablePointer<Int>?
) -> Int {
    guard let seq = runtimeSequenceBox(from: seqRaw) else {
        let sourceElements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function)
        let newSeq = RuntimeSequenceBox(steps: [
            .source(elements: sourceElements),
            .distinctByStep(fnPtr: fnPtr, closureRaw: closureRaw),
        ])
        return registerRuntimeObject(newSeq)
    }
    var newSteps = seq.steps
    newSteps.append(.distinctByStep(fnPtr: fnPtr, closureRaw: closureRaw))
    let newSeq = RuntimeSequenceBox(steps: newSteps, constrainOnceState: seq.constrainOnceState)
    return registerRuntimeObject(newSeq)
}

@_cdecl("kk_sequence_takeWhile")
public func kk_sequence_takeWhile(_ seqRaw: Int, _ fnPtr: Int, _ closureRaw: Int) -> Int {
    return runtimeSequenceAppending(.takeWhileStep(fnPtr: fnPtr, closureRaw: closureRaw), to: seqRaw, caller: #function)
}

@_cdecl("kk_sequence_filterNot")
public func kk_sequence_filterNot(_ seqRaw: Int, _ fnPtr: Int, _ closureRaw: Int) -> Int {
    guard let seq = runtimeSequenceBox(from: seqRaw) else {
        let sourceElements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function)
        let filtered = applyFilterNotStep(sourceElements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: nil)
        return registerRuntimeObject(RuntimeListBox(elements: filtered))
    }
    var newSteps = seq.steps
    newSteps.append(.filterNotStep(fnPtr: fnPtr, closureRaw: closureRaw))
    let newSeq = RuntimeSequenceBox(steps: newSteps, constrainOnceState: seq.constrainOnceState)
    return registerRuntimeObject(newSeq)
}

@_cdecl("kk_sequence_dropWhile")
public func kk_sequence_dropWhile(_ seqRaw: Int, _ fnPtr: Int, _ closureRaw: Int) -> Int {
    return runtimeSequenceAppending(.dropWhileStep(fnPtr: fnPtr, closureRaw: closureRaw), to: seqRaw, caller: #function)
}


@_cdecl("kk_sequence_mapNotNull")
public func kk_sequence_mapNotNull(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        return runtimeSequenceAppending(.mapNotNullStep(fnPtr: fnPtr, closureRaw: closureRaw), to: seqRaw, caller: #function)
    }
}

@_cdecl("kk_sequence_firstNotNullOf")
public func kk_sequence_firstNotNullOf(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var found = false
        var result = runtimeNullSentinelInt
        let visit: (Int) -> Bool = { elem in
            var thrown = 0
            let transformed = lambda(closureRaw, elem, &thrown)
            if thrown != 0 {
                outThrown?.pointee = thrown
                return false
            }
            if let normalized = runtimeMapNotNullResultValue(transformed) {
                result = normalized
                found = true
                return false
            }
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

        if let outThrown, outThrown.pointee != 0 {
            return handleCollectionLambdaThrow(outThrown.pointee, outThrown)
        }
        if !found {
            return handleCollectionLambdaThrow(runtimeAllocateNoSuchElementException(message: kSequenceNoNonNullTransformResult), outThrown)
        }
        return result
    }
}

@_cdecl("kk_sequence_firstNotNullOfOrNull")
public func kk_sequence_firstNotNullOfOrNull(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var result = runtimeNullSentinelInt
        let visit: (Int) -> Bool = { elem in
            var thrown = 0
            let transformed = lambda(closureRaw, elem, &thrown)
            if thrown != 0 {
                outThrown?.pointee = thrown
                return false
            }
            if let normalized = runtimeMapNotNullResultValue(transformed) {
                result = normalized
                return false
            }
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

        if let outThrown, outThrown.pointee != 0 {
            return handleCollectionLambdaThrow(outThrown.pointee, outThrown)
        }
        return result
    }
}

@_cdecl("kk_sequence_filterNotNull")
public func kk_sequence_filterNotNull(_ seqRaw: Int) -> Int {
    return runtimeSequenceAppending(.filterNotNullStep, to: seqRaw, caller: #function)
}

@_cdecl("kk_sequence_requireNoNulls")
public func kk_sequence_requireNoNulls(_ seqRaw: Int) -> Int {
    return runtimeSequenceAppending(.requireNoNullsStep, to: seqRaw, caller: #function)
}

@_cdecl("kk_sequence_mapIndexed")
public func kk_sequence_mapIndexed(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        return runtimeSequenceAppending(.mapIndexedStep(fnPtr: fnPtr, closureRaw: closureRaw), to: seqRaw, caller: #function)
    }
}

@_cdecl("kk_sequence_mapIndexedNotNull")
public func kk_sequence_mapIndexedNotNull(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        return runtimeSequenceAppending(.mapIndexedNotNullStep(fnPtr: fnPtr, closureRaw: closureRaw), to: seqRaw, caller: #function)
    }
}

@_cdecl("kk_sequence_filterIndexed")
public func kk_sequence_filterIndexed(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        return runtimeSequenceAppending(.filterIndexedStep(fnPtr: fnPtr, closureRaw: closureRaw), to: seqRaw, caller: #function)
    }
}

@_cdecl("kk_sequence_onEachIndexed")
public func kk_sequence_onEachIndexed(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        return runtimeSequenceAppending(.onEachIndexedStep(fnPtr: fnPtr, closureRaw: closureRaw), to: seqRaw, caller: #function)
    }
}

@_cdecl("kk_sequence_withIndex")
public func kk_sequence_withIndex(_ seqRaw: Int) -> Int {
    return runtimeSequenceAppending(.withIndexStep, to: seqRaw, caller: #function)
}



public func kk_sequence_zipWithNextTransform(_ seqRaw: Int, _ fnPtr: Int, _ closureRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let elements: [Int]
    if let seq = runtimeSequenceBox(from: seqRaw) {
        elements = evaluateSequence(seq, outThrown: outThrown)
        if let outThrown, outThrown.pointee != 0 {
            return 0
        }
    } else {
        elements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function)
    }
    guard elements.count >= 2 else {
        return registerRuntimeObject(RuntimeListBox(elements: []))
    }
    var results: [Int] = []
    results.reserveCapacity(elements.count - 1)
    for i in 0 ..< elements.count - 1 {
        var thrown = 0
        let result = runtimeInvokeCollectionLambda2(fnPtr: fnPtr, closureRaw: closureRaw, lhs: elements[i], rhs: elements[i + 1], outThrown: &thrown)
        if thrown != 0 {
            if let outThrown = outThrown {
                outThrown.pointee = thrown
            }
            return 0
        }
        results.append(maybeUnbox(result))
    }
    return registerRuntimeObject(RuntimeListBox(elements: results))
}

@_cdecl("kk_sequence_flatMap")
public func kk_sequence_flatMap(_ seqRaw: Int, _ fnPtr: Int, _ closureRaw: Int) -> Int {
    return runtimeSequenceAppending(.flatMapStep(fnPtr: fnPtr, closureRaw: closureRaw), to: seqRaw, caller: #function)
}

@_cdecl("kk_sequence_flatMapIndexed")
public func kk_sequence_flatMapIndexed(_ seqRaw: Int, _ fnPtr: Int, _ closureRaw: Int) -> Int {
    return runtimeSequenceAppending(.flatMapIndexedStep(fnPtr: fnPtr, closureRaw: closureRaw), to: seqRaw, caller: #function)
}

@_cdecl("kk_sequence_to_list")
public func kk_sequence_to_list(_ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        // The typed materialization is not yet owned by a registered list
        // while source callbacks may run arbitrary code and collect.
        var valueRoots: [RuntimeGCRootedValue] = []
        defer { withExtendedLifetime(valueRoots) {} }
        var sourceShape: RuntimeSourceSequenceListShape?
        guard let values = runtimeSequenceSourceValuesOrThrow(
            from: seqRaw,
            caller: #function,
            outThrown: outThrown,
            retainSourceValue: { value in
                if let raw = value.childReferenceRawValue,
                   runtimeRawMayBeManagedReference(raw) {
                    valueRoots.append(RuntimeGCRootedValue(raw))
                }
            },
            publicListShape: { sourceShape = $0 }
        ) else {
            return runtimeNullSentinelInt
        }
        switch sourceShape {
        case .empty:
            return kk_emptyList()
        case .singleton:
            // Keep the typed value (e.g. Char) rather than round-tripping
            // through the raw singleton factory ABI.
            let list = RuntimeListBox(values: values)
            list.freeze()
            return registerRuntimeObject(list, typeID: singletonListRuntimeTypeID)
        case .arrayList:
            return registerRuntimeObject(RuntimeListBox(values: values), typeID: arrayListRuntimeTypeID)
        case nil:
            // Other boxed compatibility sources retain their existing path.
            return registerRuntimeObject(RuntimeListBox(values: values))
        }
    }
}


private func runtimeSequenceSortedByDirection(_ seqRaw: Int, descending: Bool, caller: StaticString) -> Int {
    let elements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: caller)
    let sorted = elements.enumerated().sorted { lhs, rhs in
        let comparison = runtimeCompareValues(lhs.element, rhs.element)
        if comparison != 0 {
            return descending ? comparison > 0 : comparison < 0
        }
        return lhs.offset < rhs.offset
    }.map(\.element)
    let seq = RuntimeSequenceBox(steps: [.source(elements: sorted)])
    return registerRuntimeObject(seq)
}

private func runtimeSequenceSortedByKeyDirection(
    _ seqRaw: Int, _ fnPtr: Int, _ closureRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?,
    descending: Bool, caller: StaticString
) -> Int {
    let elements = runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: caller)
    let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
    var elems: [Int] = []
    var keys: [Int] = []
    elems.reserveCapacity(elements.count)
    keys.reserveCapacity(elements.count)
    for elem in elements {
        var thrown = 0
        let key = lambda(closureRaw, elem, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            return registerRuntimeObject(RuntimeSequenceBox(steps: [.source(elements: [])]))
        }
        elems.append(elem)
        keys.append(maybeUnbox(key))
    }
    let sorted = elems.indices.sorted { lhs, rhs in
        let comparison = runtimeCompareValues(keys[lhs], keys[rhs])
        if comparison != 0 {
            return descending ? comparison > 0 : comparison < 0
        }
        return lhs < rhs
    }
    let seq = RuntimeSequenceBox(steps: [.source(elements: sorted.map { elems[$0] })])
    return registerRuntimeObject(seq)
}

@_cdecl("kk_sequence_sorted")
public func kk_sequence_sorted(_ seqRaw: Int) -> Int {
    runtimeSequenceSortedByDirection(seqRaw, descending: false, caller: #function)
}

@_cdecl("kk_sequence_sortedBy")
public func kk_sequence_sortedBy(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        return runtimeSequenceSortedByKeyDirection(seqRaw, fnPtr, closureRaw, outThrown, descending: false, caller: #function)
    }
}

@_cdecl("kk_sequence_sortedByDescending")
public func kk_sequence_sortedByDescending(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        return runtimeSequenceSortedByKeyDirection(seqRaw, fnPtr, closureRaw, outThrown, descending: true, caller: #function)
    }
}

@_cdecl("kk_sequence_sortedDescending")
public func kk_sequence_sortedDescending(_ seqRaw: Int) -> Int {
    runtimeSequenceSortedByDirection(seqRaw, descending: true, caller: #function)
}


@_cdecl("kk_sequence_shuffled")
public func kk_sequence_shuffled(_ seqRaw: Int) -> Int {
    return runtimeSequenceAppending(.shuffledStep(randomRaw: nil), to: seqRaw, caller: #function)
}

@_cdecl("kk_sequence_shuffled_random")
public func kk_sequence_shuffled_random(_ seqRaw: Int, _ randomRaw: Int) -> Int {
    return runtimeSequenceAppending(.shuffledStep(randomRaw: randomRaw), to: seqRaw, caller: #function)
}
