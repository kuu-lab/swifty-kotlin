package java.util.concurrent.atomic

import kotlin.internal.KsSymbolName

// Native KSwiftK compatibility for the JDK reference array. This preserves
// the existing nullable raw member contract; the JVM uses its platform class.
public class AtomicReferenceArray<T> {
    @KsSymbolName("kk_atomic_ref_array_new")
    public constructor(size: Int)

    @KsSymbolName("kk_atomic_ref_array_loadAt")
    public external fun loadAt(index: Int): T?

    @KsSymbolName("kk_atomic_ref_array_storeAt")
    public external fun storeAt(index: Int, value: T?): Unit

    @KsSymbolName("kk_atomic_ref_array_loadAt")
    public external operator fun get(index: Int): T?

    @KsSymbolName("kk_atomic_ref_array_storeAt")
    public external operator fun set(index: Int, value: T?): Unit

    @KsSymbolName("kk_atomic_ref_array_exchangeAt")
    public external fun exchangeAt(index: Int, newValue: T?): T?

    @KsSymbolName("kk_atomic_ref_array_compareAndSetAt")
    public external fun compareAndSetAt(index: Int, expect: T?, update: T?): Boolean

    @KsSymbolName("kk_atomic_ref_array_compareAndExchangeAt")
    public external fun compareAndExchangeAt(index: Int, expect: T?, update: T?): T?

    public fun getAndSet(index: Int, newValue: T?): T? =
        exchangeAt(index, newValue)

    public fun compareAndSet(index: Int, expect: T?, update: T?): Boolean =
        compareAndSetAt(index, expect, update)

    public fun weakCompareAndSet(index: Int, expect: T?, update: T?): Boolean =
        compareAndSet(index, expect, update)

    public fun lazySet(index: Int, newValue: T?): Unit = storeAt(index, newValue)

    public fun length(): Int = size

    public val size: Int
        get() = __kkAtomicRefArraySize()

    @KsSymbolName("kk_atomic_ref_array_size")
    private external fun __kkAtomicRefArraySize(): Int
}
