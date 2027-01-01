import Foundation

final class RuntimeUuidBox {
    let mostSignificantBits: Int64
    let leastSignificantBits: Int64

    init(mostSignificantBits: Int64, leastSignificantBits: Int64) {
        self.mostSignificantBits = mostSignificantBits
        self.leastSignificantBits = leastSignificantBits
    }





}

private final class RuntimeUuidLexicalOrderComparatorBox {}

private typealias RuntimeUuidBits = (mostSignificantBits: Int64, leastSignificantBits: Int64)

private let kkUuidLexicalOrderComparator: @convention(c) (
    Int,
    Int,
    Int,
    UnsafeMutablePointer<Int>?
) -> Int = { _, lhsRaw, rhsRaw, outThrown in
    guard let lhs = runtimeUuidBits(from: lhsRaw),
          let rhs = runtimeUuidBits(from: rhsRaw)
    else {
        outThrown?.pointee = runtimeAllocateIllegalArgumentException(
            message: "Uuid.LEXICAL_ORDER.compare expected Uuid arguments"
        )
        return 0
    }
    return runtimeCompareUuidLexically(lhs, rhs)
}

private func runtimeCompareUuidLexically(_ lhs: RuntimeUuidBits, _ rhs: RuntimeUuidBits) -> Int {
    let lhsMsb = UInt64(bitPattern: lhs.mostSignificantBits)
    let rhsMsb = UInt64(bitPattern: rhs.mostSignificantBits)
    if lhsMsb != rhsMsb {
        return lhsMsb < rhsMsb ? -1 : 1
    }
    let lhsLsb = UInt64(bitPattern: lhs.leastSignificantBits)
    let rhsLsb = UInt64(bitPattern: rhs.leastSignificantBits)
    if lhsLsb != rhsLsb {
        return lhsLsb < rhsLsb ? -1 : 1
    }
    return 0
}

@_cdecl("__kk_uuid_lexicalOrder")
public func __kk_uuid_lexicalOrder() -> Int {
    let raw = registerRuntimeObject(RuntimeUuidLexicalOrderComparatorBox())
    _ = kk_object_register_itable_method(raw, 0, 0, unsafeBitCast(kkUuidLexicalOrderComparator, to: Int.self))
    // Needed for itableDynamic dispatch (e.g. `sortedWith(Uuid.lexicalOrder())`)
    // — see the identical Comparator gap fixed in RuntimeComparator.swift.
    _ = kk_object_register_itable_iface(raw, Int(runtimeStableNominalTypeID(fqName: "kotlin.Comparator")), 0)
    return raw
}

private func runtimeUuidBits(from rawValue: Int) -> RuntimeUuidBits? {
    if let legacyBox = resolveRuntimeHandle(rawValue, as: RuntimeUuidBox.self) {
        return (legacyBox.mostSignificantBits, legacyBox.leastSignificantBits)
    }
    guard let arrayBox = runtimeArrayBox(from: rawValue) else {
        return nil
    }
    let elements = arrayBox.elements
    if elements.count >= 4 {
        return (
            mostSignificantBits: Int64(elements[2]),
            leastSignificantBits: Int64(elements[3])
        )
    }
    if elements.count >= 2 {
        return (
            mostSignificantBits: Int64(elements[0]),
            leastSignificantBits: Int64(elements[1])
        )
    }
    return nil
}

private let runtimeUuidClassID: Int64 = runtimeStableNominalTypeID(fqName: "kotlin.uuid.Uuid")
private let runtimeUuidComparableTypeID: Int64 = runtimeStableNominalTypeID(fqName: "kotlin.Comparable")

private let runtimeUuidCompareToItableThunk: @convention(c) (
    Int,
    Int,
    UnsafeMutablePointer<Int>?
) -> Int = { receiver, other, outThrown in
    runtimeThrowingBridge(outThrown) {
        // The erased Comparable bridge owns the nominal parameter check.
        // Only Uuid values have the layout accepted by this typed method.
        guard runtimeObjectTypeID(rawValue: receiver) == runtimeUuidClassID,
              runtimeObjectTypeID(rawValue: other) == runtimeUuidClassID,
              let lhs = runtimeUuidBits(from: receiver),
              let rhs = runtimeUuidBits(from: other)
        else {
            throw RuntimeThrownHandle(runtimeAllocateClassCastException(
                message: "Uuid.compareTo expected Uuid arguments"
            ))
        }
        return runtimeCompareUuidLexically(lhs, rhs)
    }
}

private func runtimeUuidObjectRaw(mostSignificantBits: Int64, leastSignificantBits: Int64) -> Int {
    // Uuid values are created here rather than by the Kotlin constructor, so its
    // equals/hashCode overrides are never registered per object. Value equality
    // is structural over the two bit slots.
    runtimeRegisterDataClass(classID: runtimeUuidClassID)
    let raw = kk_object_new(4, Int(runtimeUuidClassID))
    guard let box = runtimeArrayBox(from: raw), box.count >= 4 else {
        return raw
    }
    box[2] = Int(mostSignificantBits)
    box[3] = Int(leastSignificantBits)
    // Runtime-created values do not execute the source constructor's
    // Comparable registration. Install the actual nominal method witness.
    runtimeRegisterTypeEdge(childTypeID: runtimeUuidClassID, parentTypeID: runtimeUuidComparableTypeID)
    _ = kk_object_register_itable_iface(raw, Int(runtimeUuidComparableTypeID), 0)
    _ = kk_object_register_itable_method(raw, 0, 0, unsafeBitCast(runtimeUuidCompareToItableThunk, to: Int.self))
    return raw
}

@_cdecl("__kk_uuid_random")
public func __kk_uuid_random() -> Int {
    var rng = SystemRandomNumberGenerator()
    var msb = Int64(bitPattern: rng.next() as UInt64)
    var lsb = Int64(bitPattern: rng.next() as UInt64)

    // Set version to 4 (bits 12-15 of time_hi_and_version)
    msb = msb & ~(0xF << 12) | (4 << 12)
    // Set variant to IETF (bits 62-63 of clock_seq)
    lsb = lsb & ~(0x3 << 62) | (Int64(2) << 62)

    return runtimeUuidObjectRaw(mostSignificantBits: msb, leastSignificantBits: lsb)
}

@_cdecl("__kk_uuid_fromLongs")
public func __kk_uuid_fromLongs(_ msbRaw: Int, _ lsbRaw: Int) -> Int {
    return runtimeUuidObjectRaw(
        mostSignificantBits: Int64(kk_unbox_long(msbRaw)),
        leastSignificantBits: Int64(kk_unbox_long(lsbRaw))
    )
}

@_cdecl("__kk_uuid_toKotlinUuid")
public func kk_uuid_toKotlinUuid(_ receiver: Int) -> Int {
    guard let box = runtimeUuidBits(from: receiver) else {
        return runtimeUuidObjectRaw(mostSignificantBits: 0, leastSignificantBits: 0)
    }
    return runtimeUuidObjectRaw(
        mostSignificantBits: box.mostSignificantBits,
        leastSignificantBits: box.leastSignificantBits
    )
}
