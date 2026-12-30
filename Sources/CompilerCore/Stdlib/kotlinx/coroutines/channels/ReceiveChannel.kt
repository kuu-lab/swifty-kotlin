package kotlinx.coroutines.channels

// KSwiftK currently represents ReceiveChannel as the same runtime Channel
// handle. Keep that compatibility alias until the distinct read-only
// interface has an ordinary runtime dispatch contract.
public typealias ReceiveChannel<T> = Channel<T>
