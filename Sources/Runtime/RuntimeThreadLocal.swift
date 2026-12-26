import Foundation

private final class RuntimeThreadLocalBox {}

// The production caller owns the thread-local lock while operating on this
// state. Independent, unregistered state fixtures can exercise the same
// transitions without touching the runtime singleton or GC.
extension ThreadLocalState {
    func value(receiver: UInt, owner: ObjectIdentifier) -> Int? {
        threadLocalValues[receiver]?[owner]
    }

    mutating func store(receiver: UInt, owner: ObjectIdentifier, value: Int) {
        threadLocalValues[receiver, default: [:]][owner] = value
        threadLocalReceiversByOwner[owner, default: []].insert(receiver)
    }

    // Remove the value and any empty receiver row. The caller updates the
    // reverse owner index in the appropriate order.
    private mutating func removeValue(receiver: UInt, owner: ObjectIdentifier) {
        threadLocalValues[receiver]?.removeValue(forKey: owner)
        if threadLocalValues[receiver]?.isEmpty == true {
            threadLocalValues.removeValue(forKey: receiver)
        }
    }

    mutating func remove(receiver: UInt, owner: ObjectIdentifier) {
        removeValue(receiver: receiver, owner: owner)
        threadLocalReceiversByOwner[owner]?.remove(receiver)
        if threadLocalReceiversByOwner[owner]?.isEmpty == true {
            threadLocalReceiversByOwner.removeValue(forKey: owner)
        }
    }

    mutating func retireOwner(_ owner: ObjectIdentifier) {
        guard let receivers = threadLocalReceiversByOwner.removeValue(forKey: owner) else {
            return
        }
        for receiver in receivers {
            removeValue(receiver: receiver, owner: owner)
        }
    }
}

/// The pthread owns this token until the thread actually terminates. A
/// Foundation Thread object's address alone does not provide that lifetime.
private final class RuntimeThreadLocalOwner {
    deinit {
        let owner = ObjectIdentifier(self)
        runtimeStorage.withThreadLocalLock { state in
            state.retireOwner(owner)
        }
    }
}

private let runtimeThreadLocalOwnerKey = makePthreadKey()

private func runtimeThreadLocalOwner(create: Bool) -> RuntimeThreadLocalOwner? {
    if let existing: RuntimeThreadLocalOwner = pthreadGetValue(runtimeThreadLocalOwnerKey) {
        return existing
    }
    guard create else { return nil }
    let owner = RuntimeThreadLocalOwner()
    pthreadSetValue(runtimeThreadLocalOwnerKey, owner)
    return owner
}

private func runtimeThreadLocalBox(from rawValue: Int) -> RuntimeThreadLocalBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: rawValue) else {
        return nil
    }
    let isThreadLocalBox = runtimeStorage.withThreadLocalLock { state in
        state.threadLocalBoxes.contains(UInt(bitPattern: ptr))
    }
    guard isThreadLocalBox else {
        return nil
    }
    return tryCast(ptr, to: RuntimeThreadLocalBox.self)
}

@_cdecl("__kk_thread_local_new")
public func __kk_thread_local_new() -> Int {
    let box = RuntimeThreadLocalBox()
    let ptr = UnsafeMutableRawPointer(Unmanaged.passRetained(box).toOpaque())
    runtimeStorage.withThreadLocalLock { state in
        state.threadLocalBoxes.insert(UInt(bitPattern: ptr))
    }
    runtimeStorage.withGCLock { state in
        state.objectPointers.insert(UInt(bitPattern: ptr))
    }
    return Int(bitPattern: ptr)
}

@_cdecl("__kk_thread_local_has_value")
public func __kk_thread_local_has_value(_ receiver: Int) -> Int {
    guard let owner = runtimeThreadLocalOwner(create: false) else { return 0 }
    let threadKey = ObjectIdentifier(owner)
    return runtimeStorage.withThreadLocalLock { state in
        state.value(receiver: UInt(bitPattern: receiver), owner: threadKey) == nil ? 0 : 1
    }
}

@_cdecl("__kk_thread_local_value")
public func __kk_thread_local_value(_ receiver: Int) -> Int {
    guard let owner = runtimeThreadLocalOwner(create: false) else { return runtimeNullSentinelInt }
    let threadKey = ObjectIdentifier(owner)
    return runtimeStorage.withThreadLocalLock { state in
        state.value(receiver: UInt(bitPattern: receiver), owner: threadKey) ?? runtimeNullSentinelInt
    }
}

@_cdecl("__kk_thread_local_store")
public func __kk_thread_local_store(_ receiver: Int, _ value: Int) -> Int {
    guard runtimeThreadLocalBox(from: receiver) != nil,
          let owner = runtimeThreadLocalOwner(create: true)
    else { return 0 }
    let threadKey = ObjectIdentifier(owner)
    let receiverKey = UInt(bitPattern: receiver)
    runtimeStorage.withThreadLocalLock { state in
        state.store(receiver: receiverKey, owner: threadKey, value: value)
    }
    return 0
}

@_cdecl("__kk_thread_local_remove")
public func __kk_thread_local_remove(_ receiver: Int) -> Int {
    guard runtimeThreadLocalBox(from: receiver) != nil,
          let owner = runtimeThreadLocalOwner(create: false)
    else { return 0 }
    let threadKey = ObjectIdentifier(owner)
    let receiverKey = UInt(bitPattern: receiver)
    runtimeStorage.withThreadLocalLock { state in
        state.remove(receiver: receiverKey, owner: threadKey)
    }
    return 0
}
