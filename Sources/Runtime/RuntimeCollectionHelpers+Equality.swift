func maybeUnbox(_ value: Int) -> Int {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: value) else {
        return value
    }
    let isObjectPointer = runtimeStorage.withGCLock { state in
        state.objectPointers.contains(UInt(bitPattern: ptr))
    }
    guard isObjectPointer else {
        return value
    }
    // Recognize string/sequence boxes first so unrelated primitive casts do
    // not trip on object pointers whose class metadata lives in libswiftCore.
    if let stringBox = tryCast(ptr, to: RuntimeStringBox.self) {
        _ = stringBox
        return value
    }
    if let intBox = tryCast(ptr, to: RuntimeIntBox.self) {
        return intBox.value
    }
    if let boolBox = tryCast(ptr, to: RuntimeBoolBox.self) {
        return boolBox.value ? 1 : 0
    }
    if let longBox = tryCast(ptr, to: RuntimeLongBox.self) {
        return longBox.value
    }
    if let ulongBox = tryCast(ptr, to: RuntimeULongBox.self) {
        return ulongBox.value
    }
    if let charBox = tryCast(ptr, to: RuntimeCharBox.self) {
        return charBox.value
    }
    return value
}

/// `maybeUnbox` for values crossing into a Kotlin callback: collection-HOF
/// element arguments and the `closureRaw` capture payload. Unlike
/// `maybeUnbox`, this keeps `RuntimeLongBox`/`RuntimeULongBox` boxed — their
/// payloads collide bit-for-bit with `runtimeNullSentinelInt`
/// (`Long.MIN_VALUE`, `ULong` `2^63`), so unwrapping them at the boundary
/// would hand the callee a value indistinguishable from null for a
/// `Long?`/`ULong?` parameter (KUU-3661). Callees that declare non-null
/// `Long`/`ULong` parameters unbox inside their entry points
/// (`kk_unbox_long`/`kk_unbox_ulong` emitted by LambdaLowerer /
/// InlineErasedLambdaABI), the same convention `RuntimeFloatBox`/
/// `RuntimeDoubleBox` already rely on — `maybeUnbox` never unwraps those.
@inline(__always)
func maybeUnboxForCollectionLambdaBoundary(_ value: Int) -> Int {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: value) else {
        return value
    }
    let isObjectPointer = runtimeStorage.withGCLock { state in
        state.objectPointers.contains(UInt(bitPattern: ptr))
    }
    guard isObjectPointer else {
        return value
    }
    if tryCast(ptr, to: RuntimeLongBox.self) != nil
        || tryCast(ptr, to: RuntimeULongBox.self) != nil
    {
        return value
    }
    return maybeUnbox(value)
}

func runtimeNormalizeNullableCollectionValue(_ raw: Int) -> Int? {
    if raw == runtimeNullSentinelInt {
        return nil
    }
    return maybeUnbox(raw)
}

func runtimeMapNotNullResultValue(_ raw: Int) -> Int? {
    if raw == runtimeNullSentinelInt {
        return nil
    }
    // `raw` is a transform's return value, already boxed by KIR's ABILoweringPass
    // for its Any-typed return. Callers store or
    // forward this verbatim into a generically-typed collection/result, so it
    // must stay boxed here too — unboxing would strip the type tag a later
    // Boolean/Char render depends on.
    return raw
}

func runtimeFloatingBoxBitPattern(_ raw: Int) -> Int? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else {
        return nil
    }
    let isObjectPointer = runtimeStorage.withGCLock { state in
        state.objectPointers.contains(UInt(bitPattern: ptr))
    }
    guard isObjectPointer else {
        return nil
    }
    if let doubleBox = tryCast(ptr, to: RuntimeDoubleBox.self) {
        return Int(bitPattern: UInt(truncatingIfNeeded: doubleBox.value.bitPattern))
    }
    if let floatBox = tryCast(ptr, to: RuntimeFloatBox.self) {
        return Int(floatBox.value.bitPattern)
    }
    return nil
}

func runtimeFloatingBoxEqualsRaw(_ boxed: Int, rawBits: Int) -> Bool? {
    guard let boxedBits = runtimeFloatingBoxBitPattern(boxed),
          let pointer = UnsafeMutableRawPointer(bitPattern: boxed)
    else {
        return nil
    }
    if tryCast(pointer, to: RuntimeDoubleBox.self) != nil {
        return kk_double_equals(boxedBits, rawBits) != 0
    }
    if tryCast(pointer, to: RuntimeFloatBox.self) != nil {
        return kk_float_equals(boxedBits, rawBits) != 0
    }
    return nil
}

private func runtimeKTypeDescriptor(_ box: RuntimeKTypeBox) -> String? {
    guard box.typeNameRaw != 0,
          box.typeNameRaw != runtimeNullSentinelInt,
          let descriptor = extractString(from: UnsafeMutableRawPointer(bitPattern: box.typeNameRaw))
    else {
        return nil
    }
    return descriptor.hasSuffix("?") ? String(descriptor.dropLast()) : descriptor
}

private func runtimeKTypeClassifierEquals(_ lhs: RuntimeKTypeBox, _ rhs: RuntimeKTypeBox) -> Bool {
    if let lhsDescriptor = runtimeKTypeDescriptor(lhs) {
        return runtimeKTypeDescriptor(rhs) == lhsDescriptor
    }
    if runtimeKTypeDescriptor(rhs) != nil {
        return false
    }
    if let lhsClass = runtimeKClassBox(from: lhs.classifierRaw),
       let rhsClass = runtimeKClassBox(from: rhs.classifierRaw) {
        return lhsClass.typeToken == rhsClass.typeToken
    }
    return lhs.classifierRaw == rhs.classifierRaw
}

private func runtimeKTypeProjectionEquals(_ lhs: RuntimeKTypeProjectionBox, _ rhs: RuntimeKTypeProjectionBox) -> Bool {
    guard lhs.variance == rhs.variance else {
        return false
    }
    guard lhs.variance != nil else {
        return true
    }
    return runtimeValuesEqual(lhs.typeRaw, rhs.typeRaw)
}

private func runtimeKTypeEquals(_ lhs: RuntimeKTypeBox, _ rhs: RuntimeKTypeBox) -> Bool {
    guard lhs.isMarkedNullable == rhs.isMarkedNullable,
          runtimeKTypeClassifierEquals(lhs, rhs),
          lhs.argumentRaws.count == rhs.argumentRaws.count
    else {
        return false
    }
    for index in lhs.argumentRaws.indices {
        guard let lhsProjection = runtimeReflectionObject(
                  from: lhs.argumentRaws[index], as: RuntimeKTypeProjectionBox.self
              ),
              let rhsProjection = runtimeReflectionObject(
                  from: rhs.argumentRaws[index], as: RuntimeKTypeProjectionBox.self
              ),
              runtimeKTypeProjectionEquals(lhsProjection, rhsProjection)
        else {
            return false
        }
    }
    return true
}

func runtimeValuesEqual(
    _ lhs: Int, _ rhs: Int, outThrown: UnsafeMutablePointer<Int>? = nil
) -> Bool {
    if lhs == rhs {
        return true
    }
    if lhs == runtimeNullSentinelInt || rhs == runtimeNullSentinelInt {
        return false
    }
    return runtimeNonNullValuesEqual(lhs, rhs, outThrown: outThrown)
}

/// Lookup-key equality for runtime collection internals (hash-table probing
/// and linear membership scans). Behaves like `runtimeValuesEqual`, but
/// additionally lets an enum-tagged `RuntimeIntBox` match a bare ordinal
/// scalar: enum arguments can still reach an erased `E` parameter slot
/// unboxed, and a lookup must keep finding the canonical box the element was
/// stored as (KUU-3027). `==`/`equals` semantics must not use this — on the
/// JVM `Enum.equals` is final reference identity, so a boxed enum entry never
/// equals a primitive scalar carrying the same ordinal.
func runtimeLookupValuesEqual(_ lhs: Int, _ rhs: Int) -> Bool {
    if runtimeValuesEqual(lhs, rhs) {
        return true
    }
    return runtimeEnumTaggedBoxMatchesOrdinal(lhs, rawSide: rhs)
        || runtimeEnumTaggedBoxMatchesOrdinal(rhs, rawSide: lhs)
}

private func runtimeListElementsEqual(
    _ lhs: [Int], _ rhs: [Int], outThrown: UnsafeMutablePointer<Int>? = nil
) -> Bool {
    guard lhs.count == rhs.count else { return false }
    guard let outThrown else {
        return zip(lhs, rhs).allSatisfy { runtimeValuesEqual($0.0, $0.1) }
    }
    // List.equals invokes the non-null left element's equals even for an
    // identical element handle or a null right element. Stop at the first
    // failure, preserving its original exception without clearing the channel
    // during a nested List comparison.
    for (left, right) in zip(lhs, rhs) {
        if outThrown.pointee != 0 { return false }
        let equal = if left == runtimeNullSentinelInt {
            right == runtimeNullSentinelInt
        } else {
            runtimeAnyObjectEquality(left, right, outThrown: outThrown)
                ?? runtimeValuesEqual(left, right, outThrown: outThrown)
        }
        if outThrown.pointee != 0 || !equal { return false }
    }
    return true
}

private func runtimeEnumTaggedBoxMatchesOrdinal(_ boxedSide: Int, rawSide: Int) -> Bool {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: boxedSide) else {
        return false
    }
    let isRegistered = runtimeStorage.withGCLock { state in
        state.objectPointers.contains(UInt(bitPattern: ptr))
    }
    guard isRegistered,
          let intBox = tryCast(ptr, to: RuntimeIntBox.self),
          intBox.enumClassID != nil
    else {
        return false
    }
    return intBox.value == rawSide
}

/// Callers that have already established — via means other than guessing
/// from the raw bits, e.g. `kk_nullable_primitive_eq`'s object-pointer-registry
/// check — that neither operand is genuinely null should call this directly:
/// `runtimeValuesEqual`'s sentinel shortcut cannot tell a real null from a
/// raw (never-boxed) `Long`/`ULong` value that happens to equal the sentinel's
/// bit pattern (`Long.MIN_VALUE`, `ULong` `2^63`), so routing through it would
/// reintroduce exactly the ambiguity the caller already resolved.
func runtimeNonNullValuesEqual(
    _ lhs: Int, _ rhs: Int, outThrown: UnsafeMutablePointer<Int>? = nil
) -> Bool {
    if lhs == rhs {
        return true
    }
    if let callableReferenceEquality = runtimeCallableReferenceValuesEqual(lhs, rhs) {
        return callableReferenceEquality
    }
    // A boxed value class carries its nominal type ID as a side-table tag
    // (kk_tag_value_class_box / kk_value_class_box). Boxed equals is nominal
    // on the JVM — `A("x") == "x"` is false because the operands have
    // different runtime types — so a tag mismatch, including a tagged box
    // against an untagged box or a raw value, is unequal before any payload
    // comparison below can unwrap it. Two boxes of the same value class fall
    // through and compare payloads, matching the underlying type's `==`.
    if runtimeValueClassTypeID(rawValue: lhs) != runtimeValueClassTypeID(rawValue: rhs) {
        return false
    }
    let lhsPtr = UnsafeMutableRawPointer(bitPattern: lhs)
    let rhsPtr = UnsafeMutableRawPointer(bitPattern: rhs)
    let lhsIsObjectPointer = runtimeStorage.withGCLock { state in
        lhsPtr.map { state.objectPointers.contains(UInt(bitPattern: $0)) } ?? false
    }
    let rhsIsObjectPointer = runtimeStorage.withGCLock { state in
        rhsPtr.map { state.objectPointers.contains(UInt(bitPattern: $0)) } ?? false
    }
    if lhsIsObjectPointer != rhsIsObjectPointer {
        // Boxed Double/Float vs a raw floating-point word follows Kotlin's
        // boxed `equals` semantics. maybeUnbox leaves those boxes as pointers,
        // so it would report every such pair unequal.
        let boxedSide = lhsIsObjectPointer ? lhs : rhs
        let rawSide = lhsIsObjectPointer ? rhs : lhs
        if let equal = runtimeFloatingBoxEqualsRaw(boxedSide, rawBits: rawSide) {
            return equal
        }
        // An enum-tagged box never equals a bare scalar carrying the same
        // ordinal: JVM `Enum.equals` is final reference identity, so
        // `(E.A as Any) == 0` must be false (KUU-3027). Collection probe
        // paths that may receive enum arguments unboxed go through
        // `runtimeLookupValuesEqual` instead.
        if let ptr = UnsafeMutableRawPointer(bitPattern: boxedSide),
           let intBox = tryCast(ptr, to: RuntimeIntBox.self),
           intBox.enumClassID != nil {
            return false
        }
        return maybeUnbox(lhs) == maybeUnbox(rhs)
    }
    let lhsRange = lhsIsObjectPointer ? runtimeRangeBox(from: lhs) : nil
    let rhsRange = rhsIsObjectPointer ? runtimeRangeBox(from: rhs) : nil
    if lhsRange != nil || rhsRange != nil {
        guard let lhsRange, let rhsRange else {
            return false
        }
        return runtimeRangesEqual(lhsRange, rhsRange)
    }
    if runtimeIsUnitBox(lhs) || runtimeIsUnitBox(rhs) {
        return runtimeIsUnitBox(lhs) && runtimeIsUnitBox(rhs)
    }
    if !lhsIsObjectPointer, !rhsIsObjectPointer {
        return lhs == rhs
    }
    guard let lhsPtr, let rhsPtr else {
        return lhs == rhs
    }
    if let lhsBig = tryCast(lhsPtr, to: RuntimeBigNumberBox.self) {
        guard let rhsBig = tryCast(rhsPtr, to: RuntimeBigNumberBox.self) else { return false }
        return lhsBig.kind == rhsBig.kind && lhsBig.value == rhsBig.value
    }
    if tryCast(rhsPtr, to: RuntimeBigNumberBox.self) != nil {
        return false
    }
    if let lhsResult = tryCast(lhsPtr, to: RuntimeResultBox.self),
       let rhsResult = tryCast(rhsPtr, to: RuntimeResultBox.self)
    {
        guard lhsResult.isSuccess == rhsResult.isSuccess else { return false }
        let lhsValue = lhsResult.isSuccess ? lhsResult.value : lhsResult.exception
        let rhsValue = rhsResult.isSuccess ? rhsResult.value : rhsResult.exception
        return runtimeValuesEqual(lhsValue, rhsValue)
    }
    if runtimeIsMapEntry(rawValue: lhs) || runtimeIsMapEntry(rawValue: rhs) {
        if runtimeIsIdentityMapEntry(lhs) {
            guard let lhsEntry = runtimeMapEntryValues(rawValue: lhs),
                  let rhsEntry = runtimeIdentityMapEntryValues(rhs) else { return false }
            return lhsEntry.key == rhsEntry.key && lhsEntry.value == rhsEntry.value
        }
        guard let lhsEntry = runtimeMapEntryValues(rawValue: lhs) ?? runtimeSourceMapEntryValues(lhs),
              let rhsEntry = runtimeMapEntryValues(rawValue: rhs) ?? runtimeSourceMapEntryValues(rhs)
        else {
            return false
        }
        return runtimeValuesEqual(lhsEntry.key, rhsEntry.key)
            && runtimeValuesEqual(lhsEntry.value, rhsEntry.value)
    }
    if let lhsType = tryCast(lhsPtr, to: RuntimeKTypeBox.self),
       let rhsType = tryCast(rhsPtr, to: RuntimeKTypeBox.self) {
        return runtimeKTypeEquals(lhsType, rhsType)
    }
    if let lhsProjection = tryCast(lhsPtr, to: RuntimeKTypeProjectionBox.self),
       let rhsProjection = tryCast(rhsPtr, to: RuntimeKTypeProjectionBox.self) {
        return runtimeKTypeProjectionEquals(lhsProjection, rhsProjection)
    }
    if let lhsParameter = tryCast(lhsPtr, to: RuntimeKParameterBox.self) {
        guard let rhsParameter = tryCast(rhsPtr, to: RuntimeKParameterBox.self) else {
            return false
        }
        return runtimeKParameterBoxesEqual(lhsParameter, rhsParameter)
    }
    if let lhsString = tryCast(lhsPtr, to: RuntimeStringBox.self),
       let rhsString = tryCast(rhsPtr, to: RuntimeStringBox.self)
    {
        return runtimeStringsEqual(lhsString.value, rhsString.value)
    }
    if let lhsInt = tryCast(lhsPtr, to: RuntimeIntBox.self),
       let rhsInt = tryCast(rhsPtr, to: RuntimeIntBox.self)
    {
        // Enum values are represented as boxed ordinals at Any boundaries.
        // Their nominal class is part of equals semantics: Direction.NORTH
        // must not equal Color.RED merely because both have ordinal zero.
        if lhsInt.enumClassID != nil || rhsInt.enumClassID != nil {
            return lhsInt.enumClassID == rhsInt.enumClassID
                && lhsInt.value == rhsInt.value
        }
        return lhsInt.primitiveTypeBase == rhsInt.primitiveTypeBase
            && lhsInt.value == rhsInt.value
    }
    if let lhsBool = tryCast(lhsPtr, to: RuntimeBoolBox.self),
       let rhsBool = tryCast(rhsPtr, to: RuntimeBoolBox.self)
    {
        return lhsBool.value == rhsBool.value
    }
    if let lhsLong = tryCast(lhsPtr, to: RuntimeLongBox.self),
       let rhsLong = tryCast(rhsPtr, to: RuntimeLongBox.self)
    {
        return lhsLong.value == rhsLong.value
    }
    if let lhsULong = tryCast(lhsPtr, to: RuntimeULongBox.self),
       let rhsULong = tryCast(rhsPtr, to: RuntimeULongBox.self)
    {
        return lhsULong.value == rhsULong.value
    }
    // Boxed floating-point equality follows Kotlin's `Double.equals`/
    // `Float.equals`, not IEEE `==`: all NaNs compare equal, while -0.0 and
    // +0.0 remain distinct.
    if let lhsFloat = tryCast(lhsPtr, to: RuntimeFloatBox.self),
       let rhsFloat = tryCast(rhsPtr, to: RuntimeFloatBox.self)
    {
        return (lhsFloat.value.isNaN && rhsFloat.value.isNaN)
            || lhsFloat.value.bitPattern == rhsFloat.value.bitPattern
    }
    if let lhsDouble = tryCast(lhsPtr, to: RuntimeDoubleBox.self),
       let rhsDouble = tryCast(rhsPtr, to: RuntimeDoubleBox.self)
    {
        return (lhsDouble.value.isNaN && rhsDouble.value.isNaN)
            || lhsDouble.value.bitPattern == rhsDouble.value.bitPattern
    }
    if let lhsChar = tryCast(lhsPtr, to: RuntimeCharBox.self),
       let rhsChar = tryCast(rhsPtr, to: RuntimeCharBox.self)
    {
        return lhsChar.value == rhsChar.value
    }
    if let lhsDuration = tryCast(lhsPtr, to: RuntimeDurationBox.self),
       let rhsDuration = tryCast(rhsPtr, to: RuntimeDurationBox.self)
    {
        return lhsDuration.rawValue == rhsDuration.rawValue
    }
    if let lhsInstant = tryCast(lhsPtr, to: RuntimeInstantBox.self),
       let rhsInstant = tryCast(rhsPtr, to: RuntimeInstantBox.self)
    {
        return lhsInstant.epochSeconds == rhsInstant.epochSeconds
            && lhsInstant.nanoOfSecond == rhsInstant.nanoOfSecond
    }
    // BigDecimal values are RuntimeBigNumberBox handles (a canonical decimal
    // string), not RuntimeObjectBox, so the Kotlin `equals` override is never
    // consulted on this path. Nullable `BigDecimal?` `==`/`!=` reaches here
    // and must apply the same scale+value semantics as `BigDecimal.equals`.
    if let lhsBig = tryCast(lhsPtr, to: RuntimeBigNumberBox.self),
       let rhsBig = tryCast(rhsPtr, to: RuntimeBigNumberBox.self),
       lhsBig.kind == .decimal, rhsBig.kind == .decimal
    {
        return runtimeBigDecimalCanonicalEquals(lhsBig.value, rhsBig.value)
    }
    if let lhsList = runtimeListBox(from: lhs),
       let rhsList = runtimeListBox(from: rhs)
    {
        return runtimeListElementsEqual(lhsList.elements, rhsList.elements, outThrown: outThrown)
    }
    if let lhsList = runtimeListBox(from: lhs),
       let rhsTypeID = runtimeObjectTypeID(rawValue: rhs),
       runtimeIsAssignable(sourceTypeID: rhsTypeID, targetTypeID: listRuntimeTypeID),
       let rhsElements = runtimeIterableElements(from: rhs)
    {
        return runtimeListElementsEqual(lhsList.elements, rhsElements)
    }
    if let rhsList = runtimeListBox(from: rhs),
       let lhsTypeID = runtimeObjectTypeID(rawValue: lhs),
       runtimeIsAssignable(sourceTypeID: lhsTypeID, targetTypeID: listRuntimeTypeID),
       let lhsElements = runtimeIterableElements(from: lhs)
    {
        return runtimeListElementsEqual(lhsElements, rhsList.elements)
    }
    if let lhsSet = runtimeSetBox(from: lhs), lhsSet.usesReferenceEquality {
        if let rhsSet = runtimeSetBox(from: rhs) {
            return lhsSet.count == rhsSet.count && rhsSet.elements.allSatisfy { lhsSet.contains(rawValue: $0) }
        }
        guard let rhsType = runtimeObjectTypeID(rawValue: rhs),
              runtimeIsAssignable(sourceTypeID: rhsType, targetTypeID: runtimeStableNominalTypeID(fqName: "kotlin.collections.Set")),
              let elements = runtimeIterableElements(from: rhs) else { return false }
        return lhsSet.count == elements.count && elements.allSatisfy { lhsSet.contains(rawValue: $0) }
    }
    if let lhsSet = tryCast(lhsPtr, to: RuntimeSetBox.self),
       let rhsSet = tryCast(rhsPtr, to: RuntimeSetBox.self)
    {
        let lhsElems = lhsSet.elements
        let rhsElems = rhsSet.elements
        guard lhsElems.count == rhsElems.count else { return false }
        return lhsElems.allSatisfy { rhsSet.contains(rawValue: $0) }
    }
    if let lhsMap = tryCast(lhsPtr, to: RuntimeMapBox.self),
       let rhsMap = tryCast(rhsPtr, to: RuntimeMapBox.self)
    {
        guard lhsMap.keys.count == rhsMap.keys.count else { return false }
        for lhsKey in lhsMap.keys {
            guard let lhsIdx = lhsMap.index(ofRawKey: lhsKey),
                  let rhsIdx = rhsMap.index(ofRawKey: lhsKey),
                  let lhsValue = lhsMap.rawValue(at: lhsIdx),
                  let rhsValue = rhsMap.rawValue(at: rhsIdx)
            else {
                return false
            }
            if !runtimeValuesEqual(lhsValue, rhsValue) {
                return false
            }
        }
        return true
    }
    // Only boxes tagged as kotlin.Pair/kotlin.Triple compare structurally:
    // RuntimePairBox also backs untyped internal 2-tuples (see kk_pair_new),
    // which keep reference equality.
    if runtimeObjectTypeID(rawValue: lhs) == runtimePairNominalTypeID,
       runtimeObjectTypeID(rawValue: rhs) == runtimePairNominalTypeID,
       let lhsPair = tryCast(lhsPtr, to: RuntimePairBox.self),
       let rhsPair = tryCast(rhsPtr, to: RuntimePairBox.self)
    {
        return runtimeValuesEqual(lhsPair.firstValue, rhsPair.firstValue)
            && runtimeValuesEqual(lhsPair.secondValue, rhsPair.secondValue)
    }
    if runtimeObjectTypeID(rawValue: lhs) == runtimeTripleNominalTypeID,
       runtimeObjectTypeID(rawValue: rhs) == runtimeTripleNominalTypeID,
       let lhsTriple = tryCast(lhsPtr, to: RuntimeTripleBox.self),
       let rhsTriple = tryCast(rhsPtr, to: RuntimeTripleBox.self)
    {
        return runtimeValuesEqual(lhsTriple.firstValue, rhsTriple.firstValue)
            && runtimeValuesEqual(lhsTriple.secondValue, rhsTriple.secondValue)
            && runtimeValuesEqual(lhsTriple.thirdValue, rhsTriple.thirdValue)
    }
    if let lhsLocale = tryCast(lhsPtr, to: RuntimeLocaleBox.self),
       let rhsLocale = tryCast(rhsPtr, to: RuntimeLocaleBox.self)
    {
        return lhsLocale.language == rhsLocale.language &&
            lhsLocale.country == rhsLocale.country &&
            lhsLocale.variant == rhsLocale.variant
    }
    if let lhsObj = tryCast(lhsPtr, to: RuntimeObjectBox.self),
       let rhsObj = tryCast(rhsPtr, to: RuntimeObjectBox.self)
    {
        if lhsObj.backingSetBox == nil, rhsObj.backingSetBox == nil {
            if let overridden = runtimeObjectEqualsOverride(lhs, rhs) {
                return overridden
            }
            guard lhsObj.classID == rhsObj.classID else { return false }
            guard runtimeIsDataClass(classID: lhsObj.classID) else { return lhs == rhs }
        }
        guard lhsObj.classID == rhsObj.classID else { return false }
        let lhsElems = lhsObj.elements
        let rhsElems = rhsObj.elements
        guard lhsElems.count == rhsElems.count else { return false }
        let fieldMask = runtimeDataClassFieldMask(classID: lhsObj.classID)
        for i in lhsElems.indices {
            if let fieldMask, i < 63, fieldMask & (1 << Int64(i)) == 0 { continue }
            // swiftlint:disable:next for_where
            if !runtimeValuesEqual(lhsElems[i], rhsElems[i]) {
                return false
            }
        }
        return true
    }
    return lhs == rhs
}

@_cdecl("__kk_values_equal")
public func __kk_values_equal(_ lhs: Int, _ rhs: Int) -> Int {
    kk_box_bool(runtimeValuesEqual(lhs, rhs) ? 1 : 0)
}

/// Objects.deepEquals must retain an erased equals override's exception channel,
/// including when a nested array element supplies null as the right operand.
@_cdecl("__kk_objects_equals")
public func __kk_objects_equals(_ lhs: Int, _ rhs: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        if let overridden = runtimeObjectEqualsOverride(lhs, rhs, outThrown: outThrown) {
            return kk_box_bool(overridden ? 1 : 0)
        }
        if runtimeFloatingBoxBitPattern(lhs) != nil, runtimeFloatingBoxBitPattern(rhs) != nil,
           let lhsPointer = UnsafeMutableRawPointer(bitPattern: lhs),
           let rhsPointer = UnsafeMutableRawPointer(bitPattern: rhs)
        {
            if let left = tryCast(lhsPointer, to: RuntimeFloatBox.self),
               let right = tryCast(rhsPointer, to: RuntimeFloatBox.self)
            {
                return kk_box_bool((left.value.isNaN && right.value.isNaN)
                    || left.value.bitPattern == right.value.bitPattern ? 1 : 0)
            }
            if let left = tryCast(lhsPointer, to: RuntimeDoubleBox.self),
               let right = tryCast(rhsPointer, to: RuntimeDoubleBox.self)
            {
                return kk_box_bool((left.value.isNaN && right.value.isNaN)
                    || left.value.bitPattern == right.value.bitPattern ? 1 : 0)
            }
        }
        return kk_box_bool((runtimeAnyObjectEquality(lhs, rhs) ?? runtimeValuesEqual(lhs, rhs, outThrown: outThrown)) ? 1 : 0)
    }
}

func runtimeObjectEqualsOverride(
    _ lhs: Int,
    _ rhs: Int,
    outThrown: UnsafeMutablePointer<Int>? = nil
) -> Bool? {
    guard let lhsPtr = UnsafeMutableRawPointer(bitPattern: lhs),
          let functionRaw = runtimeStorage.withMetadataLock({ state in
              state.objectEqualsOverrides[UInt(bitPattern: lhsPtr)]
          })
    else {
        return nil
    }
    let equals = unsafeBitCast(
        functionRaw,
        to: (@convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int).self
    )
    return equals(lhs, rhs, outThrown) != 0
}

func runtimeObjectHashCodeOverride(_ value: Int, outThrown: UnsafeMutablePointer<Int>? = nil) -> Int? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: value),
          let functionRaw = runtimeStorage.withMetadataLock({ state in
              state.objectHashCodeOverrides[UInt(bitPattern: ptr)]
          })
    else {
        return nil
    }
    let hashCode = unsafeBitCast(
        functionRaw,
        to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self
    )
    return Int(Int32(truncatingIfNeeded: hashCode(value, outThrown)))
}

func runtimeAnyObjectEquality(
    _ lhs: Int, _ rhs: Int, outThrown: UnsafeMutablePointer<Int>? = nil
) -> Bool? {
    guard let lhsPtr = UnsafeMutableRawPointer(bitPattern: lhs)
    else {
        return nil
    }
    let lhsIsRegisteredObject = runtimeStorage.withGCLock { state in
        state.objectPointers.contains(UInt(bitPattern: lhsPtr))
    }
    guard lhsIsRegisteredObject,
          let lhsObject = tryCast(lhsPtr, to: RuntimeObjectBox.self)
    else {
        return nil
    }

    if let overridden = runtimeObjectEqualsOverride(lhs, rhs, outThrown: outThrown) {
        return overridden
    }
    if let callableReferenceEquality = runtimeCallableReferenceValuesEqual(lhs, rhs) {
        return callableReferenceEquality
    }

    guard let rhsPtr = UnsafeMutableRawPointer(bitPattern: rhs),
          runtimeStorage.withGCLock({ state in
              state.objectPointers.contains(UInt(bitPattern: rhsPtr))
          }),
          let rhsObject = tryCast(rhsPtr, to: RuntimeObjectBox.self)
    else {
        return false
    }

    guard lhsObject.classID == rhsObject.classID else {
        return false
    }
    guard runtimeIsDataClass(classID: lhsObject.classID) else {
        return lhs == rhs
    }
    return runtimeValuesEqual(lhs, rhs)
}

func runtimeValuesEqual(_ lhs: RuntimeValue, _ rhs: RuntimeValue) -> Bool {
    if lhs.tag == rhs.tag {
        switch lhs.tag {
        case RuntimeValue.charTag:
            return lhs.payload0 == rhs.payload0
        case RuntimeValue.stringTag:
            guard let lhsData = UnsafePointer<UInt8>(bitPattern: lhs.payload0),
                  let rhsData = UnsafePointer<UInt8>(bitPattern: rhs.payload0)
            else {
                return lhs.payload0 == rhs.payload0
            }
            return runtimeStringsEqual(
                runtimeStringFromFlatFields(
                    data: lhsData,
                    length: lhs.payload1,
                    byteCount: lhs.payload2,
                    hash: lhs.payload3
                ),
                runtimeStringFromFlatFields(
                    data: rhsData,
                    length: rhs.payload1,
                    byteCount: rhs.payload2,
                    hash: rhs.payload3
                )
            )
        default:
            return runtimeValuesEqual(lhs.payload0, rhs.payload0)
        }
    }
    return runtimeValuesEqual(lhs.legacyRawValue, rhs.legacyRawValue)
}

private func runtimeStructuralEquality(
    _ lhs: Int, _ rhs: Int, outThrown: UnsafeMutablePointer<Int>? = nil
) -> Bool {
    runtimeAnyObjectEquality(lhs, rhs, outThrown: outThrown) ?? runtimeValuesEqual(lhs, rhs, outThrown: outThrown)
}

@_cdecl("kk_structural_eq")
public func kk_structural_eq(_ lhs: Int, _ rhs: Int) -> Int {
    runtimeStructuralEquality(lhs, rhs) ? 1 : 0
}

@_cdecl("kk_structural_ne")
public func kk_structural_ne(_ lhs: Int, _ rhs: Int) -> Int {
    runtimeStructuralEquality(lhs, rhs) ? 0 : 1
}

@_cdecl("__kk_structural_eq_throwing")
public func __kk_structural_eq_throwing(
    _ lhs: Int, _ rhs: Int, _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = 0
    let equal = runtimeStructuralEquality(lhs, rhs, outThrown: outThrown)
    if let outThrown, outThrown.pointee != 0 { return 0 }
    return equal ? 1 : 0
}

/// Null-aware equality for `==`/`!=` where at least one operand is a
/// nullable `Long`/`ULong`/`Double`/`Float`. Those are the only primitives
/// whose full raw (unboxed) value range coincides with the runtime null
/// sentinel (`Long.MIN_VALUE`, `ULong` `2^63`, `-0.0`'s bit pattern), so
/// `kk_structural_eq`/`ne`'s "raw value equals the sentinel implies null"
/// guess (in `runtimeValuesEqual`) cannot tell a genuine null apart from a
/// genuine value that happens to share that bit pattern.
///
/// `nullableRaw` is the operand statically known to be nullable. Its slot
/// holds the null sentinel, a registered box, or a raw value (external
/// nullable numeric entries
/// pass raw bits through unchanged), so only the sentinel itself marks
/// null — a registry membership test would misclassify every raw non-null
/// value as null. A raw value that equals the sentinel's bit pattern
/// (e.g. a `Long?` slot holding `Long.MIN_VALUE` unboxed) stays
/// indistinguishable from null at the bit level; preserving its non-null
/// identity is the boxing side's job, not this comparison's.  `peerRaw` is
/// the other operand — a provably non-null value if `peerIsNullable == 0`
/// (its raw bits are never treated as a possible null, so a peer holding
/// raw `Long.MIN_VALUE` still compares by value), otherwise checked for
/// the sentinel the same way as `nullableRaw`. Once neither side is null,
/// the comparison defers to `runtimeNonNullValuesEqual`, which already
/// normalizes boxed-vs-raw pairs (e.g. a boxed `Long.MIN_VALUE` against
/// the raw literal `Long.MIN_VALUE`).
private func runtimeNullablePrimitiveEqualityCheck(
    nullableRaw: Int,
    peerRaw: Int,
    peerIsNullable: Int
) -> Bool {
    if peerIsNullable >= 2 {
        // A nullable slot of a sentinel-colliding value class (e.g. `V?`
        // wrapping Double) carries that class's tagged box. Boxed equals is
        // nominal on the JVM, so this IEEE shortcut must not compare a tagged
        // box's payload bits against a raw or differently-tagged peer; the
        // flag-0/1 path delegates to runtimeNonNullValuesEqual, which already
        // applies the same tag check (KUU-3616).
        if runtimeValueClassTypeID(rawValue: nullableRaw) != runtimeValueClassTypeID(rawValue: peerRaw) {
            return false
        }
        // Kotlin `P? == P` on floating point is IEEE-754 once nullness is
        // ruled out (`-0.0 == 0.0`, `NaN != NaN`) — not the boxed `equals`
        // bit-pattern compare runtimeNonNullValuesEqual uses. Flags 2/3 mark
        // a provably non-null raw Double/Float peer; 4/5 mark a Double?/
        // Float? slot whose sentinel still means null. The operands may be
        // raw words or registered (possibly tagged) boxes;
        // runtimeFloatingBoxBitPattern exposes a box's payload and a raw
        // non-null word passes through as its own bit pattern.
        let nullableIsNull = nullableRaw == runtimeNullSentinelInt
        let peerIsNull = (peerIsNullable == 4 || peerIsNullable == 5)
            && peerRaw == runtimeNullSentinelInt
        if nullableIsNull || peerIsNull {
            return nullableIsNull && peerIsNull
        }
        let lhsBits = runtimeFloatingBoxBitPattern(nullableRaw) ?? nullableRaw
        let rhsBits = runtimeFloatingBoxBitPattern(peerRaw) ?? peerRaw
        if peerIsNullable == 2 || peerIsNullable == 4 {
            return Double(bitPattern: UInt64(bitPattern: Int64(lhsBits)))
                == Double(bitPattern: UInt64(bitPattern: Int64(rhsBits)))
        }
        return Float(bitPattern: UInt32(truncatingIfNeeded: lhsBits))
            == Float(bitPattern: UInt32(truncatingIfNeeded: rhsBits))
    }
    let nullableIsNull = nullableRaw == runtimeNullSentinelInt
    let peerIsNull = peerIsNullable != 0 && peerRaw == runtimeNullSentinelInt
    if nullableIsNull || peerIsNull {
        return nullableIsNull && peerIsNull
    }
    return runtimeNonNullValuesEqual(nullableRaw, peerRaw)
}

@_cdecl("kk_nullable_primitive_eq")
public func kk_nullable_primitive_eq(_ nullableRaw: Int, _ peerRaw: Int, _ peerIsNullable: Int) -> Int {
    runtimeNullablePrimitiveEqualityCheck(nullableRaw: nullableRaw, peerRaw: peerRaw, peerIsNullable: peerIsNullable) ? 1 : 0
}

@_cdecl("kk_nullable_primitive_ne")
public func kk_nullable_primitive_ne(_ nullableRaw: Int, _ peerRaw: Int, _ peerIsNullable: Int) -> Int {
    runtimeNullablePrimitiveEqualityCheck(nullableRaw: nullableRaw, peerRaw: peerRaw, peerIsNullable: peerIsNullable) ? 0 : 1
}

/// Null-aware `equals` (not `==`) for a `Double?`/`Float?` operand pair in
/// synthesized data class `equals`. The sentinel means null and only equals
/// itself; non-null operands — a registered floating-point box or a raw
/// (never-boxed) bit pattern — compare with Kotlin `Double.equals`/
/// `Float.equals` semantics: NaN equals NaN regardless of payload while -0.0
/// differs from +0.0. `kk_nullable_primitive_eq` is not reusable here: it
/// applies operator `==` semantics, which on floating point is IEEE-754
/// (NaN unequal to itself, -0.0 equal to +0.0) — the opposite contract.
@_cdecl("kk_nullable_double_equals")
public func kk_nullable_double_equals(_ lhs: Int, _ rhs: Int) -> Int {
    let lhsNull = lhs == runtimeNullSentinelInt
    let rhsNull = rhs == runtimeNullSentinelInt
    if lhsNull || rhsNull {
        return (lhsNull && rhsNull) ? 1 : 0
    }
    let lhsBits = runtimeFloatingBoxBitPattern(lhs) ?? lhs
    let rhsBits = runtimeFloatingBoxBitPattern(rhs) ?? rhs
    let a = Double(bitPattern: UInt64(bitPattern: Int64(lhsBits)))
    let b = Double(bitPattern: UInt64(bitPattern: Int64(rhsBits)))
    return ((a.isNaN && b.isNaN) || lhsBits == rhsBits) ? 1 : 0
}

@_cdecl("kk_nullable_float_equals")
public func kk_nullable_float_equals(_ lhs: Int, _ rhs: Int) -> Int {
    let lhsNull = lhs == runtimeNullSentinelInt
    let rhsNull = rhs == runtimeNullSentinelInt
    if lhsNull || rhsNull {
        return (lhsNull && rhsNull) ? 1 : 0
    }
    let lhsBits = runtimeFloatingBoxBitPattern(lhs) ?? lhs
    let rhsBits = runtimeFloatingBoxBitPattern(rhs) ?? rhs
    let a = Float(bitPattern: UInt32(truncatingIfNeeded: lhsBits))
    let b = Float(bitPattern: UInt32(truncatingIfNeeded: rhsBits))
    return ((a.isNaN && b.isNaN) || lhsBits == rhsBits) ? 1 : 0
}
