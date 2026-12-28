import Dispatch
import Foundation
import RuntimeCAtomics

struct HeapObjectRecord {
    let pointer: UnsafeMutableRawPointer
    let byteCount: Int
    let generation: UInt64
}

enum TracedGCReference {
    case heap(key: UInt, generation: UInt64)
    case managed(key: UInt, generation: UInt64)
    case result(key: UInt, generation: UInt64)
}

struct ActiveFrameRecord {
    let functionID: UInt32
    let frameBase: UnsafeMutableRawPointer?
    let rootCount: Int?
}

/// Class-backed on purpose (KUU-3850): every `kk_gc_shadow_set` used to route
/// through `shadowFrames[threadID]?[count - 1].slots[slot]`, which copied the
/// frame's slot table and the surrounding array on each write (CoW + malloc)
/// — several times per generated call. Class storage keeps slot writes
/// in place.
// Exclusivity is unchecked on the frame-record classes below: each is mutated
// only by its owning thread on the enrolled fast path, or under the GC lock,
// and the per-access dynamic checks were a quarter of generated call overhead.
final class GCShadowFrame {
    @exclusivity(unchecked) var slots: [Int: Int] = [:]
    /// The ABI's reserved slots `-1` (returned value) and `-2` (thrown
    /// exception), held until the caller records them in its own slots.
    /// Fields rather than `slots` keys: every slot write checks both, and
    /// each dictionary probe costs a SipHash.
    @exclusivity(unchecked) var returnHandoff: Int?
    @exclusivity(unchecked) var thrownHandoff: Int?
    @exclusivity(unchecked) var handoffs: Set<Int> = []
    @exclusivity(unchecked) var pendingReturnHandoffs: Set<Int> = []
    // Generated frames publish their precise root slots here
    // (kk_gc_frame_enter) instead of a separate GCActiveFrameStack record.
    @exclusivity(unchecked) var rootSlots: UnsafeMutableRawPointer?
    @exclusivity(unchecked) var rootCount = 0
    // The generated function's logical stack-trace entry; classNameRaw == 0
    // means the frame carries none (runtime helper or untraced frame).
    @exclusivity(unchecked) var stackTrace = RuntimeLogicalStackTraceFrame(
        classNameRaw: 0, methodNameRaw: 0, fileNameRaw: 0, line: 0
    )

    func clearReturnHandoffs(matching value: Int) {
        if returnHandoff == value {
            returnHandoff = nil
        }
        if thrownHandoff == value {
            thrownHandoff = nil
        }
    }

    func resetForReuse() {
        if !slots.isEmpty { slots.removeAll(keepingCapacity: true) }
        returnHandoff = nil
        thrownHandoff = nil
        if !handoffs.isEmpty { handoffs.removeAll(keepingCapacity: true) }
        if !pendingReturnHandoffs.isEmpty { pendingReturnHandoffs.removeAll(keepingCapacity: true) }
        rootSlots = nil
        rootCount = 0
        stackTrace.classNameRaw = 0
    }
}

// Frames above `depth` stay allocated (reset) for reuse, so a generated call's
// push/pop only moves `depth` instead of shuffling frame objects between arrays.
final class GCShadowFrameStack {
    private static let retainedSpareFrames = 64
    @exclusivity(unchecked) private var storage: [GCShadowFrame] = []
    @exclusivity(unchecked) private(set) var depth = 0
    // Frames currently carrying precise root slots. kk_gc_frame_leave used to
    // add a pending root whenever the leaving frame held its thread's only
    // root record; kk_gc_frame_exit keeps that condition via this count.
    @exclusivity(unchecked) private(set) var rootFrameCount = 0
    @exclusivity(unchecked) private(set) var tracedFrameCount = 0

    var frames: ArraySlice<GCShadowFrame> { storage[..<depth] }

    var top: GCShadowFrame? { depth > 0 ? storage[depth - 1] : nil }

    func frame(at index: Int) -> GCShadowFrame { storage[index] }

    func push(
        rootSlots: UnsafeMutableRawPointer? = nil,
        rootCount: Int = 0,
        stackTrace: RuntimeLogicalStackTraceFrame? = nil
    ) {
        if depth == storage.count { storage.append(GCShadowFrame()) }
        let frame = storage[depth]
        if rootCount > 0, let rootSlots {
            frame.rootSlots = rootSlots
            frame.rootCount = rootCount
            rootFrameCount += 1
        }
        if let stackTrace, stackTrace.classNameRaw != 0 {
            frame.stackTrace = stackTrace
            tracedFrameCount += 1
        }
        depth += 1
    }

    // Innermost frame carrying a stack-trace entry (frames pushed by runtime
    // helpers carry none and may sit above it).
    var topTracedFrame: GCShadowFrame? {
        guard tracedFrameCount > 0 else { return nil }
        var index = depth - 1
        while index >= 0 {
            if storage[index].stackTrace.classNameRaw != 0 { return storage[index] }
            index -= 1
        }
        return nil
    }

    func pop() {
        depth -= 1
        if storage[depth].rootCount > 0 { rootFrameCount -= 1 }
        if storage[depth].stackTrace.classNameRaw != 0 { tracedFrameCount -= 1 }
        storage[depth].resetForReuse()
        let spare = storage.count - depth
        if spare > Self.retainedSpareFrames {
            storage.removeLast(spare - Self.retainedSpareFrames)
        }
    }
}

final class GCActiveFrameStack {
    @exclusivity(unchecked) var records: [ActiveFrameRecord] = []
}

final class RuntimeGCThreadFrameCache {
    @exclusivity(unchecked) var activeStack: GCActiveFrameStack?
    @exclusivity(unchecked) var shadowStack: GCShadowFrameStack?
    // Entries pushed through the legacy kk_runtime_stack_trace_enter, each
    // with the shadow stack's tracedFrameCount at push time so the logical
    // trace can interleave them with frame-owned entries.
    @exclusivity(unchecked) var legacyStackTrace: [(frame: RuntimeLogicalStackTraceFrame, tracedFramesBelow: Int)] = []
}

private let runtimeGCThreadFrameCacheKey = makePthreadKey()

@inline(__always)
func runtimeGCThreadFrameCache() -> RuntimeGCThreadFrameCache {
    if let cached: RuntimeGCThreadFrameCache = pthreadGetValue(runtimeGCThreadFrameCacheKey) {
        return cached
    }
    let cache = RuntimeGCThreadFrameCache()
    pthreadSetValue(runtimeGCThreadFrameCacheKey, cache)
    return cache
}

/// `ObjectIdentifier(Thread.current)` costs an Objective-C
/// `+[NSThread currentThread]` round trip per call, and GC frame entry points
/// run several times per generated call (KUU-3850). The same `ObjectIdentifier`
/// is cached in a pthread TLS slot: Darwin keeps one `NSThread` instance per
/// OS thread, so the cached key is identical to what the uncached path
/// produces. Keep that object alive through the pthread destructor so its
/// identifier cannot be reused before abandoned registrations are removed.
private let runtimeGCThreadIDKey: pthread_key_t = {
    var key = pthread_key_t()
    #if canImport(Glibc) || canImport(Musl)
    let status = pthread_key_create(&key) { (ptr: UnsafeMutableRawPointer?) in
        guard let ptr else { return }
        runtimeGCThreadIDDestroyed(ptr)
    }
    #else
    let status = pthread_key_create(&key) { (ptr: UnsafeMutableRawPointer) in
        runtimeGCThreadIDDestroyed(ptr)
    }
    #endif
    precondition(status == 0, "Unable to create GC thread identity TLS key")
    return key
}()

private func runtimeGCThreadIDDestroyed(_ pointer: UnsafeMutableRawPointer) {
    // Do not ask Thread.current or consult other TLS keys: their destructors
    // may already have run. The retained identity is the original map key.
    let thread = Unmanaged<Thread>.fromOpaque(pointer).takeRetainedValue()
    runtimeGCDiscardExitedThread(ObjectIdentifier(thread))
    withExtendedLifetime(thread) {}
}

/// Called only after a thread has stopped executing managed code. Remove its
/// published roots first, then retire the coordinator registration. A collector
/// waiting for an active mutator must not wake before its stacks are gone.
/// Never hold gcLock and the coordinator condition lock at the same time.
func runtimeGCDiscardExitedThread(_ threadID: ObjectIdentifier) {
    runtimeStorage.withGCLock { state in
        state.shadowFrames.removeValue(forKey: threadID)
        state.activeFrames.removeValue(forKey: threadID)
        runtimeClearThreadPendingGCRootsLocked(threadID: threadID, state: &state)
    }
    runtimeGCSafepoints.discardExitedThread(threadID)
}

@inline(__always)
func runtimeGCCurrentThreadID() -> ObjectIdentifier {
    if let cached = pthread_getspecific(runtimeGCThreadIDKey) {
        return ObjectIdentifier(
            Unmanaged<AnyObject>.fromOpaque(cached).takeUnretainedValue()
        )
    }
    let thread = Thread.current
    let retained = Unmanaged.passRetained(thread)
    let status = pthread_setspecific(runtimeGCThreadIDKey, retained.toOpaque())
    if status != 0 {
        retained.release()
        preconditionFailure("Unable to register GC thread identity")
    }
    return ObjectIdentifier(thread)
}

@discardableResult
func runtimeWithQuiescentGCFrames(_ body: () -> Void) -> Bool {
    runtimeWithQuiescentGCFramesResult {
        body()
        return true
    }
}

@discardableResult
func runtimeWithQuiescentGCFramesResult(_ body: () -> Bool) -> Bool {
    runtimeGCSafepoints.withQuiescentFramesResult(body)
}

final class RuntimeGCResetWorkLease: @unchecked Sendable {
    private let lock = NSLock()
    private var active = true

    init() {
        runtimeGCSafepoints.beginResetWork()
        runtimeStorage.withGCLock { $0.pendingResetWork += 1 }
    }

    func finish() {
        lock.lock()
        guard active else {
            lock.unlock()
            return
        }
        active = false
        lock.unlock()
        runtimeStorage.withGCLock { $0.pendingResetWork -= 1 }
        runtimeGCSafepoints.endResetWork()
    }

    deinit { finish() }
}

/// Total multiplicity across `pendingGCRootCountsByThread`, mirrored for the
/// safepoint fast path. Written only under the GC lock; a stale zero is safe
/// because a concurrent add bumps the transient epoch and is retired at the
/// next safepoint.
nonisolated(unsafe) private let runtimeGCPendingRootTotal: UnsafeMutablePointer<Int> = {
    let cell = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    cell.initialize(to: 0)
    return cell
}()

@inline(__always)
private func runtimeGCAddPendingRootTotal(_ delta: Int) {
    _ = kkrt_atomic_word_fetch_add(runtimeGCPendingRootTotal, delta)
}

/// Bumped (under the GC lock) whenever any thread adds transient state that
/// `clearTransientReturnHandoffsLocked` retires: a frame's `-1`/`-2` return
/// slots, `handoffs`, `pendingReturnHandoffs`, or a thread pending root.
/// Generated code reaches a safepoint on every loop iteration, so the
/// safepoint skips the GC lock while the counter still equals the value this
/// thread last cleared at — no thread can have added anything to clear since.
nonisolated(unsafe) private let runtimeGCTransientEpoch: UnsafeMutablePointer<Int> = {
    let cell = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    cell.initialize(to: 0)
    return cell
}()

private let runtimeGCTransientClearedEpochKey: pthread_key_t = {
    var key = pthread_key_t()
    pthread_key_create(&key, nil)
    return key
}()

@inline(__always)
func runtimeNoteTransientGCStateLocked() {
    _ = kkrt_atomic_word_fetch_add(runtimeGCTransientEpoch, 1)
}

@discardableResult
func runtimeRecordShadowHandoffLocked(
    _ value: Int, threadID: ObjectIdentifier, state: inout GCState
) -> Bool {
    guard value != 0, value != runtimeNullSentinelInt,
          let topFrame = state.shadowFrames[threadID]?.top else { return false }
    topFrame.handoffs.insert(value)
    runtimeNoteTransientGCStateLocked()
    return true
}

final class RuntimeStorageHeapRoots {
    weak var storage: AnyObject?
    var fields: [Int: UInt]

    init(storage: AnyObject, fields: [Int: UInt]) {
        self.storage = storage
        self.fields = fields
    }
}

final class RuntimeTracedLeaseRoots {
    weak var storage: AnyObject?
    let references: [TracedGCReference]

    init(storage: AnyObject, references: [TracedGCReference]) {
        self.storage = storage
        self.references = references
    }
}

final class RuntimeCoroutineRootStorage {}

final class RuntimeGCRootedValue {
    let value: Int
    private let gcRootStorage = RuntimeCoroutineRootStorage()

    init(_ value: Int) {
        self.value = value
        runtimeStorage.withGCLock { state in
            runtimeRecordCoroutineHeapRootsLocked([value], storage: gcRootStorage, state: &state)
        }
    }

    func rootedValue() -> Int {
        withExtendedLifetime(self) {
            let threadID = runtimeGCCurrentThreadID()
            runtimeStorage.withGCLock { state in
                runtimeRecordShadowHandoffLocked(value, threadID: threadID, state: &state)
            }
            return value
        }
    }
}

struct FrameMapDescriptorC {
    let rootCount: UInt32
    let rootOffsets: UnsafePointer<Int32>?
}

/// `typeToken` uniquely identifies a `KClass<T>` at runtime for every token
/// that carries a real classifier identity, so caching by it alone ensures
/// stable hits across repeated evaluations. Ambiguous (unknown-base) tokens
/// all encode to 0 — `Nothing`, erased bounds, unresolved types — so the
/// decoded name hint joins the key for those; `nil` for everything else.
struct KClassCacheKey: Hashable {
    let typeToken: Int
    let ambiguousNameHint: String?
    /// KUU-4018: JVM array Class objects are reified per component type
    /// (`Integer[].class != String[].class`). `Array<E>::class` keys on the
    /// interned `RuntimeArrayComponentType` descriptor id of E here; 0 for
    /// every non-array classifier and for erased/unknown element identity,
    /// which keeps the plain `__kk_kclass_create` interning behaviour.
    let arrayComponent: Int
}

struct JavaClassCacheKey: Hashable {
    let typeToken: Int
    var runtimeClassName: String? = nil
    var functionIdentity: Int? = nil
    var enclosingClassName: String? = nil
}

struct RuntimeGCRootSetCounts {
    var threadLocalReferences: Int64 = 0
    var stackReferences: Int64 = 0
    var globalReferences: Int64 = 0
    var stableReferences: Int64 = 0
}

struct RuntimeGCMarkSweepStats {
    var markedCount: Int64 = 0
    var sweptCount: Int64 = 0
    var keptCount: Int64 = 0
    var memoryUsageBeforeBytes: Int64 = 0
    var memoryUsageAfterBytes: Int64 = 0
    var rootSet = RuntimeGCRootSetCounts()
}

struct RuntimeGCInfoSnapshot {
    var epoch: Int64
    var startTimeNs: Int64
    var endTimeNs: Int64
    var firstPauseRequestTimeNs: Int64
    var firstPauseStartTimeNs: Int64
    var firstPauseEndTimeNs: Int64
    var secondPauseRequestTimeNs: Int64?
    var secondPauseStartTimeNs: Int64?
    var secondPauseEndTimeNs: Int64?
    var postGcCleanupTimeNs: Int64?
    var rootSet: RuntimeGCRootSetCounts
    var markedCount: Int64
    var sweptCount: Int64
    var keptCount: Int64
    var memoryUsageBeforeBytes: Int64
    var memoryUsageAfterBytes: Int64

    /// Field order is part of the Kotlin-facing ABI: `GC.kt`'s `__lastGCInfo`
    /// unpacks these indices into the GCInfo constructor. Absent optional
    /// timestamps serialize as `runtimeNullSentinelInt` (Int64.min).
    var serializedFieldValues: [Int] {
        func ns(_ value: Int64?) -> Int {
            guard let value else { return runtimeNullSentinelInt }
            return Int(clamping: value)
        }
        return [
            Int(clamping: epoch),
            Int(clamping: startTimeNs),
            Int(clamping: endTimeNs),
            Int(clamping: firstPauseRequestTimeNs),
            Int(clamping: firstPauseStartTimeNs),
            Int(clamping: firstPauseEndTimeNs),
            ns(secondPauseRequestTimeNs),
            ns(secondPauseStartTimeNs),
            ns(secondPauseEndTimeNs),
            ns(postGcCleanupTimeNs),
            Int(clamping: rootSet.threadLocalReferences),
            Int(clamping: rootSet.stackReferences),
            Int(clamping: rootSet.globalReferences),
            Int(clamping: rootSet.stableReferences),
            Int(clamping: markedCount),
            Int(clamping: sweptCount),
            Int(clamping: keptCount),
            Int(clamping: memoryUsageBeforeBytes),
            Int(clamping: memoryUsageAfterBytes),
        ]
    }
}

struct GCState {
    private(set) var heapObjects: [UInt: HeapObjectRecord] = [:]
    /// Exact bytes in registered raw heap allocations, including their headers.
    /// ARC/managedObjectPointers do not have a byte-count record here.
    private(set) var liveHeapBytes: UInt64 = 0
    var nextHeapGeneration: UInt64 = 0
    var managedObjectPointers: Set<UInt> = []
    var managedObjectGenerations: [UInt: UInt64] = [:]
    var nextManagedObjectGeneration: UInt64 = 0
    var pendingGCRoots: Set<UInt> = []
    var pendingGCRootCountsByThread: [ObjectIdentifier: [UInt: Int]] = [:]
    /// ARC releases are deferred until after `gcLock` is released so object
    /// deinitializers may safely call back into the runtime.
    var retiredManagedObjects: [UnsafeMutableRawPointer] = []
    var nextForeignResourceToken: Int = 1
    var foreignResources: [Int: RuntimeForeignResourceLease] = [:]
    var retiredForeignResources: [RuntimeForeignResourceLease] = []
    var objectPointers = RuntimePointerSet()
    var retainedAtomicReferenceHandles: Set<UInt> = []
    var retainedObjectHeapFields: [UInt: [Int: UInt]] = [:]
    var tracedObjectReferences: [UInt: [TracedGCReference]] = [:]
    var tracedResultGenerations: [UInt: UInt64] = [:]
    var nextTracedResultGeneration: UInt64 = 0
    var tracedResultLeaseRoots: [ObjectIdentifier: RuntimeTracedLeaseRoots] = [:]
    var retainedArrayHeapFields: [ObjectIdentifier: RuntimeStorageHeapRoots] = [:]
    var arrayStorageByOwner: [UInt: ObjectIdentifier] = [:]
    var objectJobHandles: [UInt: Int] = [:]
    var retainedCoroutineHeapFields: [ObjectIdentifier: RuntimeStorageHeapRoots] = [:]
    var retainedFutureHeapFields: [ObjectIdentifier: RuntimeStorageHeapRoots] = [:]
    var borrowedObjectPointers: Set<UInt> = []
    var unitBoxPointer: UInt? = nil
    var globalRootSlots: Set<UInt> = []
    var globalWordRootSlots: Set<UInt> = []
    /// Mirror thread-local words so collection never dereferences TLS storage
    /// after its owning thread exits.
    var threadLocalGlobalValues: [ObjectIdentifier: [UInt: Int]] = [:]
    var frameMaps: [UInt32: [Int32]] = [:]
    var activeFrames: [ObjectIdentifier: GCActiveFrameStack] = [:]
    var shadowFrames: [ObjectIdentifier: GCShadowFrameStack] = [:]
    var pendingResetWork = 0
    var coroutineRoots: Set<UInt> = []
    /// Per-target refcount for `kotlin.native.ref.Pinned<T>` (kk_pin_object/
    /// kk_unpin_object). Every pin call returns an independent `RuntimePinnedBox`
    /// handle, so the same target may be pinned by several handles at once;
    /// the GC root must survive until the last handle unpins. A plain
    /// membership set would let one handle's unpin drop the root while a
    /// sibling pin is still held, leaving it dangling into freed memory.
    var pinnedObjectCounts: [UInt: Int] = [:]
    var stableRefCounts: [UInt: Int] = [:]
    /// Kotlin/JVM reference-identity cache for `kk_box_*` primitive boxing:
    /// Boolean (both values), Char (0..127), and Int/Long/Short/Byte
    /// (-128..127) boxes share one canonical object per value, so `===` on
    /// two independently boxed values matches the JVM. Keys are
    /// `(primitiveTypeBase << 32) | payloadBits`; values are tagged handles.
    /// Unsigned kinds and Float/Double are deliberately absent — JVM does
    /// not cache them.
    var identityPrimitiveBoxCache: [Int64: Int] = [:]
    /// Tagged handles minted through `identityPrimitiveBoxCache`. A shared
    /// cache box must never be nominal-type tagged in place, so
    /// `kk_tag_value_class_box` consults this set and clones instead.
    var identityPrimitiveBoxHandles: Set<UInt> = []
    var enumIdentityBoxCache: [RuntimeEnumBoxCacheKey: Int] = [:]
    var gcEpoch: Int64 = 0
    var lastGCInfo: RuntimeGCInfoSnapshot? = nil

    // Callers hold gcLock for each registry mutation. UInt64 keeps the
    // counter exact even above the range of the signed GCInfo ABI fields.
    fileprivate mutating func registerHeapObject(_ pointer: UnsafeMutableRawPointer, byteCount: Int) {
        let key = UInt(bitPattern: pointer)
        precondition(heapObjects[key] == nil, "Managed heap address is already registered")
        precondition(nextHeapGeneration < UInt64.max, "Managed heap generation exhausted")
        precondition(byteCount >= 0, "Managed heap allocation size must be nonnegative")
        let (total, overflow) = liveHeapBytes.addingReportingOverflow(UInt64(byteCount))
        precondition(!overflow, "Managed heap byte count exhausted")
        nextHeapGeneration += 1
        runtimePointerSetWidenBounds(key)
        heapObjects[key] = HeapObjectRecord(
            pointer: pointer,
            byteCount: byteCount,
            generation: nextHeapGeneration
        )
        liveHeapBytes = total
    }

    // Removing a registration does not release the pointer; callers modeling
    // storage reuse are responsible for its lifetime and any re-registration.
    @discardableResult
    mutating func removeHeapObjectRegistration(forKey key: UInt) -> HeapObjectRecord? {
        guard let record = heapObjects.removeValue(forKey: key) else { return nil }
        liveHeapBytes -= UInt64(record.byteCount)
        return record
    }

    fileprivate mutating func clearHeapObjectRegistrations() {
        heapObjects.removeAll(keepingCapacity: false)
        liveHeapBytes = 0
    }

    fileprivate mutating func installHeapSweepSurvivors(
        _ survivors: [UInt: HeapObjectRecord], sweptBytes: UInt64
    ) {
        heapObjects = survivors
        liveHeapBytes -= sweptBytes
    }
}

func runtimeAddPendingGCRootLocked(_ key: UInt, threadID: ObjectIdentifier, state: inout GCState) {
    state.pendingGCRoots.insert(key)
    state.pendingGCRootCountsByThread[threadID, default: [:]][key, default: 0] += 1
    runtimeGCAddPendingRootTotal(1)
    runtimeNoteTransientGCStateLocked()
}

func runtimeConsumePendingGCRootLocked(_ key: UInt, threadID: ObjectIdentifier, state: inout GCState) {
    // `pendingGCRoots` only gains a key together with a per-thread count, so
    // when this thread holds none the scan below cannot change anything —
    // and every root-slot store lands here, mostly with unrelated values.
    guard let current = state.pendingGCRootCountsByThread[threadID]?[key] else { return }
    if current <= 1 {
        state.pendingGCRootCountsByThread[threadID]?.removeValue(forKey: key)
        if state.pendingGCRootCountsByThread[threadID]?.isEmpty == true {
            state.pendingGCRootCountsByThread.removeValue(forKey: threadID)
        }
    } else {
        state.pendingGCRootCountsByThread[threadID]?[key] = current - 1
    }
    runtimeGCAddPendingRootTotal(-1)
    let hasRemainingOwner = state.pendingGCRootCountsByThread.values.contains { ($0[key] ?? 0) > 0 }
    if !hasRemainingOwner {
        state.pendingGCRoots.remove(key)
    }
}

func runtimeRemovePendingGCRootLocked(_ key: UInt, state: inout GCState) {
    state.pendingGCRoots.remove(key)
    var removedCount = 0
    for threadID in Array(state.pendingGCRootCountsByThread.keys) {
        if let count = state.pendingGCRootCountsByThread[threadID]?.removeValue(forKey: key) {
            removedCount += count
        }
        if state.pendingGCRootCountsByThread[threadID]?.isEmpty == true {
            state.pendingGCRootCountsByThread.removeValue(forKey: threadID)
        }
    }
    if removedCount > 0 {
        runtimeGCAddPendingRootTotal(-removedCount)
    }
}

func runtimeClearThreadPendingGCRootsLocked(threadID: ObjectIdentifier, state: inout GCState) {
    guard let threadCounts = state.pendingGCRootCountsByThread.removeValue(forKey: threadID) else {
        return
    }
    runtimeGCAddPendingRootTotal(-threadCounts.values.reduce(0, +))
    for key in threadCounts.keys {
        let hasRemainingOwner = state.pendingGCRootCountsByThread.values.contains { ($0[key] ?? 0) > 0 }
        if !hasRemainingOwner {
            state.pendingGCRoots.remove(key)
        }
    }
}

private extension GCState {
    @inline(__always)
    borrowing func trackedHeapFields<Element>(
        _ values: [Element], rawValue: (Element) -> Int?
    ) -> [Int: UInt] {
        var fields: [Int: UInt] = [:]
        for (index, value) in values.enumerated() {
            guard let raw = rawValue(value) else { continue }
            let key = UInt(bitPattern: raw)
            if heapObjects[key] != nil || objectPointers.contains(key) {
                fields[index] = key
            }
        }
        return fields
    }
}

func runtimeRecordCoroutineHeapRootsLocked(
    _ values: [Int], storage: RuntimeCoroutineRootStorage, state: inout GCState
) {
    let storageID = ObjectIdentifier(storage)
    let fields = state.trackedHeapFields(values, rawValue: { $0 })
    if fields.isEmpty {
        state.retainedCoroutineHeapFields.removeValue(forKey: storageID)
    } else {
        state.retainedCoroutineHeapFields[storageID] = RuntimeStorageHeapRoots(storage: storage, fields: fields)
    }
}

enum RuntimeCompletionHandoff {
    case all
    case valueOrExceptionWhenCompleted
    case exceptionWhenCompleted
    case exception
}

func runtimeRecordCompletionHandoffLocked(
    _ handoff: RuntimeCompletionHandoff, completed: Bool, value: Int, exception: Int,
    threadID: ObjectIdentifier, state: inout GCState
) {
    switch handoff {
    case .all:
        runtimeRecordShadowHandoffLocked(value, threadID: threadID, state: &state)
        runtimeRecordShadowHandoffLocked(exception, threadID: threadID, state: &state)
    case .valueOrExceptionWhenCompleted:
        if completed {
            runtimeRecordShadowHandoffLocked(exception == 0 ? value : exception, threadID: threadID, state: &state)
        }
    case .exceptionWhenCompleted:
        if completed { runtimeRecordShadowHandoffLocked(exception, threadID: threadID, state: &state) }
    case .exception:
        runtimeRecordShadowHandoffLocked(exception, threadID: threadID, state: &state)
    }
}

func recordRetainedBoxManagedHeapFieldsLocked(_ box: AnyObject, owner: UInt, state: inout GCState) {
    if let array = box as? RuntimeArrayBox {
        array.recordManagedHeapFieldsLocked(owner: owner, state: &state)
    } else if let list = box as? RuntimeListBox, let storageID = list.gcArrayStorageID() {
        state.arrayStorageByOwner[owner] = storageID
    } else if let function = box as? RuntimeFunctionValueBox {
        let capture = UInt(bitPattern: function.closureRaw)
        if state.heapObjects[capture] != nil || state.objectPointers.contains(capture) {
            state.retainedObjectHeapFields[owner] = [-1: capture]
        }
    } else if let sequence = box as? RuntimeSequenceBox {
        recordDelegatedSequenceReferencesLocked(sequence.delegatedSourceReferences, owner: owner, state: &state)
    } else if let iterator = box as? RuntimeSequenceIteratorBox {
        recordDelegatedSequenceReferencesLocked(iterator.delegatedSourceReferences, owner: owner, state: &state)
    } else if let pair = box as? RuntimePairBox {
        recordRetainedBoxManagedHeapValuesLocked(
            [pair.firstValue, pair.secondValue], owner: owner, state: &state
        )
    } else if let triple = box as? RuntimeTripleBox {
        recordRetainedBoxManagedHeapValuesLocked(
            [triple.firstValue, triple.secondValue, triple.thirdValue], owner: owner, state: &state
        )
    } else if let result = box as? RuntimeResultBox {
        let payload = result.isSuccess ? result.value : result.exception
        let child = UInt(bitPattern: payload)
        let reference: TracedGCReference?
        if let allocation = state.heapObjects[child] {
            reference = .heap(key: child, generation: allocation.generation)
        } else if let generation = state.managedObjectGenerations[child] {
            reference = .managed(key: child, generation: generation)
        } else if let generation = state.tracedResultGenerations[child] {
            reference = .result(key: child, generation: generation)
        } else {
            reference = nil
        }
        if let reference {
            if state.tracedResultGenerations[owner] == nil {
                precondition(state.nextTracedResultGeneration < UInt64.max, "Result generation exhausted")
                state.nextTracedResultGeneration += 1
                state.tracedResultGenerations[owner] = state.nextTracedResultGeneration
            }
            state.tracedObjectReferences[owner] = [reference]
        } else {
            state.tracedObjectReferences.removeValue(forKey: owner)
            state.tracedResultGenerations.removeValue(forKey: owner)
        }
    }
}

private func recordDelegatedSequenceReferencesLocked(
    _ references: [Int], owner: UInt, state: inout GCState
) {
    let fields = state.trackedHeapFields(references, rawValue: { $0 })
    if fields.isEmpty {
        state.retainedObjectHeapFields.removeValue(forKey: owner)
    } else {
        state.retainedObjectHeapFields[owner] = fields
    }
}

private func recordRetainedBoxManagedHeapValuesLocked(
    _ values: [RuntimeValue], owner: UInt, state: inout GCState
) {
    let fields = state.trackedHeapFields(values, rawValue: { $0.childReferenceRawValue })
    if fields.isEmpty {
        state.retainedObjectHeapFields.removeValue(forKey: owner)
    } else {
        state.retainedObjectHeapFields[owner] = fields
    }
}

struct MetadataState {
    var kClassBoxCache: [KClassCacheKey: Int] = [:]
    var javaClassCache: [JavaClassCacheKey: Int] = [:]
    var primitiveJavaClassCache: [Int: Int] = [:]
    var delegatedPropertyStubCache: [String: Int] = [:]
    var kTypeProjectionStarRaw: Int?
    var kTypeParameterCache: [Int: Int] = [:]
    var enumEntriesCache: [Int64: Int] = [:]
    var enumValuesByTypeToken: [Int64: [RuntimeEnumValueDescriptor]] = [:]
    // Enum Class handles outlive the boxed entry used to obtain javaClass.
    var enumClassifierIDs: Set<Int64> = []
    var objectTypeByPointer: [UInt: Int64] = [:]
    /// Nominal type IDs that belong to value classes — every class ID
    /// `kk_tag_value_class_box`/`kk_value_class_box` has tagged a box with.
    /// `objectTypeByPointer` also tags lists, map entries, iterators and other
    /// runtime internals, so equality cannot treat every tagged pointer as a
    /// value-class box; this set distinguishes them (KUU-3616).
    var valueClassTypeIDs: Set<Int64> = []
    var arrayTypeIDsByPointer: [UInt: Set<Int64>] = [:]
    var typeParents: [Int64: Set<Int64>] = [:]
    var reflectionTypeEdgesRegistered = false
    var primitiveTypeEdgesRegistered = false
    var bigDecimalTypeEdgesRegistered = false
    var rangeTypeEdgesRegistered = false
    var jobFamilyTypeEdgesRegistered = false
    var channelFamilyTypeEdgesRegistered = false
    var coroutineDispatcherTypeEdgesRegistered = false
    var sortedCollectionTypeEdgesRegistered = false
    var mapEntryTypeEdgesRegistered = false
    var cinteropTypeEdgesRegistered = false
    var dataClassIDs: Set<Int64> = []
    var dataClassFieldMasks: [Int64: Int64] = [:]
    var objectVtableMethods: [UInt: [Int: Int]] = [:]
    var objectEqualsOverrides: [UInt: Int] = [:]
    var objectHashCodeOverrides: [UInt: Int] = [:]
    var objectAnyToStringMethods: [UInt: Int] = [:]
    var nominalAnyToStringMethods: [Int64: Int] = [:]
    var objectItableMethods: [UInt: [UInt64: Int]] = [:]
    var objectInterfaceSlots: [UInt: [Int64: Int]] = [:]
}

struct FlowState {
    var flowHandles: [UInt: AnyObject] = [:]
    var flowRetainCounts: [UInt: Int] = [:]
}

struct ThreadLocalState {
    var threadLocalBoxes: Set<UInt> = []
    var threadLocalValues: [UInt: [ObjectIdentifier: Int]] = [:]
    var threadLocalReceiversByOwner: [ObjectIdentifier: Set<UInt>] = [:]
}

struct DelegateState {
    var callableRefMetadataByValue: [Int: RuntimeCallableRefMetadata] = [:]
    var functionValueCallableRefIdentityByValue: [Int: RuntimeCallableReferenceIdentity] = [:]
    var callableAdapterIdentityByValue: [Int: RuntimeCallableAdapterIdentity] = [:]
    var functionTypePayloadByValue: [Int: Int] = [:]
    var functionDescriptionsByValue: [Int: String] = [:]
    var functionEnclosingClassNamesByPointer: [Int: String] = [:]
}

/// Non-reentrant mutual-exclusion lock for the runtime's global state tables.
///
/// `NSLock` dispatches `lock`/`unlock` through `objc_msgSend` on Darwin, which
/// showed up as `objc_msgSend$unlock` next to `pthread_mutex_unlock` in the
/// hot path profile (KUU-3018). `os_unfair_lock` is acquired and released with
/// a single atomic operation when uncontended and needs no ObjC dispatch. The
/// storage is heap-allocated once because the lock must never move.
final class RuntimeFastLock: @unchecked Sendable {
    #if canImport(Darwin)
        private let storage: UnsafeMutablePointer<os_unfair_lock>

        init() {
            storage = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
            storage.initialize(to: os_unfair_lock())
        }

        deinit {
            storage.deallocate()
        }

        @inline(__always)
        func lock() {
            os_unfair_lock_lock(storage)
        }

        @inline(__always)
        func unlock() {
            os_unfair_lock_unlock(storage)
        }
    #else
        private let storage: UnsafeMutablePointer<pthread_mutex_t>

        init() {
            storage = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
            storage.initialize(to: pthread_mutex_t())
            pthread_mutex_init(storage, nil)
        }

        deinit {
            pthread_mutex_destroy(storage)
            storage.deallocate()
        }

        @inline(__always)
        func lock() {
            pthread_mutex_lock(storage)
        }

        @inline(__always)
        func unlock() {
            pthread_mutex_unlock(storage)
        }
    #endif
}

final class RuntimeStorageBox: @unchecked Sendable {
    private let gcLock = RuntimeFastLock()
    private let metadataLock = RuntimeFastLock()
    private let flowLock = RuntimeFastLock()
    private let threadLocalLock = RuntimeFastLock()
    private let delegateLock = RuntimeFastLock()
    private let delegatedPropertyStubLock = NSLock()

    // Each state table is guarded by its lock above and lives behind a stable
    // heap pointer. Reaching a table through a class stored property would make
    // every `body(&state)` call pay `swift_beginAccess`/`swift_endAccess`
    // (dynamic exclusivity enforcement); the lock already provides the
    // exclusivity, so the pointer indirection removes that overhead (KUU-3018).
    private let gcState = RuntimeStorageBox.makeState(GCState())
    private let metadataState = RuntimeStorageBox.makeState(MetadataState())
    private let flowState = RuntimeStorageBox.makeState(FlowState())
    private let threadLocalState = RuntimeStorageBox.makeState(ThreadLocalState())
    private let delegateState = RuntimeStorageBox.makeState(DelegateState())

    private static func makeState<State>(_ initial: State) -> UnsafeMutablePointer<State> {
        let pointer = UnsafeMutablePointer<State>.allocate(capacity: 1)
        pointer.initialize(to: initial)
        return pointer
    }

    let coroutineSuspendedBox = RuntimeStringBox("COROUTINE_SUSPENDED")
    let flowStopSentinelBox = RuntimeStringBox("FLOW_STOP_SENTINEL")
    let sequenceCompletedBox = RuntimeStringBox("SEQUENCE_COMPLETED")

    @discardableResult
    @inline(__always)
    func withGCLock<R>(_ body: (inout GCState) -> R) -> R {
        gcLock.lock()
        defer { gcLock.unlock() }
        return body(&gcState.pointee)
    }

    @discardableResult
    @inline(__always)
    func withMetadataLock<R>(_ body: (inout MetadataState) -> R) -> R {
        metadataLock.lock()
        defer { metadataLock.unlock() }
        return body(&metadataState.pointee)
    }

    @discardableResult
    @inline(__always)
    func withFlowLock<R>(_ body: (inout FlowState) -> R) -> R {
        flowLock.lock()
        defer { flowLock.unlock() }
        return body(&flowState.pointee)
    }

    @discardableResult
    @inline(__always)
    func withFlowAndGCLocks<R>(_ body: (inout FlowState, inout GCState) -> R) -> R {
        flowLock.lock()
        gcLock.lock()
        defer {
            gcLock.unlock()
            flowLock.unlock()
        }
        return body(&flowState.pointee, &gcState.pointee)
    }

    @discardableResult
    @inline(__always)
    func withThreadLocalLock<R>(_ body: (inout ThreadLocalState) -> R) -> R {
        threadLocalLock.lock()
        defer { threadLocalLock.unlock() }
        return body(&threadLocalState.pointee)
    }

    @discardableResult
    @inline(__always)
    func withThreadLocalAndGCLocks<R>(_ body: (inout ThreadLocalState, inout GCState) -> R) -> R {
        threadLocalLock.lock()
        gcLock.lock()
        defer {
            gcLock.unlock()
            threadLocalLock.unlock()
        }
        return body(&threadLocalState.pointee, &gcState.pointee)
    }

    @discardableResult
    @inline(__always)
    func withDelegateLock<R>(_ body: (inout DelegateState) -> R) -> R {
        delegateLock.lock()
        defer { delegateLock.unlock() }
        return body(&delegateState.pointee)
    }

    @discardableResult
    @inline(__always)
    func withDelegatedPropertyStubLock<R>(_ body: () -> R) -> R {
        delegatedPropertyStubLock.lock()
        defer { delegatedPropertyStubLock.unlock() }
        return body()
    }
}

let runtimeStorage = RuntimeStorageBox()

let kkObjMarkFlag: UInt32 = 1 << 0

private let runtimeGCDefaultTargetHeapBytes = 100 * 1024 * 1024

private let runtimeGCDefaultMainThreadFinalizerBatchSize = 100
private let runtimeGCDefaultMainThreadFinalizerMaxTimeInTaskNs = 10_000_000
private let runtimeGCDefaultMainThreadFinalizerMinTimeBetweenTasksNs = 0

final class RuntimeGCTuningState: @unchecked Sendable {
    private let lock = NSLock()
    private var targetHeapBytes = runtimeGCDefaultTargetHeapBytes
    private var targetHeapUtilization = 0.5
    private var maxHeapBytes = max(
        runtimeGCDefaultTargetHeapBytes,
        Int(clamping: ProcessInfo.processInfo.physicalMemory)
    )
    private var mainThreadFinalizerProcessorBatchSize = runtimeGCDefaultMainThreadFinalizerBatchSize
    private var mainThreadFinalizerProcessorMaxTimeInTaskNs = runtimeGCDefaultMainThreadFinalizerMaxTimeInTaskNs
    private var mainThreadFinalizerProcessorMinTimeBetweenTasksNs = runtimeGCDefaultMainThreadFinalizerMinTimeBetweenTasksNs

    private func withLock<R>(_ body: () -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func currentTargetHeapBytes() -> Int {
        withLock { targetHeapBytes }
    }

    func setTargetHeapBytes(_ value: Int) {
        withLock { targetHeapBytes = value }
    }

    func currentTargetHeapUtilization() -> Double {
        withLock { targetHeapUtilization }
    }

    func setTargetHeapUtilization(_ value: Double) {
        withLock { targetHeapUtilization = value }
    }

    func currentMaxHeapBytes() -> Int {
        withLock { maxHeapBytes }
    }

    func setMaxHeapBytes(_ value: Int) {
        withLock { maxHeapBytes = value }
    }

    func reset() {
        withLock {
            targetHeapBytes = runtimeGCDefaultTargetHeapBytes
            targetHeapUtilization = 0.5
            maxHeapBytes = max(
                runtimeGCDefaultTargetHeapBytes,
                Int(clamping: ProcessInfo.processInfo.physicalMemory)
            )
        }
    }

    func currentMainThreadFinalizerProcessorBatchSize() -> Int {
        withLock { mainThreadFinalizerProcessorBatchSize }
    }

    func setMainThreadFinalizerProcessorBatchSize(_ value: Int) {
        withLock { mainThreadFinalizerProcessorBatchSize = value }
    }

    func currentMainThreadFinalizerProcessorMaxTimeInTaskNs() -> Int {
        withLock { mainThreadFinalizerProcessorMaxTimeInTaskNs }
    }

    func setMainThreadFinalizerProcessorMaxTimeInTaskNs(_ value: Int) {
        withLock { mainThreadFinalizerProcessorMaxTimeInTaskNs = value }
    }

    func currentMainThreadFinalizerProcessorMinTimeBetweenTasksNs() -> Int {
        withLock { mainThreadFinalizerProcessorMinTimeBetweenTasksNs }
    }

    func setMainThreadFinalizerProcessorMinTimeBetweenTasksNs(_ value: Int) {
        withLock { mainThreadFinalizerProcessorMinTimeBetweenTasksNs = value }
    }
}

private let runtimeGCTuningState = RuntimeGCTuningState()

public func kk_alloc(_ size: UInt32, _ typeInfo: UnsafeRawPointer) -> UnsafeMutableRawPointer {
    let headerSize = MemoryLayout<KKObjHeader>.stride
    let alignment = max(MemoryLayout<KKObjHeader>.alignment, MemoryLayout<UInt64>.alignment)
    let allocationSize = max(Int(size), headerSize)
    let ptr = UnsafeMutableRawPointer.allocate(byteCount: allocationSize, alignment: alignment)
    ptr.initializeMemory(as: UInt8.self, repeating: 0, count: allocationSize)
    let typedInfo = typeInfo.assumingMemoryBound(to: KTypeInfo.self)
    ptr.assumingMemoryBound(to: KKObjHeader.self).pointee = KKObjHeader(
        typeInfo: typedInfo,
        flags: 0,
        size: UInt32(allocationSize)
    )
    runtimeRegisterHeapAllocation(ptr, byteCount: allocationSize)
    return ptr
}

func runtimeRegisterHeapAllocation(_ pointer: UnsafeMutableRawPointer, byteCount: Int) {
    runtimeStorage.withGCLock { state in
        state.registerHeapObject(pointer, byteCount: byteCount)
    }
}

// `_ gcRaw: Int = 0` carries the `GC` object receiver that bundled-source member
// `external fun`/property-accessor calls pass across the ABI (see Platform.kt's
// identical bridge functions). The default keeps every pre-existing zero-argument
// Swift call site (tests, `RuntimeMemory.swift`) source-compatible: Swift call
// sites fill the default at compile time, while compiled Kotlin always supplies it.
@inline(__always)
private func runtimeGCNowNanos() -> Int64 {
    Int64(clamping: DispatchTime.now().uptimeNanoseconds)
}

@_cdecl("kk_gc_collect")
public func kk_gc_collect(_ gcRaw: Int = 0) {
    _ = gcRaw
    let startTimeNs = runtimeGCNowNanos()
    let firstPauseRequestTimeNs = runtimeGCNowNanos()
    runtimeGCSafepoints.beginCollection()
    defer { runtimeGCSafepoints.endCollection() }
    let callableRoots = runtimeCallableRoots()
    var passEpoch: Int64 = 0
    // Hold the thread-local lock until marking has finished: taking a snapshot
    // before acquiring gcLock can miss a value published in the intervening gap.
    let retired = runtimeStorage.withThreadLocalAndGCLocks { threadLocal, state -> ([RuntimeForeignResourceLease], [UnsafeMutableRawPointer]) in
        let firstPauseStartTimeNs = runtimeGCNowNanos()
        let stats = performMarkAndSweepLocked(
            state: &state,
            threadLocalValues: threadLocal.threadLocalValues,
            callableRoots: callableRoots
        )
        let firstPauseEndTimeNs = runtimeGCNowNanos()
        let retired = state.retiredForeignResources
        state.retiredForeignResources.removeAll()
        let retiredManagedObjects = state.retiredManagedObjects
        state.retiredManagedObjects.removeAll()
        let endTimeNs = runtimeGCNowNanos()
        state.gcEpoch += 1
        passEpoch = state.gcEpoch
        state.lastGCInfo = RuntimeGCInfoSnapshot(
            epoch: passEpoch,
            startTimeNs: startTimeNs,
            endTimeNs: endTimeNs,
            firstPauseRequestTimeNs: firstPauseRequestTimeNs,
            firstPauseStartTimeNs: firstPauseStartTimeNs,
            firstPauseEndTimeNs: firstPauseEndTimeNs,
            secondPauseRequestTimeNs: nil,
            secondPauseStartTimeNs: nil,
            secondPauseEndTimeNs: nil,
            postGcCleanupTimeNs: nil,
            rootSet: stats.rootSet,
            markedCount: stats.markedCount,
            sweptCount: stats.sweptCount,
            keptCount: stats.keptCount,
            memoryUsageBeforeBytes: stats.memoryUsageBeforeBytes,
            memoryUsageAfterBytes: stats.memoryUsageAfterBytes
        )
        return (retired, retiredManagedObjects)
    }
    withExtendedLifetime(retired.0) {}
    for pointer in retired.1 {
        Unmanaged<AnyObject>.fromOpaque(pointer).release()
    }
    let postGcCleanupTimeNs = runtimeGCNowNanos()
    runtimeStorage.withGCLock { state in
        // A newer pass may have already published its own snapshot; only patch
        // in the cleanup timestamp while this pass is still the latest one.
        guard state.lastGCInfo?.epoch == passEpoch else {
            return
        }
        state.lastGCInfo?.postGcCleanupTimeNs = postGcCleanupTimeNs
    }
}

@_cdecl("kk_gc_schedule")
public func kk_gc_schedule(_ gcRaw: Int = 0) -> Int {
    _ = gcRaw
    kk_gc_collect()
    return 0
}

@_cdecl("kk_gc_last_gc_info")
public func kk_gc_last_gc_info(_ gcRaw: Int = 0) -> Int {
    _ = gcRaw
    guard let snapshot = runtimeStorage.withGCLock({ $0.lastGCInfo }) else {
        return runtimeNullSentinelInt
    }
    return registerRuntimeObject(RuntimeListBox(elements: snapshot.serializedFieldValues))
}

@_cdecl("kk_gc_target_heap_bytes")
public func kk_gc_target_heap_bytes(_ gcRaw: Int = 0) -> Int {
    _ = gcRaw
    return runtimeGCTuningState.currentTargetHeapBytes()
}

@_cdecl("kk_gc_target_heap_bytes_set")
public func kk_gc_target_heap_bytes_set(_ gcRaw: Int, _ value: Int) -> Int {
    _ = gcRaw
    runtimeGCTuningState.setTargetHeapBytes(value)
    return 0
}

// `kk_gc_target_heap_utilization` used to return a genuine Swift `Double`, but
// every external-fun call this compiler emits passes Double/Float as their raw
// IEEE bit pattern packed into an `Int` (there is no floating-point LLVM type in
// the backend at all - see e.g. `__kk_math_sqrt`). Once this property became a
// real bundled-source declaration instead of a synthetic sema stub, a genuine
// `Double` return would read back as a garbage register value. Fixed here to use
// the same bit-pattern convention as every other Double-typed external fun.
@_cdecl("kk_gc_target_heap_utilization")
public func kk_gc_target_heap_utilization(_ gcRaw: Int = 0) -> Int {
    _ = gcRaw
    return kk_double_to_bits(runtimeGCTuningState.currentTargetHeapUtilization())
}

@_cdecl("kk_gc_target_heap_utilization_set")
public func kk_gc_target_heap_utilization_set(_ gcRaw: Int, _ value: Int) -> Int {
    _ = gcRaw
    runtimeGCTuningState.setTargetHeapUtilization(kk_bits_to_double(value))
    return 0
}

@_cdecl("kk_gc_max_heap_bytes")
public func kk_gc_max_heap_bytes(_ gcRaw: Int = 0) -> Int {
    _ = gcRaw
    return runtimeGCTuningState.currentMaxHeapBytes()
}

@_cdecl("kk_gc_max_heap_bytes_set")
public func kk_gc_max_heap_bytes_set(_ gcRaw: Int, _ value: Int) -> Int {
    _ = gcRaw
    runtimeGCTuningState.setMaxHeapBytes(value)
    return 0
}

@_cdecl("kk_gc_main_thread_finalizer_processor_available")
public func kk_gc_main_thread_finalizer_processor_available(_ receiverRaw: Int) -> Int {
    _ = receiverRaw
    return 1
}

@_cdecl("kk_gc_main_thread_finalizer_processor_batch_size_load")
public func kk_gc_main_thread_finalizer_processor_batch_size_load(_ receiverRaw: Int) -> Int {
    _ = receiverRaw
    return runtimeGCTuningState.currentMainThreadFinalizerProcessorBatchSize()
}

@_cdecl("kk_gc_main_thread_finalizer_processor_batch_size_store")
public func kk_gc_main_thread_finalizer_processor_batch_size_store(_ receiverRaw: Int, _ value: Int) -> Int {
    _ = receiverRaw
    runtimeGCTuningState.setMainThreadFinalizerProcessorBatchSize(value)
    return 0
}

@_cdecl("kk_gc_main_thread_finalizer_processor_max_time_in_task_load")
public func kk_gc_main_thread_finalizer_processor_max_time_in_task_load(_ receiverRaw: Int) -> Int {
    _ = receiverRaw
    return runtimeGCTuningState.currentMainThreadFinalizerProcessorMaxTimeInTaskNs()
}

@_cdecl("kk_gc_main_thread_finalizer_processor_max_time_in_task_store")
public func kk_gc_main_thread_finalizer_processor_max_time_in_task_store(_ receiverRaw: Int, _ value: Int) -> Int {
    _ = receiverRaw
    runtimeGCTuningState.setMainThreadFinalizerProcessorMaxTimeInTaskNs(value)
    return 0
}

@_cdecl("kk_gc_main_thread_finalizer_processor_min_time_between_tasks_load")
public func kk_gc_main_thread_finalizer_processor_min_time_between_tasks_load(_ receiverRaw: Int) -> Int {
    _ = receiverRaw
    return runtimeGCTuningState.currentMainThreadFinalizerProcessorMinTimeBetweenTasksNs()
}

@_cdecl("kk_gc_main_thread_finalizer_processor_min_time_between_tasks_store")
public func kk_gc_main_thread_finalizer_processor_min_time_between_tasks_store(_ receiverRaw: Int, _ value: Int) -> Int {
    _ = receiverRaw
    runtimeGCTuningState.setMainThreadFinalizerProcessorMinTimeBetweenTasksNs(value)
    return 0
}

@discardableResult
@_cdecl("kk_register_global_root")
public func kk_register_global_root(_ slot: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int {
    guard let slot else {
        return 0
    }
    runtimeStorage.withGCLock { state in
        state.globalRootSlots.insert(UInt(bitPattern: slot))
    }
    return 0
}

public func kk_unregister_global_root(_ slot: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) {
    guard let slot else {
        return
    }
    runtimeStorage.withGCLock { state in
        state.globalRootSlots.remove(UInt(bitPattern: slot))
    }
}

/// Compiler globals have static lifetime. Other callers must unregister the
/// word slot before its storage expires; a zero store does not unregister it.
@_cdecl("kk_gc_store_global")
@discardableResult
public func kk_gc_store_global(_ slot: UnsafeMutablePointer<Int>?, _ value: Int) -> Int {
    guard let slot else { preconditionFailure("GC global root slot is null") }
    runtimeStorage.withGCLock { state in
        state.globalWordRootSlots.insert(UInt(bitPattern: slot))
        slot.pointee = value
    }
    return 0
}

/// Swift-side counterpart to kk_unregister_global_root, not a compiler ABI
/// entry point. Remove the word registration without changing the slot value
/// or a separate pointer-root registration of the same address.
public func kk_unregister_global_word_root(_ slot: UnsafeMutablePointer<Int>?) {
    guard let slot else { return }
    runtimeStorage.withGCLock { state in
        state.globalWordRootSlots.remove(UInt(bitPattern: slot))
    }
}

private final class GCThreadLocalGlobalOwner {
    deinit {
        let ownerID = ObjectIdentifier(self)
        runtimeStorage.withGCLock { state in
            state.threadLocalGlobalValues.removeValue(forKey: ownerID)
        }
    }
}

private let gcThreadLocalGlobalOwnerKey = makePthreadKey()

/// Mirror the word instead of registering the address of per-thread storage,
/// which may become invalid when the thread terminates.
@_cdecl("kk_gc_store_thread_local_global")
@discardableResult
public func kk_gc_store_thread_local_global(_ slot: UnsafeMutablePointer<Int>?, _ value: Int) -> Int {
    guard let slot else { preconditionFailure("GC thread-local global slot is null") }
    let owner: GCThreadLocalGlobalOwner
    if let existing: GCThreadLocalGlobalOwner = pthreadGetValue(gcThreadLocalGlobalOwnerKey) {
        owner = existing
    } else {
        owner = GCThreadLocalGlobalOwner()
        pthreadSetValue(gcThreadLocalGlobalOwnerKey, owner)
    }
    let ownerID = ObjectIdentifier(owner)
    let slotID = UInt(bitPattern: slot)
    runtimeStorage.withGCLock { state in
        slot.pointee = value
        if value == 0 || value == runtimeNullSentinelInt {
            state.threadLocalGlobalValues[ownerID]?.removeValue(forKey: slotID)
            if state.threadLocalGlobalValues[ownerID]?.isEmpty == true {
                state.threadLocalGlobalValues.removeValue(forKey: ownerID)
            }
        } else {
            state.threadLocalGlobalValues[ownerID, default: [:]][slotID] = value
        }
    }
    return 0
}

// RUNTIME-TEST-HOOK: GC-FRAME - Runtime tests register synthetic stack maps.
public func kk_register_frame_map(_ functionID: UInt32, _ mapPtr: UnsafeRawPointer?) {
    runtimeStorage.withGCLock { state in
        guard let mapPtr else {
            state.frameMaps.removeValue(forKey: functionID)
            return
        }
        guard UInt(bitPattern: mapPtr).isMultiple(of: UInt(MemoryLayout<FrameMapDescriptorC>.alignment))
        else { return }
        let descriptor = mapPtr.assumingMemoryBound(to: FrameMapDescriptorC.self).pointee
        // Bound the count before converting to Int or reading/copying any
        // offset. The legacy synthetic-map hook has no buffer extent field.
        guard descriptor.rootCount <= 65_536 else { return }
        let count = Int(descriptor.rootCount)
        guard count > 0 else {
            state.frameMaps[functionID] = []
            return
        }
        guard let offsetsPtr = descriptor.rootOffsets,
              UInt(bitPattern: offsetsPtr).isMultiple(of: UInt(MemoryLayout<Int32>.alignment))
        else { return }
        let offsets = UnsafeBufferPointer(start: offsetsPtr, count: count)
        let slotAlignment = MemoryLayout<UnsafeMutableRawPointer?>.alignment
        // Reject the whole malformed replacement, keeping any existing valid
        // map. Signed aligned offsets on either side of the base are legal.
        guard offsets.allSatisfy({ Int($0).isMultiple(of: slotAlignment) }) else { return }
        state.frameMaps[functionID] = Array(offsets)
    }
}

// RUNTIME-TEST-HOOK: GC-FRAME - Runtime tests exercise frame registration and scanning.
public func kk_push_frame(_ functionID: UInt32, _ frameBase: UnsafeMutableRawPointer?) {
    let threadID = runtimeGCCurrentThreadID()
    runtimeGCSafepoints.enterFrame()
    runtimeStorage.withGCLock { state in
        let stack: GCActiveFrameStack
        if let existing = state.activeFrames[threadID] {
            stack = existing
        } else {
            stack = GCActiveFrameStack()
            state.activeFrames[threadID] = stack
        }
        stack.records.append(
            ActiveFrameRecord(functionID: functionID, frameBase: frameBase, rootCount: nil)
        )
    }
}

/// Serializes a frame-root write with root scanning during collection.
/// The caller must keep the slot allocated until its frame is popped and keep
/// the value rooted until this write completes. This is not a safepoint protocol.
// RUNTIME-TEST-HOOK: GC-FRAME - Runtime tests exercise synchronized root writes.
public func kk_store_frame_root(
    _ slot: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
    _ value: UnsafeMutableRawPointer?
) {
    guard let slot else { return }
    runtimeStorage.withGCLock { _ in
        slot.pointee = value
    }
}

// RUNTIME-TEST-HOOK: GC-FRAME - Runtime tests balance synthetic frames.
public func kk_pop_frame() {
    let threadID = runtimeGCCurrentThreadID()
    let didPop = runtimeStorage.withGCLock { state -> Bool in
        guard let stack = state.activeFrames[threadID], !stack.records.isEmpty else {
            return false
        }
        stack.records.removeLast()
        if stack.records.isEmpty {
            state.activeFrames.removeValue(forKey: threadID)
        }
        return true
    }
    if didPop {
        runtimeGCSafepoints.leaveFrame()
    }
}

@_cdecl("kk_gc_push_root_frame")
public func kk_gc_push_root_frame(_ rootSlots: UnsafeMutableRawPointer?, _ rootCount: Int) -> Int {
    guard let rootSlots, rootCount > 0 else { return 0 }
    runtimeGCSafepoints.enterFrame()
    let cache = runtimeGCThreadFrameCache()
    if runtimeGCMutatorTLSState().isActiveUnparkedMutator,
       let stack = cache.activeStack,
       !stack.records.isEmpty
    {
        stack.records.append(
            ActiveFrameRecord(functionID: 0, frameBase: rootSlots, rootCount: rootCount)
        )
        return 0
    }
    let threadID = runtimeGCCurrentThreadID()
    runtimeStorage.withGCLock { state in
        let stack: GCActiveFrameStack
        if let existing = state.activeFrames[threadID] {
            stack = existing
        } else {
            stack = cache.activeStack ?? GCActiveFrameStack()
            state.activeFrames[threadID] = stack
        }
        cache.activeStack = stack
        stack.records.append(
            ActiveFrameRecord(functionID: 0, frameBase: rootSlots, rootCount: rootCount)
        )
    }
    return 0
}

public func kk_gc_root_store(_ slot: UnsafeMutablePointer<Int>?, _ value: Int) -> Int {
    guard let slot else { return 0 }
    let threadID = runtimeGCCurrentThreadID()
    runtimeStorage.withGCLock { state in
        slot.pointee = value
        runtimeConsumePendingGCRootLocked(UInt(bitPattern: value), threadID: threadID, state: &state)
    }
    return 0
}

@_cdecl("kk_gc_frame_leave")
public func kk_gc_frame_leave(_ returnValue: Int, _ hasRootFrame: Int) -> Int {
    if hasRootFrame != 0,
       runtimeGCMutatorTLSState().isActiveUnparkedMutator,
       let stack = runtimeGCThreadFrameCache().activeStack,
       stack.records.count > 1
    {
        stack.records.removeLast()
        runtimeGCSafepoints.leaveFrame()
        return 0
    }
    let threadID = runtimeGCCurrentThreadID()
    let didPop = runtimeStorage.withGCLock { state -> Bool in
        var popped = false
        if hasRootFrame != 0, let stack = state.activeFrames[threadID], !stack.records.isEmpty {
            stack.records.removeLast()
            if stack.records.isEmpty {
                state.activeFrames.removeValue(forKey: threadID)
            }
            popped = true
        }
        let key = UInt(bitPattern: returnValue)
        if state.heapObjects[key] != nil || state.objectPointers.contains(key) {
            runtimeAddPendingGCRootLocked(key, threadID: threadID, state: &state)
        }
        return popped
    }
    if didPop {
        runtimeGCSafepoints.leaveFrame()
    }
    return 0
}

// These operations serialize root records, but do not stop mutators or protect
// a freshly allocated value before it is published. A safepoint protocol is
// required before generated code can rely on them for automatic reclamation.
@_cdecl("kk_gc_shadow_push")
@discardableResult
public func kk_gc_shadow_push() -> Int {
    runtimeGCShadowPush(rootSlots: nil, rootCount: 0, stackTrace: nil)
    return 0
}

// One entry call per generated function: enrols the mutator and pushes a
// shadow frame carrying the function's precise root slots and its logical
// stack-trace entry (none when `classNameRaw` is 0). The slots must already be
// zeroed (and hold the reference parameters) when this runs, so the frame is
// never visible half-initialized.
@_cdecl("kk_gc_frame_enter_traced")
@discardableResult
public func kk_gc_frame_enter_traced(
    _ rootSlots: UnsafeMutableRawPointer?,
    _ rootCount: Int,
    _ classNameRaw: Int,
    _ methodNameRaw: Int,
    _ fileNameRaw: Int,
    _ line: Int
) -> Int {
    runtimeGCSafepoints.enter()
    runtimeGCShadowPush(
        rootSlots: rootSlots,
        rootCount: rootCount,
        stackTrace: RuntimeLogicalStackTraceFrame(
            classNameRaw: classNameRaw, methodNameRaw: methodNameRaw, fileNameRaw: fileNameRaw, line: max(0, line)
        )
    )
    return 0
}

@_cdecl("kk_gc_frame_enter")
@discardableResult
public func kk_gc_frame_enter(_ rootSlots: UnsafeMutableRawPointer?, _ rootCount: Int) -> Int {
    kk_gc_frame_enter_traced(rootSlots, rootCount, 0, 0, 0, 0)
}

// One exit call per generated function: pops the frame entered by
// kk_gc_frame_enter, hands `result`/`thrown` off to the parent frame, and
// leaves the mutator. Without an enrolled parent frame the returned or thrown
// value is also kept as a pending root, as kk_gc_frame_leave did.
@_cdecl("kk_gc_frame_exit")
@discardableResult
public func kk_gc_frame_exit(_ result: Int, _ thrown: Int) -> Int {
    runtimePopGCShadowFrame(
        result, thrown, preservingParentHandoffs: false, pendingRoot: thrown != 0 ? thrown : result
    )
    runtimeGCSafepoints.leave()
    return 0
}

private func runtimeGCShadowPush(
    rootSlots: UnsafeMutableRawPointer?,
    rootCount: Int,
    stackTrace: RuntimeLogicalStackTraceFrame?
) {
    runtimeGCSafepoints.enterFrame()
    let cache = runtimeGCThreadFrameCache()
    if runtimeGCMutatorTLSState().isActiveUnparkedMutator,
       let stack = cache.shadowStack,
       stack.depth > 0
    {
        stack.push(rootSlots: rootSlots, rootCount: rootCount, stackTrace: stackTrace)
        return
    }
    let threadID = runtimeGCCurrentThreadID()
    runtimeStorage.withGCLock { state in
        let stack: GCShadowFrameStack
        if let existing = state.shadowFrames[threadID] {
            stack = existing
        } else {
            stack = cache.shadowStack ?? GCShadowFrameStack()
            state.shadowFrames[threadID] = stack
        }
        cache.shadowStack = stack
        stack.push(rootSlots: rootSlots, rootCount: rootCount, stackTrace: stackTrace)
    }
}

func clearTransientReturnHandoffsLocked(threadID: ObjectIdentifier, state: inout GCState) {
    if let frame = state.shadowFrames[threadID]?.top {
        frame.returnHandoff = nil
        frame.thrownHandoff = nil
        frame.handoffs.removeAll()
        frame.pendingReturnHandoffs.removeAll()
    }
    runtimeClearThreadPendingGCRootsLocked(threadID: threadID, state: &state)
}

@_cdecl("kk_gc_shadow_set")
@discardableResult
public func kk_gc_shadow_set(_ slot: Int, _ value: Int) -> Int {
    if runtimeGCMutatorTLSState().isActiveUnparkedMutator,
       let frame = runtimeGCThreadFrameCache().shadowStack?.top,
       slot >= -1
    {
        // The collector cannot scan this enrolled thread while it is actively
        // mutating its own frame; parking at the next safepoint publishes these
        // writes through the coordinator's condition lock. Pending-root
        // retirement is deliberately left to that safepoint, which is
        // conservative but correct.
        if slot == -1 {
            if value == 0 {
                frame.returnHandoff = nil
                frame.thrownHandoff = nil
                frame.handoffs.removeAll()
                frame.pendingReturnHandoffs.removeAll()
            } else {
                frame.clearReturnHandoffs(matching: value)
                if !frame.handoffs.isEmpty {
                    frame.handoffs.remove(value)
                }
                if !frame.pendingReturnHandoffs.isEmpty {
                    frame.pendingReturnHandoffs.remove(value)
                }
            }
            return 0
        }
        frame.slots[slot] = value
        frame.clearReturnHandoffs(matching: value)
        if !frame.pendingReturnHandoffs.isEmpty {
            frame.pendingReturnHandoffs.remove(value)
        }
        return 0
    }
    let threadID = runtimeGCCurrentThreadID()
    runtimeStorage.withGCLock { state in
        guard let frame = state.shadowFrames[threadID]?.top, slot >= -1 else {
            preconditionFailure("GC shadow root write requires an active frame and a nonnegative slot")
        }
        if slot == -1 {
            if value == 0 {
                clearTransientReturnHandoffsLocked(threadID: threadID, state: &state)
            } else {
                frame.clearReturnHandoffs(matching: value)
                if !frame.handoffs.isEmpty {
                    frame.handoffs.remove(value)
                }
                if !frame.pendingReturnHandoffs.isEmpty {
                    frame.pendingReturnHandoffs.remove(value)
                }
                runtimeConsumePendingGCRootLocked(UInt(bitPattern: value), threadID: threadID, state: &state)
            }
            return
        }
        frame.slots[slot] = value
        frame.clearReturnHandoffs(matching: value)
        if !frame.pendingReturnHandoffs.isEmpty {
            frame.pendingReturnHandoffs.remove(value)
        }
    }
    return 0
}

func runtimeClearTransientReturnHandoffs() {
    // Read before locking: an add racing with this clear either lands before
    // it (and is cleared) or bumps the epoch past `epoch` (and is cleared at
    // the next safepoint).
    let epoch = kkrt_atomic_word_load(runtimeGCTransientEpoch)
    let cleared = Int(bitPattern: pthread_getspecific(runtimeGCTransientClearedEpochKey))
    guard epoch != cleared else { return }
    if runtimeGCMutatorTLSState().isActiveUnparkedMutator,
       let frame = runtimeGCThreadFrameCache().shadowStack?.top,
       kkrt_atomic_word_load(runtimeGCPendingRootTotal) == 0
    {
        frame.returnHandoff = nil
        frame.thrownHandoff = nil
        frame.handoffs.removeAll()
        frame.pendingReturnHandoffs.removeAll()
        pthread_setspecific(runtimeGCTransientClearedEpochKey, UnsafeRawPointer(bitPattern: epoch))
        return
    }
    let threadID = runtimeGCCurrentThreadID()
    runtimeStorage.withGCLock { state in
        clearTransientReturnHandoffsLocked(threadID: threadID, state: &state)
    }
    pthread_setspecific(runtimeGCTransientClearedEpochKey, UnsafeRawPointer(bitPattern: epoch))
}

@_cdecl("kk_gc_shadow_pop")
@discardableResult
public func kk_gc_shadow_pop(_ result: Int, _ thrown: Int) -> Int {
    runtimePopGCShadowFrame(result, thrown, preservingParentHandoffs: false)
    return 0
}

// Native helper frames can run between a generated return and its caller's
// slot write. Preserve any outstanding caller handoff before publishing a new
// native result; an explicit per-call commit is needed to retire it earlier.
@discardableResult
func runtimePopNativeGCShadowFrame(_ result: Int, _ thrown: Int) -> Int {
    runtimePopGCShadowFrame(result, thrown, preservingParentHandoffs: true)
    return 0
}

private func runtimePopGCShadowFrame(
    _ result: Int, _ thrown: Int, preservingParentHandoffs: Bool, pendingRoot: Int = 0
) {
    if runtimeGCMutatorTLSState().isActiveUnparkedMutator,
       let stack = runtimeGCThreadFrameCache().shadowStack,
       stack.depth > 1,
       pendingRoot == 0 || stack.top?.rootCount == 0 || stack.rootFrameCount > 1
    {
        let count = stack.depth
        if preservingParentHandoffs {
            let parent = stack.frame(at: count - 2)
            if let previous = parent.returnHandoff, previous != 0, previous != runtimeNullSentinelInt {
                parent.pendingReturnHandoffs.insert(previous)
            }
            if let previous = parent.thrownHandoff, previous != 0, previous != runtimeNullSentinelInt {
                parent.pendingReturnHandoffs.insert(previous)
            }
        }
        stack.pop()
        let parent = stack.frame(at: count - 2)
        parent.returnHandoff = result
        parent.thrownHandoff = thrown
        // A scalar handoff roots nothing, so it need not force the next
        // safepoint to retire this thread's transient state.
        if preservingParentHandoffs || thrown != 0 || runtimeRawMayBeManagedReference(result) {
            runtimeNoteTransientGCStateLocked()
        }
        runtimeGCSafepoints.leaveFrame()
        return
    }
    let threadID = runtimeGCCurrentThreadID()
    runtimeStorage.withGCLock { state in
        guard let stack = state.shadowFrames[threadID], stack.depth > 0 else {
            preconditionFailure("GC shadow frame pop requires an active frame")
        }
        let count = stack.depth
        if preservingParentHandoffs, count > 1 {
            let parent = stack.frame(at: count - 2)
            for handoff in [parent.returnHandoff, parent.thrownHandoff] {
                guard let previous = handoff,
                      previous != 0, previous != runtimeNullSentinelInt
                else { continue }
                let key = UInt(bitPattern: previous)
                if state.heapObjects[key] != nil || state.objectPointers.contains(key) {
                    parent.pendingReturnHandoffs.insert(previous)
                    runtimeNoteTransientGCStateLocked()
                }
            }
        }
        stack.pop()
        if pendingRoot != 0 {
            let key = UInt(bitPattern: pendingRoot)
            if state.heapObjects[key] != nil || state.objectPointers.contains(key) {
                runtimeAddPendingGCRootLocked(key, threadID: threadID, state: &state)
            }
        }
        if count == 1 {
            state.shadowFrames.removeValue(forKey: threadID)
        } else {
            let parent = stack.frame(at: count - 2)
            parent.returnHandoff = result
            parent.thrownHandoff = thrown
            runtimeNoteTransientGCStateLocked()
        }
    }
    runtimeGCSafepoints.leaveFrame()
}

// RUNTIME-TEST-HOOK: GC-FRAME - Backend tests check generated frame balance.
public func kk_gc_shadow_depth() -> Int {
    let threadID = runtimeGCCurrentThreadID()
    return runtimeStorage.withGCLock { state in
        state.shadowFrames[threadID]?.depth ?? 0
    }
}

@_cdecl("kk_register_coroutine_root")
public func kk_register_coroutine_root(_ value: UnsafeMutableRawPointer?) {
    guard let value else {
        return
    }
    runtimeStorage.withGCLock { state in
        state.coroutineRoots.insert(UInt(bitPattern: value))
    }
}

@_cdecl("kk_unregister_coroutine_root")
public func kk_unregister_coroutine_root(_ value: UnsafeMutableRawPointer?) {
    guard let value else {
        return
    }
    runtimeStorage.withGCLock { state in
        state.coroutineRoots.remove(UInt(bitPattern: value))
    }
}

// RUNTIME-TEST-HOOK: GC-METRICS - Runtime tests assert managed heap object counts.
public func kk_runtime_heap_object_count() -> UInt32 {
    runtimeStorage.withGCLock { state in
        UInt32(state.heapObjects.count)
    }
}

// RUNTIME-TEST-HOOK: RUNTIME-RESET - Runtime tests isolate process-global runtime state.
public func kk_runtime_force_reset() {
    _ = runtimeTryForceReset()
}

@discardableResult
func runtimeTryForceReset() -> Bool {
    runtimeWithQuiescentGCFramesResult {
        guard runtimeTryResetGC() else { return false }
        kk_runtime_reset_metadata()
        kk_runtime_reset_flow()
        kk_runtime_reset_thread_local()
        kk_runtime_reset_delegate()
        runtimeResetDebugState()
        return true
    }
}

/// `objectPointers` is deliberately preserved: every entry is a box the runtime
/// still holds a `passRetained` reference to, so dropping the entry reclaims
/// nothing and only makes a live handle unresolvable. Test isolation resets run
/// while other suites of the same process still own such handles, and an
/// unresolvable live handle surfaces as a KSWIFTK-RUNTIME-0001 invalid-handle
/// panic (invalid range/array/string handle). Entries are removed by whoever
/// releases the box.
@discardableResult
func kk_runtime_reset_gc() -> Bool {
    runtimeTryResetGC()
}

/// Test isolation cannot destroy frame records or their heap while a native
/// callback is still unwinding on another thread. In that case leave the
/// runtime intact; a later isolation reset can run after those frames exit.
private func runtimeTryResetGC() -> Bool {
    runtimeWithQuiescentGCFrames {
        runtimeResetAtomicfuParkingCaches()
        resetActiveWorkerRegistry()
        runtimeCancelFoundationRunLoops()
        let retired = runtimeStorage.withGCLock { state -> [RuntimeForeignResourceLease] in
            var retired = state.retiredForeignResources
            state.retiredForeignResources.removeAll()
            for token in Array(state.foreignResources.keys) {
                if state.foreignResources[token]?.owner != nil,
                   let lease = state.foreignResources.removeValue(forKey: token) { retired.append(lease) }
            }
            for (key, object) in state.heapObjects {
                runtimeForgetFrozenObject(Int(bitPattern: key))
                object.pointer.deallocate()
            }
            state.clearHeapObjectRegistrations()
            let registered = state.objectPointers
            state.retainedObjectHeapFields = state.retainedObjectHeapFields.reduce(into: [:]) { retained, entry in
                guard registered.contains(entry.key) else { return }
                let fields = entry.value.filter { registered.contains($0.value) }
                if !fields.isEmpty { retained[entry.key] = fields }
            }
            func keepRegisteredFields(_ mirrors: inout [ObjectIdentifier: RuntimeStorageHeapRoots]) {
                mirrors = mirrors.filter { $0.value.storage != nil }
                for roots in mirrors.values {
                    roots.fields = roots.fields.filter { registered.contains($0.value) }
                }
            }
            keepRegisteredFields(&state.retainedArrayHeapFields)
            keepRegisteredFields(&state.retainedCoroutineHeapFields)
            keepRegisteredFields(&state.retainedFutureHeapFields)
            state.arrayStorageByOwner = state.arrayStorageByOwner.filter { registered.contains($0.key) }
            state.objectJobHandles = state.objectJobHandles.filter { registered.contains($0.key) }
            state.tracedResultLeaseRoots = state.tracedResultLeaseRoots.filter { $0.value.storage != nil }
            pruneTracedObjectReferencesLocked(state: &state)
            state.globalRootSlots.removeAll(keepingCapacity: false)
            state.globalWordRootSlots.removeAll(keepingCapacity: false)
            state.threadLocalGlobalValues.removeAll(keepingCapacity: false)
            state.frameMaps.removeAll(keepingCapacity: false)
            state.activeFrames.removeAll(keepingCapacity: false)
            state.shadowFrames.removeAll(keepingCapacity: false)
            state.coroutineRoots.removeAll(keepingCapacity: false)
            state.pendingGCRoots.removeAll(keepingCapacity: false)
            state.pendingGCRootCountsByThread.removeAll(keepingCapacity: false)
            kkrt_atomic_word_store(runtimeGCPendingRootTotal, 0)
            state.pinnedObjectCounts.removeAll(keepingCapacity: false)
            state.stableRefCounts.removeAll(keepingCapacity: false)
            state.gcEpoch = 0
            state.lastGCInfo = nil
            return retired
        }
        withExtendedLifetime(retired) {}
        runtimeGCTuningState.reset()
        resetCaseInsensitiveOrderCache()
    }
}

func kk_runtime_reset_metadata() {
    let cachedReflectionBoxes = runtimeStorage.withDelegatedPropertyStubLock {
        runtimeStorage.withMetadataLock { state -> [UnsafeMutableRawPointer] in
            var boxes = state.kClassBoxCache.values.compactMap(UnsafeMutableRawPointer.init(bitPattern:))
            boxes += state.javaClassCache.values.compactMap(UnsafeMutableRawPointer.init(bitPattern:))
            boxes += state.primitiveJavaClassCache.values.compactMap(UnsafeMutableRawPointer.init(bitPattern:))
            boxes += state.delegatedPropertyStubCache.values.compactMap(UnsafeMutableRawPointer.init(bitPattern:))
            if let starRaw = state.kTypeProjectionStarRaw,
               let pointer = UnsafeMutableRawPointer(bitPattern: starRaw) {
                boxes.append(pointer)
            }
            boxes += state.kTypeParameterCache.values.compactMap(UnsafeMutableRawPointer.init(bitPattern:))
            state.kClassBoxCache.removeAll(keepingCapacity: false)
            state.javaClassCache.removeAll(keepingCapacity: false)
            state.primitiveJavaClassCache.removeAll(keepingCapacity: false)
            state.delegatedPropertyStubCache.removeAll(keepingCapacity: false)
            state.kTypeProjectionStarRaw = nil
            state.kTypeParameterCache.removeAll(keepingCapacity: false)
            state.objectTypeByPointer.removeAll(keepingCapacity: false)
            state.arrayTypeIDsByPointer.removeAll(keepingCapacity: false)
            state.typeParents.removeAll(keepingCapacity: false)
            state.reflectionTypeEdgesRegistered = false
            state.primitiveTypeEdgesRegistered = false
            state.bigDecimalTypeEdgesRegistered = false
            state.rangeTypeEdgesRegistered = false
            state.jobFamilyTypeEdgesRegistered = false
            state.channelFamilyTypeEdgesRegistered = false
            state.coroutineDispatcherTypeEdgesRegistered = false
            state.sortedCollectionTypeEdgesRegistered = false
            state.mapEntryTypeEdgesRegistered = false
            state.cinteropTypeEdgesRegistered = false
            state.dataClassIDs.removeAll(keepingCapacity: false)
            state.dataClassFieldMasks.removeAll(keepingCapacity: false)
            state.objectVtableMethods.removeAll(keepingCapacity: false)
            state.objectEqualsOverrides.removeAll(keepingCapacity: false)
            state.objectHashCodeOverrides.removeAll(keepingCapacity: false)
            state.objectAnyToStringMethods.removeAll(keepingCapacity: false)
            state.nominalAnyToStringMethods.removeAll(keepingCapacity: false)
            state.objectItableMethods.removeAll(keepingCapacity: false)
            state.objectInterfaceSlots.removeAll(keepingCapacity: false)
            return boxes
        }
    }
    releaseRegisteredRuntimeBoxes(cachedReflectionBoxes)
    runtimeKClassMetadataRegistry.reset()
    runtimeKClassObjectRegistry.reset()
    runtimeKConstructorRegistry.reset()
    runtimeKMemberRegistry.reset()
    runtimeJavaMethodRegistry.reset()
    runtimeJavaFieldRegistry.reset()
    runtimeKCompanionRegistry.reset()
    runtimeKNestedClassRegistry.reset()
    runtimeRegisterCollectionTypeEdges()
    runtimeRegisterBuilderTypeEdges()
    runtimeRestoreCanonicalCollectionSingletonMetadata()
}

func removeRuntimeObjectMetadata(forObjectKey key: UInt) {
    removeRuntimeObjectMetadata(forObjectKeys: CollectionOfOne(key)) { $0 == key }
}

private func removeRuntimeObjectMetadata(forObjectKeys keys: Set<UInt>) {
    removeRuntimeObjectMetadata(forObjectKeys: keys) { keys.contains($0) }
}

// Singleton release needs no temporary set; sweep supplies a Set so each
// reflection cache is traversed once with constant-time membership checks.
private func removeRuntimeObjectMetadata<Keys: Collection>(
    forObjectKeys keys: Keys, contains: (UInt) -> Bool
) where Keys.Element == UInt {
    guard !keys.isEmpty else { return }
    runtimeStorage.withMetadataLock { state in
        state.kClassBoxCache = state.kClassBoxCache.filter { _, raw in
            !contains(UInt(bitPattern: raw))
        }
        state.javaClassCache = state.javaClassCache.filter { _, raw in
            !contains(UInt(bitPattern: raw))
        }
        state.primitiveJavaClassCache = state.primitiveJavaClassCache.filter { _, raw in
            !contains(UInt(bitPattern: raw))
        }
        if let raw = state.kTypeProjectionStarRaw, contains(UInt(bitPattern: raw)) {
            state.kTypeProjectionStarRaw = nil
        }
        state.kTypeParameterCache = state.kTypeParameterCache.filter { _, raw in
            !contains(UInt(bitPattern: raw))
        }
        for key in keys {
            state.objectTypeByPointer.removeValue(forKey: key)
            state.arrayTypeIDsByPointer.removeValue(forKey: key)
            state.objectVtableMethods.removeValue(forKey: key)
            state.objectEqualsOverrides.removeValue(forKey: key)
            state.objectHashCodeOverrides.removeValue(forKey: key)
            state.objectAnyToStringMethods.removeValue(forKey: key)
            state.objectItableMethods.removeValue(forKey: key)
            state.objectInterfaceSlots.removeValue(forKey: key)
        }
    }
    runtimeStorage.withDelegateLock { state in
        for key in keys {
            state.functionTypePayloadByValue.removeValue(forKey: Int(bitPattern: key))
            state.functionDescriptionsByValue.removeValue(forKey: Int(bitPattern: key))
        }
    }
}

func kk_runtime_reset_flow() {
    let flowKeys = runtimeStorage.withFlowLock { state -> [UInt] in
        let keys = Array(state.flowHandles.keys)
        state.flowHandles.removeAll(keepingCapacity: false)
        state.flowRetainCounts.removeAll(keepingCapacity: false)
        return keys
    }
    runtimeStorage.withGCLock { state in
        for key in flowKeys {
            state.objectPointers.remove(key)
            state.arrayStorageByOwner.removeValue(forKey: key)
            state.objectJobHandles.removeValue(forKey: key)
            state.borrowedObjectPointers.remove(key)
            state.retainedObjectHeapFields.removeValue(forKey: key)
            state.tracedObjectReferences.removeValue(forKey: key)
            state.tracedResultGenerations.removeValue(forKey: key)
        }
    }
}

func kk_runtime_reset_thread_local() {
    let boxes = runtimeStorage.withThreadLocalLock { state -> [UnsafeMutableRawPointer] in
        let boxes = state.threadLocalBoxes.compactMap(UnsafeMutableRawPointer.init(bitPattern:))
        state.threadLocalBoxes.removeAll(keepingCapacity: false)
        state.threadLocalValues.removeAll(keepingCapacity: false)
        state.threadLocalReceiversByOwner.removeAll(keepingCapacity: false)
        return boxes
    }
    releaseRegisteredRuntimeBoxes(boxes)
}

private func releaseRegisteredRuntimeBoxes(_ pointers: [UnsafeMutableRawPointer]) {
    guard !pointers.isEmpty else {
        return
    }
    runtimeStorage.withGCLock { state in
        for pointer in pointers {
            let key = UInt(bitPattern: pointer)
            state.objectPointers.remove(key)
            state.managedObjectPointers.remove(key)
            state.managedObjectGenerations.removeValue(forKey: key)
            runtimeRemovePendingGCRootLocked(key, state: &state)
            state.arrayStorageByOwner.removeValue(forKey: key)
            state.objectJobHandles.removeValue(forKey: key)
            state.retainedAtomicReferenceHandles.remove(key)
            state.retainedObjectHeapFields.removeValue(forKey: key)
            state.tracedObjectReferences.removeValue(forKey: key)
            state.tracedResultGenerations.removeValue(forKey: key)
        }
    }
    for pointer in pointers {
        let base = runtimePrimitiveBoxBasePointer(from: Int(bitPattern: pointer)) ?? pointer
        Unmanaged<AnyObject>.fromOpaque(base).release()
    }
}

func kk_runtime_reset_delegate() {
    runtimeStorage.withDelegateLock { state in
        state.callableRefMetadataByValue.removeAll(keepingCapacity: false)
        state.functionValueCallableRefIdentityByValue.removeAll(keepingCapacity: false)
        state.callableAdapterIdentityByValue.removeAll(keepingCapacity: false)
        state.functionTypePayloadByValue.removeAll(keepingCapacity: false)
        state.functionDescriptionsByValue.removeAll(keepingCapacity: false)
        state.functionEnclosingClassNamesByPointer.removeAll(keepingCapacity: false)
    }
}

@discardableResult
func performMarkAndSweepLocked(state: inout GCState, threadLocalValues: [UInt: [ObjectIdentifier: Int]] = [:], callableRoots: [Int] = []) -> RuntimeGCMarkSweepStats {
    var stats = RuntimeGCMarkSweepStats()
    stats.memoryUsageBeforeBytes = Int64(clamping: state.liveHeapBytes)
    state.retainedArrayHeapFields = state.retainedArrayHeapFields.filter { $0.value.storage != nil }
    state.retainedCoroutineHeapFields = state.retainedCoroutineHeapFields.filter { $0.value.storage != nil }
    state.retainedFutureHeapFields = state.retainedFutureHeapFields.filter { $0.value.storage != nil }
    state.tracedResultLeaseRoots = state.tracedResultLeaseRoots.filter { $0.value.storage != nil }
    var worklist: [UnsafeMutableRawPointer] = []
    worklist.reserveCapacity(state.heapObjects.count + state.managedObjectPointers.count)
    collectRootPointersLocked(state: state, threadLocalValues: threadLocalValues, counts: &stats.rootSet, into: &worklist)
    var resolvedCallableRoots = 0
    for rawRoot in callableRoots {
        if let pointer = UnsafeMutableRawPointer(bitPattern: rawRoot) {
            worklist.append(pointer)
            resolvedCallableRoots += 1
        }
    }
    stats.rootSet.globalReferences += Int64(resolvedCallableRoots)
    var seededLeaseRoots = 0
    for lease in state.foreignResources.values {
        if lease.owner == nil || lease.owner.map({
            state.objectPointers.contains($0) && !state.managedObjectPointers.contains($0)
        }) == true {
            let roots = (lease.dependentRoots + lease.attachmentRoots).compactMap(UnsafeMutableRawPointer.init(bitPattern:))
            worklist.append(contentsOf: roots)
            seededLeaseRoots += roots.count
        }
    }
    let retainedAtomicRootsStart = worklist.count
    collectRetainedAtomicPayloadRootsLocked(state: state, into: &worklist)
    stats.rootSet.stableReferences += Int64(seededLeaseRoots + worklist.count - retainedAtomicRootsStart)

    guard !state.heapObjects.isEmpty || !state.managedObjectPointers.isEmpty else {
        pruneTracedObjectReferencesLocked(state: &state)
        return stats
    }

    var markedManagedObjects: Set<UInt> = []
    markedManagedObjects.reserveCapacity(state.managedObjectPointers.count)
    var visitedRuntimeBoxes: Set<UInt> = []
    while let current = worklist.popLast() {
        let key = UInt(bitPattern: current)
        if let object = state.heapObjects[key] {
            let header = object.pointer.assumingMemoryBound(to: KKObjHeader.self)
            if (header.pointee.flags & kkObjMarkFlag) == 0 {
                header.pointee.flags |= kkObjMarkFlag
                stats.markedCount += 1
                appendObjectChildrenLocked(of: object, into: &worklist)
                for lease in state.foreignResources.values where lease.owner == key {
                    worklist.append(contentsOf: (lease.dependentRoots + lease.attachmentRoots).compactMap(UnsafeMutableRawPointer.init(bitPattern:)))
                }
            }
        }

        if state.managedObjectPointers.contains(key),
           markedManagedObjects.insert(key).inserted
        {
            stats.markedCount += 1
            for lease in state.foreignResources.values where lease.owner == key {
                worklist.append(contentsOf: (lease.dependentRoots + lease.attachmentRoots).compactMap(UnsafeMutableRawPointer.init(bitPattern:)))
            }
        }

        if state.objectPointers.contains(key),
           visitedRuntimeBoxes.insert(key).inserted
        {
            if state.managedObjectPointers.contains(key), let fields = state.retainedObjectHeapFields[key] {
                for child in fields.values {
                    if let pointer = UnsafeMutableRawPointer(bitPattern: child) {
                        worklist.append(pointer)
                    }
                }
            }
            for child in state.tracedObjectReferences[key] ?? [] {
                let childKey: UInt
                switch child {
                case let .heap(key, generation):
                    guard state.heapObjects[key]?.generation == generation else { continue }
                    childKey = key
                case let .managed(key, generation):
                    guard state.managedObjectGenerations[key] == generation,
                          state.managedObjectPointers.contains(key) else { continue }
                    childKey = key
                case let .result(key, generation):
                    guard state.tracedResultGenerations[key] == generation,
                          state.objectPointers.contains(key) else { continue }
                    childKey = key
                }
                if let pointer = UnsafeMutableRawPointer(bitPattern: childKey) {
                    worklist.append(pointer)
                }
            }
            appendRuntimeBoxChildrenLocked(of: current, state: state, into: &worklist)
        }
    }

    // Discover all keys to retire before freeing any raw storage or queuing
    // managed ARC releases. Cache entries must not outlive address reuse, and
    // filtering once per pass avoids rescanning every cache for each object.
    var sweptKeys: Set<UInt> = []
    for (key, object) in state.heapObjects {
        let header = object.pointer.assumingMemoryBound(to: KKObjHeader.self)
        if (header.pointee.flags & kkObjMarkFlag) == 0 {
            sweptKeys.insert(key)
        }
    }
    for key in state.managedObjectPointers
    where !markedManagedObjects.contains(key) && UnsafeMutableRawPointer(bitPattern: key) != nil {
        sweptKeys.insert(key)
    }
    removeRuntimeObjectMetadata(forObjectKeys: sweptKeys)

    var survivors: [UInt: HeapObjectRecord] = [:]
    survivors.reserveCapacity(state.heapObjects.count)
    var sweptBytes: UInt64 = 0
    for (key, object) in state.heapObjects {
        let header = object.pointer.assumingMemoryBound(to: KKObjHeader.self)
        if (header.pointee.flags & kkObjMarkFlag) != 0 {
            header.pointee.flags &= ~kkObjMarkFlag
            survivors[key] = object
            stats.keptCount += 1
        } else {
            state.retireForeignResources(ownedBy: key)
            runtimeForgetFrozenObject(Int(bitPattern: key))
            object.pointer.deallocate()
            sweptBytes += UInt64(object.byteCount)
            stats.sweptCount += 1
        }
    }
    state.installHeapSweepSurvivors(survivors, sweptBytes: sweptBytes)
    stats.memoryUsageAfterBytes = Int64(clamping: state.liveHeapBytes)
    for key in Array(state.managedObjectPointers) where !markedManagedObjects.contains(key) {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: key) else {
            continue
        }
        state.managedObjectPointers.remove(key)
        state.managedObjectGenerations.removeValue(forKey: key)
        runtimeRemovePendingGCRootLocked(key, state: &state)
        _ = state.objectPointers.remove(key)
        state.arrayStorageByOwner.removeValue(forKey: key)
        state.objectJobHandles.removeValue(forKey: key)
        state.retainedObjectHeapFields.removeValue(forKey: key)
        state.tracedObjectReferences.removeValue(forKey: key)
        state.tracedResultGenerations.removeValue(forKey: key)
        state.retireForeignResources(ownedBy: key)
        runtimeForgetFrozenObject(Int(bitPattern: pointer))
        unregisterActiveWorker(handle: Int(bitPattern: pointer))
        state.retiredManagedObjects.append(pointer)
        stats.sweptCount += 1
    }
    state.pendingGCRoots.removeAll(keepingCapacity: false)
    state.pendingGCRootCountsByThread.removeAll(keepingCapacity: false)
    kkrt_atomic_word_store(runtimeGCPendingRootTotal, 0)
    pruneTracedObjectReferencesLocked(state: &state)
    return stats
}

private func pruneTracedObjectReferencesLocked(state: inout GCState) {
    var parents: [UInt: [UInt]] = [:]
    var liveOwners: Set<UInt> = []
    var worklist: [UInt] = []
    for (owner, references) in state.tracedObjectReferences where state.objectPointers.contains(owner) {
        for reference in references {
            switch reference {
            case let .heap(key, generation):
                if state.heapObjects[key]?.generation == generation, liveOwners.insert(owner).inserted {
                    worklist.append(owner)
                }
            case let .managed(key, generation):
                if state.managedObjectGenerations[key] == generation,
                   state.managedObjectPointers.contains(key), liveOwners.insert(owner).inserted {
                    worklist.append(owner)
                }
            case let .result(key, generation):
                if state.tracedResultGenerations[key] == generation, state.objectPointers.contains(key) {
                    parents[key, default: []].append(owner)
                }
            }
        }
    }
    while let child = worklist.popLast() {
        for parent in parents[child] ?? [] where liveOwners.insert(parent).inserted {
            worklist.append(parent)
        }
    }
    for (owner, references) in state.tracedObjectReferences {
        guard liveOwners.contains(owner) else {
            state.tracedObjectReferences.removeValue(forKey: owner)
            state.tracedResultGenerations.removeValue(forKey: owner)
            continue
        }
        state.tracedObjectReferences[owner] = references.filter { reference in
            switch reference {
            case let .heap(key, generation):
                return state.heapObjects[key]?.generation == generation
            case let .managed(key, generation):
                return state.managedObjectGenerations[key] == generation && state.managedObjectPointers.contains(key)
            case let .result(key, generation):
                return liveOwners.contains(key) && state.tracedResultGenerations[key] == generation
            }
        }
    }
}

private func appendRuntimeBoxChildrenLocked(
    of pointer: UnsafeMutableRawPointer,
    state: GCState,
    into worklist: inout [UnsafeMutableRawPointer]
) {
    let rawValue = Int(bitPattern: pointer)
    let basePointer = runtimePrimitiveBoxBasePointer(from: rawValue) ?? pointer
    let object = Unmanaged<AnyObject>.fromOpaque(basePointer).takeUnretainedValue()
    let childRefs: [Int]
    if let array = object as? RuntimeArrayBox {
        childRefs = array.gcChildRefsLocked(state: state)
    } else if let list = object as? RuntimeListBox {
        childRefs = list.gcChildRefsLocked(state: state)
    } else if let provider = object as? RuntimeChildReferenceProviding {
        childRefs = provider.childRefs
    } else {
        return
    }
    for rawChild in childRefs {
        guard rawChild != 0,
              rawChild != runtimeNullSentinelInt,
              let child = UnsafeMutableRawPointer(bitPattern: rawChild)
        else {
            continue
        }
        let childKey = UInt(bitPattern: child)
        guard state.heapObjects[childKey] != nil
                || state.managedObjectPointers.contains(childKey)
                || state.objectPointers.contains(childKey)
        else {
            continue
        }
        worklist.append(child)
    }
}

/// Append a nonzero raw address and return its root-count contribution.
@inline(__always)
private func appendRootAddress(_ address: UInt, into worklist: inout [UnsafeMutableRawPointer]) -> Int64 {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return 0 }
    worklist.append(pointer)
    return 1
}

func collectRootPointersLocked(state: GCState, threadLocalValues: [UInt: [ObjectIdentifier: Int]], counts: inout RuntimeGCRootSetCounts, into worklist: inout [UnsafeMutableRawPointer]) {
    for (owner, fields) in state.retainedObjectHeapFields
    where state.objectPointers.contains(owner) && !state.managedObjectPointers.contains(owner) {
        for child in fields.values {
            counts.stableReferences += appendRootAddress(child, into: &worklist)
        }
    }

    let externallyOwnedArrayStorage = Set(state.arrayStorageByOwner.compactMap { owner, storageID in
        state.objectPointers.contains(owner) && !state.managedObjectPointers.contains(owner) ? storageID : nil
    })
    for (storageID, roots) in state.retainedArrayHeapFields
    where roots.storage != nil && externallyOwnedArrayStorage.contains(storageID) {
        for child in roots.fields.values {
            counts.stableReferences += appendRootAddress(child, into: &worklist)
        }
    }

    for roots in state.retainedCoroutineHeapFields.values where roots.storage != nil {
        for child in roots.fields.values {
            counts.stableReferences += appendRootAddress(child, into: &worklist)
        }
    }

    for roots in state.retainedFutureHeapFields.values where roots.storage != nil {
        for child in roots.fields.values {
            counts.stableReferences += appendRootAddress(child, into: &worklist)
        }
    }

    for roots in state.tracedResultLeaseRoots.values where roots.storage != nil {
        for reference in roots.references {
            let key: UInt
            switch reference {
            case let .heap(address, generation):
                guard state.heapObjects[address]?.generation == generation else { continue }
                key = address
            case let .managed(address, generation):
                guard state.managedObjectGenerations[address] == generation,
                      state.managedObjectPointers.contains(address) else { continue }
                key = address
            case let .result(address, generation):
                guard state.tracedResultGenerations[address] == generation,
                      state.objectPointers.contains(address) else { continue }
                key = address
            }
            if let pointer = UnsafeMutableRawPointer(bitPattern: key) {
                worklist.append(pointer)
                counts.stableReferences += 1
            }
        }
    }

    for slotAddress in state.globalRootSlots {
        guard let slot = UnsafeMutablePointer<UnsafeMutableRawPointer?>(bitPattern: slotAddress),
              let value = slot.pointee
        else {
            continue
        }
        worklist.append(value)
        counts.globalReferences += 1
    }

    for slotAddress in state.globalWordRootSlots where !state.globalRootSlots.contains(slotAddress) {
        guard let slot = UnsafeMutablePointer<Int>(bitPattern: slotAddress),
              slot.pointee != runtimeNullSentinelInt
        else { continue }
        counts.globalReferences += appendRootAddress(UInt(bitPattern: slot.pointee), into: &worklist)
    }

    for stack in state.activeFrames.values {
        for frame in stack.records {
            if let rootCount = frame.rootCount, let frameBase = frame.frameBase {
                let slots = frameBase.assumingMemoryBound(to: Int.self)
                for index in 0 ..< rootCount {
                    let raw = slots[index]
                    guard raw != 0, raw != runtimeNullSentinelInt else { continue }
                    counts.stackReferences += appendRootAddress(UInt(bitPattern: raw), into: &worklist)
                }
                continue
            }
            guard let frameBase = frame.frameBase,
                  let offsets = state.frameMaps[frame.functionID],
                  UInt(bitPattern: frameBase).isMultiple(of: UInt(MemoryLayout<UnsafeMutableRawPointer?>.alignment))
            else {
                continue
            }
            for offset in offsets {
                let slot = frameBase.advanced(by: Int(offset)).assumingMemoryBound(to: UnsafeMutableRawPointer?.self)
                if let value = slot.pointee {
                    worklist.append(value)
                    counts.stackReferences += 1
                }
            }
        }
    }

    for stack in state.shadowFrames.values {
        for frame in stack.frames {
            if frame.rootCount > 0, let rootSlots = frame.rootSlots {
                let slots = rootSlots.assumingMemoryBound(to: Int.self)
                for index in 0 ..< frame.rootCount {
                    let raw = slots[index]
                    guard raw != 0, raw != runtimeNullSentinelInt else { continue }
                    counts.stackReferences += appendRootAddress(UInt(bitPattern: raw), into: &worklist)
                }
            }
            let handoffSlots = [frame.returnHandoff, frame.thrownHandoff].compactMap { $0 }
            for raw in frame.slots.values + handoffSlots {
                guard raw != runtimeNullSentinelInt,
                      (state.heapObjects[UInt(bitPattern: raw)] != nil || state.objectPointers.contains(UInt(bitPattern: raw)))
                else { continue }
                counts.stackReferences += appendRootAddress(UInt(bitPattern: raw), into: &worklist)
            }
            for raw in frame.handoffs {
                guard raw != runtimeNullSentinelInt,
                      (state.heapObjects[UInt(bitPattern: raw)] != nil || state.objectPointers.contains(UInt(bitPattern: raw)))
                else { continue }
                counts.stackReferences += appendRootAddress(UInt(bitPattern: raw), into: &worklist)
            }
            for raw in frame.pendingReturnHandoffs {
                guard raw != runtimeNullSentinelInt,
                      (state.heapObjects[UInt(bitPattern: raw)] != nil || state.objectPointers.contains(UInt(bitPattern: raw)))
                else { continue }
                counts.stackReferences += appendRootAddress(UInt(bitPattern: raw), into: &worklist)
            }
        }
    }

    for pendingRoot in state.pendingGCRoots {
        counts.stackReferences += appendRootAddress(pendingRoot, into: &worklist)
    }

    for root in state.coroutineRoots {
        counts.stackReferences += appendRootAddress(root, into: &worklist)
    }

    for pinned in state.pinnedObjectCounts.keys {
        counts.stableReferences += appendRootAddress(pinned, into: &worklist)
    }

    for stableRefTarget in state.stableRefCounts.keys {
        counts.stableReferences += appendRootAddress(stableRefTarget, into: &worklist)
    }

    for threadValues in threadLocalValues.values {
        for raw in threadValues.values {
            counts.threadLocalReferences += appendRootAddress(UInt(bitPattern: raw), into: &worklist)
        }
    }

    for threadValues in state.threadLocalGlobalValues.values {
        for raw in threadValues.values {
            counts.threadLocalReferences += appendRootAddress(UInt(bitPattern: raw), into: &worklist)
        }
    }
}

func appendObjectChildrenLocked(of object: HeapObjectRecord, into worklist: inout [UnsafeMutableRawPointer]) {
    let header = object.pointer.assumingMemoryBound(to: KKObjHeader.self).pointee
    guard let typeInfo = header.typeInfo else {
        return
    }
    let descriptor = typeInfo.pointee
    let fieldCount = Int(descriptor.fieldCount)
    guard fieldCount > 0 else {
        return
    }

    let headerSize = MemoryLayout<KKObjHeader>.stride
    let pointerAlignment = MemoryLayout<UnsafeMutableRawPointer?>.alignment
    let pointerSize = MemoryLayout<UnsafeMutableRawPointer?>.size
    for index in 0 ..< fieldCount {
        guard let offset = Int(exactly: descriptor.fieldOffsets[index]),
              offset >= headerSize,
              offset % pointerAlignment == 0
        else { continue }
        let (end, overflow) = offset.addingReportingOverflow(pointerSize)
        guard !overflow, end <= object.byteCount else { continue }
        let fieldSlot = object.pointer.advanced(by: offset).assumingMemoryBound(to: UnsafeMutableRawPointer?.self)
        if let child = fieldSlot.pointee {
            worklist.append(child)
        }
    }
}
