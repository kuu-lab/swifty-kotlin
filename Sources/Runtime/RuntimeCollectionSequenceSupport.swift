import Foundation

/// JDK-compatible `BigDecimal.hashCode()` for a canonical decimal string:
/// `31 * unscaledValue.hashCode() + scale`, where `BigInteger.hashCode()` folds
/// the big-endian 32-bit magnitude words as `31 * h + word` and applies the sign.
/// The JDK's compact-long path computes the same value (KUU-4630).
func runtimeBigDecimalJvmHashCode(_ canonical: String) -> Int32 {
    guard let parts = try? runtimeBigDecimalParts(canonical) else { return 0 }
    // Little-endian base-2^32 magnitude via digit-wise multiply-accumulate.
    var words: [UInt32] = []
    for scalar in parts.digits.unicodeScalars {
        var carry = UInt64(scalar.value - 48)
        for index in words.indices {
            let product = UInt64(words[index]) * 10 + carry
            words[index] = UInt32(truncatingIfNeeded: product)
            carry = product >> 32
        }
        if carry != 0 { words.append(UInt32(carry)) }
    }
    var magnitudeHash: Int32 = 0
    for word in words.reversed() {
        magnitudeHash = 31 &* magnitudeHash &+ Int32(bitPattern: word)
    }
    let signedHash: Int32 = words.isEmpty ? 0 : (parts.negative ? 0 &- magnitudeHash : magnitudeHash)
    return 31 &* signedHash &+ Int32(truncatingIfNeeded: parts.scale)
}

let runtimeListBuilderTypeID: Int64 = {
    let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.__KSwiftKListBuilder")
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: mutableListRuntimeTypeID)
    runtimeRegisterTypeEdge(
        childTypeID: id,
        parentTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.RandomAccess")
    )
    return id
}()

// A frozen builder still implements MutableSet and rejects writes at runtime.
// Keep that conformance without claiming HashSet or LinkedHashSet identity.
let runtimeSetBuilderTypeID: Int64 = {
    let id = runtimeStableNominalTypeID(fqName: "kotlin.collections.__KSwiftKSetBuilder")
    runtimeRegisterTypeEdge(
        childTypeID: id,
        parentTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableSet")
    )
    runtimeRegisterTypeEdge(childTypeID: id, parentTypeID: setRuntimeTypeID)
    return id
}()

func runtimeRegisterBuilderTypeEdges() {
    runtimeRegisterTypeEdge(childTypeID: runtimeListBuilderTypeID, parentTypeID: mutableListRuntimeTypeID)
    runtimeRegisterTypeEdge(
        childTypeID: runtimeListBuilderTypeID,
        parentTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.RandomAccess")
    )
    runtimeRegisterTypeEdge(
        childTypeID: runtimeSetBuilderTypeID,
        parentTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableSet")
    )
    runtimeRegisterTypeEdge(childTypeID: runtimeSetBuilderTypeID, parentTypeID: setRuntimeTypeID)
}

@_cdecl("__kk_builder_list_new")
public func __kk_builder_list_new(_ capacity: Int) -> Int {
    registerRuntimeObject(RuntimeListBox(capacity: capacity), typeID: runtimeListBuilderTypeID)
}

@_cdecl("__kk_builder_set_new")
public func __kk_builder_set_new(_ capacity: Int) -> Int {
    registerRuntimeObject(RuntimeSetBox(capacity: capacity), typeID: runtimeSetBuilderTypeID)
}

@_cdecl("__kk_builder_map_new")
public func __kk_builder_map_new(_ capacity: Int) -> Int {
    registerRuntimeObject(RuntimeMapBox(capacity: capacity), typeID: mutableMapRuntimeTypeID)
}

@_cdecl("__kk_builder_list_freeze")
public func __kk_builder_list_freeze(_ raw: Int) -> Int {
    runtimeListBox(from: raw)?.freeze()
    return raw
}

@_cdecl("__kk_builder_set_freeze")
public func __kk_builder_set_freeze(_ raw: Int) -> Int {
    runtimeSetBox(from: raw)?.freeze()
    return raw
}

@_cdecl("__kk_builder_map_freeze")
public func __kk_builder_map_freeze(_ raw: Int) -> Int {
    runtimeMapBox(from: raw)?.freeze()
    return raw
}

@_cdecl("__kk_enum_set_class")
public func __kk_enum_set_class(_ classRaw: Int) -> Int {
    let classifierRaw: Int
    if runtimeKClassBox(from: classRaw) != nil {
        classifierRaw = classRaw
    } else if let javaClass = resolveRuntimeHandle(classRaw, as: RuntimeJavaClassBox.self) {
        classifierRaw = __kk_kclass_create(javaClass.typeToken, javaClass.nameHint)
    } else {
        return runtimeNullSentinelInt
    }
    guard let classifier = runtimeKClassBox(from: classifierRaw) else { return runtimeNullSentinelInt }
    if classifier.metadata?.isEnumClass == true { return classifierRaw }
    let token = Int64(classifier.typeToken)
    guard token & RuntimeTypeTokenEncoding.baseMask == RuntimeTypeTokenEncoding.nominalBase else {
        return runtimeNullSentinelInt
    }
    let classID = (token >> RuntimeTypeTokenEncoding.payloadShift) & RuntimeTypeTokenEncoding.payloadMask
    return runtimeStorage.withMetadataLock { $0.enumClassifierIDs.contains(classID) }
        ? classifierRaw : runtimeNullSentinelInt
}

@_cdecl("__kk_enum_set_values")
public func __kk_enum_set_values(_ classRaw: Int) -> Int {
    let typeToken: Int
    if let javaClass = resolveRuntimeHandle(classRaw, as: RuntimeJavaClassBox.self) {
        typeToken = javaClass.typeToken
    } else if let kClass = runtimeKClassBox(from: classRaw) {
        typeToken = kClass.typeToken
    } else {
        return runtimeNullSentinelInt
    }
    let isRegistered = runtimeStorage.withMetadataLock {
        $0.enumValuesByTypeToken[Int64(typeToken)] != nil
    }
    guard isRegistered else { return runtimeNullSentinelInt }
    return kk_enum_values_for_token(typeToken)
}

// The target version must stay in sync with the rest of the toolchain
// (`kotlinLanguageVersion` in CodegenPhase / LibraryDiscovery, README, AGENTS.md,
// and `KOTLIN_VERSION` in .github/workflows/nightly-full.yml).
public let kotlinTargetVersion = (major: 2, minor: 4, patch: 20)

@_cdecl("__kk_kotlin_version_current")
public func __kk_kotlin_version_current() -> Int {
    (kotlinTargetVersion.major << 16) | (kotlinTargetVersion.minor << 8) | kotlinTargetVersion.patch
}

public func kk_sequence_from_list(_ listRaw: Int) -> Int {
    guard let list = runtimeListBox(from: listRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_sequence_from_list received invalid list handle")
    }
    let seq = RuntimeSequenceBox(steps: [.source(elements: list.elements)])
    return registerRuntimeObject(seq)
}


@_cdecl("__kk_empty_sequence")
public func __kk_empty_sequence() -> Int {
    let seq = RuntimeSequenceBox(steps: [.source(elements: [])])
    return registerRuntimeObject(seq)
}


@_cdecl("kk_sequence_ifEmpty")
public func kk_sequence_ifEmpty(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let elements = runtimeSequenceSourceElements(from: seqRaw) ?? []
        if elements.isEmpty {
            var thrown = 0
            let lambda = unsafeBitCast(fnPtr, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
            let result = lambda(closureRaw, &thrown)
            if thrown != 0 {
                outThrown?.pointee = thrown
                return registerRuntimeObject(RuntimeSequenceBox(steps: [.source(elements: [])]))
            }
            return result
        }
        return seqRaw
    }
}

@_cdecl("__kk_sequence_of")
public func __kk_sequence_of(_ arrayRaw: Int) -> Int {
    let elements: [Int]
    if let arr = runtimeArrayBox(from: arrayRaw) {
        elements = Array(arr.elements)
    } else if let list = runtimeListBox(from: arrayRaw) {
        elements = Array(list.elements)
    } else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_sequence_of expected RuntimeArrayBox or RuntimeListBox")
    }
    let seq = RuntimeSequenceBox(steps: [.source(elements: elements)])
    return registerRuntimeObject(seq)
}

/// Used by the compiler to ensure `Sequence + element` always passes a
/// collection handle to `kk_sequence_plus`, avoiding the ambiguity where
/// a raw element value could collide with a live runtime object handle.
@_cdecl("kk_sequence_of_single")
public func kk_sequence_of_single(_ element: Int) -> Int {
    let seq = RuntimeSequenceBox(steps: [.source(elements: [element])])
    return registerRuntimeObject(seq)
}

@_cdecl("__kk_sequence_generate")
public func __kk_sequence_generate(_ seed: Int, _ fnPtr: Int, _ closureRaw: Int) -> Int {
    let seq = RuntimeSequenceBox(steps: [.generator(seed: seed, fnPtr: fnPtr, closureRaw: closureRaw)])
    return registerRuntimeObject(seq)
}

@_cdecl("__kk_sequence_generate_noarg")
public func __kk_sequence_generate_noarg(_ fnPtr: Int, _ closureRaw: Int) -> Int {
    let seq = RuntimeSequenceBox(steps: [.nullableGenerator(fnPtr: fnPtr, closureRaw: closureRaw)])
    return registerRuntimeObject(seq)
}

@_cdecl("kk_sequence_constrainOnce")
public func kk_sequence_constrainOnce(_ seqRaw: Int) -> Int {
    guard let seq = runtimeSequenceBox(from: seqRaw) else {
        // A source Sequence owns its iterator; do not traverse it while
        // constructing a one-shot view. Legacy non-Sequence handles retain
        // their existing compatibility route.
        let step: SequenceStepKind
        if runtimeHasSourceSequenceIterator(seqRaw) {
            step = .delegatedSource(raw: seqRaw)
        } else {
            step = .source(elements: runtimeSequenceSourceElementsOrPanic(from: seqRaw, caller: #function))
        }
        let constrained = RuntimeSequenceBox(
            steps: [step],
            constrainOnceState: RuntimeSequenceConstrainOnceState()
        )
        return registerRuntimeObject(constrained)
    }
    let constrained = RuntimeSequenceBox(
        steps: seq.steps,
        constrainOnceState: seq.constrainOnceState ?? RuntimeSequenceConstrainOnceState()
    )
    return registerRuntimeObject(constrained)
}

@_cdecl("kk_sequence_reduceIndexed")
public func kk_sequence_reduceIndexed(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var hasAccumulator = false
        var acc = 0
        var index = 0
        let visit: (Int) -> Bool = { elem in
            if !hasAccumulator {
                hasAccumulator = true
                acc = elem
                index += 1
                return true
            }
            let step = runtimeApplyFoldIndexedStep(
                index: index,
                accumulator: acc,
                element: elem,
                fnPtr: fnPtr,
                closureRaw: closureRaw,
                outThrown: outThrown
            )
            if step.thrown != 0 { return false }
            acc = step.accumulator
            index += 1
            return true
        }

        runtimeTraverseSequenceSource(
            seqRaw,
            caller: #function,
            outThrown: outThrown,
            yield: visit
        )

        if let outThrown, outThrown.pointee != 0 { return 0 }
        if !hasAccumulator {
            outThrown?.pointee = runtimeAllocateUnsupportedOperationException(message: kEmptySequenceCannotReduce)
            return 0
        }
        return acc
    }
}

@_cdecl("kk_sequence_reduceIndexedOrNull")
public func kk_sequence_reduceIndexedOrNull(
    _ seqRaw: Int,
    _ fnPtr: Int,
    _ closureRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        var hasAccumulator = false
        var acc = 0
        var index = 0
        let visit: (Int) -> Bool = { elem in
            if !hasAccumulator {
                hasAccumulator = true
                acc = maybeUnbox(elem)
                index += 1
                return true
            }
            let step = runtimeApplyFoldIndexedStep(
                index: index,
                accumulator: acc,
                element: elem,
                fnPtr: fnPtr,
                closureRaw: closureRaw,
                outThrown: outThrown
            )
            if step.thrown != 0 { return false }
            acc = step.accumulator
            index += 1
            return true
        }

        runtimeTraverseSequenceSource(
            seqRaw,
            caller: #function,
            outThrown: outThrown,
            yield: visit
        )

        if let outThrown, outThrown.pointee != 0 { return 0 }
        if !hasAccumulator {
            return runtimeNullSentinelInt
        }
        return acc
    }
}

// The backend declares every runtime extern as returning i64, so a Unit external
// must return a word (0) like the other Unit externals instead of C `void`.
@_cdecl("__kk_system_arraycopy")
public func kk_system_arraycopy(
    _ sourceRaw: Int,
    _ sourcePosition: Int,
    _ destinationRaw: Int,
    _ destinationPosition: Int,
    _ length: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard sourceRaw != runtimeNullSentinelInt, destinationRaw != runtimeNullSentinelInt else {
            throw RuntimeThrownHandle(runtimeAllocateNullPointerException(message: nil))
        }
        guard let source = runtimeArrayBoxExcludingObjects(from: sourceRaw),
              let destination = runtimeArrayBoxExcludingObjects(from: destinationRaw)
        else {
            throw RuntimeThrownHandle(runtimeAllocateArrayStoreException(message: nil))
        }
        guard sourcePosition >= 0, destinationPosition >= 0, length >= 0,
              sourcePosition <= source.count, destinationPosition <= destination.count,
              length <= source.count - sourcePosition,
              length <= destination.count - destinationPosition
        else {
            throw RuntimeThrownHandle(runtimeAllocateArrayIndexOutOfBoundsException(message: nil))
        }

        let sourceKind = runtimePrimitiveArrayElementKind(rawValue: sourceRaw)
        let destinationKind = runtimePrimitiveArrayElementKind(rawValue: destinationRaw)
        switch (sourceKind, destinationKind) {
        case let (sourceKind?, destinationKind?) where sourceKind == destinationKind:
            break
        case (nil, nil):
            break
        default:
            throw RuntimeThrownHandle(runtimeAllocateArrayStoreException(message: nil))
        }

        let copiedValues = Array(source.values[sourcePosition ..< sourcePosition + length])
        if destinationKind == nil {
            let targetComponent = destination.componentType
            let sourceComponent = source.componentType
            for (offset, value) in copiedValues.enumerated() {
                guard runtimeArrayElementIsAssignable(
                    value,
                    sourceComponent: sourceComponent,
                    to: targetComponent
                ) else {
                    throw RuntimeThrownHandle(runtimeAllocateArrayStoreException(message: nil))
                }
                destination.setValue(value, at: destinationPosition + offset)
            }
        } else {
            for (offset, value) in copiedValues.enumerated() {
                destination.setValue(value, at: destinationPosition + offset)
            }
        }
        return 0
    }
}
