
func runtimeSequenceBox(from rawValue: Int) -> RuntimeSequenceBox? {
    resolveRuntimeHandle(rawValue, as: RuntimeSequenceBox.self)
}

func runtimeSequenceBuilderBox(from rawValue: Int) -> RuntimeSequenceBuilderBox? {
    resolveRuntimeHandle(rawValue, as: RuntimeSequenceBuilderBox.self)
}

private let runtimeSequenceInterfaceTypeID: Int64 = runtimeStableNominalTypeID(fqName: "kotlin.sequences.Sequence")
private let runtimeIteratorInterfaceTypeID: Int64 = runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterator")

final class RuntimeSequenceIteratorBox {
    let seq: RuntimeSequenceBox
    fileprivate var elements: [Int] = []
    fileprivate var index: Int = 0
    fileprivate var materialized: Bool = false
    private var flatMapCursor: RuntimeSequenceFlatMapIteratorCursor?
    fileprivate var pullCursor: RuntimeSequencePullIteratorCursor?
    private var directDelegated: RuntimeSequenceSourceIterator?
    private var delegatedIteratorRaw: Int?

    var delegatedSourceReferences: [Int] {
        seq.delegatedSourceReferences + (delegatedIteratorRaw.map { [$0] } ?? [])
    }

    init(seq: RuntimeSequenceBox, outThrown: UnsafeMutablePointer<Int>? = nil) {
        self.seq = seq
        // A trailing transform or a different source still uses its existing evaluator.
        if seq.steps.count == 2,
           case let .source(elements) = seq.steps[0],
           case let .flatMapStep(fnPtr, closureRaw) = seq.steps[1]
        {
            flatMapCursor = RuntimeSequenceFlatMapIteratorCursor(
                seq: seq, elements: elements, fnPtr: fnPtr, closureRaw: closureRaw
            )
            return
        }
        if let firstStep = seq.steps.first {
            switch firstStep {
            case let .generator(seed, fnPtr, closureRaw):
                pullCursor = RuntimeSequencePullIteratorCursor(
                    seq: seq,
                    source: .seeded(seed: seed, fnPtr: fnPtr, closureRaw: closureRaw)
                )
            case let .nullableGenerator(fnPtr, closureRaw):
                pullCursor = RuntimeSequencePullIteratorCursor(
                    seq: seq,
                    source: .nullable(fnPtr: fnPtr, closureRaw: closureRaw)
                )
            case let .lazyBuilder(coroutine):
                pullCursor = RuntimeSequencePullIteratorCursor(
                    seq: seq,
                    source: .builder(coroutine.freshIterator())
                )
            case let .pullSource(produce):
                pullCursor = RuntimeSequencePullIteratorCursor(
                    seq: seq,
                    source: .pull(produce: produce)
                )
            case let .delegatedSource(raw):
                guard let source = RuntimeSequenceSourceIterator.make(from: raw, outThrown: outThrown) else {
                    return
                }
                delegatedIteratorRaw = source.runtimeIteratorRaw
                if seq.steps.count == 1 {
                    directDelegated = source
                } else {
                    pullCursor = RuntimeSequencePullIteratorCursor(seq: seq, source: .delegated(source))
                }
            case .concatSource, .minusSource:
                pullCursor = RuntimeSequencePullIteratorCursor(
                    seq: seq,
                    source: .composite(RuntimeSequenceCompositeSourceCursor(step: firstStep))
                )
            default:
                break
            }
        }
    }

    func materialize(outThrown: UnsafeMutablePointer<Int>?) {
        guard !materialized else { return }
        guard pullCursor == nil else { return }
        elements = evaluateSequence(seq, outThrown: outThrown, markConsumption: true)
        materialized = true
    }

    func hasNext(outThrown: UnsafeMutablePointer<Int>?) -> Bool {
        if let directDelegated {
            return directDelegated.hasNext(outThrown: outThrown)
        }
        if let pullCursor {
            return pullCursor.hasNext(outThrown: outThrown)
        }
        if let flatMapCursor {
            return flatMapCursor.hasNext(outThrown: outThrown)
        }
        materialize(outThrown: outThrown)
        return index < elements.count
    }

    func next(outThrown: UnsafeMutablePointer<Int>?) -> Int {
        if let directDelegated {
            // The actual source iterator owns exhaustion and exceptions. Do
            // not add a hasNext probe or prefetch for the untransformed view.
            return directDelegated.nextReady(outThrown: outThrown)
        }
        if let pullCursor {
            return pullCursor.next(outThrown: outThrown)
        }
        if let flatMapCursor {
            return flatMapCursor.next(outThrown: outThrown)
        }
        materialize(outThrown: outThrown)
        if (outThrown?.pointee ?? 0) != 0 { return 0 }
        guard index < elements.count else { return runtimeThrowIteratorExhausted(outThrown) }
        let value = elements[index]
        index += 1
        return value
    }
}

private final class RuntimeSequenceFlatMapIteratorCursor {
    private let seq: RuntimeSequenceBox
    private let elements: [Int]
    private let transform: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int
    private let closureRaw: Int
    private var index = 0
    private var inner: RuntimeSequenceSourceIterator?
    private var started = false
    private var exhausted = false

    init(seq: RuntimeSequenceBox, elements: [Int], fnPtr: Int, closureRaw: Int) {
        self.seq = seq
        self.elements = elements
        transform = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        self.closureRaw = closureRaw
    }

    func hasNext(outThrown: UnsafeMutablePointer<Int>?) -> Bool {
        guard !exhausted else { return false }
        if !started {
            started = true
            guard runtimeSequenceBeginTraversal(seq, outThrown: outThrown) else {
                exhausted = true
                return false
            }
        }

        while true {
            if let inner, inner.hasNext(outThrown: outThrown) {
                return true
            }
            if (outThrown?.pointee ?? 0) != 0 { return false }
            inner = nil
            guard index < elements.count else {
                exhausted = true
                return false
            }
            let value = elements[index]
            index += 1
            var thrown = 0
            let raw = transform(closureRaw, value, &thrown)
            if thrown != 0 {
                outThrown?.pointee = thrown
                return false
            }
            inner = RuntimeSequenceSourceIterator.make(from: raw, outThrown: outThrown)
            if (outThrown?.pointee ?? 0) != 0 { return false }
        }
    }

    func next(outThrown: UnsafeMutablePointer<Int>?) -> Int {
        let hasElement = hasNext(outThrown: outThrown)
        if (outThrown?.pointee ?? 0) != 0 { return 0 }
        guard hasElement, let inner else { return runtimeThrowIteratorExhausted(outThrown) }
        return inner.nextReady(outThrown: outThrown)
    }
}

fileprivate final class RuntimeSequencePullIteratorCursor {
    fileprivate enum Source {
        case seeded(seed: Int, fnPtr: Int, closureRaw: Int)
        case nullable(fnPtr: Int, closureRaw: Int)
        case builder(RuntimeSequenceCoroutine)
        case pull(produce: () -> Int?)
        case composite(RuntimeSequenceCompositeSourceCursor)
        case delegated(RuntimeSequenceSourceIterator)
    }

    private let seq: RuntimeSequenceBox
    private let source: Source
    private let transformSteps: [SequenceStepKind]
    private let state = SequenceTraversalState()
    private var seededPending = true
    private var current: Int?
    private var bufferedElements: [Int] = []
    private var bufferedIndex = 0
    private var exhausted = false
    private var builderFailed = false
    private var started = false

    init(seq: RuntimeSequenceBox, source: Source) {
        self.seq = seq
        self.source = source
        transformSteps = seq.steps.filter {
            switch $0 {
            case .source, .valueSource, .stringSource, .builder, .generator, .nullableGenerator, .lazyBuilder, .pullSource,
                 .delegatedSource, .concatSource, .minusSource:
                false
            default:
                true
            }
        }
    }

    func hasNext(outThrown: UnsafeMutablePointer<Int>?) -> Bool {
        if builderFailed {
            outThrown?.pointee = runtimeAllocateIllegalStateException(message: "Iterator has failed.")
            return false
        }
        if bufferedIndex < bufferedElements.count { return true }
        guard !exhausted else { return false }
        if !started {
            started = true
            guard runtimeSequenceBeginTraversal(seq, outThrown: outThrown) else {
                exhausted = true
                return false
            }
        }

        while bufferedIndex >= bufferedElements.count, !exhausted, !state.stop {
            bufferedElements.removeAll(keepingCapacity: true)
            bufferedIndex = 0
            guard let element = nextSourceElement(outThrown: outThrown) else {
                if (outThrown?.pointee ?? 0) != 0 { return false }
                exhausted = true
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: { [weak self] value in
                        self?.bufferedElements.append(value)
                        return true
                    }
                )
                break
            }
            runtimeSequenceTransformElement(
                element,
                steps: transformSteps,
                stepIndex: 0,
                state: state,
                outThrown: outThrown,
                yield: { [weak self] value in
                    self?.bufferedElements.append(value)
                    return true
                }
            )
            if (outThrown?.pointee ?? 0) != 0 {
                exhausted = true
                return false
            }
        }
        return bufferedIndex < bufferedElements.count
    }

    func next(outThrown: UnsafeMutablePointer<Int>?) -> Int {
        let hasElement = hasNext(outThrown: outThrown)
        if (outThrown?.pointee ?? 0) != 0 { return 0 }
        guard hasElement, bufferedIndex < bufferedElements.count else {
            return runtimeThrowIteratorExhausted(outThrown)
        }
        let value = bufferedElements[bufferedIndex]
        bufferedIndex += 1
        return value
    }

    private func nextSourceElement(outThrown: UnsafeMutablePointer<Int>?) -> Int? {
        switch source {
        case let .builder(coroutine):
            var thrown = 0
            let next = coroutine.nextElement(outThrown: &thrown)
            if thrown != 0 {
                builderFailed = true
                outThrown?.pointee = thrown
                return nil
            }
            switch next {
            case let .value(value): return value
            case .done: return nil
            }
        case let .seeded(seed, fnPtr, closureRaw):
            if seededPending {
                seededPending = false
                current = seed
                return seed
            }
            guard let previous = current else {
                exhausted = true
                return nil
            }
            let nextFn = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var thrown = 0
            let nextValue = nextFn(closureRaw, previous, &thrown)
            if thrown != 0 {
                outThrown?.pointee = thrown
                return nil
            }
            guard nextValue != runtimeNullSentinelInt else {
                exhausted = true
                return nil
            }
            current = nextValue
            return nextValue
        case let .nullable(fnPtr, closureRaw):
            let nextFn = unsafeBitCast(fnPtr, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var thrown = 0
            let nextValue = nextFn(closureRaw, &thrown)
            if thrown != 0 {
                outThrown?.pointee = thrown
                return nil
            }
            guard nextValue != runtimeNullSentinelInt else {
                exhausted = true
                return nil
            }
            return nextValue
        case let .pull(produce):
            guard let nextValue = produce() else {
                exhausted = true
                return nil
            }
            return nextValue
        case let .composite(cursor):
            return cursor.next(outThrown: outThrown)
        case let .delegated(iterator):
            return iterator.next(outThrown: outThrown)
        }
    }
}

fileprivate final class RuntimeSequenceCompositeSourceCursor {
    private enum Operation {
        case concat(lhsRaw: Int, rhsRaw: Int)
        case minus(sourceRaw: Int, element: Int)
    }

    private let operation: Operation
    private var lhsCursor: RuntimeSequenceSourceIterator?
    private var rhsCursor: RuntimeSequenceSourceIterator?
    private var sourceCursor: RuntimeSequenceSourceIterator?
    private var lhsStarted = false
    private var rhsStarted = false
    private var sourceStarted = false
    private var lhsExhausted = false
    private var removedFirstMatch = false

    init(step: SequenceStepKind) {
        switch step {
        case let .concatSource(lhsRaw, rhsRaw):
            operation = .concat(lhsRaw: lhsRaw, rhsRaw: rhsRaw)
        case let .minusSource(sourceRaw, element):
            operation = .minus(sourceRaw: sourceRaw, element: element)
        default:
            fatalError("RuntimeSequenceCompositeSourceCursor requires a composite source step")
        }
    }

    func next(outThrown: UnsafeMutablePointer<Int>?) -> Int? {
        switch operation {
        case let .concat(lhsRaw, rhsRaw):
            if !lhsStarted {
                lhsStarted = true
                lhsCursor = RuntimeSequenceSourceIterator.make(from: lhsRaw, outThrown: outThrown)
                if (outThrown?.pointee ?? 0) != 0 { return nil }
            }
            if !lhsExhausted {
                if let element = lhsCursor?.next(outThrown: outThrown) {
                    return element
                }
                if (outThrown?.pointee ?? 0) != 0 { return nil }
                lhsExhausted = true
            }
            if !rhsStarted {
                rhsStarted = true
                rhsCursor = RuntimeSequenceSourceIterator.make(from: rhsRaw, outThrown: outThrown)
                if (outThrown?.pointee ?? 0) != 0 { return nil }
            }
            return rhsCursor?.next(outThrown: outThrown)
        case let .minus(sourceRaw, element):
            if !sourceStarted {
                sourceStarted = true
                sourceCursor = RuntimeSequenceSourceIterator.make(from: sourceRaw, outThrown: outThrown)
                if (outThrown?.pointee ?? 0) != 0 { return nil }
            }
            while let value = sourceCursor?.next(outThrown: outThrown) {
                if !removedFirstMatch && runtimeLookupValuesEqual(value, element) {
                    removedFirstMatch = true
                    continue
                }
                return value
            }
            return nil
        }
    }
}

fileprivate final class RuntimeSequenceSourceIterator {
    private enum Source {
        case sequence(RuntimeSequenceIteratorBox)
        case elements([Int])
        case array(RuntimeArrayBox, root: RuntimeGCRootedValue, count: Int)
        // A private cursor may outlive the temporary handoff from iterator().
        // Its owned root follows the Swift cursor's lifetime even when the
        // cursor is nested in a composite or flatMap iterator.
        case runtimeIterator(RuntimeGCRootedValue)
    }

    private let source: Source
    private var index = 0

    private init(source: Source) {
        self.source = source
    }

    var runtimeIteratorRaw: Int? {
        if case let .runtimeIterator(root) = source { return root.value }
        return nil
    }

    static func make(from rawValue: Int, outThrown: UnsafeMutablePointer<Int>?) -> RuntimeSequenceSourceIterator? {
        if let seq = runtimeSequenceBox(from: rawValue) {
            let iteratorSource: RuntimeSequenceBox
            if case .delegatedSource? = seq.steps.first {
                // Composite/nested sequence acquisition must claim a delegated
                // one-shot source before asking its underlying iterator.
                guard runtimeSequenceBeginTraversal(seq, outThrown: outThrown) else { return nil }
                iteratorSource = RuntimeSequenceBox(steps: seq.steps)
            } else {
                iteratorSource = seq
            }
            let iterator = RuntimeSequenceIteratorBox(seq: iteratorSource, outThrown: outThrown)
            guard (outThrown?.pointee ?? 0) == 0 else { return nil }
            return RuntimeSequenceSourceIterator(source: .sequence(iterator))
        }
        if let list = runtimeListBox(from: rawValue) {
            return RuntimeSequenceSourceIterator(source: .elements(list.elements))
        }
        if let set = runtimeSetBox(from: rawValue) {
            return RuntimeSequenceSourceIterator(source: .elements(set.elements))
        }
        if let range = runtimeRangeBox(from: rawValue) {
            return RuntimeSequenceSourceIterator(source: .elements(runtimeRangeIterableElements(range)))
        }
        if let array = runtimeArrayBoxExcludingObjects(from: rawValue) {
            return RuntimeSequenceSourceIterator(
                source: .array(array, root: RuntimeGCRootedValue(rawValue), count: array.count)
            )
        }
        if runtimeObjectBox(from: rawValue) != nil {
            let iteratorFnPtr = kk_itable_lookup_dynamic(rawValue, Int(runtimeSequenceInterfaceTypeID), 0)
            guard iteratorFnPtr != 0 else {
                fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: sequence plus/minus received a non-Sequence object")
            }
            let iteratorFn = unsafeBitCast(
                iteratorFnPtr,
                to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self
            )
            var thrown = 0
            let iteratorRaw = iteratorFn(rawValue, &thrown)
            if thrown != 0 {
                if let outThrown {
                    outThrown.pointee = thrown
                } else {
                    fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: sequence iterator() threw while evaluating plus/minus")
                }
                return nil
            }
            return RuntimeSequenceSourceIterator(source: .runtimeIterator(RuntimeGCRootedValue(iteratorRaw)))
        }
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: sequence plus/minus received an invalid source handle")
    }

    func next(outThrown: UnsafeMutablePointer<Int>?) -> Int? {
        switch source {
        case let .sequence(iterator):
            guard iterator.hasNext(outThrown: outThrown) else { return nil }
            if (outThrown?.pointee ?? 0) != 0 { return nil }
            let element = iterator.next(outThrown: outThrown)
            if (outThrown?.pointee ?? 0) != 0 { return nil }
            return element
        case let .elements(elements):
            guard index < elements.count else { return nil }
            let element = elements[index]
            index += 1
            return element
        case let .array(array, _, count):
            guard index < count else { return nil }
            let element = array[index]
            index += 1
            return element
        case let .runtimeIterator(root):
            let iteratorRaw = root.value
            let hasNext = runtimeIteratorMethodCall(iteratorRaw, methodSlot: 0, outThrown: outThrown)
            if (outThrown?.pointee ?? 0) != 0 || hasNext == 0 { return nil }
            let element = runtimeIteratorMethodCall(iteratorRaw, methodSlot: 1, outThrown: outThrown)
            if (outThrown?.pointee ?? 0) != 0 { return nil }
            return element
        }
    }

    func hasNext(outThrown: UnsafeMutablePointer<Int>?) -> Bool {
        switch source {
        case let .sequence(iterator):
            return iterator.hasNext(outThrown: outThrown)
        case let .elements(elements):
            return index < elements.count
        case let .array(_, _, count):
            return index < count
        case let .runtimeIterator(root):
            let iteratorRaw = root.value
            return runtimeIteratorMethodCall(iteratorRaw, methodSlot: 0, outThrown: outThrown) != 0
        }
    }

    func nextReady(outThrown: UnsafeMutablePointer<Int>?) -> Int {
        switch source {
        case let .sequence(iterator):
            return iterator.next(outThrown: outThrown)
        case let .elements(elements):
            let value = elements[index]
            index += 1
            return value
        case let .array(array, _, _):
            let value = array[index]
            index += 1
            return value
        case let .runtimeIterator(root):
            let iteratorRaw = root.value
            return runtimeIteratorMethodCall(iteratorRaw, methodSlot: 1, outThrown: outThrown)
        }
    }

}

func runtimeSequenceIteratorBox(from rawValue: Int) -> RuntimeSequenceIteratorBox? {
    resolveRuntimeHandle(rawValue, as: RuntimeSequenceIteratorBox.self)
}


private func runtimeIteratorMethodCall(
    _ iterRaw: Int,
    methodSlot: Int,
    outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    let fnPtr = kk_itable_lookup_dynamic(iterRaw, Int(runtimeIteratorInterfaceTypeID), methodSlot)
    guard fnPtr != 0 else {
        return 0
    }
    let fn = unsafeBitCast(
        fnPtr,
        to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self
    )
    return fn(iterRaw, outThrown)
}

func runtimeHasSourceSequenceIterator(_ rawValue: Int) -> Bool {
    runtimeObjectBox(from: rawValue) != nil
        && kk_itable_lookup_dynamic(rawValue, Int(runtimeSequenceInterfaceTypeID), 0) != 0
}

func runtimeTraverseSourceSequenceObject(
    _ rawValue: Int,
    outThrown: UnsafeMutablePointer<Int>?,
    iterator: ((Int) -> Void)? = nil,
    yield: (Int) -> Bool
) -> Bool {
    let iteratorFnPtr = kk_itable_lookup_dynamic(rawValue, Int(runtimeSequenceInterfaceTypeID), 0)
    guard iteratorFnPtr != 0 else {
        return false
    }
    let iteratorFn = unsafeBitCast(
        iteratorFnPtr,
        to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self
    )
    var thrown: Int = 0
    let iterRaw = iteratorFn(rawValue, &thrown)
    iterator?(iterRaw)
    if thrown != 0 {
        if let outThrown {
            outThrown.pointee = thrown
        } else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: source Sequence iterator() threw an exception")
        }
        return true
    }
    while true {
        var hasNextThrown: Int = 0
        let hasNext = runtimeIteratorMethodCall(iterRaw, methodSlot: 0, outThrown: &hasNextThrown)
        if hasNextThrown != 0 {
            if let outThrown {
                outThrown.pointee = hasNextThrown
            } else {
                fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: source Sequence Iterator.hasNext() threw an exception")
            }
            return true
        }
        if hasNext == 0 { break }
        var nextThrown: Int = 0
        let element = runtimeIteratorMethodCall(iterRaw, methodSlot: 1, outThrown: &nextThrown)
        if nextThrown != 0 {
            if let outThrown {
                outThrown.pointee = nextThrown
            } else {
                fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: source Sequence Iterator.next() threw an exception")
            }
            return true
        }
        if !yield(element) { break }
    }
    return true
}

private func runtimeObjectBox(from rawValue: Int) -> RuntimeObjectBox? {
    resolveRuntimeHandle(rawValue, as: RuntimeObjectBox.self)
}

func runtimeArrayBoxExcludingObjects(from rawValue: Int) -> RuntimeArrayBox? {
    guard let array = runtimeArrayBox(from: rawValue),
          type(of: array) == RuntimeArrayBox.self
    else {
        return nil
    }
    return array
}

func runtimeSequenceSourceElements(from rawValue: Int) -> [Int]? {
    if let seq = runtimeSequenceBox(from: rawValue) {
        return evaluateSequence(seq)
    }
    if let list = runtimeListBox(from: rawValue) {
        return list.elements
    }
    if let set = runtimeSetBox(from: rawValue) {
        return set.elements
    }
    if let range = runtimeRangeBox(from: rawValue) {
        return runtimeRangeIterableElements(range)
    }
    if runtimeObjectBox(from: rawValue) != nil {
        var elements: [Int] = []
        if runtimeTraverseSourceSequenceObject(rawValue, outThrown: nil, yield: { elem in
            elements.append(elem)
            return true
        }) {
            return elements
        }
        return nil
    }
    if let array = runtimeArrayBoxExcludingObjects(from: rawValue) {
        return array.elements
    }
    return nil
}

func runtimeSequenceSourceValues(from rawValue: Int) -> [RuntimeValue]? {
    if let seq = runtimeSequenceBox(from: rawValue) {
        return evaluateSequenceValues(seq)
    }
    if let list = runtimeListBox(from: rawValue) {
        return list.values
    }
    if let set = runtimeSetBox(from: rawValue) {
        return set.values
    }
    if let range = runtimeRangeBox(from: rawValue) {
        return runtimeRangeIterableElements(range).map { RuntimeValue(raw: $0) }
    }
    if runtimeObjectBox(from: rawValue) != nil {
        var values: [RuntimeValue] = []
        var iteratorRaw = 0
        if runtimeTraverseSourceSequenceObject(
            rawValue,
            outThrown: nil,
            iterator: { iteratorRaw = $0 },
            yield: { elem in
                values.append(runtimeSourceIteratorValue(elem, iteratorRaw: iteratorRaw))
                return true
            }
        ) {
            return values
        }
        return nil
    }
    if let array = runtimeArrayBoxExcludingObjects(from: rawValue) {
        return array.values
    }
    return nil
}

func runtimeSequenceSourceElementsOrThrow(
    from rawValue: Int,
    caller: StaticString,
    outThrown: UnsafeMutablePointer<Int>?
) -> [Int]? {
    if let seq = runtimeSequenceBox(from: rawValue) {
        let elements = evaluateSequence(seq, outThrown: outThrown)
        if let outThrown, outThrown.pointee != 0 {
            return nil
        }
        return elements
    }
    if let list = runtimeListBox(from: rawValue) {
        return list.elements
    }
    if let set = runtimeSetBox(from: rawValue) {
        return set.elements
    }
    if let range = runtimeRangeBox(from: rawValue) {
        return runtimeRangeIterableElements(range)
    }
    if runtimeObjectBox(from: rawValue) != nil {
        var elements: [Int] = []
        if runtimeTraverseSourceSequenceObject(rawValue, outThrown: outThrown, yield: { elem in
            elements.append(elem)
            return true
        }) {
            return elements
        }
    }
    if let array = runtimeArrayBoxExcludingObjects(from: rawValue) {
        return array.elements
    }
    fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: \(caller) received invalid sequence handle")
}

func runtimeSequenceSourceValuesOrThrow(
    from rawValue: Int,
    caller: StaticString,
    outThrown: UnsafeMutablePointer<Int>?
) -> [RuntimeValue]? {
    if let seq = runtimeSequenceBox(from: rawValue) {
        let values = evaluateSequenceValues(seq, outThrown: outThrown)
        if let outThrown, outThrown.pointee != 0 {
            return nil
        }
        return values
    }
    if let list = runtimeListBox(from: rawValue) {
        return list.values
    }
    if let set = runtimeSetBox(from: rawValue) {
        return set.values
    }
    if let range = runtimeRangeBox(from: rawValue) {
        return runtimeRangeIterableElements(range).map { RuntimeValue(raw: $0) }
    }
    if runtimeObjectBox(from: rawValue) != nil {
        var values: [RuntimeValue] = []
        var iteratorRaw = 0
        if runtimeTraverseSourceSequenceObject(
            rawValue,
            outThrown: outThrown,
            iterator: { iteratorRaw = $0 },
            yield: { elem in
                values.append(runtimeSourceIteratorValue(elem, iteratorRaw: iteratorRaw))
                return true
            }
        ) {
            if let outThrown, outThrown.pointee != 0 { return nil }
            return values
        }
    }
    if let array = runtimeArrayBoxExcludingObjects(from: rawValue) {
        return array.values
    }
    fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: \(caller) received invalid sequence handle")
}

func runtimeSequenceSourceElementsOrPanic(from rawValue: Int, caller: StaticString) -> [Int] {
    if let elements = runtimeSequenceSourceElements(from: rawValue) {
        return elements
    }
    fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: \(caller) received invalid sequence handle")
}

func runtimeSequenceSourceValuesOrPanic(from rawValue: Int, caller: StaticString) -> [RuntimeValue] {
    if let values = runtimeSequenceSourceValues(from: rawValue) {
        return values
    }
    fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: \(caller) received invalid sequence handle")
}

final class SequenceTraversalState {
    var stop = false
    var stopByDownstream = false
    var takeCounts: [Int: Int] = [:]
    var dropCounts: [Int: Int] = [:]
    var distinctSeen: [Int: Set<RuntimeElementKey>] = [:]
    var distinctBySeen: [Int: Set<RuntimeElementKey>] = [:]
    var chunkedBuffers: [Int: [Int]] = [:]
}


let kEmptySequenceNoSuchElement = "Sequence is empty."
let kSequenceNoNonNullTransformResult = "No element of the sequence was transformed to a non-null value."
let kEmptySequenceCannotReduce = "Empty sequence can't be reduced."
private let kSequenceConstrainedOnceConsumed = "This sequence can be consumed only once."
private let kSequenceRequireNoNullsFoundNull = "null element found in sequence."

private func runtimeSequenceBeginTraversal(
    _ seq: RuntimeSequenceBox,
    outThrown: UnsafeMutablePointer<Int>?
) -> Bool {
    guard let state = seq.constrainOnceState else {
        return true
    }
    if !state.claim() {
        if let outThrown {
            outThrown.pointee = runtimeAllocateIllegalStateException(message: kSequenceConstrainedOnceConsumed)
            return false
        }
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: IllegalStateException: \(kSequenceConstrainedOnceConsumed)")
    }
    return true
}

private func runtimeSequenceTransformElement(
    _ element: Int,
    steps: [SequenceStepKind],
    stepIndex: Int,
    state: SequenceTraversalState,
    outThrown: UnsafeMutablePointer<Int>?,
    yield: @escaping (Int) -> Bool
) {
    if state.stop { return }
    if stepIndex >= steps.count {
        state.stop = !yield(element)
        state.stopByDownstream = state.stop
        return
    }

    switch steps[stepIndex] {
    case let .mapStep(fnPtr, closureRaw):
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        let mapped = lambda(closureRaw, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        runtimeSequenceTransformElement(
            mapped,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case let .filterStep(fnPtr, closureRaw):
        let predicate = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        let predicateResult = predicate(closureRaw, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        if runtimeCollectionBool(predicateResult) {
            runtimeSequenceTransformElement(
                element,
                steps: steps,
                stepIndex: stepIndex + 1,
                state: state,
                outThrown: outThrown,
                yield: yield
            )
        }
    case let .filterNotStep(fnPtr, closureRaw):
        let predicate = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        let predicateResult = predicate(closureRaw, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        if !runtimeCollectionBool(predicateResult) {
            runtimeSequenceTransformElement(
                element,
                steps: steps,
                stepIndex: stepIndex + 1,
                state: state,
                outThrown: outThrown,
                yield: yield
            )
        }
    case let .takeStep(count):
        let emitted = state.takeCounts[stepIndex, default: 0]
        if emitted >= count {
            state.stop = true
            return
        }
        runtimeSequenceTransformElement(
            element,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: { value in
                let currentCount = state.takeCounts[stepIndex, default: 0]
                if currentCount >= count {
                    state.stop = true
                    return false
                }
                state.takeCounts[stepIndex] = currentCount + 1
                let shouldContinue = yield(value)
                if state.takeCounts[stepIndex, default: 0] >= count {
                    state.stop = true
                }
                return shouldContinue && !state.stop
            }
        )
    case let .dropStep(count):
        let skipped = state.dropCounts[stepIndex, default: 0]
        if skipped < count {
            state.dropCounts[stepIndex] = skipped + 1
            return
        }
        runtimeSequenceTransformElement(
            element,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case .distinctStep:
        guard state.distinctSeen[stepIndex, default: []]
            .insert(RuntimeElementKey(value: element)).inserted
        else {
            return
        }
        runtimeSequenceTransformElement(
            element,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case let .distinctByStep(fnPtr, closureRaw):
        let selector = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        let key = maybeUnbox(selector(closureRaw, element, &thrown))
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        guard state.distinctBySeen[stepIndex, default: []]
            .insert(RuntimeElementKey(value: key)).inserted
        else {
            return
        }
        runtimeSequenceTransformElement(
            element,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case let .takeWhileStep(fnPtr, closureRaw):
        let predicate = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        let predicateResult = predicate(closureRaw, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        if maybeUnbox(predicateResult) != 0 {
            runtimeSequenceTransformElement(
                element,
                steps: steps,
                stepIndex: stepIndex + 1,
                state: state,
                outThrown: outThrown,
                yield: yield
            )
        } else {
            state.stop = true
        }
    case let .dropWhileStep(fnPtr, closureRaw):
        let dropping = state.dropCounts[stepIndex, default: 1] != 0
        if dropping {
            let predicate = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var thrown = 0
            let predicateResult = predicate(closureRaw, element, &thrown)
            if thrown != 0 {
                outThrown?.pointee = thrown
                state.stop = true
                return
            }
            if maybeUnbox(predicateResult) == 0 {
                state.dropCounts[stepIndex] = 0
                runtimeSequenceTransformElement(
                    element,
                    steps: steps,
                    stepIndex: stepIndex + 1,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
        } else {
            runtimeSequenceTransformElement(
                element,
                steps: steps,
                stepIndex: stepIndex + 1,
                state: state,
                outThrown: outThrown,
                yield: yield
            )
        }
    case let .onEachStep(fnPtr, closureRaw):
        let action = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        _ = action(closureRaw, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        runtimeSequenceTransformElement(
            element,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case let .onEachIndexedStep(fnPtr, closureRaw):
        let action = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        let index = state.takeCounts[stepIndex, default: 0]
        state.takeCounts[stepIndex] = index + 1
        var thrown = 0
        _ = action(closureRaw, index, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        runtimeSequenceTransformElement(
            element,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case let .mapNotNullStep(fnPtr, closureRaw):
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        let mapped = lambda(closureRaw, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        if let unboxed = runtimeMapNotNullResultValue(mapped) {
            runtimeSequenceTransformElement(
                unboxed,
                steps: steps,
                stepIndex: stepIndex + 1,
                state: state,
                outThrown: outThrown,
                yield: yield
            )
        }
    case .filterNotNullStep:
        if runtimeNormalizeNullableCollectionValue(element) != nil {
            runtimeSequenceTransformElement(
                element,
                steps: steps,
                stepIndex: stepIndex + 1,
                state: state,
                outThrown: outThrown,
                yield: yield
            )
        }
    case .requireNoNullsStep:
        if runtimeNormalizeNullableCollectionValue(element) == nil {
            outThrown?.pointee = runtimeAllocateIllegalArgumentException(message: kSequenceRequireNoNullsFoundNull)
            state.stop = true
            return
        }
        runtimeSequenceTransformElement(
            element,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case let .mapIndexedStep(fnPtr, closureRaw):
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        let index = state.takeCounts[stepIndex, default: 0]
        state.takeCounts[stepIndex] = index + 1
        var thrown = 0
        let mapped = lambda(closureRaw, index, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        runtimeSequenceTransformElement(
            mapped,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case let .mapIndexedNotNullStep(fnPtr, closureRaw):
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        let index = state.takeCounts[stepIndex, default: 0]
        state.takeCounts[stepIndex] = index + 1
        var thrown = 0
        let mapped = lambda(closureRaw, index, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        if let unboxed = runtimeMapNotNullResultValue(mapped) {
            runtimeSequenceTransformElement(
                unboxed,
                steps: steps,
                stepIndex: stepIndex + 1,
                state: state,
                outThrown: outThrown,
                yield: yield
            )
        }
    case let .filterIndexedStep(fnPtr, closureRaw):
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        let index = state.takeCounts[stepIndex, default: 0]
        state.takeCounts[stepIndex] = index + 1
        var thrown = 0
        let predicateResult = lambda(closureRaw, index, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        if runtimeCollectionBool(predicateResult) {
            runtimeSequenceTransformElement(
                element,
                steps: steps,
                stepIndex: stepIndex + 1,
                state: state,
                outThrown: outThrown,
                yield: yield
            )
        }
    case .withIndexStep:
        let index = state.takeCounts[stepIndex, default: 0]
        state.takeCounts[stepIndex] = index + 1
        runtimeSequenceTransformElement(
            runtimeIndexedValueNew(index: index, value: element),
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case let .flatMapStep(fnPtr, closureRaw):
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var thrown = 0
        let subRaw = lambda(closureRaw, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        guard let subElements = runtimeSequenceSourceElementsOrThrow(from: subRaw, caller: #function, outThrown: outThrown) else {
            state.stop = true
            return
        }
        for subElem in subElements {
            runtimeSequenceTransformElement(
                subElem,
                steps: steps,
                stepIndex: stepIndex + 1,
                state: state,
                outThrown: outThrown,
                yield: yield
            )
            if state.stop { return }
        }
    case let .flatMapIndexedStep(fnPtr, closureRaw):
        let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
        let index = state.takeCounts[stepIndex, default: 0]
        state.takeCounts[stepIndex] = index + 1
        var thrown = 0
        let subRaw = lambda(closureRaw, index, element, &thrown)
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        guard let subElements = runtimeSequenceSourceElementsOrThrow(from: subRaw, caller: #function, outThrown: outThrown) else {
            state.stop = true
            return
        }
        for subElem in subElements {
            runtimeSequenceTransformElement(
                subElem,
                steps: steps,
                stepIndex: stepIndex + 1,
                state: state,
                outThrown: outThrown,
                yield: yield
            )
            if state.stop { return }
        }
    case .shuffledStep:
        return
    case .source, .valueSource, .stringSource, .builder, .generator, .nullableGenerator, .lazyBuilder, .pullSource:
        runtimeSequenceTransformElement(
            element,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case .delegatedSource, .concatSource, .minusSource:
        runtimeSequenceTransformElement(
            element,
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    case let .chunkedTransformStep(size, fnPtr, closureRaw):
        let chunkSize = max(1, size)
        var buffer = state.chunkedBuffers[stepIndex, default: []]
        buffer.append(element)
        if buffer.count < chunkSize {
            state.chunkedBuffers[stepIndex] = buffer
            return
        }

        state.chunkedBuffers[stepIndex] = []
        let chunk = RuntimeListBox(elements: buffer)
        let chunkRaw = registerRuntimeObject(chunk)
        var thrown = 0
        let transformed = runtimeInvokeCollectionLambda1MaybeWrapped(
            fnPtr: fnPtr,
            closureRaw: closureRaw,
            value: chunkRaw,
            outThrown: &thrown
        )
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        runtimeSequenceTransformElement(
            maybeUnbox(transformed),
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    }
}

private func runtimeSequenceFlushChunkedTransforms(
    _ steps: [SequenceStepKind],
    state: SequenceTraversalState,
    outThrown: UnsafeMutablePointer<Int>?,
    yield: @escaping (Int) -> Bool
) {
    for stepIndex in steps.indices {
        if state.stopByDownstream { return }
        guard case let .chunkedTransformStep(_, fnPtr, closureRaw) = steps[stepIndex] else {
            continue
        }
        guard let buffer = state.chunkedBuffers.removeValue(forKey: stepIndex), !buffer.isEmpty else { continue }

        let chunk = RuntimeListBox(elements: buffer)
        let chunkRaw = registerRuntimeObject(chunk)
        var thrown = 0
        let transformed = runtimeInvokeCollectionLambda1MaybeWrapped(
            fnPtr: fnPtr,
            closureRaw: closureRaw,
            value: chunkRaw,
            outThrown: &thrown
        )
        if thrown != 0 {
            outThrown?.pointee = thrown
            state.stop = true
            return
        }
        runtimeSequenceTransformElement(
            maybeUnbox(transformed),
            steps: steps,
            stepIndex: stepIndex + 1,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    }
}

func runtimeTraverseSequenceWithState(
    _ seq: RuntimeSequenceBox,
    state: SequenceTraversalState,
    outThrown: UnsafeMutablePointer<Int>?,
    markConsumption: Bool = true,
    yield: @escaping (Int) -> Bool
) {
    if markConsumption, !runtimeSequenceBeginTraversal(seq, outThrown: outThrown) {
        return
    }

    if let shuffledIndex = seq.steps.firstIndex(where: { step in
        if case .shuffledStep = step { return true }
        return false
    }) {
        let prefix = Array(seq.steps[..<shuffledIndex])
        let rest: [SequenceStepKind] =
            (shuffledIndex + 1) < seq.steps.endIndex
            ? Array(seq.steps[(shuffledIndex + 1)...])
            : []
        guard case let .shuffledStep(randomOpt) = seq.steps[shuffledIndex] else {
            return
        }
        let prefixBox = RuntimeSequenceBox(steps: prefix)
        var materialized = evaluateSequence(prefixBox)
        materialized = runtimeShuffleElementHandles(materialized, randomRaw: randomOpt)
        var newSteps: [SequenceStepKind] = [.source(elements: materialized)]
        newSteps.append(contentsOf: rest)
        return runtimeTraverseSequenceWithState(
            RuntimeSequenceBox(steps: newSteps),
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    }
    let transformSteps = seq.steps.filter {
        switch $0 {
        case .source, .valueSource, .stringSource, .builder, .generator, .nullableGenerator, .lazyBuilder, .pullSource,
             .delegatedSource, .concatSource, .minusSource:
            false
        default:
            true
        }
    }
    let emit: (Int) -> Void = { element in
        runtimeSequenceTransformElement(
            element,
            steps: transformSteps,
            stepIndex: 0,
            state: state,
            outThrown: outThrown,
            yield: yield
        )
    }

    for step in seq.steps {
        switch step {
        case let .source(sourceElements), let .builder(sourceElements):
            for element in sourceElements {
                emit(element)
                if state.stop { break }
            }
            if (outThrown?.pointee ?? 0) == 0 {
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
            return
        case let .valueSource(sourceValues):
            for value in sourceValues {
                emit(value.legacyRawValue)
                if state.stop { break }
            }
            if (outThrown?.pointee ?? 0) == 0 {
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
            return
        case let .pullSource(produce):
            while true {
                if state.stop { break }
                guard let element = produce() else { break }
                emit(element)
                if state.stop { break }
            }
            if (outThrown?.pointee ?? 0) == 0 {
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
            return
        case let .delegatedSource(raw):
            guard let source = RuntimeSequenceSourceIterator.make(from: raw, outThrown: outThrown) else { return }
            while !state.stop {
                guard let element = source.next(outThrown: outThrown) else { break }
                emit(element)
            }
            if (outThrown?.pointee ?? 0) == 0 {
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
            return
        case let .concatSource(lhsRaw, rhsRaw):
            let source = RuntimeSequenceCompositeSourceCursor(step: .concatSource(lhsRaw: lhsRaw, rhsRaw: rhsRaw))
            while !state.stop {
                guard let element = source.next(outThrown: outThrown) else { break }
                emit(element)
            }
            if (outThrown?.pointee ?? 0) == 0 {
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
            return
        case let .minusSource(sourceRaw, element):
            let source = RuntimeSequenceCompositeSourceCursor(step: .minusSource(sourceRaw: sourceRaw, element: element))
            while !state.stop {
                guard let nextElement = source.next(outThrown: outThrown) else { break }
                emit(nextElement)
            }
            if (outThrown?.pointee ?? 0) == 0 {
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
            return
        case let .lazyBuilder(coroutine):
            let coroutine = coroutine.freshIterator()
            var done = false
            while true {
                if state.stop || done { break }
                let next = coroutine.nextElement(outThrown: outThrown)
                switch next {
                case let .value(element):
                    emit(element)
                case .done:
                    done = true
                }
                if state.stop { break }
            }
            if (outThrown?.pointee ?? 0) == 0 {
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
            return
        case let .stringSource(source):
            // NOTE: Kotlin Char is a UTF-16 code unit (16-bit). Iterating unicodeScalars
            // produces values > 0xFFFF for supplementary characters (e.g. emoji),
            // which do not fit in a Kotlin Char. We iterate utf16 code units instead to
            // match Kotlin's Char semantics correctly. Supplementary characters are split
            // into two surrogate code units, which is the expected Kotlin behaviour.
            for codeUnit in runtimeKotlinStringUTF16CodeUnits(source) {
                emit(Int(codeUnit))
                if state.stop { break }
            }
            if (outThrown?.pointee ?? 0) == 0 {
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
            return
        case let .generator(seed, fnPtr, closureRaw):
            let nextFn = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var current = seed
            emit(current)
            if state.stop { return }

            while !state.stop {
                var thrown = 0
                let next = nextFn(closureRaw, current, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    state.stop = true
                    return
                }
                // KSP-500: don't unbox here. The compiler wraps nextFunction in
                // a boxing adapter (CallLowerer+ClosureAdapters.swift's
                // makeGenerateSequenceBoxingAdapter) whenever the element type
                // is a primitive, so `next` already comes back boxed — the
                // element must stay boxed to be distinguishable by later
                // `is`/filterIsInstance checks on a Sequence<Any>. The callee
                // unboxes `current` itself on entry (kk_unbox_int et al. are
                // idempotent), so feeding a boxed value back in is safe.
                if next == runtimeNullSentinelInt { break }
                emit(next)
                current = next
            }
            if (outThrown?.pointee ?? 0) == 0 {
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
            return
        case let .nullableGenerator(fnPtr, closureRaw):
            let noArgFn = unsafeBitCast(fnPtr, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
            while !state.stop {
                var thrown = 0
                let next = noArgFn(closureRaw, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    state.stop = true
                    return
                }
                if next == runtimeNullSentinelInt { break }
                emit(next)
            }
            if (outThrown?.pointee ?? 0) == 0 {
                runtimeSequenceFlushChunkedTransforms(
                    transformSteps,
                    state: state,
                    outThrown: outThrown,
                    yield: yield
                )
            }
            return
        case .mapStep, .filterStep, .filterNotStep, .takeStep, .dropStep, .distinctStep,
             .distinctByStep, .takeWhileStep, .dropWhileStep, .onEachStep,
             .onEachIndexedStep, .mapNotNullStep, .filterNotNullStep,
             .filterIndexedStep, .requireNoNullsStep, .mapIndexedStep, .mapIndexedNotNullStep, .withIndexStep, .flatMapStep,
             .flatMapIndexedStep, .chunkedTransformStep, .shuffledStep:
            continue
        }
    }
}

func runtimeTraverseSequence(
    _ seq: RuntimeSequenceBox,
    outThrown: UnsafeMutablePointer<Int>?,
    markConsumption: Bool = true,
    yield: @escaping (Int) -> Bool
) {
    let state = SequenceTraversalState()
    runtimeTraverseSequenceWithState(
        seq,
        state: state,
        outThrown: outThrown,
        markConsumption: markConsumption,
        yield: yield
    )
}

@discardableResult
func runtimeTraverseSequenceSource(
    _ rawValue: Int,
    caller: StaticString,
    outThrown: UnsafeMutablePointer<Int>?,
    yield: @escaping (Int) -> Bool
) -> SequenceTraversalState? {
    if let seq = runtimeSequenceBox(from: rawValue) {
        let state = SequenceTraversalState()
        runtimeTraverseSequenceWithState(seq, state: state, outThrown: outThrown, yield: yield)
        return state
    }
    if runtimeTraverseSourceSequenceObject(rawValue, outThrown: outThrown, yield: yield) {
        return nil
    }
    if runtimeTraverseRangeSource(rawValue, outThrown: outThrown, yield: yield) {
        return nil
    }
    for elem in runtimeSequenceSourceElementsOrPanic(from: rawValue, caller: caller) {
        // swiftlint:disable:next for_where
        if !yield(elem) { break }
    }
    return nil
}

private func runtimeTraverseRangeSource(
    _ rawValue: Int,
    outThrown: UnsafeMutablePointer<Int>?,
    yield: (Int) -> Bool
) -> Bool {
    guard runtimeRangeBox(from: rawValue) != nil else {
        return false
    }

    let iteratorRaw = kk_range_iterator(rawValue, outThrown)
    if let outThrown, outThrown.pointee != 0 {
        return true
    }
    guard runtimeRangeIteratorBox(from: iteratorRaw) != nil else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: range iterator bridge returned an invalid handle")
    }

    while true {
        let hasNext = kk_iterator_hasNext(iteratorRaw, outThrown)
        if let outThrown, outThrown.pointee != 0 {
            return true
        }
        if hasNext == 0 {
            break
        }

        let element = kk_iterator_next(iteratorRaw, outThrown)
        if let outThrown, outThrown.pointee != 0 {
            return true
        }
        if !yield(element) {
            break
        }
    }
    return true
}

private func extractSourceElements(from step: SequenceStepKind, outThrown: UnsafeMutablePointer<Int>? = nil) -> [Int]? {
    switch step {
    case let .source(sourceElements):
        return sourceElements
    case let .valueSource(sourceValues):
        return sourceValues.map(\.legacyRawValue)
    case let .builder(builderElements):
        return builderElements
    case let .lazyBuilder(coroutine):
        let iterator = coroutine.freshIterator()
        var elements: [Int] = []
        while case let .value(element) = iterator.nextElement(outThrown: outThrown) {
            elements.append(element)
        }
        return elements
    case let .pullSource(produce):
        var elements: [Int] = []
        while let element = produce() {
            elements.append(element)
        }
        return elements
    default:
        return nil
    }
}

private func applyTakeWhileStep(_ elements: [Int], fnPtr: Int, closureRaw: Int, outThrown: UnsafeMutablePointer<Int>?) -> [Int] {
    let predicate = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
    var result: [Int] = []
    for elem in elements {
        var thrown = 0
        let predicateResult = predicate(closureRaw, elem, &thrown)
        if thrown != 0 {
            if let outThrown = outThrown {
                outThrown.pointee = thrown
            }
            return []
        }
        if maybeUnbox(predicateResult) == 0 {
            break
        }
        result.append(elem)
    }
    return result
}

private func applyDropWhileStep(_ elements: [Int], fnPtr: Int, closureRaw: Int, outThrown: UnsafeMutablePointer<Int>?) -> [Int] {
    let predicate = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
    var dropping = true
    var result: [Int] = []
    for elem in elements {
        if dropping {
            var thrown = 0
            let predicateResult = predicate(closureRaw, elem, &thrown)
            if thrown != 0 {
                if let outThrown = outThrown {
                    outThrown.pointee = thrown
                }
                return []
            }
            if maybeUnbox(predicateResult) == 0 {
                dropping = false
                result.append(elem)
            }
        } else {
            result.append(elem)
        }
    }
    return result
}

private func applyRequireNoNullsStep(_ elements: [Int], outThrown: UnsafeMutablePointer<Int>?) -> [Int] {
    for elem in elements where runtimeNormalizeNullableCollectionValue(elem) == nil {
        let thrown = runtimeAllocateIllegalArgumentException(message: kSequenceRequireNoNullsFoundNull)
        if let outThrown {
            outThrown.pointee = thrown
        } else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: Sequence.requireNoNulls encountered null but no outThrown was available.")
        }
        return []
    }
    return elements
}

private func applyOnEachIndexedStep(_ elements: [Int], fnPtr: Int, closureRaw: Int, outThrown: UnsafeMutablePointer<Int>?) -> [Int] {
    for (idx, elem) in elements.enumerated() {
        var thrown = 0
        _ = runtimeInvokeCollectionLambda2(fnPtr: fnPtr, closureRaw: closureRaw, lhs: idx, rhs: elem, outThrown: &thrown)
        if thrown != 0 {
            if let outThrown = outThrown {
                outThrown.pointee = thrown
            }
            return []
        }
    }
    return elements
}

private func applyWithIndexStep(_ elements: [Int]) -> [Int] {
    var pairs: [Int] = []
    pairs.reserveCapacity(elements.count)
    for (idx, elem) in elements.enumerated() {
        pairs.append(runtimeIndexedValueNew(index: idx, value: elem))
    }
    return pairs
}

private func applyFlatMapStep(_ elements: [Int], fnPtr: Int, closureRaw: Int, outThrown: UnsafeMutablePointer<Int>?) -> [Int] {
    var result: [Int] = []
    for elem in elements {
        var thrown = 0
        let subRaw = runtimeInvokeCollectionLambda1(fnPtr: fnPtr, closureRaw: closureRaw, value: elem, outThrown: &thrown)
        if thrown != 0 {
            if let outThrown = outThrown {
                outThrown.pointee = thrown
            }
            return []
        }
        if let subElements = runtimeCollectionElements(from: subRaw) {
            result.append(contentsOf: subElements)
        } else if let subSeq = runtimeSequenceBox(from: subRaw) {
            result.append(contentsOf: evaluateSequence(subSeq, outThrown: outThrown))
            if let outThrown, outThrown.pointee != 0 { return [] }
        }
    }
    return result
}

private func applyFlatMapIndexedStep(_ elements: [Int], fnPtr: Int, closureRaw: Int, outThrown: UnsafeMutablePointer<Int>?) -> [Int] {
    var result: [Int] = []
    for (index, elem) in elements.enumerated() {
        var thrown = 0
        let subRaw = runtimeInvokeCollectionLambda2(fnPtr: fnPtr, closureRaw: closureRaw, lhs: index, rhs: elem, outThrown: &thrown)
        if thrown != 0 {
            if let outThrown = outThrown {
                outThrown.pointee = thrown
            }
            return []
        }
        if let subElements = runtimeCollectionElements(from: subRaw) {
            result.append(contentsOf: subElements)
        } else if let subSeq = runtimeSequenceBox(from: subRaw) {
            result.append(contentsOf: evaluateSequence(subSeq, outThrown: outThrown))
            if let outThrown, outThrown.pointee != 0 { return [] }
        }
    }
    return result
}

private func applyChunkedTransformStep(
    _ elements: [Int],
    size: Int,
    fnPtr: Int,
    closureRaw: Int,
    outThrown: UnsafeMutablePointer<Int>?
) -> [Int] {
    guard !elements.isEmpty else { return [] }

    let chunkSize = max(1, size)
    let expectedChunkCount = elements.count / chunkSize + (elements.count % chunkSize == 0 ? 0 : 1)
    var result: [Int] = []
    result.reserveCapacity(expectedChunkCount)

    var buffer: [Int] = []
    buffer.reserveCapacity(min(chunkSize, elements.count))

    for element in elements {
        buffer.append(element)
        if buffer.count != chunkSize { continue }

        let chunk = RuntimeListBox(elements: buffer)
        let chunkRaw = registerRuntimeObject(chunk)
        var thrown = 0
        let transformed = runtimeInvokeCollectionLambda1MaybeWrapped(
            fnPtr: fnPtr,
            closureRaw: closureRaw,
            value: chunkRaw,
            outThrown: &thrown
        )
        if thrown != 0 {
            if let outThrown = outThrown {
                outThrown.pointee = thrown
            }
            return []
        }
        result.append(maybeUnbox(transformed))
        buffer = []
    }

    if !buffer.isEmpty {
        let chunk = RuntimeListBox(elements: buffer)
        let chunkRaw = registerRuntimeObject(chunk)
        var thrown = 0
        let transformed = runtimeInvokeCollectionLambda1MaybeWrapped(
            fnPtr: fnPtr,
            closureRaw: closureRaw,
            value: chunkRaw,
            outThrown: &thrown
        )
        if thrown != 0 {
            if let outThrown = outThrown {
                outThrown.pointee = thrown
            }
            return []
        }
        result.append(maybeUnbox(transformed))
    }

    return result
}

private func runtimeShuffleElementHandles(_ elements: [Int], randomRaw: Int?) -> [Int] {
    guard elements.count > 1 else { return elements }
    if let randomRaw {
        var out = elements
        for i in stride(from: out.count - 1, through: 1, by: -1) {
            let j = runtimeRandomNextIntBelow(randomRaw, i + 1)
            out.swapAt(i, j)
        }
        return out
    }
    return elements.shuffled()
}

func evaluateSequence(
    _ seq: RuntimeSequenceBox,
    outThrown: UnsafeMutablePointer<Int>? = nil,
    markConsumption: Bool = true
) -> [Int] {
    if markConsumption, !runtimeSequenceBeginTraversal(seq, outThrown: outThrown) {
        return []
    }

    let hasTransformSteps = seq.steps.contains {
        switch $0 {
        case .source, .valueSource, .stringSource, .builder, .generator, .nullableGenerator, .lazyBuilder, .pullSource:
            return false
        default:
            return true
        }
    }
    // Preserve Kotlin sequence laziness even for source-backed sequences.
    // Without the traversal path, intermediate steps like onEachIndexed would
    // eagerly touch every source element before downstream take()/first()
    // short-circuits, which is observably incorrect.
    if hasTransformSteps {
        var result: [Int] = []
        runtimeTraverseSequence(seq, outThrown: outThrown, markConsumption: false) { elem in
            result.append(elem)
            return true
        }
        if let outThrown, outThrown.pointee != 0 { return [] }
        return result
    }

    var elements: [Int] = []
    for step in seq.steps {
        if let source = extractSourceElements(from: step, outThrown: outThrown) {
            elements = source
            break
        }
        if case let .valueSource(values) = step {
            elements = values.map(\.legacyRawValue)
            break
        }
        if case let .stringSource(source) = step {
            elements = runtimeKotlinStringUTF16CodeUnits(source).map { Int($0) }
            break
        }
        if case let .generator(seed, fnPtr, closureRaw) = step {
            var current = seed
            var generated: [Int] = [current]
            while true {
                var thrown = 0
                let next = runtimeInvokeCollectionLambda1(fnPtr: fnPtr, closureRaw: closureRaw, value: current, outThrown: &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return []
                }
                if next == runtimeNullSentinelInt { break }
                generated.append(next)
                current = next
            }
            elements = generated
            break
        }
        if case let .nullableGenerator(fnPtr, closureRaw) = step {
            let noArgFn = unsafeBitCast(fnPtr, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var generated: [Int] = []
            while true {
                var thrown = 0
                let next = noArgFn(closureRaw, &thrown)
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return []
                }
                if next == runtimeNullSentinelInt { break }
                generated.append(next)
            }
            elements = generated
            break
        }
    }

    for step in seq.steps {
        switch step {
        case .source, .valueSource, .stringSource, .builder, .generator, .nullableGenerator, .lazyBuilder, .pullSource,
             .delegatedSource, .concatSource, .minusSource:
            break
        case let .mapStep(fnPtr, closureRaw):
            elements = applyMapStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: nil)
        case let .filterStep(fnPtr, closureRaw):
            elements = applyFilterStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: nil)
        case let .filterNotStep(fnPtr, closureRaw):
            elements = applyFilterNotStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: nil)
        case let .takeStep(count):
            if count >= 0, count < elements.count {
                elements = Array(elements.prefix(count))
            }
        case let .dropStep(count):
            if count >= 0, count < elements.count {
                elements = Array(elements.dropFirst(count))
            } else if count >= elements.count {
                elements = []
            }
        case .distinctStep:
            var seen = Set<RuntimeElementKey>()
            seen.reserveCapacity(elements.count)
            elements = elements.filter { seen.insert(RuntimeElementKey(value: $0)).inserted }
        case let .distinctByStep(fnPtr, closureRaw):
            let selector = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var seen = Set<RuntimeElementKey>()
            seen.reserveCapacity(elements.count)
            var distinct: [Int] = []
            for elem in elements {
                var thrown = 0
                let key = maybeUnbox(selector(closureRaw, elem, &thrown))
                if thrown != 0 {
                    outThrown?.pointee = thrown
                    return []
                }
                if seen.insert(RuntimeElementKey(value: key)).inserted {
                    distinct.append(elem)
                }
            }
            elements = distinct
        case let .takeWhileStep(fnPtr, closureRaw):
            elements = applyTakeWhileStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
        case let .dropWhileStep(fnPtr, closureRaw):
            elements = applyDropWhileStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
        case let .onEachStep(fnPtr, closureRaw):
            let action = unsafeBitCast(fnPtr, to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self)
            for elem in elements {
                var thrown = 0
                _ = action(closureRaw, elem, &thrown)
                if thrown != 0 {
                    if let outThrown {
                        outThrown.pointee = thrown
                        return []
                    }
                    fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: sequence onEach lambda threw but no outThrown available")
                }
            }
        case let .onEachIndexedStep(fnPtr, closureRaw):
            elements = applyOnEachIndexedStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
        case let .mapNotNullStep(fnPtr, closureRaw):
            elements = applyMapNotNullStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
        case .filterNotNullStep:
            elements = applyFilterNotNullStep(elements)
        case .requireNoNullsStep:
            elements = applyRequireNoNullsStep(elements, outThrown: outThrown)
        case let .mapIndexedStep(fnPtr, closureRaw):
            elements = applyMapIndexedStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
        case let .mapIndexedNotNullStep(fnPtr, closureRaw):
            elements = applyMapIndexedNotNullStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
        case let .filterIndexedStep(fnPtr, closureRaw):
            elements = applyFilterIndexedStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
        case .withIndexStep:
            elements = applyWithIndexStep(elements)
        case let .flatMapStep(fnPtr, closureRaw):
            elements = applyFlatMapStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
        case let .flatMapIndexedStep(fnPtr, closureRaw):
            elements = applyFlatMapIndexedStep(elements, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
        case let .chunkedTransformStep(size, fnPtr, closureRaw):
            elements = applyChunkedTransformStep(elements, size: size, fnPtr: fnPtr, closureRaw: closureRaw, outThrown: outThrown)
        case let .shuffledStep(randomOpt):
            elements = runtimeShuffleElementHandles(elements, randomRaw: randomOpt)
        }
        if let outThrown, outThrown.pointee != 0 { return [] }
    }

    return elements
}

private func evaluateSequenceValues(
    _ seq: RuntimeSequenceBox,
    outThrown: UnsafeMutablePointer<Int>? = nil,
    markConsumption: Bool = true
) -> [RuntimeValue] {
    if markConsumption, !runtimeSequenceBeginTraversal(seq, outThrown: outThrown) {
        return []
    }
    if seq.steps.count == 1, case let .delegatedSource(raw) = seq.steps[0] {
        return runtimeSequenceSourceValuesOrThrow(from: raw, caller: #function, outThrown: outThrown) ?? []
    }

    let hasTransformSteps = seq.steps.contains {
        switch $0 {
        case .source, .valueSource, .stringSource, .builder, .generator, .nullableGenerator, .lazyBuilder, .pullSource:
            return false
        default:
            return true
        }
    }
    if hasTransformSteps {
        return evaluateSequence(seq, outThrown: outThrown, markConsumption: false).map { RuntimeValue(raw: $0) }
    }

    for step in seq.steps {
        switch step {
        case let .valueSource(values):
            return values
        case let .stringSource(source):
            return runtimeKotlinStringUTF16CodeUnits(source).map { RuntimeValue(charScalar: Int($0)) }
        case .generator, .nullableGenerator:
            return evaluateSequence(seq, outThrown: outThrown, markConsumption: false).map { RuntimeValue(raw: $0) }
        default:
            if let source = extractSourceElements(from: step, outThrown: outThrown) {
                return source.map { RuntimeValue(raw: $0) }
            }
        }
    }
    return []
}



@_cdecl("kk_sequence_box_iterator")
public func kk_sequence_box_iterator(_ seqRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard let seq = runtimeSequenceBox(from: seqRaw) else {
            return 0
        }
        guard runtimeSequenceBeginTraversal(seq, outThrown: outThrown) else {
            return 0
        }
        let iteratorSource = seq.constrainOnceState == nil ? seq : RuntimeSequenceBox(steps: seq.steps)
        let iterator = RuntimeSequenceIteratorBox(seq: iteratorSource, outThrown: outThrown)
        guard (outThrown?.pointee ?? 0) == 0 else { return 0 }
        return registerRuntimeObject(iterator)
    }
}

@_cdecl("kk_sequence_iterator_hasNext")
public func kk_sequence_iterator_hasNext(_ iterRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard let iter = runtimeSequenceIteratorBox(from: iterRaw) else {
            return 0
        }
        return iter.hasNext(outThrown: outThrown) ? 1 : 0
    }
}

@_cdecl("kk_sequence_iterator_next")
public func kk_sequence_iterator_next(_ iterRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard let iter = runtimeSequenceIteratorBox(from: iterRaw) else {
            return 0
        }
        return iter.next(outThrown: outThrown)
    }
}

func registerRuntimeSequenceItable(raw: Int) {
    _ = kk_object_register_itable_iface(raw, Int(runtimeSequenceInterfaceTypeID), 0)
    let iteratorPtr = unsafeBitCast(
        kk_sequence_box_iterator as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
        to: Int.self
    )
    _ = kk_object_register_itable_method(raw, 0, 0, iteratorPtr)
}
