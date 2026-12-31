//
// All C memory here is real `malloc`'d unmanaged memory: `memScoped`/`Arena`
// allocations are owned by a `RuntimeCInteropArenaBox` and freed in bulk by
// `kk_arena_clear`, `nativeHeap` allocations are individually owned and freed
// by `kk_native_placement_free`. Pointer handles carry real machine-word
// addresses inside `RuntimeCPointerBox` / `RuntimeCOpaquePointerBox`, so the
// values can be passed to genuine C callsites.

import Foundation

#if os(macOS)
import Darwin
#elseif os(Linux)
import Glibc
#endif

enum RuntimeCInteropVarKind: Equatable {
    case boolean, int8, uint8, int16, uint16, int32, uint32
    case int64, uint64, float32, float64, char16
    case pointer, aggregate, vector128

    var size: Int {
        switch self {
        case .boolean, .int8, .uint8: return 1
        case .int16, .uint16, .char16: return 2
        case .int32, .uint32, .float32: return 4
        case .int64, .uint64, .float64, .pointer, .aggregate: return 8
        case .vector128: return 16
        }
    }

    var align: Int {
        switch self {
        case .vector128: return 16
        default: return min(size, 8)
        }
    }
}

func runtimeCInteropVarKind(forTypeToken token: Int) -> RuntimeCInteropVarKind? {
    let wide = Int64(truncatingIfNeeded: token)
    let base = wide & RuntimeTypeTokenEncoding.baseMask
    switch base {
    case RuntimeTypeTokenEncoding.booleanBase: return .boolean
    case RuntimeTypeTokenEncoding.byteBase: return .int8
    case RuntimeTypeTokenEncoding.ubyteBase: return .uint8
    case RuntimeTypeTokenEncoding.shortBase: return .int16
    case RuntimeTypeTokenEncoding.ushortBase: return .uint16
    case RuntimeTypeTokenEncoding.intBase: return .int32
    case RuntimeTypeTokenEncoding.uintBase: return .uint32
    case RuntimeTypeTokenEncoding.longBase: return .int64
    case RuntimeTypeTokenEncoding.ulongBase: return .uint64
    case RuntimeTypeTokenEncoding.floatBase: return .float32
    case RuntimeTypeTokenEncoding.doubleBase: return .float64
    case RuntimeTypeTokenEncoding.charBase: return .char16
    case RuntimeTypeTokenEncoding.nominalBase:
        let payload = (wide >> RuntimeTypeTokenEncoding.payloadShift) & RuntimeTypeTokenEncoding.payloadMask
        return runtimeCInteropVarKind(forNominalTypeID: payload)
    default:
        return nil
    }
}

private let runtimeCInteropNominalVarKinds: [Int64: RuntimeCInteropVarKind] = {
    let names: [(String, RuntimeCInteropVarKind)] = [
        ("BooleanVar", .boolean), ("BooleanVarOf", .boolean),
        ("ByteVar", .int8), ("ByteVarOf", .int8),
        ("UByteVar", .uint8), ("UByteVarOf", .uint8),
        ("ShortVar", .int16), ("ShortVarOf", .int16),
        ("UShortVar", .uint16), ("UShortVarOf", .uint16),
        ("IntVar", .int32), ("IntVarOf", .int32),
        ("UIntVar", .uint32), ("UIntVarOf", .uint32),
        ("LongVar", .int64), ("LongVarOf", .int64),
        ("ULongVar", .uint64), ("ULongVarOf", .uint64),
        ("FloatVar", .float32), ("FloatVarOf", .float32),
        ("DoubleVar", .float64), ("DoubleVarOf", .float64),
        ("CPointerVar", .pointer), ("CPointerVarOf", .pointer),
        ("COpaquePointerVar", .pointer), ("CEnumVar", .int32),
        ("Vector128", .vector128),
        ("CStructVar", .aggregate), ("CVariable", .aggregate),
    ]
    return Dictionary(names.map { name, kind in
        (runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.\(name)"), kind)
    }, uniquingKeysWith: { first, _ in first })
}()

func runtimeCInteropVarKind(forNominalTypeID typeID: Int64) -> RuntimeCInteropVarKind? {
    runtimeCInteropNominalVarKinds[typeID]
}

func runtimeCInteropNominalTypeID(forTypeToken token: Int) -> Int64 {
    let wide = Int64(truncatingIfNeeded: token)
    guard wide & RuntimeTypeTokenEncoding.baseMask == RuntimeTypeTokenEncoding.nominalBase else {
        return 0
    }
    return (wide >> RuntimeTypeTokenEncoding.payloadShift) & RuntimeTypeTokenEncoding.payloadMask
}


// A token belongs to one allocation, not one numerical address. Aliases retain
// it after clear/free, so a later allocation reusing that address cannot make
// stale aliases live again.
final class RuntimeCInteropAllocation: @unchecked Sendable {
    let address: UInt
    private let lock = NSLock()
    private var live = true

    init(_ pointer: UnsafeMutableRawPointer) {
        address = UInt(bitPattern: pointer)
    }

    func withLive<T>(_ body: () -> T) -> T? {
        lock.lock()
        defer { lock.unlock() }
        guard live else { return nil }
        return body()
    }

    func release() {
        lock.lock()
        defer { lock.unlock() }
        guard live else { return }
        live = false
        free(UnsafeMutableRawPointer(bitPattern: address))
    }
}

@inline(__always)
func withLiveCInteropAllocation<T>(_ allocation: RuntimeCInteropAllocation?, _ body: () -> T) -> T? {
    if let allocation { return allocation.withLive(body) }
    return body()
}

final class RuntimeCInteropArenaBox: @unchecked Sendable {
    private let lock = NSLock()
    private var allocations: [RuntimeCInteropAllocation] = []
    private var deferredBlocks: [Int] = []
    private var cleared = false
    init() {}

    func addDeferred(_ block: Int) {
        lock.lock()
        defer { lock.unlock() }
        if cleared {
            runtimeStructuredPanic("kotlinx.cinterop: defer on a cleared scope")
        }
        deferredBlocks.append(block)
    }

    func allocate(size: Int, align: Int) -> RuntimeCInteropAllocation {
        lock.lock()
        defer { lock.unlock() }
        if cleared {
            runtimeStructuredPanic("kotlinx.cinterop: allocation into a cleared scope")
        }
        let byteSize = max(1, size)
        let raw: UnsafeMutableRawPointer
        if align > MemoryLayout<UnsafeMutableRawPointer>.alignment {
            var ptr: UnsafeMutableRawPointer?
            if posix_memalign(&ptr, align, byteSize) != 0 || ptr == nil {
                runtimeStructuredPanic("kotlinx.cinterop: allocation failed")
            }
            raw = ptr.unsafelyUnwrapped
        } else {
            guard let allocated = malloc(byteSize) else {
                runtimeStructuredPanic("kotlinx.cinterop: allocation failed")
            }
            raw = allocated
        }
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: byteSize)
        let allocation = RuntimeCInteropAllocation(raw)
        allocations.append(allocation)
        return allocation
    }

    /// Arena allocations are arena-owned; `free` on them releases immediately
    /// and untracks the address so `clear()` does not double-free it.
    func freeNow(_ address: UInt) -> Bool { freeNow(address, allocation: nil) }

    func freeNow(_ address: UInt, allocation expected: RuntimeCInteropAllocation?) -> Bool {
        lock.lock()
        guard let index = allocations.firstIndex(where: {
            $0.address == address && (expected == nil || $0 === expected)
        }) else {
            lock.unlock()
            return false
        }
        let allocation = allocations.remove(at: index)
        lock.unlock()
        allocation.release()
        return true
    }

    func clear(outThrown: UnsafeMutablePointer<Int>?) {
        lock.lock()
        if cleared {
            lock.unlock()
            return
        }
        cleared = true
        let deferred = deferredBlocks.reversed() as [Int]
        let addrs = allocations
        allocations.removeAll()
        deferredBlocks.removeAll()
        lock.unlock()

        var firstThrow = 0
        for block in deferred {
            var thrown = 0
            _ = kk_function_invoke_0(block, &thrown)
            if thrown != 0 && firstThrow == 0 {
                firstThrow = thrown
            }
        }
        for allocation in addrs {
            allocation.release()
        }
        if firstThrow != 0 {
            if let outThrown {
                outThrown.pointee = firstThrow
            } else {
                runtimeStructuredPanic("kotlinx.cinterop: defer block threw in a non-throwing clear()")
            }
        }
    }
}

final class RuntimeCInteropNativeHeapBox: @unchecked Sendable {
    private let lock = NSLock()
    private var allocations: [UInt: RuntimeCInteropAllocation] = [:]

    func allocate(size: Int, align: Int) -> RuntimeCInteropAllocation {
        let byteSize = max(1, size)
        let raw: UnsafeMutableRawPointer
        if align > MemoryLayout<UnsafeMutableRawPointer>.alignment {
            var ptr: UnsafeMutableRawPointer?
            if posix_memalign(&ptr, align, byteSize) != 0 || ptr == nil {
                runtimeStructuredPanic("kotlinx.cinterop: nativeHeap allocation failed")
            }
            raw = ptr.unsafelyUnwrapped
        } else {
            guard let allocated = malloc(byteSize) else {
                runtimeStructuredPanic("kotlinx.cinterop: nativeHeap allocation failed")
            }
            raw = allocated
        }
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: byteSize)
        let allocation = RuntimeCInteropAllocation(raw)
        lock.lock()
        allocations[allocation.address] = allocation
        lock.unlock()
        return allocation
    }

    func freeNow(_ address: UInt) -> Bool { freeNow(address, allocation: nil) }

    func freeNow(_ address: UInt, allocation expected: RuntimeCInteropAllocation?) -> Bool {
        lock.lock()
        guard let allocation = allocations[address],
              expected == nil || allocation === expected
        else {
            lock.unlock()
            return false
        }
        allocations.removeValue(forKey: address)
        lock.unlock()
        allocation.release()
        return true
    }
}

final class RuntimeCInteropNativePtrBox: @unchecked Sendable {
    let address: UInt
    let owner: AnyObject?
    let allocation: RuntimeCInteropAllocation?

    init(address: UInt, owner: AnyObject? = nil, allocation: RuntimeCInteropAllocation? = nil) {
        self.address = address
        self.owner = owner
        self.allocation = allocation
    }
}

/// `owner` keeps the arena alive while any var aliasing its memory survives.
final class RuntimeCInteropVarBox: @unchecked Sendable {
    let address: UInt
    let pointeeTypeID: Int64
    let owner: AnyObject?
    let allocation: RuntimeCInteropAllocation?

    init(
        address: UInt,
        pointeeTypeID: Int64,
        owner: AnyObject?,
        allocation: RuntimeCInteropAllocation? = nil
    ) {
        self.address = address
        self.pointeeTypeID = pointeeTypeID
        self.owner = owner
        self.allocation = allocation
    }
}


private let cinteropMemScopeTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.MemScope")
private let cinteropArenaTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.Arena")
private let cinteropArenaBaseTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.ArenaBase")
private let cinteropAutofreeScopeTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.AutofreeScope")
private let cinteropDeferScopeTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.DeferScope")
private let cinteropNativePlacementTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.NativePlacement")
private let cinteropNativeFreeablePlacementTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.NativeFreeablePlacement")
private let cinteropNativeHeapObjectTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.nativeHeap")
private let cinteropNativePtrTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.NativePtr")
private let cinteropCPointerTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.CPointer")
private let cinteropCVariableTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.CVariable")
private let cinteropCPrimitiveVarTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.CPrimitiveVar")
private let cinteropCPointedTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.CPointed")
private let cinteropNativePointedTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.NativePointed")
let cinteropByteVarTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.ByteVar")
private let cinteropByteVarOfTypeID = runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.ByteVarOf")

private func cinteropVariableClassID(for pointeeTypeID: Int64) -> Int64 {
    if pointeeTypeID == cinteropByteVarTypeID { return cinteropByteVarOfTypeID }
    return pointeeTypeID != 0 ? pointeeTypeID : cinteropCVariableTypeID
}

func registerCInteropRuntimeTypeMetadata() {
    runtimeStorage.withMetadataLock { state in
        if state.cinteropTypeEdgesRegistered {
            return
        }
        var edges: [(Int64, Int64)] = [
            (cinteropMemScopeTypeID, cinteropArenaBaseTypeID),
            (cinteropArenaTypeID, cinteropArenaBaseTypeID),
            (cinteropArenaBaseTypeID, cinteropAutofreeScopeTypeID),
            (cinteropAutofreeScopeTypeID, cinteropDeferScopeTypeID),
            (cinteropAutofreeScopeTypeID, cinteropNativePlacementTypeID),
            (cinteropNativeHeapObjectTypeID, cinteropNativeFreeablePlacementTypeID),
            (cinteropNativeFreeablePlacementTypeID, cinteropNativePlacementTypeID),
            (cinteropCPrimitiveVarTypeID, cinteropCVariableTypeID),
            (cinteropCVariableTypeID, cinteropCPointedTypeID),
            (cinteropCPointedTypeID, cinteropNativePointedTypeID),
        ]
        for name in [
            "BooleanVar", "BooleanVarOf", "ByteVar", "ByteVarOf",
            "UByteVar", "UByteVarOf", "ShortVar", "ShortVarOf",
            "UShortVar", "UShortVarOf", "IntVar", "IntVarOf",
            "UIntVar", "UIntVarOf", "LongVar", "LongVarOf",
            "ULongVar", "ULongVarOf", "FloatVar", "FloatVarOf",
            "DoubleVar", "DoubleVarOf", "CEnumVar",
        ] {
            edges.append((runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.\(name)"), cinteropCPrimitiveVarTypeID))
        }
        for name in ["CStructVar", "CPointerVar", "CPointerVarOf", "COpaquePointerVar", "Vector128"] {
            edges.append((runtimeStableNominalTypeID(fqName: "kotlinx.cinterop.\(name)"), cinteropCVariableTypeID))
        }
        for (child, parent) in edges {
            state.typeParents[child, default: []].insert(parent)
        }
        state.cinteropTypeEdgesRegistered = true
    }
}


func resolveCInteropArenaBox(from handle: Int) -> RuntimeCInteropArenaBox? {
    guard handle != 0, handle != runtimeNullSentinelInt,
          let ptr = UnsafeMutableRawPointer(bitPattern: handle),
          runtimeStorage.withGCLock({ $0.objectPointers.contains(UInt(bitPattern: ptr)) })
    else {
        return nil
    }
    return tryCast(ptr, to: RuntimeCInteropArenaBox.self)
}

func resolveCInteropNativeHeapBox(from handle: Int) -> RuntimeCInteropNativeHeapBox? {
    guard handle != 0, handle != runtimeNullSentinelInt,
          let ptr = UnsafeMutableRawPointer(bitPattern: handle),
          runtimeStorage.withGCLock({ $0.objectPointers.contains(UInt(bitPattern: ptr)) })
    else {
        return nil
    }
    return tryCast(ptr, to: RuntimeCInteropNativeHeapBox.self)
}

func resolveCInteropVarBox(from handle: Int) -> RuntimeCInteropVarBox? {
    guard handle != 0, handle != runtimeNullSentinelInt,
          let ptr = UnsafeMutableRawPointer(bitPattern: handle),
          runtimeStorage.withGCLock({ $0.objectPointers.contains(UInt(bitPattern: ptr)) })
    else {
        return nil
    }
    return tryCast(ptr, to: RuntimeCInteropVarBox.self)
}

func resolveCInteropNativePtrBox(from handle: Int) -> RuntimeCInteropNativePtrBox? {
    guard handle != 0, handle != runtimeNullSentinelInt,
          let ptr = UnsafeMutableRawPointer(bitPattern: handle),
          runtimeStorage.withGCLock({ $0.objectPointers.contains(UInt(bitPattern: ptr)) })
    else {
        return nil
    }
    return tryCast(ptr, to: RuntimeCInteropNativePtrBox.self)
}

func resolveCOpaquePointerBox(from handle: Int) -> RuntimeCOpaquePointerBox? {
    guard handle != 0, handle != runtimeNullSentinelInt,
          let ptr = UnsafeMutableRawPointer(bitPattern: handle),
          runtimeStorage.withGCLock({ $0.objectPointers.contains(UInt(bitPattern: ptr)) })
    else {
        return nil
    }
    return tryCast(ptr, to: RuntimeCOpaquePointerBox.self)
}


@_cdecl("kk_memscope_new")
public func kk_memscope_new() -> Int {
    registerCInteropRuntimeTypeMetadata()
    return registerRuntimeObject(
        RuntimeCInteropArenaBox(),
        typeID: cinteropMemScopeTypeID
    )
}

@_cdecl("kk_arena_new")
public func kk_arena_new() -> Int {
    registerCInteropRuntimeTypeMetadata()
    return registerRuntimeObject(
        RuntimeCInteropArenaBox(),
        typeID: cinteropArenaTypeID
    )
}

// Kotlin/Native exposes nativeHeap as a process-wide object. Its allocation
// registry must be the same registry used by every subsequent free access.
private let runtimeNativeHeap = RuntimeCInteropNativeHeapBox()

@_cdecl("kk_native_heap_get")
public func kk_native_heap_get() -> Int {
    registerCInteropRuntimeTypeMetadata()
    // The Swift singleton owns the object for the process lifetime. Register
    // the borrowed handle (as for runtime dispatcher singletons), so repeated
    // getters do not retain it and explicit object release cannot destroy it.
    let pointer = Unmanaged.passUnretained(runtimeNativeHeap).toOpaque()
    let key = UInt(bitPattern: pointer)
    runtimeStorage.withGCLock { state in
        state.objectPointers.insert(key)
        state.borrowedObjectPointers.insert(key)
    }
    let raw = Int(bitPattern: pointer)
    runtimeRegisterObjectType(rawValue: raw, classID: cinteropNativeHeapObjectTypeID)
    return raw
}


/// Returns a `NativePtr` box. `size` arrives as a boxed Long, `align` as a
/// boxed Int (unboxers pass raw ints through unchanged).
@_cdecl("kk_arena_alloc_raw")
public func kk_arena_alloc_raw(_ scope: Int, _ size: Int, _ align: Int) -> Int {
    let byteCount = kk_unbox_long(size)
    let alignment = max(1, kk_unbox_int(align))
    guard byteCount >= 0 else { return 0 }
    let owner: AnyObject
    let allocation: RuntimeCInteropAllocation
    if let arena = resolveCInteropArenaBox(from: scope) {
        allocation = arena.allocate(size: byteCount, align: alignment)
        owner = arena
    } else if let heap = resolveCInteropNativeHeapBox(from: scope) {
        allocation = heap.allocate(size: byteCount, align: alignment)
        owner = heap
    } else {
        return 0
    }
    return registerRuntimeObject(
        RuntimeCInteropNativePtrBox(address: allocation.address, owner: owner, allocation: allocation),
        typeID: cinteropNativePtrTypeID
    )
}

@_cdecl("kk_arena_alloc_var")
public func kk_arena_alloc_var(_ scope: Int, _ typeToken: Int) -> Int {
    guard let kind = runtimeCInteropVarKind(forTypeToken: typeToken) else {
        return 0
    }
    let typeID = runtimeCInteropNominalTypeID(forTypeToken: typeToken)
    let owner: AnyObject
    let allocation: RuntimeCInteropAllocation
    if let arena = resolveCInteropArenaBox(from: scope) {
        allocation = arena.allocate(size: kind.size, align: kind.align)
        owner = arena
    } else if let heap = resolveCInteropNativeHeapBox(from: scope) {
        allocation = heap.allocate(size: kind.size, align: kind.align)
        owner = heap
    } else {
        return 0
    }
    return registerRuntimeObject(
        RuntimeCInteropVarBox(
            address: allocation.address, pointeeTypeID: typeID, owner: owner, allocation: allocation
        ),
        typeID: typeID != 0 ? typeID : cinteropCVariableTypeID
    )
}

@_cdecl("kk_arena_alloc_array")
public func kk_arena_alloc_array(_ scope: Int, _ count: Int, _ typeToken: Int) -> Int {
    let elementCount = kk_unbox_long(count)
    guard elementCount >= 0,
          let kind = runtimeCInteropVarKind(forTypeToken: typeToken)
    else {
        return 0
    }
    let typeID = runtimeCInteropNominalTypeID(forTypeToken: typeToken)
    let (byteSize, overflow) = kind.size.multipliedReportingOverflow(by: max(1, elementCount))
    guard !overflow else { return 0 }
    let owner: AnyObject
    let allocation: RuntimeCInteropAllocation
    if let arena = resolveCInteropArenaBox(from: scope) {
        allocation = arena.allocate(size: byteSize, align: kind.align)
        owner = arena
    } else if let heap = resolveCInteropNativeHeapBox(from: scope) {
        allocation = heap.allocate(size: byteSize, align: kind.align)
        owner = heap
    } else {
        return 0
    }
    return registerRuntimeObject(
        RuntimeCPointerBox(address: allocation.address, pointeeTypeID: typeID, owner: owner, allocation: allocation),
        typeID: cinteropCPointerTypeID
    )
}

@_cdecl("kk_native_placement_free")
public func kk_native_placement_free(_ scope: Int, _ pointerHandle: Int) -> Int {
    let address: UInt
    let allocation: RuntimeCInteropAllocation?
    if let ptr = resolveCPointerBox(from: pointerHandle) {
        address = ptr.address
        allocation = ptr.allocation
    } else if let opaque = resolveCOpaquePointerBox(from: pointerHandle) {
        address = opaque.address
        allocation = nil
    } else if let varBox = resolveCInteropVarBox(from: pointerHandle) {
        address = varBox.address
        allocation = varBox.allocation
    } else if let nativePtr = resolveCInteropNativePtrBox(from: pointerHandle) {
        // allocRaw returns this box rather than a typed CPointer or CVariable.
        address = nativePtr.address
        allocation = nativePtr.allocation
    } else {
        return 0
    }
    if let arena = resolveCInteropArenaBox(from: scope) {
        _ = arena.freeNow(address, allocation: allocation)
        return 0
    }
    if let heap = resolveCInteropNativeHeapBox(from: scope) {
        _ = heap.freeNow(address, allocation: allocation)
    }
    return 0
}

@_cdecl("kk_defer_scope_defer")
public func kk_defer_scope_defer(_ scope: Int, _ block: Int) -> Int {
    guard let arena = resolveCInteropArenaBox(from: scope) else { return 0 }
    arena.addDeferred(block)
    return 0
}

/// Propagates the first deferred block exception through `outThrown` after
/// freeing all allocations.
@_cdecl("kk_arena_clear")
public func kk_arena_clear(_ scope: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard let arena = resolveCInteropArenaBox(from: scope) else { return 0 }
        arena.clear(outThrown: outThrown)
        return 0
    }
}


@_cdecl("kk_cvar_ptr")
public func kk_cvar_ptr(_ varHandle: Int) -> Int {
    guard let box = resolveCInteropVarBox(from: varHandle) else { return 0 }
    return registerRuntimeObject(
        RuntimeCPointerBox(address: box.address, pointeeTypeID: box.pointeeTypeID, owner: box.owner, allocation: box.allocation),
        typeID: cinteropCPointerTypeID
    )
}

@_cdecl("kk_cvar_raw_ptr")
public func kk_cvar_raw_ptr(_ varHandle: Int) -> Int {
    guard let box = resolveCInteropVarBox(from: varHandle) else { return 0 }
    return registerRuntimeObject(
        RuntimeCInteropNativePtrBox(address: box.address, owner: box.owner, allocation: box.allocation),
        typeID: cinteropNativePtrTypeID
    )
}

@inline(__always)
private func cinteropLoadValue(_ varHandle: Int, _ read: (UnsafeRawPointer) -> Int) -> Int {
    guard let box = resolveCInteropVarBox(from: varHandle),
          let ptr = UnsafeRawPointer(bitPattern: box.address)
    else {
        return 0
    }
    return withLiveCInteropAllocation(box.allocation) { read(ptr) } ?? 0
}

@inline(__always)
private func cinteropStoreValue(_ varHandle: Int, _ write: (UnsafeMutableRawPointer) -> Void) -> Int {
    guard let box = resolveCInteropVarBox(from: varHandle),
          let ptr = UnsafeMutableRawPointer(bitPattern: box.address)
    else {
        return 0
    }
    _ = withLiveCInteropAllocation(box.allocation) { write(ptr) }
    return 0
}

// Loads return raw scalars (primitive KIR temps carry raw values, like
// `__kk_atomic_int_load`); stores consume raw scalars via the passthrough
// unboxers so either representation is accepted.
@_cdecl("kk_cvar_bool_load")
public func kk_cvar_bool_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in ptr.load(as: UInt8.self) != 0 ? 1 : 0 }
}

@_cdecl("kk_cvar_bool_store")
public func kk_cvar_bool_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(of: UInt8(kk_unbox_bool(value) != 0 ? 1 : 0), as: UInt8.self)
    }
}

@_cdecl("kk_cvar_byte_load")
public func kk_cvar_byte_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in Int(Int8(bitPattern: ptr.load(as: UInt8.self))) }
}

@_cdecl("kk_cvar_byte_store")
public func kk_cvar_byte_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(of: UInt8(truncatingIfNeeded: kk_unbox_int(value)), as: UInt8.self)
    }
}

@_cdecl("kk_cvar_ubyte_load")
public func kk_cvar_ubyte_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in Int(ptr.load(as: UInt8.self)) }
}

@_cdecl("kk_cvar_ubyte_store")
public func kk_cvar_ubyte_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(of: UInt8(truncatingIfNeeded: kk_unbox_int(value)), as: UInt8.self)
    }
}

@_cdecl("kk_cvar_short_load")
public func kk_cvar_short_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in Int(ptr.load(as: Int16.self)) }
}

@_cdecl("kk_cvar_short_store")
public func kk_cvar_short_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(of: Int16(truncatingIfNeeded: kk_unbox_int(value)), as: Int16.self)
    }
}

@_cdecl("kk_cvar_ushort_load")
public func kk_cvar_ushort_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in Int(ptr.load(as: UInt16.self)) }
}

@_cdecl("kk_cvar_ushort_store")
public func kk_cvar_ushort_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(of: UInt16(truncatingIfNeeded: kk_unbox_int(value)), as: UInt16.self)
    }
}

@_cdecl("kk_cvar_int_load")
public func kk_cvar_int_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in Int(ptr.load(as: Int32.self)) }
}

@_cdecl("kk_cvar_int_store")
public func kk_cvar_int_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(of: Int32(truncatingIfNeeded: kk_unbox_int(value)), as: Int32.self)
    }
}

@_cdecl("kk_cvar_uint_load")
public func kk_cvar_uint_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in Int(ptr.load(as: UInt32.self)) }
}

@_cdecl("kk_cvar_uint_store")
public func kk_cvar_uint_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(of: UInt32(truncatingIfNeeded: kk_unbox_int(value)), as: UInt32.self)
    }
}

@_cdecl("kk_cvar_long_load")
public func kk_cvar_long_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in Int(ptr.load(as: Int64.self)) }
}

@_cdecl("kk_cvar_long_store")
public func kk_cvar_long_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(of: Int64(kk_unbox_long(value)), as: Int64.self)
    }
}

@_cdecl("kk_cvar_ulong_load")
public func kk_cvar_ulong_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in Int(truncatingIfNeeded: ptr.load(as: UInt64.self)) }
}

@_cdecl("kk_cvar_ulong_store")
public func kk_cvar_ulong_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(of: UInt64(bitPattern: Int64(kk_unbox_ulong(value))), as: UInt64.self)
    }
}

@_cdecl("kk_cvar_float_load")
public func kk_cvar_float_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in
        Int(ptr.load(as: Float.self).bitPattern)
    }
}

@_cdecl("kk_cvar_float_store")
public func kk_cvar_float_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(
            of: Float(bitPattern: UInt32(truncatingIfNeeded: kk_unbox_float(value))),
            as: Float.self
        )
    }
}

@_cdecl("kk_cvar_double_load")
public func kk_cvar_double_load(_ varHandle: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in
        Int(truncatingIfNeeded: ptr.load(as: Double.self).bitPattern)
    }
}

@_cdecl("kk_cvar_double_store")
public func kk_cvar_double_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        ptr.storeBytes(
            of: Double(bitPattern: UInt64(truncatingIfNeeded: kk_unbox_double(value))),
            as: Double.self
        )
    }
}

/// `CPointerVar.value` reads a pointer word out of storage; a nonzero word is
/// boxed as a CPointer handle, zero reads back as `null` (the sentinel).
/// `pointeeTypeToken` carries the pointee nominal type recovered from the
/// `CPointerVarOf<T>` instantiation at the call site so `pointed`/`get`/`plus`
/// keep the concrete pointee instead of degrading to the generic CVariable.
@_cdecl("kk_cvar_cpointer_load")
public func kk_cvar_cpointer_load(_ varHandle: Int, _ pointeeTypeToken: Int) -> Int {
    cinteropLoadValue(varHandle) { ptr in
        let address = ptr.load(as: UInt.self)
        guard address != 0 else { return runtimeNullSentinelInt }
        return registerRuntimeObject(
            RuntimeCPointerBox(
                address: address,
                pointeeTypeID: runtimeCInteropNominalTypeID(forTypeToken: pointeeTypeToken)
            ),
            typeID: cinteropCPointerTypeID
        )
    }
}

@_cdecl("kk_cvar_cpointer_store")
public func kk_cvar_cpointer_store(_ varHandle: Int, _ value: Int) -> Int {
    cinteropStoreValue(varHandle) { ptr in
        let address: UInt
        if let box = resolveCPointerBox(from: value) {
            address = box.address
        } else if let opaque = resolveCOpaquePointerBox(from: value) {
            address = opaque.address
        } else {
            address = 0
        }
        ptr.storeBytes(of: address, as: UInt.self)
    }
}


@_cdecl("kk_cpointer_pointed")
public func kk_cpointer_pointed(_ handle: Int) -> Int {
    guard let box = resolveCPointerBox(from: handle) else { return 0 }
    return registerRuntimeObject(
        RuntimeCInteropVarBox(
            address: box.address, pointeeTypeID: box.pointeeTypeID, owner: box.owner, allocation: box.allocation
        ),
        typeID: cinteropVariableClassID(for: box.pointeeTypeID)
    )
}

@_cdecl("kk_cpointer_get")
public func kk_cpointer_get(_ handle: Int, _ index: Int) -> Int {
    guard let box = resolveCPointerBox(from: handle) else { return 0 }
    let kind = runtimeCInteropVarKind(forNominalTypeID: box.pointeeTypeID) ?? .aggregate
    let offset = kk_unbox_int(index) &* kind.size
    return registerRuntimeObject(
        RuntimeCInteropVarBox(
            address: box.address &+ UInt(bitPattern: offset),
            pointeeTypeID: box.pointeeTypeID,
            owner: box.owner,
            allocation: box.allocation
        ),
        typeID: cinteropVariableClassID(for: box.pointeeTypeID)
    )
}

@_cdecl("kk_cpointer_reinterpret")
public func kk_cpointer_reinterpret(_ handle: Int, _ typeToken: Int) -> Int {
    guard let box = resolveCPointerBox(from: handle) else { return 0 }
    let typeID = runtimeCInteropNominalTypeID(forTypeToken: typeToken)
    return registerRuntimeObject(
        RuntimeCPointerBox(address: box.address, pointeeTypeID: typeID, owner: box.owner, allocation: box.allocation),
        typeID: cinteropCPointerTypeID
    )
}

@_cdecl("kk_cpointer_get_pointer")
public func kk_cpointer_get_pointer(_ handle: Int, _ scope: Int) -> Int {
    _ = scope
    return handle
}

@_cdecl("kk_cpointer_raw_ptr")
public func kk_cpointer_raw_ptr(_ handle: Int) -> Int {
    let box = resolveCPointerBox(from: handle)
    return registerRuntimeObject(
        RuntimeCInteropNativePtrBox(address: box?.address ?? 0, owner: box?.owner, allocation: box?.allocation),
        typeID: cinteropNativePtrTypeID
    )
}

@inline(__always)
private func cinteropIndexValue(_ raw: Int) -> Int {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw),
          runtimeIsRegisteredObjectPointer(UInt(bitPattern: ptr))
    else {
        return raw
    }
    if let intBox = tryCast(ptr, to: RuntimeIntBox.self) { return intBox.value }
    if let longBox = tryCast(ptr, to: RuntimeLongBox.self) { return longBox.value }
    return raw
}

@_cdecl("kk_cpointer_plus")
public func kk_cpointer_plus(_ handle: Int, _ index: Int) -> Int {
    guard handle != 0, handle != runtimeNullSentinelInt else {
        return handle == runtimeNullSentinelInt ? runtimeNullSentinelInt : 0
    }
    guard let box = resolveCPointerBox(from: handle) else { return 0 }
    let stride = runtimeCInteropVarKind(forNominalTypeID: box.pointeeTypeID)?.size ?? 0
    let offset = cinteropIndexValue(index) &* stride
    return registerRuntimeObject(
        RuntimeCPointerBox(
            address: box.address &+ UInt(bitPattern: offset),
            pointeeTypeID: box.pointeeTypeID,
            owner: box.owner,
            allocation: box.allocation
        ),
        typeID: cinteropCPointerTypeID
    )
}

@inline(__always)
private func cinteropStoreCPointerElement(
    _ handle: Int,
    _ index: Int,
    _ value: Int,
    _ write: (UnsafeMutableRawPointer, Int) -> Void
) -> Int {
    guard let box = resolveCPointerBox(from: handle),
          let base = UnsafeMutableRawPointer(bitPattern: box.address)
    else {
        return 0
    }
    let stride = runtimeCInteropVarKind(forNominalTypeID: box.pointeeTypeID)?.size ?? 0
    let offset = cinteropIndexValue(index) &* stride
    _ = withLiveCInteropAllocation(box.allocation) { write(base.advanced(by: offset), value) }
    return 0
}

@_cdecl("kk_cpointer_set_bool")
public func kk_cpointer_set_bool(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(of: UInt8(kk_unbox_bool(v) != 0 ? 1 : 0), as: UInt8.self)
    }
}

@_cdecl("kk_cpointer_set_byte")
public func kk_cpointer_set_byte(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(of: UInt8(truncatingIfNeeded: kk_unbox_int(v)), as: UInt8.self)
    }
}

@_cdecl("kk_cpointer_set_ubyte")
public func kk_cpointer_set_ubyte(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(of: UInt8(truncatingIfNeeded: kk_unbox_int(v)), as: UInt8.self)
    }
}

@_cdecl("kk_cpointer_set_short")
public func kk_cpointer_set_short(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(of: Int16(truncatingIfNeeded: kk_unbox_int(v)), as: Int16.self)
    }
}

@_cdecl("kk_cpointer_set_ushort")
public func kk_cpointer_set_ushort(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(of: UInt16(truncatingIfNeeded: kk_unbox_int(v)), as: UInt16.self)
    }
}

@_cdecl("kk_cpointer_set_int")
public func kk_cpointer_set_int(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(of: Int32(truncatingIfNeeded: kk_unbox_int(v)), as: Int32.self)
    }
}

@_cdecl("kk_cpointer_set_uint")
public func kk_cpointer_set_uint(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(of: UInt32(truncatingIfNeeded: kk_unbox_int(v)), as: UInt32.self)
    }
}

@_cdecl("kk_cpointer_set_long")
public func kk_cpointer_set_long(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(of: Int64(kk_unbox_long(v)), as: Int64.self)
    }
}

@_cdecl("kk_cpointer_set_ulong")
public func kk_cpointer_set_ulong(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(of: UInt64(bitPattern: Int64(kk_unbox_ulong(v))), as: UInt64.self)
    }
}

@_cdecl("kk_cpointer_set_float")
public func kk_cpointer_set_float(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(
            of: Float(bitPattern: UInt32(truncatingIfNeeded: kk_unbox_float(v))),
            as: Float.self
        )
    }
}

@_cdecl("kk_cpointer_set_double")
public func kk_cpointer_set_double(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        ptr.storeBytes(
            of: Double(bitPattern: UInt64(truncatingIfNeeded: kk_unbox_double(v))),
            as: Double.self
        )
    }
}

@_cdecl("kk_cpointer_set_cpointer")
public func kk_cpointer_set_cpointer(_ handle: Int, _ index: Int, _ value: Int) -> Int {
    cinteropStoreCPointerElement(handle, index, value) { ptr, v in
        let address: UInt
        if let box = resolveCPointerBox(from: v) {
            address = box.address
        } else if let opaque = resolveCOpaquePointerBox(from: v) {
            address = opaque.address
        } else {
            address = 0
        }
        ptr.storeBytes(of: address, as: UInt.self)
    }
}

@_cdecl("kk_interpret_cpointer")
public func kk_interpret_cpointer(_ nativePtrHandle: Int, _ typeToken: Int) -> Int {
    guard let box = resolveCInteropNativePtrBox(from: nativePtrHandle), box.address != 0 else {
        return runtimeNullSentinelInt
    }
    let typeID = runtimeCInteropNominalTypeID(forTypeToken: typeToken)
    return registerRuntimeObject(
        RuntimeCPointerBox(address: box.address, pointeeTypeID: typeID, owner: box.owner, allocation: box.allocation),
        typeID: cinteropCPointerTypeID
    )
}

@_cdecl("kk_long_to_cpointer")
public func kk_long_to_cpointer(_ value: Int, _ pointeeTypeToken: Int) -> Int {
    let ptrBox = resolveCInteropNativePtrBox(from: value)
    let address: UInt
    if let ptrBox {
        address = ptrBox.address
    } else {
        address = UInt(bitPattern: kk_unbox_long(value))
    }
    guard address != 0 else { return runtimeNullSentinelInt }
    let typeID = runtimeCInteropNominalTypeID(forTypeToken: pointeeTypeToken)
    return registerRuntimeObject(
        RuntimeCPointerBox(address: address, pointeeTypeID: typeID, owner: ptrBox?.owner, allocation: ptrBox?.allocation),
        typeID: cinteropCPointerTypeID
    )
}

@_cdecl("kk_cpointer_toKString")
public func kk_cpointer_toKString(_ handle: Int) -> Int {
    guard let box = resolveCPointerBox(from: handle),
          box.address != 0,
          let bytes = UnsafePointer<UInt8>(bitPattern: box.address)
    else {
        return runtimeNullSentinelInt
    }
    guard let string = withLiveCInteropAllocation(box.allocation, {
        var collected: [UInt8] = []
        var index = 0
        while bytes[index] != 0 {
            collected.append(bytes[index])
            index += 1
        }
        return String(decoding: collected, as: UTF8.self)
    }) else { return runtimeNullSentinelInt }
    return runtimeMakeStringRaw(string)
}


@_cdecl("kk_string_to_cptr")
public func kk_string_to_cptr(_ scope: Int, _ stringHandle: Int) -> Int {
    guard let swiftString = extractString(from: UnsafeMutableRawPointer(bitPattern: stringHandle))
    else {
        return runtimeNullSentinelInt
    }
    var bytes = Array(swiftString.utf8)
    bytes.append(0)
    let owner: AnyObject
    let allocation: RuntimeCInteropAllocation
    if let arena = resolveCInteropArenaBox(from: scope) {
        allocation = arena.allocate(size: bytes.count, align: 1)
        owner = arena
    } else if let heap = resolveCInteropNativeHeapBox(from: scope) {
        allocation = heap.allocate(size: bytes.count, align: 1)
        owner = heap
    } else {
        return runtimeNullSentinelInt
    }
    guard allocation.withLive({
        bytes.withUnsafeBytes { src in
            if let base = src.baseAddress, let dst = UnsafeMutableRawPointer(bitPattern: allocation.address) {
                dst.copyMemory(from: base, byteCount: bytes.count)
            }
        }
        return true
    }) == true else { return runtimeNullSentinelInt }
    return registerRuntimeObject(
        RuntimeCPointerBox(address: allocation.address, pointeeTypeID: cinteropByteVarTypeID, owner: owner, allocation: allocation),
        typeID: cinteropCPointerTypeID
    )
}

/// `CValuesRef.getPointer(scope)` — copies the buffered C bytes into the scope
/// so the returned pointer outlives the CValues handle.
@_cdecl("kk_cvalues_get_pointer")
public func kk_cvalues_get_pointer(_ cvaluesHandle: Int, _ scope: Int) -> Int {
    guard cvaluesHandle != 0, cvaluesHandle != runtimeNullSentinelInt,
          let ptr = UnsafeMutableRawPointer(bitPattern: cvaluesHandle),
          runtimeStorage.withGCLock({ $0.objectPointers.contains(UInt(bitPattern: ptr)) }),
          let box = tryCast(ptr, to: RuntimeCValuesBox.self),
          let base = box.storage.baseAddress
    else {
        return runtimeNullSentinelInt
    }
    let byteCount = box.storage.count
    let owner: AnyObject
    let allocation: RuntimeCInteropAllocation
    if let arena = resolveCInteropArenaBox(from: scope) {
        allocation = arena.allocate(size: byteCount, align: 8)
        owner = arena
    } else if let heap = resolveCInteropNativeHeapBox(from: scope) {
        allocation = heap.allocate(size: byteCount, align: 8)
        owner = heap
    } else {
        return runtimeNullSentinelInt
    }
    guard allocation.withLive({
        UnsafeMutableRawPointer(bitPattern: allocation.address)?.copyMemory(from: base, byteCount: byteCount)
        return true
    }) == true else { return runtimeNullSentinelInt }
    return registerRuntimeObject(
        RuntimeCPointerBox(address: allocation.address, pointeeTypeID: box.pointeeTypeID, owner: owner, allocation: allocation),
        typeID: cinteropCPointerTypeID
    )
}


@_cdecl("kk_native_ptr_toLong")
public func kk_native_ptr_toLong(_ handle: Int) -> Int {
    guard let box = resolveCInteropNativePtrBox(from: handle) else { return 0 }
    return Int(bitPattern: box.address)
}

@_cdecl("kk_native_null_ptr")
public func kk_native_null_ptr() -> Int {
    registerRuntimeObject(
        RuntimeCInteropNativePtrBox(address: 0),
        typeID: cinteropNativePtrTypeID
    )
}


@_cdecl("kk_cinterop_sizeof")
public func kk_cinterop_sizeof(_ typeToken: Int) -> Int {
    runtimeCInteropVarKind(forTypeToken: typeToken)?.size ?? 0
}

@_cdecl("kk_cinterop_alignof")
public func kk_cinterop_alignof(_ typeToken: Int) -> Int {
    runtimeCInteropVarKind(forTypeToken: typeToken)?.align ?? 0
}
