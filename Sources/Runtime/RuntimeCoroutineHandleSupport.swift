#if os(macOS)
import Darwin
#elseif os(Linux)
import Glibc
#endif
import Dispatch
import Foundation
import RuntimeCAtomics

/// Per-thread stack of the jobs whose coroutine bursts are currently
/// executing on that thread.
///
/// Every suspend-entry burst (`runSuspendEntryLoopWithContinuation`'s loop
/// body) pushes its job for the duration of the burst and pops it on exit.
/// `RuntimeJobHandle.join()` consults this to detect a join that can never
/// be satisfied by waiting: when the joined job's own body is an ancestor
/// frame on the calling thread, the job cannot reach a terminal state until
/// this very stack unwinds past the join — parking the thread or draining
/// the event loop would deadlock (KUU-4477).
///
/// The classic shape is a synchronous nested wait: a `flow { }` emitter
/// invoked inside a `produce` body parks its caller in
/// `RuntimeEventLoop.run(until:)`, and a `coroutineScope` child-wait resumed
/// underneath that drain then tries to join the very produce job whose burst
/// owns the parked emitter.
final class RuntimeBurstJobStack: @unchecked Sendable {
    private static let pthreadKey = makePthreadKey()

    private let lock = NSLock()
    private var jobs: [RuntimeJobHandle?] = []

    static var current: RuntimeBurstJobStack {
        if let existing = pthread_getspecific(pthreadKey) {
            return Unmanaged<RuntimeBurstJobStack>.fromOpaque(existing).takeUnretainedValue()
        }
        let stack = RuntimeBurstJobStack()
        pthread_setspecific(pthreadKey, Unmanaged.passRetained(stack).toOpaque())
        return stack
    }

    private static var existing: RuntimeBurstJobStack? {
        guard let raw = pthread_getspecific(pthreadKey) else { return nil }
        return Unmanaged<RuntimeBurstJobStack>.fromOpaque(raw).takeUnretainedValue()
    }

    func push(_ job: RuntimeJobHandle?) {
        lock.lock()
        jobs.append(job)
        lock.unlock()
    }

    func pop() {
        lock.lock()
        _ = jobs.popLast()
        lock.unlock()
    }

    static func isBurstingOnCurrentThread(_ job: RuntimeJobHandle) -> Bool {
        guard let stack = existing else { return false }
        return stack.contains(job)
    }

    private func contains(_ job: RuntimeJobHandle) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return jobs.contains { $0 === job }
    }
}

func makePthreadKey() -> pthread_key_t {
    var key = pthread_key_t()
    #if canImport(Glibc) || canImport(Musl)
    pthread_key_create(&key) { (ptr: UnsafeMutableRawPointer?) in
        guard let ptr else { return }
        Unmanaged<AnyObject>.fromOpaque(ptr).release()
    }
    #else
    pthread_key_create(&key) { (ptr: UnsafeMutableRawPointer) in
        Unmanaged<AnyObject>.fromOpaque(ptr).release()
    }
    #endif
    return key
}
/// Scalar TLS words do not own a retained object or require a destructor.
func makePthreadKeyWithoutDestructor() -> pthread_key_t {
    var key = pthread_key_t()
    pthread_key_create(&key, nil)
    return key
}
func pthreadGetValue<T: AnyObject>(_ key: pthread_key_t) -> T? {
    guard let raw = pthread_getspecific(key) else { return nil }
    return Unmanaged<T>.fromOpaque(raw).takeUnretainedValue()
}

func pthreadSetValue<T: AnyObject>(_ key: pthread_key_t, _ value: T?) {
    if let prev = pthread_getspecific(key) {
        Unmanaged<AnyObject>.fromOpaque(prev).release()
    }
    if let value {
        let raw = Unmanaged.passRetained(value).toOpaque()
        pthread_setspecific(key, raw)
    } else {
        pthread_setspecific(key, nil)
    }
}

/// Identifier of a suspend-entry-loop invocation ("task").
///
/// Values are drawn from a global monotonic counter and are never reused, so a
/// map entry that outlives the invocation it belongs to (the async path leaves
/// entries in place for the resume-continuation chain) can never be picked up
/// by a later, unrelated invocation. An `ObjectIdentifier` of a per-invocation
/// token cannot give that guarantee: the allocator reuses the address of a
/// deallocated token, which silently aliases the two invocations and makes
/// `RuntimeContinuationState.current` / `RuntimeCoroutineScope.current` resolve
/// to another coroutine's state.
struct RuntimeTaskKey: Hashable, Sendable {
    let rawValue: UInt64

    private static let lock = NSLock()
    nonisolated(unsafe) private static var nextRawValue: UInt64 = 1

    static func makeUnique() -> RuntimeTaskKey {
        lock.lock()
        let value = nextRawValue
        nextRawValue &+= 1
        lock.unlock()
        return RuntimeTaskKey(rawValue: value)
    }
}

// Call only with the collector lock held. Reference-cell mutations use that
// same lock, and matching uses the already-locked registry (no recursive lock).
func collectRetainedAtomicPayloadRootsLocked(
    state: GCState,
    into worklist: inout [UnsafeMutableRawPointer]
) {
    func appendManagedPayload(_ raw: Int) {
        let key = UInt(bitPattern: raw)
        guard state.heapObjects[key] != nil || state.managedObjectPointers.contains(key),
              let pointer = UnsafeMutableRawPointer(bitPattern: raw)
        else {
            return
        }
        worklist.append(pointer)
    }

    for handle in state.retainedAtomicReferenceHandles {
        guard state.objectPointers.contains(handle),
              let pointer = UnsafeMutableRawPointer(bitPattern: handle)
        else {
            continue
        }
        let object = Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue()
        if let reference = object as? AtomicRefBox {
            appendManagedPayload(reference.load())
        } else if let array = object as? AtomicRefArrayBox {
            for index in 0 ..< array.size() {
                appendManagedPayload(array.load(at: index))
            }
        }
    }
}

func resolveRuntimeHandle<T: AnyObject>(_ rawValue: Int, as _: T.Type) -> T? {
    resolveRuntimeObjectHandle(rawValue) as? T
}

/// Explicit release removes membership under the same lock, so the retain must
/// happen before unlocking. Casting and dropping the returned reference happen
/// outside the lock: object deinitializers may re-enter the runtime.
func resolveRuntimeObjectHandle(_ rawValue: Int) -> AnyObject? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: rawValue) else {
        return nil
    }
    return runtimeStorage.withGCLock { state in
        guard state.objectPointers.contains(UInt(bitPattern: ptr)) else {
            return nil
        }
        let normalized = runtimePrimitiveBoxBasePointer(from: rawValue) ?? ptr
        return Unmanaged<AnyObject>.fromOpaque(normalized).retain().takeRetainedValue()
    }
}

final class RuntimeKClassObjectRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var objects: [Int: (object: Int, initializer: Int)] = [:]
    private var subclasses: [Int: [Int]] = [:]

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        objects.removeAll()
        subclasses.removeAll()
    }

    func registerObject(token: Int, object: Int, initializer: Int) {
        lock.lock()
        defer { lock.unlock() }
        objects[token] = (object, initializer)
    }

    func object(token: Int) -> (object: Int, initializer: Int)? {
        lock.lock()
        defer { lock.unlock() }
        return objects[token]
    }

    func registerSubclass(token: Int, subclass: Int) {
        lock.lock()
        defer { lock.unlock() }
        if !(subclasses[token] ?? []).contains(subclass) {
            subclasses[token, default: []].append(subclass)
        }
    }

    func subclasses(token: Int) -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        return subclasses[token] ?? []
    }
}

let runtimeKClassObjectRegistry = RuntimeKClassObjectRegistry()

@_cdecl("__kk_kclass_register_object")
public func __kk_kclass_register_object(_ typeToken: Int, _ objectRaw: Int, _ initializerRaw: Int) -> Int {
    runtimeKClassObjectRegistry.registerObject(token: typeToken, object: objectRaw, initializer: initializerRaw)
    return 0
}

@_cdecl("__kk_kclass_object_instance")
public func __kk_kclass_object_instance(_ kclassRaw: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard let box = runtimeKClassBox(from: kclassRaw),
              let entry = runtimeKClassObjectRegistry.object(token: box.typeToken) else {
            return runtimeNullSentinelInt
        }
        if let pointer = UnsafeRawPointer(bitPattern: entry.initializer) {
            let initialize = unsafeBitCast(pointer, to: (@convention(c) (UnsafeMutablePointer<Int>?) -> Int).self)
            var thrown = 0
            _ = initialize(&thrown)
            if thrown != 0 {
                outThrown?.pointee = thrown
                return runtimeNullSentinelInt
            }
        }
        return entry.object
    }
}

@_cdecl("__kk_kclass_register_sealed_subclass")
public func __kk_kclass_register_sealed_subclass(_ typeToken: Int, _ subclassToken: Int, _ nameHint: Int) -> Int {
    let subclass = __kk_kclass_create(subclassToken, nameHint)
    runtimeKClassObjectRegistry.registerSubclass(token: typeToken, subclass: subclass)
    return 0
}

@_cdecl("__kk_kclass_sealed_subclasses")
public func __kk_kclass_sealed_subclasses(_ kclassRaw: Int) -> Int {
    guard let box = runtimeKClassBox(from: kclassRaw), box.metadata?.isSealedClass == true else {
        return registerRuntimeObject(RuntimeListBox(elements: []))
    }
    return registerRuntimeObject(RuntimeListBox(elements: runtimeKClassObjectRegistry.subclasses(token: box.typeToken)))
}

/// Liveness registry for the coroutine runtime handles that outlive their owner's
/// last reference: continuations, scopes, jobs and async tasks.
///
/// These handles travel through generated code as raw pointer-sized integers and
/// are routinely resolved again *after* the runtime has released them
/// (`kk_coroutine_state_exit` releases a continuation, `waitForChildren`
/// releases child job/task handles). Casting such a stale pointer reads freed
/// memory, and once the allocator recycles the address the cast succeeds against
/// an unrelated live object of the same type — one coroutine then mutates
/// another's state (e.g. a producer's launcher arguments), which surfaces far
/// away as an "invalid handle" panic.
///
/// `objectPointers` cannot answer "is this handle still alive?" for these types:
/// `kk_coroutine_state_exit` unregisters a continuation while the suspend-entry
/// loop still holds a reference to it, so membership there means "not yet
/// exited", not "not yet freed". This registry records an entry in `init` and
/// drops it in `deinit`, so it is populated exactly while the object is alive.
///
/// Each entry holds the object *weakly*. Resolution looks the address up and
/// loads that weak reference while holding the same lock that serializes
/// register/unregister: a weak load acquires a strong reference atomically
/// with respect to deallocation, so it yields either the live object or nil —
/// never a pointer into freed memory. That closes the TOCTOU window a
/// membership-check-then-unretained-cast leaves open, where another thread
/// could drop the last retain (and recycle the address) between the check and
/// the cast. The resolved strong reference keeps the object alive until the
/// caller's operation completes, and a stale handle can only ever resolve to a
/// currently-registered, correctly-typed live object.
enum RuntimeLiveHandles {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var entries: [UInt: WeakEntry] = [:]

    private final class WeakEntry {
        weak var object: AnyObject?

        init(_ object: AnyObject) {
            self.object = object
        }
    }

    static func register(_ object: AnyObject) {
        let key = address(of: object)
        lock.lock()
        entries[key] = WeakEntry(object)
        lock.unlock()
    }

    static func unregister(_ object: AnyObject) {
        let key = address(of: object)
        lock.lock()
        entries.removeValue(forKey: key)
        lock.unlock()
    }

    static func resolve(_ pointer: UnsafeMutableRawPointer) -> AnyObject? {
        let key = UInt(bitPattern: pointer)
        lock.lock()
        defer { lock.unlock() }
        return entries[key]?.object
    }

    private static func address(of object: AnyObject) -> UInt {
        UInt(bitPattern: Unmanaged.passUnretained(object).toOpaque())
    }
}

func resolveLiveRuntimeHandle<T: AnyObject>(_ rawValue: Int, as _: T.Type) -> T? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: rawValue),
          let object = RuntimeLiveHandles.resolve(ptr)
    else {
        return nil
    }
    return object as? T
}

/// `objectPointers` also contains borrowed singleton and flow handles for
/// historical ABI reasons. Those handles have their own lifecycle and must not
/// be passed to `Unmanaged.release()` here.
private func runtimeTakeObjectForRelease(_ rawValue: Int) -> UnsafeMutableRawPointer? {
    guard rawValue != 0,
          rawValue != runtimeNullSentinelInt,
          let pointer = UnsafeMutableRawPointer(bitPattern: rawValue)
    else {
        return nil
    }

    let removed = runtimeStorage.withGCLock { state -> Bool in
        let key = UInt(bitPattern: pointer)
        guard state.objectPointers.contains(key),
              !state.borrowedObjectPointers.contains(key),
              state.unitBoxPointer != key
        else {
            return false
        }

        // A pinned or StableRef target still has an external root. Refusing
        // the explicit release keeps those root contracts intact; the owner
        // can retry after unpin/dispose has completed.
        guard state.pinnedObjectCounts[key] == nil, state.stableRefCounts[key] == nil else {
            return false
        }
        if state.identityPrimitiveBoxHandles.remove(key) != nil {
            state.identityPrimitiveBoxCache = state.identityPrimitiveBoxCache.filter { $0.value != rawValue }
            state.enumIdentityBoxCache = state.enumIdentityBoxCache.filter { $0.value != rawValue }
        }
        state.retainedAtomicReferenceHandles.remove(key)
        state.retainedObjectHeapFields.removeValue(forKey: key)
        state.tracedObjectReferences.removeValue(forKey: key)
        state.tracedResultGenerations.removeValue(forKey: key)
        state.arrayStorageByOwner.removeValue(forKey: key)
        state.objectJobHandles.removeValue(forKey: key)
        state.managedObjectPointers.remove(key)
        state.managedObjectGenerations.removeValue(forKey: key)
        runtimeRemovePendingGCRootLocked(key, state: &state)
        return state.objectPointers.remove(key) != nil
    }
    guard removed else {
        return nil
    }

    return pointer
}

@discardableResult
func runtimeReleaseObject(_ rawValue: Int) -> Bool {
    guard let pointer = runtimeTakeObjectForRelease(rawValue) else {
        return false
    }

    let key = UInt(bitPattern: pointer)
    let foreignResources = runtimeForeignResourcesTakeForReleasedOwner(rawValue)
    defer { withExtendedLifetime(foreignResources) {} }
    removeRuntimeObjectMetadata(forObjectKey: key)
    runtimeForgetFrozenObject(rawValue)
    unregisterActiveWorker(handle: rawValue)
    let basePointer = runtimePrimitiveBoxBasePointer(from: rawValue) ?? pointer
    Unmanaged<AnyObject>.fromOpaque(basePointer).release()
    return true
}

public func kk_object_release(_ objectRaw: Int) -> Int {
    runtimeReleaseObject(objectRaw) ? 1 : 0
}

// Generated function prologues call `kk_stack_overflow_check` once with a
// marker address inside their own stack frame. While the marker stays above
// the current thread's overflow bound the check returns 0; once it drops below
// the bound it returns a freshly allocated `kotlin.StackOverflowError` handle,
// which the prologue propagates through the ordinary `outThrown` channel —
// turning a native stack exhaustion SIGSEGV into a catchable exception.
//
// The bound is the thread's lowest usable stack address plus a reserve, found
// lazily per thread (compiled code also runs on DispatchQueue.global() worker
// threads, which have their own smaller stacks) and cached in a pthread TLS
// slot so the per-frame check is just one TLS read and a compare.

private let runtimeStackOverflowMinReserve = 64 * 1024
private let runtimeStackOverflowMaxReserve = 256 * 1024
private let runtimeStackOverflowReserveDivisor = 8

private let runtimeStackBoundTLSKey: pthread_key_t = makePthreadKeyWithoutDestructor()

private func runtimeStackOverflowReserve(forStackSize size: Int) -> Int {
    min(
        max(size / runtimeStackOverflowReserveDivisor, runtimeStackOverflowMinReserve),
        runtimeStackOverflowMaxReserve
    )
}

private func runtimeComputeCurrentThreadStackLowBound() -> Int {
    var size: UInt = 0
    let low = Int(kkrt_thread_stack_low_address(&size))
    guard low > 0, size > 0 else {
        return 0
    }
    return low + runtimeStackOverflowReserve(forStackSize: Int(size))
}

private func runtimeCurrentThreadStackLowBound() -> Int {
    if let cached = pthread_getspecific(runtimeStackBoundTLSKey) {
        return Int(bitPattern: cached)
    }
    let bound = runtimeComputeCurrentThreadStackLowBound()
    pthread_setspecific(runtimeStackBoundTLSKey, UnsafeMutableRawPointer(bitPattern: bound))
    return bound
}

@_cdecl("kk_stack_overflow_check")
public func kk_stack_overflow_check(_ marker: Int) -> Int {
    let bound = runtimeCurrentThreadStackLowBound()
    guard bound > 0, marker < bound else {
        return 0
    }
    return runtimeAllocateStackOverflowError(message: nil)
}

private enum RuntimeThreadLifecycle {
    static let condition = NSCondition()
    nonisolated(unsafe) static var nonDaemonCount = 0
}

@_cdecl("__kk_thread_non_daemon_start")
public func __kk_thread_non_daemon_start() -> Int {
    RuntimeThreadLifecycle.condition.lock()
    RuntimeThreadLifecycle.nonDaemonCount += 1
    RuntimeThreadLifecycle.condition.unlock()
    return 0
}

@_cdecl("__kk_thread_non_daemon_finish")
public func __kk_thread_non_daemon_finish() -> Int {
    RuntimeThreadLifecycle.condition.lock()
    RuntimeThreadLifecycle.nonDaemonCount -= 1
    if RuntimeThreadLifecycle.nonDaemonCount == 0 {
        RuntimeThreadLifecycle.condition.broadcast()
    }
    RuntimeThreadLifecycle.condition.unlock()
    return 0
}

@_cdecl("__kk_thread_wait_non_daemon")
public func __kk_thread_wait_non_daemon() -> Int {
    RuntimeThreadLifecycle.condition.lock()
    while RuntimeThreadLifecycle.nonDaemonCount > 0 {
        let gcBlocking = runtimeGCSafepoints.beginBlockingIfEnrolled()
        RuntimeThreadLifecycle.condition.wait()
        // A collector may be waiting for this mutator to resume. Do not hold
        // the lifecycle lock while waiting for the collection to finish.
        RuntimeThreadLifecycle.condition.unlock()
        if gcBlocking { runtimeGCSafepoints.endBlocking() }
        RuntimeThreadLifecycle.condition.lock()
    }
    RuntimeThreadLifecycle.condition.unlock()
    return 0
}

@_cdecl("__kk_thread_report_uncaught")
public func __kk_thread_report_uncaught(_ exception: Int) -> Int {
    runtimeReportUncaughtException(exception)
    return 0
}

#if os(macOS)
#elseif os(Linux)

// Glibc's Swift module does not expose execinfo.h.
@_silgen_name("backtrace_symbols")
private func backtrace_symbols(
    _ addresses: UnsafePointer<UnsafeMutableRawPointer?>,
    _ count: Int32
) -> UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
#endif

func runtimeThrowableStackFrameLines(_ addresses: [Int]) -> [String] {
    guard !addresses.isEmpty else { return [] }
    let pointers = addresses.map { UnsafeMutableRawPointer(bitPattern: $0) }
#if os(macOS) || os(Linux)
    let symbols = pointers.withUnsafeBufferPointer { buffer in
        backtrace_symbols(buffer.baseAddress!, Int32(buffer.count))
    }
    if let symbols {
        defer { free(symbols) }
        return addresses.indices.map { index in
            let frame = symbols[index].map { String(cString: $0) }
                ?? "0x" + String(UInt(bitPattern: addresses[index]), radix: 16)
            return "\tat " + frame
        }
    }
#endif
    return addresses.map { "\tat 0x" + String(UInt(bitPattern: $0), radix: 16) }
}
