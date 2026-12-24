package java.util.concurrent.atomic

import kotlin.internal.KsSymbolName

// Native KSwiftK compatibility for the JDK reference array. This preserves
// the existing nullable raw member contract; the JVM uses its platform class.
public class AtomicReferenceArray<T> {
    @KsSymbolName("kk_atomic_ref_array_new")
    public constructor(size: Int)

    public fun loadAt(index: Int): T? {
        checkIndex(index)
        return __kkAtomicRefArrayLoadAt(index)
    }

    public fun storeAt(index: Int, value: T?): Unit {
        checkIndex(index)
        __kkAtomicRefArrayStoreAt(index, value)
    }

    public operator fun get(index: Int): T? = loadAt(index)

    public operator fun set(index: Int, value: T?): Unit = storeAt(index, value)

    public fun exchangeAt(index: Int, newValue: T?): T? {
        checkIndex(index)
        return __kkAtomicRefArrayExchangeAt(index, newValue)
    }

    public fun compareAndSetAt(index: Int, expect: T?, update: T?): Boolean {
        checkIndex(index)
        return __kkAtomicRefArrayCompareAndSetAt(index, expect, update)
    }

    public fun compareAndExchangeAt(index: Int, expect: T?, update: T?): T? {
        checkIndex(index)
        return __kkAtomicRefArrayCompareAndExchangeAt(index, expect, update)
    }

    public fun getAndSet(index: Int, newValue: T?): T? =
        exchangeAt(index, newValue)

    public fun compareAndSet(index: Int, expect: T?, update: T?): Boolean =
        compareAndSetAt(index, expect, update)

    public fun weakCompareAndSet(index: Int, expect: T?, update: T?): Boolean =
        compareAndSet(index, expect, update)

    public fun lazySet(index: Int, newValue: T?): Unit = storeAt(index, newValue)

    public fun length(): Int = size

    public fun getAndUpdate(index: Int, transform: (T?) -> T?): T? {
        while (true) {
            val old: T? = loadAt(index)
            val newValue: T? = transform(old)
            if (compareAndSetAt(index, old, newValue)) return old
        }
    }

    public fun updateAndGet(index: Int, transform: (T?) -> T?): T? {
        while (true) {
            val old: T? = loadAt(index)
            val newValue: T? = transform(old)
            if (compareAndSetAt(index, old, newValue)) return newValue
        }
    }

    public fun getAndAccumulate(index: Int, x: T?, accumulator: (T?, T?) -> T?): T? {
        while (true) {
            val old: T? = loadAt(index)
            val newValue: T? = accumulator(old, x)
            if (compareAndSetAt(index, old, newValue)) return old
        }
    }

    public fun accumulateAndGet(index: Int, x: T?, accumulator: (T?, T?) -> T?): T? {
        while (true) {
            val old: T? = loadAt(index)
            val newValue: T? = accumulator(old, x)
            if (compareAndSetAt(index, old, newValue)) return newValue
        }
    }

    public val size: Int
        get() = __kkAtomicRefArraySize()

    private fun checkIndex(index: Int) {
        val count = size
        if (index < 0 || index >= count) {
            throw IndexOutOfBoundsException("Index $index out of bounds for length $count")
        }
    }

    @KsSymbolName("kk_atomic_ref_array_loadAt")
    private external fun __kkAtomicRefArrayLoadAt(index: Int): T?

    @KsSymbolName("kk_atomic_ref_array_storeAt")
    private external fun __kkAtomicRefArrayStoreAt(index: Int, value: T?): Unit

    @KsSymbolName("kk_atomic_ref_array_exchangeAt")
    private external fun __kkAtomicRefArrayExchangeAt(index: Int, newValue: T?): T?

    @KsSymbolName("kk_atomic_ref_array_compareAndSetAt")
    private external fun __kkAtomicRefArrayCompareAndSetAt(index: Int, expect: T?, update: T?): Boolean

    @KsSymbolName("kk_atomic_ref_array_compareAndExchangeAt")
    private external fun __kkAtomicRefArrayCompareAndExchangeAt(index: Int, expect: T?, update: T?): T?

    @KsSymbolName("kk_atomic_ref_array_size")
    private external fun __kkAtomicRefArraySize(): Int
}
