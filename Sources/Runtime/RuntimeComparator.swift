import Foundation

// The hand-built comparator objects below implement `Comparator<T>` at a fixed
// itable slot (0, 0) but are constructed directly in Swift rather than
// through compiler-emitted class construction, so they never go through the
// normal per-class kk_object_register_itable_iface emission (see
// KIRVtableRegistrationLowering.swift). Call sites that only see the static
// interface type (e.g. a `Comparator<T>` parameter) resolve the slot
// dynamically via kk_itable_lookup_dynamic -> runtimeRegisteredInterfaceSlot,
// which reads this registration; without it, dispatch fails with
// "method not found in vtable/itable" (e.g. `sortedWith(CASE_INSENSITIVE_ORDER)`).
private let runtimeComparatorInterfaceTypeID: Int64 = runtimeStableNominalTypeID(fqName: "kotlin.Comparator")

@inline(__always)
private func runtimeRegisterComparatorCompareMethod(
    _ objectRaw: Int,
    _ method: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int
) {
    _ = kk_object_register_itable_method(objectRaw, 0, 0, unsafeBitCast(method, to: Int.self))
    _ = kk_object_register_itable_iface(objectRaw, Int(runtimeComparatorInterfaceTypeID), 0)
}

@inline(__always)
func runtimePrimitiveCompareKind(from raw: Int32) -> RuntimePrimitiveCompareKind {
    switch raw {
    case 1: return .long
    case 2: return .uint
    case 3: return .ulong
    case 4: return .boolean
    case 5: return .char
    case 6: return .float
    case 7: return .double
    default: return .int
    }
}


/// Reversed ordering retains the original comparator and delegates using
/// swapped operands rather than negating the result (which can be Int.min).
final class RuntimeReverseComparatorBox: RuntimeChildReferenceProviding {
    let originalRaw: Int

    init(originalRaw: Int) {
        self.originalRaw = originalRaw
    }

    var childRefs: [Int] {
        originalRaw == 0 ? [] : [originalRaw]
    }
}

private let reverseComparatorCompare: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    receiver, lhs, rhs, outThrown in
    guard let pointer = UnsafeMutableRawPointer(bitPattern: receiver),
          let box = tryCast(pointer, to: RuntimeReverseComparatorBox.self) else { return 0 }
    return kk_box_int(runtimeInvokeComparator(box.originalRaw, rhs, lhs, outThrown: outThrown))
}

func runtimeReverseComparatorRaw(_ originalRaw: Int) -> Int {
    // Reversing our own wrapper restores precisely the original comparator,
    // including the natural-order null comparator.
    if originalRaw != 0,
       runtimeStorage.withGCLock({ $0.objectPointers.contains(UInt(bitPattern: originalRaw)) }),
       let pointer = UnsafeMutableRawPointer(bitPattern: originalRaw),
       let reversed = tryCast(pointer, to: RuntimeReverseComparatorBox.self) {
        return reversed.originalRaw
    }
    let raw = registerRuntimeObject(RuntimeReverseComparatorBox(originalRaw: originalRaw), typeID: runtimeComparatorInterfaceTypeID)
    runtimeRegisterComparatorCompareMethod(raw, reverseComparatorCompare)
    return raw
}

private final class RuntimeCaseInsensitiveStringComparatorBox {}

// BUG-036/BUG-154: `String.CASE_INSENSITIVE_ORDER` is a companion `val` in real
// Kotlin, so every read must observe the same instance. The bundled source
// companion property calls this bridge on each read; cache the singleton handle
// here so those reads observe the same instance -- cleared by
// `kk_runtime_reset_gc` since a runtime reset drops GC tracking for the handle
// it points at.
private let caseInsensitiveOrderCacheLock = NSLock()
nonisolated(unsafe) private var cachedCaseInsensitiveOrderHandle = 0

func resetCaseInsensitiveOrderCache() {
    caseInsensitiveOrderCacheLock.lock()
    cachedCaseInsensitiveOrderHandle = 0
    caseInsensitiveOrderCacheLock.unlock()
}

@_cdecl("kk_string_case_insensitive_order_trampoline")
public func kk_string_case_insensitive_order_trampoline(
    _ closureRaw: Int,
    _ a: Int,
    _ b: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        _ = closureRaw
        _ = outThrown
        let lhs = runtimeStringFromRawOrPanic(a, caller: #function)
        let rhs = runtimeStringFromRawOrPanic(b, caller: #function)
        switch lhs.caseInsensitiveCompare(rhs) {
        case .orderedAscending:
            return -1
        case .orderedDescending:
            return 1
        case .orderedSame:
            return 0
        }
    }
}

@_cdecl("__kk_string_case_insensitive_order")
public func __kk_string_case_insensitive_order() -> Int {
    caseInsensitiveOrderCacheLock.lock()
    defer { caseInsensitiveOrderCacheLock.unlock() }
    if cachedCaseInsensitiveOrderHandle != 0 {
        return cachedCaseInsensitiveOrderHandle
    }
    let raw = registerRuntimeObject(RuntimeCaseInsensitiveStringComparatorBox())
    runtimeRegisterComparatorCompareMethod(raw, kk_string_case_insensitive_order_trampoline)
    cachedCaseInsensitiveOrderHandle = raw
    return raw
}


func runtimeCompareNullableValues(_ a: Int, _ b: Int) -> Int {
    let aIsNull = (a == runtimeNullSentinelInt)
    let bIsNull = (b == runtimeNullSentinelInt)
    if aIsNull && bIsNull { return 0 }
    if aIsNull { return -1 }
    if bIsNull { return 1 }
    return runtimeCompareValues(a, b)
}

@_cdecl("__kk_comparable_compareTo")
public func __kk_comparable_compareTo(
    _ lhsRaw: Int,
    _ rhsRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let areBoxedOperands = runtimeStorage.withGCLock { state in
            state.objectPointers.contains(UInt(bitPattern: lhsRaw))
                && state.objectPointers.contains(UInt(bitPattern: rhsRaw))
        }
        if areBoxedOperands,
           let lhsPointer = UnsafeMutableRawPointer(bitPattern: lhsRaw),
           let rhsPointer = UnsafeMutableRawPointer(bitPattern: rhsRaw),
           let lhs = tryCast(lhsPointer, to: RuntimeIntBox.self),
           let rhs = tryCast(rhsPointer, to: RuntimeIntBox.self),
           lhs.primitiveTypeBase == rhs.primitiveTypeBase,
           lhs.primitiveTypeBase == RuntimeTypeTokenEncoding.byteBase
               || lhs.primitiveTypeBase == RuntimeTypeTokenEncoding.shortBase
        {
            // JVM Byte/Short Comparable bridges return the difference, unlike
            // Kotlin's sign-normalized primitive compareTo intrinsics.
            if lhs.primitiveTypeBase == RuntimeTypeTokenEncoding.byteBase {
                return Int(Int8(truncatingIfNeeded: lhs.value)) - Int(Int8(truncatingIfNeeded: rhs.value))
            }
            return Int(Int16(truncatingIfNeeded: lhs.value)) - Int(Int16(truncatingIfNeeded: rhs.value))
        }
        let lhs = runtimeValueFromCollectionABI(lhsRaw)
        if lhs.tag == RuntimeValue.charTag, rhsRaw != runtimeNullSentinelInt {
            // JVM Character.compareTo preserves the code-unit difference, unlike direct Char.compareTo.
            return lhs.payload0 - kk_unbox_char(rhsRaw)
        }
        if let comparableResult = runtimeInvokeComparable(
            lhs: lhsRaw,
            rhs: rhsRaw,
            outThrown: outThrown
        ) {
            return comparableResult
        }
        return runtimeCompareNullableValues(lhsRaw, rhsRaw)
    }
}

@_cdecl("__kk_compare_with_comparator")
public func __kk_compare_with_comparator(
    _ comparatorRaw: Int,
    _ a: Int,
    _ b: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let compareFnPtr = kk_itable_lookup_dynamic(
            comparatorRaw,
            Int(runtimeComparatorInterfaceTypeID),
            0
        )
        guard compareFnPtr != 0 else {
            return kk_dispatch_error()
        }
        let compareFn = unsafeBitCast(
            compareFnPtr,
            to: (@convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int).self
        )
        return compareFn(comparatorRaw, a, b, outThrown)
    }
}
