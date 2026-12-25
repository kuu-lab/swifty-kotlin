package java.util.concurrent.atomic

import kotlin.internal.KsSymbolName

// Native compatibility for the JDK atomic handle. The JVM continues to use
// its platform class. Retain the existing KSwiftK load/store/exchange/value
// compatibility members along with the Java-style aliases.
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
        __kkJavaAtomicBooleanStore(this, value)
    }

    public fun get(): Boolean = load()

    public fun set(value: Boolean) {
        store(value)
    }

    public fun getAndSet(newValue: Boolean): Boolean = exchange(newValue)

    public fun compareAndSet(expectedValue: Boolean, newValue: Boolean): Boolean =
        compareAndExchange(expectedValue, newValue) == expectedValue

    public fun weakCompareAndSet(expect: Boolean, update: Boolean): Boolean =
        compareAndSet(expect, update)

    public fun lazySet(newValue: Boolean): Unit = store(newValue)

    public var value: Boolean
        get() = load()
        set(value) {
            store(value)
        }
}

@KsSymbolName("__kk_atomic_bool_store")
private external fun __kkJavaAtomicBooleanStore(receiver: AtomicBoolean, value: Boolean): Int
