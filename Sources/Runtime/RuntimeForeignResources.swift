import Foundation

/// ARC-owned SDK resource attached to a managed Kotlin wrapper. The lease is
/// an edge from its Kotlin owner, not a global Kotlin root. Destroy retired
/// leases after releasing the GC lock: SDK deinits can dispose pinned callbacks.
final class RuntimeForeignResourceLease: @unchecked Sendable {
    let value: AnyObject
    var owner: UInt?
    var dependentRoots: [UInt]
    var attachmentRoots: [UInt] = []
    var attachments: [AnyObject] = []
    init(value: AnyObject, dependentRoots: [UInt] = []) {
        self.value = value
        self.dependentRoots = dependentRoots
    }
}

func runtimeForeignResourceCreate(_ value: AnyObject, roots: [UInt] = []) -> Int {
    runtimeStorage.withGCLock { state in
        let token = state.nextForeignResourceToken
        precondition(token < Int.max)
        state.nextForeignResourceToken += 1
        state.foreignResources[token] = RuntimeForeignResourceLease(value: value, dependentRoots: roots)
        return token
    }
}

func runtimeForeignResource<T: AnyObject>(_ token: Int, as type: T.Type) -> T? {
    runtimeStorage.withGCLock { $0.foreignResources[token]?.value as? T }
}

func runtimeForeignResourceAttach(_ token: Int, owner: Int) -> Bool {
    runtimeStorage.withGCLock { state in
        let key = UInt(bitPattern: owner)
        guard state.heapObjects[key] != nil || state.objectPointers.contains(key), let lease = state.foreignResources[token],
              lease.owner == nil || lease.owner == key else { return false }
        lease.owner = key
        return true
    }
}

func runtimeForeignResourceForOwner<T: AnyObject>(_ owner: Int, as type: T.Type) -> T? {
    runtimeStorage.withGCLock { state in
        state.foreignResources.values.first { $0.owner == UInt(bitPattern: owner) }?.value as? T
    }
}

final class RuntimeForeignCallbackPin: @unchecked Sendable {
    private let root: Int
    private let lock = NSLock()
    private var active = true
    init(root: Int) {
        self.root = root
        runtimeStorage.withGCLock { $0.pinnedObjectCounts[UInt(bitPattern: root), default: 0] += 1 }
    }
    /// Call only after all users of this pin have finished accessing its root.
    func finish() {
        lock.lock()
        defer { lock.unlock() }
        guard active else { return }
        active = false
        runtimeStorage.withGCLock { state in
            let key = UInt(bitPattern: root)
            if let count = state.pinnedObjectCounts[key], count > 1 {
                state.pinnedObjectCounts[key] = count - 1
            } else { state.pinnedObjectCounts.removeValue(forKey: key) }
        }
    }

    deinit { finish() }
}

/// Keeps queued native arguments pinned and blocks test reset until the pins
/// are removed. The caller must keep the values rooted until construction.
final class RuntimeQueuedGCRoots: @unchecked Sendable {
    private let lock = NSLock()
    private let resetLease: RuntimeGCResetWorkLease
    private var pins: [RuntimeForeignCallbackPin]
    private var active = true

    init(_ roots: [Int]) {
        resetLease = RuntimeGCResetWorkLease()
        pins = roots.map { RuntimeForeignCallbackPin(root: $0) }
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }
        guard active else { return }
        active = false
        for pin in pins { pin.finish() }
        pins.removeAll()
        resetLease.finish()
    }

    deinit { finish() }
}

/// Transfer matching leases in dictionary iteration order directly into the
/// caller's retirement array. The caller holds gcLock and keeps the array
/// alive after unlocking; SDK deinits may reenter the runtime.
private func transferForeignResources(
    ownedBy key: UInt,
    from resources: inout [Int: RuntimeForeignResourceLease],
    into retired: inout [RuntimeForeignResourceLease]
) {
    let tokens = resources.compactMap { $0.value.owner == key ? $0.key : nil }
    for token in tokens {
        if let lease = resources.removeValue(forKey: token) {
            retired.append(lease)
        }
    }
}

extension GCState {
    mutating func retireForeignResources(ownedBy key: UInt) {
        transferForeignResources(ownedBy: key, from: &foreignResources, into: &retiredForeignResources)
    }
}

/// Retained RuntimeObjectBox instances have an explicit release lifecycle in
/// the current runtime. Tie SDK resources to that lifecycle too; do not pretend
/// those classes are kk_alloc-managed or independently auto-finalized.
func runtimeForeignResourcesTakeForReleasedOwner(_ owner: Int) -> [RuntimeForeignResourceLease] {
    runtimeStorage.withGCLock { state in
        var retired: [RuntimeForeignResourceLease] = []
        transferForeignResources(ownedBy: UInt(bitPattern: owner), from: &state.foreignResources, into: &retired)
        return retired
    }
}

/// Creation-to-constructor rollback. Release native resources outside the GC lock.
/// A token already attached to a live wrapper is deliberately retained.
func runtimeForeignResourceDiscardUnattached(_ token: Int) {
    let retired = runtimeStorage.withGCLock { state -> RuntimeForeignResourceLease? in
        guard state.foreignResources[token]?.owner == nil else { return nil }
        return state.foreignResources.removeValue(forKey: token)
    }
    withExtendedLifetime(retired) {}
}
