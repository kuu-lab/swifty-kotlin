package kotlin.concurrent

import kotlin.internal.KsSymbolName

// KSwiftK legacy compatibility handle; the official Kotlin atomic Boolean
// API is kotlin.concurrent.atomics.AtomicBoolean.
public class AtomicBoolean {
    @KsSymbolName("kk_atomic_bool_create")
    public constructor(size: Boolean)

    @KsSymbolName("__kk_atomic_bool_load")
    public external fun load(): Boolean

    @KsSymbolName("__kk_atomic_bool_exchange")
    public external fun exchange(new: Boolean): Boolean

    @KsSymbolName("__kk_atomic_bool_compareAndExchange")
    public external fun compareAndExchange(expect: Boolean, update: Boolean): Boolean

    public fun store(value: Boolean) {
        __kkAtomicBooleanStore(this, value)
    }

    public override fun toString(): String = load().toString()

    public fun get(): Boolean = load()

    public fun set(value: Boolean) {
        store(value)
    }

    public fun getAndSet(newValue: Boolean): Boolean = exchange(newValue)

    public fun compareAndSet(expectedValue: Boolean, newValue: Boolean): Boolean =
        compareAndExchange(expectedValue, newValue) == expectedValue

    public fun getAndUpdate(transform: (Boolean) -> Boolean): Boolean {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndExchange(old, newValue) == old) return old
        }
    }

    public fun updateAndGet(transform: (Boolean) -> Boolean): Boolean {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndExchange(old, newValue) == old) return newValue
        }
    }

    public fun fetchAndUpdate(transform: (Boolean) -> Boolean): Boolean {
        while (true) {
            val old = load()
            val newValue = transform(old)
            if (compareAndExchange(old, newValue) == old) return old
        }
    }

    public var value: Boolean
        get() = load()
        set(value) {
            store(value)
        }
}

@KsSymbolName("__kk_atomic_bool_store")
private external fun __kkAtomicBooleanStore(receiver: AtomicBoolean, value: Boolean): Int
