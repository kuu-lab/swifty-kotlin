import Foundation
import RuntimeCAtomics


/// The low bit records parking independently of the nonnegative frame depth
/// in the upper bits. Nested enter/leave pairs do not change collector-visible
/// state, so they can update this thread-local word without the coordinator lock.
struct RuntimeGCMutatorState {
    let encoded: UInt

    @inline(__always)
    init(encoded: UInt) {
        self.encoded = encoded
    }

    @inline(__always)
    init(depth: Int, parked: Bool) {
        assert(depth >= 0, "GC mutator depth must be nonnegative")
        encoded = (UInt(depth) << 1) | (parked ? 1 : 0)
    }

    @inline(__always)
    var depth: Int { Int(encoded >> 1) }

    @inline(__always)
    var parked: Bool { encoded & 1 != 0 }

    @inline(__always)
    var isActiveUnparkedMutator: Bool { depth > 0 && !parked }
}

private let runtimeGCMutatorDepthKey: pthread_key_t = {
    var key = pthread_key_t()
    pthread_key_create(&key, nil)
    return key
}()

@inline(__always)
func runtimeGCMutatorTLSState() -> RuntimeGCMutatorState {
    guard let raw = pthread_getspecific(runtimeGCMutatorDepthKey) else {
        return RuntimeGCMutatorState(encoded: 0)
    }
    return RuntimeGCMutatorState(encoded: UInt(bitPattern: raw))
}

@inline(__always)
func runtimeGCSetMutatorTLSState(depth: Int, parked: Bool) {
    let state = RuntimeGCMutatorState(depth: depth, parked: parked)
    pthread_setspecific(runtimeGCMutatorDepthKey, UnsafeRawPointer(bitPattern: state.encoded))
}


private let runtimeGCBlockingDepthKey: pthread_key_t = {
    var key = pthread_key_t()
    pthread_key_create(&key, nil)
    return key
}()

@inline(__always)
private func runtimeGCTLSBlockingDepth() -> Int {
    guard let raw = pthread_getspecific(runtimeGCBlockingDepthKey) else { return 0 }
    return Int(bitPattern: raw)
}

@inline(__always)
private func runtimeGCSetTLSBlockingDepth(_ depth: Int) {
    pthread_setspecific(runtimeGCBlockingDepthKey, UnsafeRawPointer(bitPattern: depth))
}

private let runtimeGCFrameCountKey: pthread_key_t = {
    var key = pthread_key_t()
    pthread_key_create(&key, nil)
    return key
}()

@inline(__always)
private func runtimeGCTLSFrameCount() -> Int {
    guard let raw = pthread_getspecific(runtimeGCFrameCountKey) else { return 0 }
    return Int(bitPattern: raw)
}

@inline(__always)
private func runtimeGCSetTLSFrameCount(_ count: Int) {
    pthread_setspecific(runtimeGCFrameCountKey, UnsafeRawPointer(bitPattern: count))
}

/// Coordinates threads that have explicitly entered the managed mutator
/// protocol. A mutator must publish its roots before polling and must not
/// access managed memory while parked. Unregistered threads are not stopped.
final class RuntimeGCSafepointCoordinator: @unchecked Sendable {
    // Class storage: every generated call enters and leaves, and mutating a
    // struct value through `mutators[id]?.field` goes through the
    // dictionary's modify coroutine, which heap-allocates its frame.
    private final class Mutator {
        var depth: Int
        var parked: Bool
        var suspendedAt: [Int] = []

        init(depth: Int, parked: Bool) {
            self.depth = depth
            self.parked = parked
        }
    }

    private let condition = NSCondition()
    private var mutators: [ObjectIdentifier: Mutator] = [:]
    private var collector: ObjectIdentifier?
    private var collectionDepth = 0
    private var collectingThreads = 0
    private final class FrameCount {
        var value = 1
    }

    // Boxed for the same modify-coroutine reason as `Mutator`: every shadow
    // frame push and pop lands here.
    private var frameCounts: [ObjectIdentifier: FrameCount] = [:]
    private var pendingResetWork = 0
    private var resetOwner: ObjectIdentifier?
    private var resetDepth = 0
    /// Mirrors `collector != nil` for the lock-free `poll()` fast path; only
    /// written under `condition`.
    private let collectionPending: UnsafeMutablePointer<Int32> = {
        let cell = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        cell.initialize(to: 0)
        return cell
    }()

    deinit {
        collectionPending.deallocate()
    }

    func enter() {
        let state = runtimeGCMutatorTLSState()
        if state.isActiveUnparkedMutator, runtimeGCTLSBlockingDepth() == 0 {
            runtimeGCSetMutatorTLSState(depth: state.depth + 1, parked: false)
            return
        }
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        let depth = state.depth
        let mutator: Mutator
        if let existing = mutators[id] {
            mutator = existing
            mutator.depth = depth + 1
        } else {
            waitForResetIfInactive(id)
            mutator = Mutator(depth: depth + 1, parked: true)
            mutators[id] = mutator
        }
        waitForOtherCollector(id, mutator: mutator)
        mutator.parked = false
        runtimeGCSetMutatorTLSState(depth: mutator.depth, parked: false)
    }

    func leave() {
        let state = runtimeGCMutatorTLSState()
        if state.isActiveUnparkedMutator, state.depth > 1, runtimeGCTLSBlockingDepth() == 0 {
            runtimeGCSetMutatorTLSState(depth: state.depth - 1, parked: false)
            return
        }
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        guard let mutator = mutators[id] else {
            preconditionFailure("GC mutator leave requires a matching enter")
        }
        mutator.depth = state.depth
        guard mutator.depth > 0 else {
            preconditionFailure("GC mutator leave requires a matching enter")
        }
        guard mutator.suspendedAt.last != mutator.depth else {
            preconditionFailure("GC mutator leave requires its blocking region to end")
        }
        if mutator.depth == 1 {
            mutators.removeValue(forKey: id)
            runtimeGCSetMutatorTLSState(depth: 0, parked: false)
            condition.broadcast()
        } else {
            mutator.depth -= 1
            if mutator.suspendedAt.last == mutator.depth {
                mutator.parked = true
                runtimeGCSetMutatorTLSState(depth: mutator.depth, parked: true)
                condition.broadcast()
            } else {
                waitForOtherCollector(id, mutator: mutator)
                runtimeGCSetMutatorTLSState(depth: mutator.depth, parked: mutator.parked)
            }
        }
    }

    func poll() {
        // Generated code polls on every loop iteration. Without a pending
        // collection the locked path below would only re-assert that this
        // mutator is unparked; a collector that starts right after this read
        // waits for the next poll, as it would for one taken a moment earlier.
        guard kkrt_atomic_i32_load(collectionPending) != 0 else { return }
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        guard let mutator = mutators[id], !mutator.parked else {
            preconditionFailure("GC safepoint requires an active mutator")
        }
        mutator.depth = runtimeGCMutatorTLSState().depth
        assert(mutator.depth > 0, "Registered GC mutator requires a positive depth")
        waitForOtherCollector(id)
        runtimeGCSetMutatorTLSState(depth: mutator.depth, parked: mutator.parked)
    }

    func pollIfEnrolled() {
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        guard let mutator = mutators[id], !mutator.parked else {
            return
        }
        mutator.depth = runtimeGCMutatorTLSState().depth
        assert(mutator.depth > 0, "Registered GC mutator requires a positive depth")
        waitForOtherCollector(id)
        runtimeGCSetMutatorTLSState(depth: mutator.depth, parked: mutator.parked)
    }

    func beginBlocking() {
        guard beginBlockingIfEnrolled() else {
            preconditionFailure("GC blocking region requires an active mutator")
        }
    }

    @discardableResult
    func beginBlockingIfEnrolled() -> Bool {
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        guard let mutator = mutators[id] else { return false }
        guard !mutator.parked else {
            preconditionFailure("GC blocking region requires an active mutator")
        }
        mutator.depth = runtimeGCMutatorTLSState().depth
        assert(mutator.depth > 0, "Registered GC mutator requires a positive depth")
        mutator.suspendedAt.append(mutator.depth)
        mutator.parked = true
        runtimeGCSetMutatorTLSState(depth: mutator.depth, parked: true)
        runtimeGCSetTLSBlockingDepth(runtimeGCTLSBlockingDepth() + 1)
        condition.broadcast()
        return true
    }

    func endBlocking() {
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        guard let mutator = mutators[id] else {
            preconditionFailure("GC blocking region end requires a matching begin")
        }
        mutator.depth = runtimeGCMutatorTLSState().depth
        assert(mutator.depth > 0, "Registered GC mutator requires a positive depth")
        guard mutator.suspendedAt.last == mutator.depth else {
            preconditionFailure("GC blocking region end requires a matching begin")
        }
        waitForOtherCollector(id)
        mutator.suspendedAt.removeLast()
        mutator.parked = false
        runtimeGCSetMutatorTLSState(depth: mutator.depth, parked: false)
        runtimeGCSetTLSBlockingDepth(max(0, runtimeGCTLSBlockingDepth() - 1))
    }

    var collectionRequested: Bool {
        condition.lock()
        defer { condition.unlock() }
        return collector != nil
    }

    func beginCollection() {
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        waitForResetIfInactive(id)
        if collector == id {
            collectionDepth += 1
            return
        }
        collectingThreads += 1
        if let mutator = mutators[id] {
            mutator.depth = runtimeGCMutatorTLSState().depth
            assert(mutator.depth > 0, "Registered GC mutator requires a positive depth")
        }
        let wasBlocking = mutators[id].map { $0.suspendedAt.last == $0.depth } ?? false
        // A registered collector waiting for another collector must itself be
        // considered parked, otherwise both collectors can wait forever.
        waitForOtherCollector(id)
        runtimeGCSetMutatorTLSState(depth: runtimeGCMutatorTLSState().depth, parked: false)
        if wasBlocking {
            mutators[id]?.parked = true
            runtimeGCSetMutatorTLSState(depth: runtimeGCMutatorTLSState().depth, parked: true)
        }
        collector = id
        kkrt_atomic_i32_store(collectionPending, 1)
        collectionDepth = 1
        condition.broadcast()
        while mutators.contains(where: { $0.key != id && !$0.value.parked }) {
            condition.wait()
        }
    }

    func endCollection() {
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        guard collector == id, collectionDepth > 0 else {
            preconditionFailure("GC collection end requires the collector thread")
        }
        collectionDepth -= 1
        if collectionDepth == 0 {
            collector = nil
            kkrt_atomic_i32_store(collectionPending, 0)
            collectingThreads -= 1
            condition.broadcast()
        }
    }

    func enterFrame() {
        let depth = runtimeGCTLSFrameCount()
        if depth > 0 {
            runtimeGCSetTLSFrameCount(depth + 1)
            return
        }
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        if let count = frameCounts[id] {
            count.value += 1
            runtimeGCSetTLSFrameCount(count.value)
        } else {
            waitForResetIfInactive(id)
            frameCounts[id] = FrameCount()
            runtimeGCSetTLSFrameCount(1)
        }
    }

    func leaveFrame() {
        let depth = runtimeGCTLSFrameCount()
        if depth > 1 {
            runtimeGCSetTLSFrameCount(depth - 1)
            return
        }
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        guard let count = frameCounts[id] else { return }
        if count.value == 1 {
            frameCounts.removeValue(forKey: id)
            runtimeGCSetTLSFrameCount(0)
            condition.broadcast()
        } else {
            count.value -= 1
            runtimeGCSetTLSFrameCount(count.value)
        }
    }

    /// GC root registries have already been cleared for this stopped thread.
    /// A waiting collector can now stop waiting for its abandoned mutator.
    func discardExitedThread(_ id: ObjectIdentifier) {
        condition.lock()
        defer { condition.unlock() }
        let hadMutator = mutators.removeValue(forKey: id) != nil
        let hadFrames = frameCounts.removeValue(forKey: id) != nil
        if hadMutator || hadFrames {
            condition.broadcast()
        }
    }

    func beginResetWork() {
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        defer { condition.unlock() }
        waitForResetIfInactive(id)
        pendingResetWork += 1
    }

    func endResetWork() {
        condition.lock()
        defer { condition.unlock() }
        if pendingResetWork > 0 {
            pendingResetWork -= 1
            if pendingResetWork == 0 {
                condition.broadcast()
            }
        }
    }

    func withQuiescentFramesResult(_ body: () -> Bool) -> Bool {
        let id = runtimeGCCurrentThreadID()
        condition.lock()
        while let owner = resetOwner, owner != id {
            condition.wait()
        }
        let canStart = mutators.isEmpty
            && collector == nil
            && collectingThreads == 0
            && frameCounts.isEmpty
            && pendingResetWork == 0
        guard canStart else {
            condition.unlock()
            return false
        }
        resetOwner = id
        resetDepth += 1
        condition.unlock()
        defer {
            condition.lock()
            resetDepth -= 1
            if resetDepth == 0 {
                resetOwner = nil
                condition.broadcast()
            }
            condition.unlock()
        }
        let isQuiescent = runtimeStorage.withGCLock { state in
            state.shadowFrames.isEmpty && state.activeFrames.isEmpty && state.pendingResetWork == 0
        }
        guard isQuiescent else { return false }
        return body()
    }

    // The condition lock is held by every caller of this method.
    private func waitForResetIfInactive(_ id: ObjectIdentifier) {
        guard mutators[id] == nil, frameCounts[id] == nil, collector != id else { return }
        while let owner = resetOwner, owner != id {
            condition.wait()
        }
    }

    // The condition lock is held by every caller of this method.
    private func waitForOtherCollector(_ id: ObjectIdentifier) {
        waitForOtherCollector(id, mutator: mutators[id])
    }

    // `mutator` must be `mutators[id]`; callers that already hold it skip
    // the repeated lookup on the per-call enter/leave path.
    private func waitForOtherCollector(_ id: ObjectIdentifier, mutator: Mutator?) {
        while let owner = collector, owner != id {
            if let mutator {
                mutator.parked = true
                runtimeGCSetMutatorTLSState(depth: mutator.depth, parked: true)
                condition.broadcast()
            } else {
                assert(runtimeGCMutatorTLSState().depth == 0, "Unregistered collector must have zero mutator depth")
                runtimeGCSetMutatorTLSState(depth: 0, parked: true)
            }
            condition.wait()
        }
        mutator?.parked = false
    }
}

let runtimeGCSafepoints = RuntimeGCSafepointCoordinator()

// These hooks are not yet emitted by the compiler. The collector coordinates
// only enrolled threads; it is not safe to sweep arbitrary runtime objects yet.
// DEAD-CDECL-TEST-HOOK: GC-FRAME - Runtime tests exercise mutator registration.
@_cdecl("__kk_gc_mutator_enter")
public func __kk_gc_mutator_enter() {
    runtimeGCSafepoints.enter()
}

// DEAD-CDECL-TEST-HOOK: GC-FRAME - Runtime tests exercise mutator registration.
@_cdecl("__kk_gc_mutator_leave")
public func __kk_gc_mutator_leave() {
    runtimeGCSafepoints.leave()
}

// DEAD-CDECL-TEST-HOOK: GC-FRAME - Runtime tests exercise safepoint polling.
@_cdecl("__kk_gc_safepoint")
public func __kk_gc_safepoint() {
    runtimeClearTransientReturnHandoffs()
    runtimeGCSafepoints.poll()
}

// The caller must publish all roots and release locks needed by the collector
// before blocking, and protect native-produced values before resuming.
// DEAD-CDECL-TEST-HOOK: GC-FRAME - Runtime tests exercise blocking transitions.
@_cdecl("__kk_gc_mutator_blocking_begin")
public func __kk_gc_mutator_blocking_begin() {
    runtimeGCSafepoints.beginBlocking()
}

// DEAD-CDECL-TEST-HOOK: GC-FRAME - Runtime tests exercise blocking transitions.
@_cdecl("__kk_gc_mutator_blocking_end")
public func __kk_gc_mutator_blocking_end() {
    runtimeGCSafepoints.endBlocking()
}
